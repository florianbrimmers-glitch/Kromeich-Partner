from __future__ import annotations

import logging
import os
import re
import time
import unicodedata
from datetime import date

import httpx

from . import problems
from .models import ContactData
from .phone import format_phone_for_contact

logger = logging.getLogger(__name__)

PROPSTACK_BASE_URL = "https://api.propstack.de/v1"
PROPSTACK_BASE_URL_V2 = "https://api.propstack.de/v2"

try:
    import gender_guesser.detector as _gender
    _gender_detector = _gender.Detector(case_sensitive=False)
except Exception:  # Bibliothek fehlt -> Anrede-Fallback wird einfach übersprungen
    _gender_detector = None


def _derive_salutation(first_name: str | None) -> str | None:
    """Leitet 'mr'/'ms' aus dem Vornamen ab – nur bei EINDEUTIGEM Geschlecht.
    Unklare/uni-sex/internationale Namen -> None (Anrede bleibt leer, kein Raten)."""
    if not first_name or _gender_detector is None:
        return None
    token = re.split(r"[ \-]", first_name.strip())[0]
    if not token:
        return None
    guess = _gender_detector.get_gender(token)
    return {"male": "mr", "female": "ms"}.get(guess)


def _norm_name(name: str | None) -> str:
    """Vergleichsform für Firmennamen: nur Buchstaben und Ziffern zählen
    ("L.I.T. AG" == "LIT AG", "GmbH & Co.KG" == "GmbH & Co. KG")."""
    return re.sub(r"[^0-9a-zäöüß]", "", (name or "").lower())


def _company_display_names(record: dict) -> set[str]:
    """Alle Namensformen, unter denen ein Firmen-Datensatz auftauchen kann.
    Altlasten mit last_name == company werden als "X (X)" angezeigt."""
    names = {_norm_name(record.get("name")), _norm_name(record.get("company"))}
    m = re.fullmatch(r"(.+) \((\1)\)", (record.get("name") or "").strip())
    if m:
        names.add(_norm_name(m.group(1)))
    names.discard("")
    return names


_LEGAL_FORMS = re.compile(
    r"\b(gmbh|co|kg|ag|se|mbh|ug|haftungsbeschrankt|ohg|gbr|e ?k|kgaa|inc|ltd|llc|bv|b v|nv|sa|sarl|plc)\b"
)


def _loose_words(name: str | None) -> str:
    """Firmenname ohne Rechtsform, Akzente und Satzzeichen, Wörter durch Leerzeichen
    getrennt ("Goodman Germany GmbH & Co. KG" -> "goodman germany").
    Gleiche Regel wie im Propstack-Connector (propstack-mcp, normalizeCompany)."""
    text = unicodedata.normalize("NFKD", (name or "").lower())
    text = "".join(ch for ch in text if not unicodedata.combining(ch)).replace("ß", "ss")
    text = re.sub(r"[^a-z0-9]+", " ", text).strip()
    return re.sub(r"\s+", " ", _LEGAL_FORMS.sub(" ", text)).strip()


def _company_search_terms(name: str) -> list[str]:
    """Suchbegriffe für die Firmensuche. Die Propstack-Suche verlangt jedes Wort der
    Eingabe: "Goodman Germany AG" findet "Goodman Germany GmbH" nicht. Deshalb
    zusätzlich ohne Rechtsform und – damit auch ein kürzer benannter Datensatz
    ("Goodman") auffällt – mit dem ersten Wort allein."""
    full = re.sub(r"\s+", " ", name.strip())
    core = " ".join(w for w in full.split(" ") if _loose_words(w))
    first = core.split(" ")[0] if core else ""
    terms: list[str] = []
    for term in (full, core, first if " " in core and len(_loose_words(first)) >= 4 else ""):
        if term and term.lower() not in (t.lower() for t in terms):
            terms.append(term)
    return terms


def _is_company_row(record: dict) -> bool:
    """Echter Firmen-Datensatz? Personen, die fälschlich als Firma markiert sind,
    haben einen Vornamen."""
    return bool(record.get("is_company")) and not record.get("first_name")


def _match_companies(company_name: str, records: list[dict]) -> tuple[list[dict], list[dict], list[dict]]:
    """Teilt Suchtreffer ein in (exakt, gleich bis auf Rechtsform, nur ähnlich).

    exakt:    gleicher Name, nur Satz-/Leerzeichen weichen ab ("L.I.T. AG" = "LIT AG")
    gleich:   gleicher Name ohne Rechtsform ("Goodman Germany AG" = "Goodman Germany GmbH")
    ähnlich:  Name ist nur länger oder kürzer ("Goodman" / "Goodman Germany GmbH")
    """
    strict = _norm_name(company_name)
    loose = _loose_words(company_name)
    exact, same, similar = [], [], []
    seen: set = set()
    for rec in records:
        if not _is_company_row(rec) or rec.get("id") is None or rec.get("id") in seen:
            continue
        seen.add(rec.get("id"))
        raw_names = [rec.get("company"), rec.get("name")]
        m = re.fullmatch(r"(.+) \((\1)\)", (rec.get("name") or "").strip())
        if m:
            raw_names.append(m.group(1))
        looses = {_loose_words(n) for n in raw_names} - {""}
        if strict in _company_display_names(rec):
            exact.append(rec)
        elif loose and any(o.replace(" ", "") == loose.replace(" ", "") for o in looses):
            same.append(rec)
        elif loose and any(o.startswith(loose + " ") or loose.startswith(o + " ") for o in looses):
            similar.append(rec)
    return exact, same, similar


def _api_key() -> str:
    return os.environ["PROPSTACK_API_KEY"]


def _api_key_v2() -> str | None:
    return os.environ.get("PROPSTACK_API_V2_CONTACTS")


def _get(url: str, *, params: dict, versuche: int = 3) -> httpx.Response:
    """GET mit Wiederholung bei 429, 5xx und Netzfehlern (lesen ist gefahrlos wiederholbar).

    Seit die Dublettenprüfung vor der KI läuft, folgen die Abfragen dicht aufeinander –
    ein einzelnes 429 darf nicht „Prüfung fehlgeschlagen, Kontakt übersprungen“ heißen."""
    letzter: Exception | None = None
    for versuch in range(versuche):
        if versuch:
            time.sleep(2 ** versuch)
        try:
            response = httpx.get(url, params=params, timeout=30.0)
            if response.status_code == 429 or response.status_code >= 500:
                letzter = httpx.HTTPStatusError(f"HTTP {response.status_code}", request=None, response=response)
                continue
            return response
        except httpx.HTTPError as e:
            letzter = e
    raise letzter if letzter else httpx.HTTPError("GET fehlgeschlagen")


def check_duplicate(email: str) -> bool | None:
    """Prüft, ob ein Kontakt mit dieser Email bereits existiert.
    Gibt None zurück, wenn die Prüfung fehlschlägt (damit kein Duplikat angelegt wird)."""
    try:
        response = _get(f"{PROPSTACK_BASE_URL}/contacts", params={"api_key": _api_key(), "email": email})
        response.raise_for_status()
        data = response.json()
        exists = isinstance(data, list) and len(data) > 0
        if exists:
            logger.info("Propstack duplicate found for %s", email)
        return exists
    except (httpx.HTTPError, ValueError) as e:
        logger.error("Propstack duplicate check failed for %s: %s", email, e)
        return None


def check_duplicate_by_name(first_name: str, last_name: str) -> bool | None:
    """Duplikat-Prüfung über Vor- und Nachname (für Kontakte ohne Email, z.B. Visitenkarten).
    Gibt None zurück, wenn die Prüfung fehlschlägt."""
    try:
        response = _get(
            f"{PROPSTACK_BASE_URL}/contacts",
            params={"api_key": _api_key(), "q": f"{first_name} {last_name}", "per": 25},
        )
        response.raise_for_status()
        data = response.json()
        if not isinstance(data, list):
            return False
        target_first = first_name.strip().lower()
        target_last = last_name.strip().lower()
        # Kein is_company-Filter: es gibt Personen, die fälschlich als Firma
        # markiert sind ("Max Muster (Firma GmbH)"). Echte Firmen-Datensätze
        # haben keinen Vornamen und matchen hier ohnehin nicht.
        for c in data:
            if (
                (c.get("first_name") or "").strip().lower() == target_first
                and (c.get("last_name") or "").strip().lower() == target_last
            ):
                logger.info("Propstack duplicate (name match) found for %s %s", first_name, last_name)
                return True
        return False
    except (httpx.HTTPError, ValueError) as e:
        logger.error("Propstack name duplicate check failed for %s %s: %s", first_name, last_name, e)
        return None


def _has_legal_form(name: str | None) -> bool:
    text = re.sub(r"[^a-z0-9]+", " ", (name or "").lower())
    return bool(_LEGAL_FORMS.search(text))


def _is_short_form_of(company_name: str, record: dict) -> bool:
    """Ist der kürzere der beiden Namen eine Kurzform ohne Rechtsform?
    ("Goodman" zu "Goodman Germany GmbH": ja; "L.I.T. AG" zu "L.I.T. Speditions GmbH": nein)"""
    other = record.get("company") or record.get("name")
    shorter = company_name if len(_loose_words(company_name)) < len(_loose_words(other)) else other
    return not _has_legal_form(shorter)


class CompanyLookupError(Exception):
    """Die Firmensuche ist gescheitert – ob es die Firma gibt, ist unbekannt."""


def find_company(company_name: str) -> int | None:
    """Sucht einen bestehenden Firmen-Datensatz (is_company=true) anhand des Namens.

    None heißt: gesucht und nicht gefunden. Scheitert die Suche selbst (Timeout, 429,
    5xx), wird CompanyLookupError geworfen – früher galt die Firma dann als „nicht
    gefunden“ und wurde neu angelegt, auch wenn es sie längst gab.

    Dieselbe Firma wird auch mit anderer Rechtsform oder Schreibweise wiedererkannt
    und verwendet.

    Nur ähnlich benannte Firma ("Goodman" / "Goodman Germany GmbH"), Entscheidung
    vom 12.11.2026: Sie wird verwendet, wenn es genau eine gibt und der kürzere
    der beiden Namen eine Kurzform ohne Rechtsform ist. Trägt der kürzere Name
    eine Rechtsform ("L.I.T. AG" / "L.I.T. Speditions GmbH"), sind es zwei
    Firmen – dann wird wie bisher neu angelegt."""
    records: list[dict] = []
    try:
        for term in _company_search_terms(company_name):
            response = _get(
                f"{PROPSTACK_BASE_URL}/contacts",
                params={"api_key": _api_key(), "q": term, "per": 50},
            )
            response.raise_for_status()
            data = response.json()
            if isinstance(data, list):
                records.extend(data)
    except (httpx.HTTPError, ValueError) as e:
        raise CompanyLookupError(f"Firmensuche für '{company_name}' fehlgeschlagen: {e}") from e

    exact, same, similar = _match_companies(company_name, records)
    for label, hits in (("gleicher Name", exact), ("gleicher Name, andere Rechtsform/Schreibweise", same)):
        if hits:
            # Bei mehreren Treffern den ältesten Datensatz nehmen (kleinste ID)
            hit = min(hits, key=lambda c: c.get("id"))
            if len(hits) > 1:
                logger.warning("Firma '%s' mehrfach vorhanden (%s): ids=%s – verwende %s",
                               company_name, label, sorted(c.get("id") for c in hits), hit.get("id"))
            logger.info("Firma gefunden (%s): %s -> %s (id=%s)", label, company_name, hit.get("name"), hit.get("id"))
            return hit.get("id")
    if similar:
        listing = ", ".join(f"{c.get('name')} ({c.get('id')})" for c in similar[:5])
        if len(similar) == 1 and _is_short_form_of(company_name, similar[0]):
            logger.warning("Firma '%s' einer ähnlich benannten Firma zugeordnet: %s", company_name, listing)
            return similar[0].get("id")
        logger.warning("Ähnlich benannte Firma vorhanden für '%s': %s – wird nicht verwendet",
                       company_name, listing)
    logger.info("Keine bestehende Firma gefunden für: %s", company_name)
    return None


def create_company(contact: ContactData) -> int | None:
    """Legt eine Firma an (V1 POST + V2 PUT commercial:true). Gibt die ID zurück."""
    client_data: dict = {"last_name": contact.company}
    if contact.street:
        client_data["office_street"] = contact.street
    if contact.house_number:
        client_data["office_house_number"] = contact.house_number
    if contact.zip_code:
        client_data["office_zip_code"] = contact.zip_code
    if contact.city:
        client_data["office_city"] = contact.city
    if contact.country:
        client_data["office_country"] = contact.country
    client_data["description"] = f"KI-Scan (GitHub Actions) vom {date.today().isoformat()} – Firma automatisch angelegt"

    company_id: int | None = None
    try:
        response = httpx.post(
            f"{PROPSTACK_BASE_URL}/contacts",
            params={"api_key": _api_key()},
            json={"client": client_data},
            headers={"Content-Type": "application/json", "Accept": "application/json"},
            timeout=30.0,
        )
        response.raise_for_status()
        company_id = response.json().get("id")
        if not company_id:
            problems.melde("Firma nicht angelegt", f"{contact.company}: Propstack lieferte keine ID")
            return None

        v2_key = _api_key_v2()
        if v2_key:
            # last_name wieder leeren: bleibt er stehen, zeigt Propstack die Firma
            # als "X (X)" an und find_company() findet sie nicht mehr -> Dubletten.
            v2_resp = httpx.put(
                f"{PROPSTACK_BASE_URL_V2}/clients/{company_id}",
                headers={"X-Api-Key": v2_key, "Content-Type": "application/json"},
                json={"commercial": True, "company": contact.company, "last_name": None},
                timeout=30.0,
            )
            if v2_resp.status_code == 200:
                logger.info("Firma angelegt: %s (id=%s, commercial=true)", contact.company, company_id)
            else:
                # Der Datensatz steht jetzt mit last_name=Firma und ohne Firmen-Kennzeichen
                # in Propstack. find_company() findet ihn nie wieder – ohne Nacharbeit
                # entsteht bei jedem weiteren Kontakt dieser Firma eine Dublette.
                problems.melde(
                    "Firma angelegt, aber nicht als Firma gekennzeichnet – bitte in Propstack nachziehen",
                    f"{contact.company} (id {company_id}, HTTP {v2_resp.status_code})",
                )
        else:
            problems.melde(
                "Firma angelegt, aber nicht als Firma gekennzeichnet – bitte in Propstack nachziehen",
                f"{contact.company} (id {company_id}, zweiter Propstack-Schlüssel fehlt)",
            )

        return company_id
    except (httpx.HTTPError, ValueError) as e:
        zusatz = f" – Datensatz {company_id} ist angelegt, aber nicht als Firma gekennzeichnet" if company_id else ""
        problems.melde("Firma nicht angelegt", f"{contact.company}: {type(e).__name__}{zusatz}")
        return company_id


def find_or_create_company(contact: ContactData) -> int | None:
    """Sucht die Firma oder legt sie neu an. Gibt die Firmen-ID zurück."""
    if not contact.company:
        return None
    try:
        company_id = find_company(contact.company)
    except CompanyLookupError as e:
        # Nicht anlegen: Ohne Suchergebnis wäre das womöglich eine Dublette.
        problems.melde("Firma nicht verknüpft – Firmensuche fehlgeschlagen", str(e)[:120])
        return None
    if company_id:
        return company_id
    return create_company(contact)


def link_contact_to_company(person_id: int, company_id: int) -> bool:
    """Verknüpft eine Person mit ihrer Firma (associate) über die V2-API.

    `name` beschreibt client_id und wird am ANDEREN Kontakt angezeigt: Die Zeile
    der Person heißt "Mitarbeiter" und erscheint an der Firma. Die Gegenzeile
    ("Firma", erscheint an der Person) ergänzt Propstack selbst.

    Am 12.11.2026 wurde das irrtümlich auf "Firma" umgestellt; danach stand am
    Kontakt die Firma als "Mitarbeiter" (in der Propstack-Oberfläche geprüft am
    13.11.2026). Nicht wieder umdrehen, ohne in der Oberfläche nachzusehen."""
    v2_key = _api_key_v2()
    if not v2_key:
        problems.melde("Kontakt angelegt, Firma nicht verknüpft", "zweiter Propstack-Schlüssel (PROPSTACK_API_V2_CONTACTS) fehlt")
        return False
    try:
        response = httpx.post(
            f"{PROPSTACK_BASE_URL_V2}/relationships",
            headers={"X-Api-Key": v2_key, "Content-Type": "application/json"},
            json={
                "internal_name": "associate",
                "name": "Mitarbeiter",
                "client_id": person_id,
                "related_client_id": company_id,
            },
            timeout=30.0,
        )
        if response.status_code in (200, 201, 204):
            logger.info("Person %s mit Firma %s verknüpft (Mitarbeiter)", person_id, company_id)
            return True
        # 422 heißt bei Propstack oft „gibt es schon“ – aber nicht immer. Dieser Import
        # verknüpft nur eben angelegte Personen; „schon verknüpft“ kann hier nicht stimmen.
        problems.melde(
            "Kontakt angelegt, Firma nicht verknüpft",
            f"Person {person_id} -> Firma {company_id}: HTTP {response.status_code}",
        )
        return False
    except httpx.HTTPError as e:
        problems.melde(
            "Kontakt angelegt, Firma nicht verknüpft",
            f"Person {person_id} -> Firma {company_id}: {type(e).__name__}",
        )
        return False


def _land_fuer_vorwahl(contact: ContactData) -> str:
    """Welches Land gilt für eine Nummer OHNE Ländervorwahl?

    Der Import kennt das Land nicht aus der Signatur – contact.country ist immer
    „Deutschland“ (Vorgabe in ContactData, die KI füllt das Feld nicht). Deshalb darf
    contact.country hier NICHT an format_phone gehen: Blind +49 zu ergänzen machte aus
    „0664 1234567“ (Wien) eine deutsche Nummer. Deshalb nur bei einem Beleg: fünfstellige PLZ oder E-Mail-Adresse auf .de.
    Sonst „unbekannt“ – dann bleibt eine Nummer ohne Ländervorwahl, wie sie ist; die
    „(0)“ nach einer vorhandenen Ländervorwahl fällt trotzdem weg."""
    plz = (contact.zip_code or "").strip()
    if re.fullmatch(r"\d{5}", plz) or (contact.email or "").strip().lower().endswith(".de"):
        return "Deutschland"
    return "unbekannt"


def _clean_phone(number: str, country: str | None) -> str:
    # format_phone_for_contact rät nicht (Connector v0.12.5): eine deutsche Mobilnummer
    # ohne Ländervorwahl bleibt bei einem Kontakt im Ausland unverändert.
    clean = format_phone_for_contact(number, country) or number
    if clean != number:
        logger.info("Telefonnummer bereinigt: %r -> %r", number, clean)
    return clean


# Schlüssel im Rückgabewert von create_contact, wenn Propstack die Adresse schon kennt.
BEREITS_VORHANDEN = "bereits_vorhanden"


def create_contact(
    contact: ContactData,
    group_ids: list[str] | None = None,
    quelle: str = "Email-Signatur",
) -> dict | None:
    client_data: dict = {}

    if contact.first_name:
        client_data["first_name"] = contact.first_name
    if contact.last_name:
        client_data["last_name"] = contact.last_name

    if contact.email:
        client_data["email"] = contact.email

    # Nummern einheitlich und wählbar schreiben – dieselbe Regel wie im Connector
    # (src/phone.py): keine 0 nach der Ländervorwahl, "00" -> "+", ohne Vorwahl +49 –
    # aber nur mit Beleg, dass der Kontakt in Deutschland sitzt (_land_fuer_vorwahl).
    # Aus Signaturen kommt oft "+49 (0) 151 …".
    land = _land_fuer_vorwahl(contact)
    if contact.phone:
        client_data["office_phone"] = _clean_phone(contact.phone, land)
    # Mobilnummern gehören in office_cell – ein Feld "mobile" kennt die
    # Propstack-API nicht, sie verwirft es ohne Fehlermeldung (HTTP 200).
    if contact.mobile:
        client_data["office_cell"] = _clean_phone(contact.mobile, land)
    if contact.company:
        client_data["company"] = contact.company
    if contact.position:
        client_data["position"] = contact.position
    if contact.street:
        client_data["office_street"] = contact.street
    if contact.house_number:
        client_data["office_house_number"] = contact.house_number
    if contact.zip_code:
        client_data["office_zip_code"] = contact.zip_code
    if contact.city:
        client_data["office_city"] = contact.city
    if contact.country:
        client_data["office_country"] = contact.country

    # Anrede: explizit aus der Signatur/Karte, sonst eindeutiger Namens-Fallback
    salutation = contact.salutation or _derive_salutation(contact.first_name)
    if salutation:
        client_data["salutation"] = salutation

    if group_ids:
        client_data["mailchimp_interest_ids"] = group_ids

    client_data["description"] = f"KI-Scan (GitHub Actions) vom {date.today().isoformat()} aus {quelle}"

    payload = {"client": client_data}

    try:
        response = httpx.post(
            f"{PROPSTACK_BASE_URL}/contacts",
            params={"api_key": _api_key()},
            json=payload,
            headers={"Content-Type": "application/json", "Accept": "application/json"},
            timeout=30.0,
        )
        response.raise_for_status()
        result = response.json()
        name = f"{contact.first_name or ''} {contact.last_name or ''}".strip()
        logger.info("Created contact in Propstack: %s (%s)", name, contact.email)
        return result
    except httpx.HTTPStatusError as e:
        text = e.response.text if e.response is not None else ""
        if e.response is not None and e.response.status_code == 400 and "bereits als Unterkontakt" in text:
            # Die Adresse steht als Unterkontakt bei einer anderen Person. Die Dublettenprüfung
            # (GET /contacts?email=) findet Unterkontakte nicht, Propstack lehnt die Anlage ab.
            # Das ist keine Störung, sondern „schon da“ (live 09./10.12.2026).
            logger.info("Bereits als Unterkontakt in Propstack: %s – %s", contact.email, text)
            return {BEREITS_VORHANDEN: text}
        logger.error(
            "Propstack create contact failed for %s: %s - %s",
            contact.email,
            e.response.status_code,
            e.response.text,
        )
        return None
    except (httpx.HTTPError, ValueError) as e:
        logger.error("Propstack create contact failed for %s: %s", contact.email, e)
        return None
