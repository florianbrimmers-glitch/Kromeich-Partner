"""Neue Standorte über den Propstack-Connector anlegen – ohne KI, mit festen Vorlagen.

Angelegt wird nur, was in Propstack gar nicht vorkommt (weder Standort noch Ort + Fläche), immer in
„Vorbereitung“ und inaktiv. Alles andere meldet der Bericht: Dort ist jede Richtung eine Entscheidung.
Der Connector prüft noch einmal auf Dubletten, liest zurück und schreibt die Prüfaufgabe.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import re
import time
from dataclasses import dataclass

import httpx

from .quellen import Angebot

STATUS_VORBEREITUNG = 163673
SUBJEKT = "eigentuemer-listen"              # muss in propstack-mcp/src/auth/service-token.ts stehen
TOKEN_GUELTIG_SEKUNDEN = 1500


@dataclass(frozen=True)
class Eigentuemer:
    firma: str                              # so steht der Name im Feld „Eigentümer“ der übrigen Einheiten
    kontakt_id: int
    vorgabe: str = ""


# Die Kontakte sind die, mit denen die Projekte der vier heute verknüpft sind (22.12.2026, nur gelesen) – bei GARBE
# nicht die gleichnamige Firma 35208583. Provisionsfrei und ausgeblendete Adresse: so steht der Bestand der vier.
EIGENTUEMER = {
    "GARBE": Eigentuemer("GARBE Industrial GmbH & Co. KG", 17958647,
                         "Vorgabe von GARBE: keine Online-Veröffentlichung durch externe Makler (Newsletter Flächenchancen, 08.10.2026)."),
    "P3": Eigentuemer("P3 Logistic Parks GmbH", 18028616),
    "CTP": Eigentuemer("CTP Invest Germany GmbH", 17272050),
    "Sirius": Eigentuemer("Sirius Facilities GmbH", 18129778),
}


@dataclass(frozen=True)
class Vorhaben:
    """Ein neuer Standort: bei mehreren Einheiten ein Projekt mit Einheiten, sonst ein Einzelobjekt."""
    quelle: str
    objekt: str
    anschrift: str
    projekt: dict | None
    einheiten: tuple[dict, ...]
    offen: tuple[str, ...] = ()

    @property
    def flaeche(self) -> float:
        return sum(e["industrial_area"] for e in self.einheiten)


def _m2(z: float) -> str:
    return f"{z:,.0f}".replace(",", ".") + " m²"


def titel(a: Angebot) -> str:
    return f"Logistikhalle in ({a.plz[:2]}) {re.sub(r'\s*\(.*?\)', '', a.ort).strip()}"


def hoehe(text: str) -> float | None:
    """„ca. 12,20 m UKB“ → 12.2; „7 – 8 m“, „6,5 m / 8,5 m“ → None (kein einzelner Wert, steht dann im Text)."""
    werte = {float(z.replace(",", ".")) for z in re.findall(r"\d{1,2}(?:,\d{1,2})?(?=\s*(?:m\b|–|-|bis))", text)}
    return werte.pop() if len(werte) == 1 else None


def bodenlast(text: str) -> float | None:
    werte = {float(z.replace(",", ".")) for z in re.findall(r"(\d{1,2}(?:,\d+)?)\s*t\s*/\s*m", text)}
    return werte.pop() * 1000 if len(werte) == 1 else None


def tore(text: str) -> tuple[int | None, int | None]:
    """„13 Überladebrücken sowie 2 ebenerdiges Sektionaltor“ → (13, 2)."""
    rampe = re.search(r"(\d+)\s*(?:Überladebrücke|Rampentor|Dock)", text, re.IGNORECASE)
    eben = re.search(r"(\d+)\s*(?:ebenerdig|Sektionaltor)", text, re.IGNORECASE)
    return (int(rampe[1]) if rampe else None, int(eben[1]) if eben else None)


def bezug(text: str) -> str:
    text = re.sub(r"^ab\s+(?=sofort|nach|\d{2}\.)", "", text.strip(), flags=re.IGNORECASE)
    return text[:100] or "auf Anfrage"


def _beschreibung(teile: list[Angebot]) -> str:
    halle, mezz, buero = (sum(getattr(a, k) or 0 for a in teile) for k in ("halle", "mezzanine", "buero"))
    flaechen = [f"ca. {_m2(halle)} Hallenfläche"]
    if mezz:
        flaechen.append(f"ca. {_m2(mezz)} Mezzaninefläche")
    if buero:
        flaechen.append(f"ca. {_m2(buero)} " + ("Büro- und Mezzaninefläche" if teile[0].buero_mit_mezzanine else "Bürofläche"))
    satz = f"Verfügbar sind {', '.join(flaechen[:-1])}{' und ' if flaechen[:-1] else ''}{flaechen[-1]}."
    if len(teile) > 1:
        satz += f" Die Fläche verteilt sich auf {len(teile)} Einheiten."
    zeiten = {bezug(a.verfuegbar) for a in teile}
    if len(zeiten) == 1:
        satz += f" Verfügbarkeit: {zeiten.pop()}."
    return satz


def _ausstattung(a: Angebot) -> str:
    zeilen = []
    if 0 < len(a.hoehe) <= 80 and (hoehe(a.hoehe) is None or a.hoehe.startswith("bis")):
        zeilen.append(re.sub(r"\s*/\s*Hallenhöhe \(UKB\):", " /", a.hoehe) if "höhe" in a.hoehe else f"Hallenhöhe {a.hoehe}")
    if a.tore and tore(a.tore) == (None, None):
        zeilen.append(f"Andienung: {a.tore}")
    return "\n".join(f"- {z}" for z in zeilen)


def _ohne_leere(d: dict) -> dict:
    return {k: v for k, v in d.items() if v not in (None, "", 0, [], {})}


def _einheit(a: Angebot, stand: str) -> dict:
    wer = EIGENTUEMER[a.quelle]
    rampen, eben = tore(a.tore)
    teilbar = a.teilbar_ab if a.teilbar_ab and a.teilbar_ab < a.halle else None    # Drei Gleichen 01: 1.850 m² „teilbar ab 1.900“
    return _ohne_leere({
        "marketing_type": "RENT", "rs_type": "INDUSTRY", "rs_category": "HALL", "status_id": STATUS_VORBEREITUNG,
        "owner_contact_id": wer.kontakt_id, "commission": "provisionsfrei",
        "internal_commission": f"Provisionsfrei wie die übrigen Einheiten dieses Eigentümers; für dieses Objekt nicht gesondert bestätigt ({stand})",
        "industrial_area": a.halle, "usable_floor_space": a.buero, "mezzanine_area": a.mezzanine,
        "hall_divisible_from": teilbar, "hall_height": hoehe(a.hoehe), "floor_load": bodenlast(a.boden),
        "dock_doors": rampen, "ground_level_doors": eben, "free_from": bezug(a.verfuegbar),
        "custom_fields": {"objekt_webseiten_url": a.url, "eigentumer": wer.firma},
        "source_link": a.url, "developer_project_name": a.objekt[:200],
        "internal_note": " ".join(filter(None, [f"Angelegt aus der Flächenliste auf der Webseite des Eigentümers, Stand {stand}.", wer.vorgabe])),
    })


def _schlicht(text: str) -> str:
    return text.lower().translate(str.maketrans({"ä": "ae", "ö": "oe", "ü": "ue", "ß": "ss"}))


def _offen(teile: list[Angebot]) -> list[str]:
    punkte = []
    wort = _schlicht(re.split(r"[\s(/-]", teile[0].ort)[0])
    if wort and wort not in _schlicht(teile[0].objekt + teile[0].url):
        # GARBE Gallin trug im August 2026 die Anschrift von Ritterhude (Vermerk an Einheit 5885042)
        punkte.append(f"Der Ort der Anschrift ({teile[0].ort}) steht nicht im Namen des Objekts – Anschrift prüfen")
    punkte += list(dict.fromkeys(h for a in teile for h in a.hinweise if "widerspricht" in h or "berichtigt" in h or "Übersicht" in h))
    if teile[0].buero_mit_mezzanine and any(a.buero for a in teile):
        punkte.append("Büro und Mezzanine nennt der Eigentümer nur zusammen; der Wert steht unter Bürofläche")
    if any(a.teilbar_ab and a.teilbar_ab >= a.halle for a in teile):
        punkte.append("„Teilbar ab“ ist auf der Webseite bei mindestens einer Einheit so groß wie die Halle; nicht übernommen")
    return punkte


def plane(teile: list[Angebot], stand: str) -> Vorhaben | None:
    """Alle Einheiten einer Webseite → ein Vorhaben. None, wenn die Anschrift fehlt (dann nur melden)."""
    a = teile[0]
    if not (a.strasse and a.plz and a.ort):
        return None
    ort = re.sub(r"\s*\(.*?\)", "", a.ort).strip()
    adresse = _ohne_leere({"street": a.strasse, "house_number": a.hausnummer, "zip_code": a.plz, "city": ort, "hide_address": True})
    texte = _ohne_leere({"description_note": _beschreibung(teile), "furnishing_note": _ausstattung(a)})
    offen = _offen(teile)
    if len(teile) == 1:
        einheit = {**_einheit(a, stand), **adresse, **texte, "title": titel(a)}
        if offen:
            einheit["internal_note"] += " Offen: " + "; ".join(offen) + "."
        return Vorhaben(a.quelle, a.objekt, a.anschrift, None, (einheit,), tuple(offen))
    wer = EIGENTUEMER[a.quelle]
    projekt = _ohne_leere({
        "name": titel(a).replace("Logistikhalle", "Logistikpark"), "marketing_type": "RENT", **adresse, **texte,
        "owner_contact_id": wer.kontakt_id, "commission": "provisionsfrei",
        "internal_commission": _einheit(a, stand)["internal_commission"], "source_link": a.url,
        "developer_project_name": a.objekt[:200], "internal_note": _einheit(a, stand)["internal_note"], "review_notes": offen,
    })
    # Beschreibung, Lage, Adresse und Provision übernimmt der Connector vom Projekt
    einheiten = tuple({**{k: v for k, v in _einheit(x, stand).items() if k not in ("commission", "internal_note")},
                       "unit_id": (x.einheit if not x.einheit[:1].isdigit() else f"Unit {x.einheit}")[:50] or f"Unit {i}"}
                      for i, x in enumerate(teile, 1))
    return Vorhaben(a.quelle, a.objekt, a.anschrift, projekt, einheiten, tuple(offen))


# --- Connector ---------------------------------------------------------------------------


class ConnectorFehler(RuntimeError):
    pass


def _b64(daten: bytes) -> str:
    return base64.urlsafe_b64encode(daten).rstrip(b"=").decode()


def service_token(secret: str, broker_id: int, jetzt: float | None = None) -> str:
    """Gleiches Format wie objekte_handler/anlage.py. „ts“ ist dort die Slack-Nachricht, hier der Beginn des Laufs."""
    jetzt = int(jetzt if jetzt is not None else time.time())
    inhalt = _b64(json.dumps({"sub": SUBJEKT, "broker_id": broker_id, "ts": f"{jetzt}.000000", "iat": jetzt,
                              "exp": jetzt + TOKEN_GUELTIG_SEKUNDEN}, separators=(",", ":")).encode())
    signatur = _b64(hmac.new(secret.encode(), f"svc.{inhalt}".encode(), hashlib.sha256).digest())
    return f"svc.{inhalt}.{signatur}"


class Connector:
    """Kleiner MCP-Client (Streamable HTTP): initialize, dann ein Werkzeug nach dem anderen."""

    def __init__(self, url: str, token: str, client: httpx.Client | None = None):
        self.url, self.nr = url, 0
        self.http = client or httpx.Client(timeout=180.0)
        self.http.headers.update({"Authorization": f"Bearer {token}", "Accept": "application/json, text/event-stream",
                                  "Content-Type": "application/json"})
        antwort = self._rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                           "clientInfo": {"name": SUBJEKT, "version": "1"}})
        self.http.headers["MCP-Protocol-Version"] = antwort.get("protocolVersion", "2025-06-18")
        self._sende({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def _sende(self, nachricht: dict) -> httpx.Response:
        antwort = self.http.post(self.url, content=json.dumps(nachricht).encode())
        if antwort.status_code == 401:
            raise ConnectorFehler("Der Connector lehnt das Service-Token ab (401): Secret falsch oder Subjekt „eigentuemer-listen“ dort nicht freigeschaltet")
        if antwort.status_code >= 400:
            raise ConnectorFehler(f"Connector antwortet mit {antwort.status_code}: {antwort.text[:300]}")
        if kennung := antwort.headers.get("mcp-session-id"):
            self.http.headers["mcp-session-id"] = kennung
        return antwort

    def _rpc(self, methode: str, params: dict) -> dict:
        self.nr += 1
        antwort = self._sende({"jsonrpc": "2.0", "id": self.nr, "method": methode, "params": params})
        text = antwort.content.decode("utf-8")
        bloecke = ([text] if "event-stream" not in antwort.headers.get("Content-Type", "")
                   else ["\n".join(z[5:].strip() for z in b.split("\n") if z.startswith("data:")) for b in re.split(r"\r?\n\r?\n", text)])
        for block in filter(str.strip, bloecke):
            daten = json.loads(block)
            if daten.get("id") == self.nr:
                if "error" in daten:
                    raise ConnectorFehler(f"{methode}: {daten['error'].get('message')}")
                return daten["result"]
        raise ConnectorFehler(f"{methode}: keine Antwort auf die Anfrage")

    def rufe(self, werkzeug: str, **angaben) -> dict:
        """Kein zweiter Versuch: Nach einem Abbruch ist offen, ob der Datensatz schon entstanden ist."""
        ergebnis = self._rpc("tools/call", {"name": werkzeug, "arguments": angaben})
        text = "\n".join(t.get("text", "") for t in ergebnis.get("content", []) if t.get("type") == "text")
        if ergebnis.get("isError"):
            raise ConnectorFehler(f"{werkzeug}: {text[:500]}")
        try:
            return json.loads(text)
        except json.JSONDecodeError as fehler:
            raise ConnectorFehler(f"{werkzeug}: Antwort nicht lesbar: {text[:300]}") from fehler


def _id(ergebnis: dict, was: str) -> int:
    """Blockiert die Dublettenprüfung, kommt eine Antwort ohne `created` – das ist kein angelegter Datensatz."""
    if ergebnis.get("created") and isinstance(ergebnis.get("id"), int):
        return ergebnis["id"]
    raise ConnectorFehler(f"{was} nicht angelegt: {json.dumps(ergebnis, ensure_ascii=False)[:400]}")


def _luecken(ergebnis: dict) -> list:
    """Was nicht gespeichert wurde. Kennt OpenStreetMap die Adresse nicht, steht das nur unter `coordinates`, nicht unter
    `fehlgeschlagen` (23.12.2026: Dresden, Drei Gleichen) – ohne Lage findet aber kein Umkreis-Gesuch die Fläche."""
    luecken, lage = list(ergebnis.get("fehlgeschlagen") or []), ergebnis.get("coordinates")
    if lage and not lage.get("verified") and not any(isinstance(x, dict) and x.get("schritt") == "Koordinaten" for x in luecken):
        luecken.append({"schritt": "Koordinaten", "grund": lage.get("note") or "nicht gesetzt"})
    return luecken


def lege_an(connector: Connector, v: Vorhaben, protokoll: list[dict]) -> None:
    """Schreibt nacheinander. Jeder angelegte Datensatz steht sofort im Protokoll, auch wenn der nächste scheitert."""
    projekt_id = None
    if v.projekt:
        ergebnis = connector.rufe("create_project", **v.projekt)
        projekt_id = _id(ergebnis, "Projekt")
        protokoll.append({"quelle": v.quelle, "objekt": v.objekt, "art": "Projekt", "id": projekt_id, "fehlgeschlagen": _luecken(ergebnis)})
    for angaben in v.einheiten:
        if projekt_id:
            angaben = {**angaben, "project_id": projekt_id}
        ergebnis = connector.rufe("create_object", **angaben)
        einheit_id = _id(ergebnis, "Einheit")
        protokoll.append({"quelle": v.quelle, "objekt": v.objekt, "art": "Einheit", "id": einheit_id, "projekt_id": projekt_id,
                          "halle": angaben["industrial_area"], "fehlgeschlagen": _luecken(ergebnis)})
        gelesen = connector.rufe("get_object", id=einheit_id)
        if abs((gelesen.get("industrial_area") or 0) - angaben["industrial_area"]) > 1 or gelesen.get("status") != "Vorbereitung":
            raise ConnectorFehler(f"{v.objekt}: Einheit {einheit_id} steht nach dem Anlegen anders in Propstack "
                                  f"({gelesen.get('industrial_area')} m², {gelesen.get('status')})")
