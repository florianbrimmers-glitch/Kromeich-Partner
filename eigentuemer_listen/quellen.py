"""Die vollständigen Flächenlisten von GARBE, P3, Sirius und CTP – von deren Webseiten, ohne KI.

Warum nicht aus den E-Mails (Befund 22.12.2026, README): Nur GARBE verschickt eine Liste. P3 zeigt in
der Mail 5 Parks, auf der Webseite 17 mit freier Fläche; CTP einige Glanzlichter, zuletzt im September;
Sirius nur den Hinweis auf sein Maklerportal.

Jede Quelle prüft selbst, ob sie vollständig gelesen ist. Ist sie es nicht, gibt es `QuelleUnlesbar`
und der Lauf wird rot – eine halbe Liste sähe sonst aus, als wären Flächen vom Markt.
"""
from __future__ import annotations

import html as html_modul
import json
import re
import time
from collections.abc import Callable
from dataclasses import dataclass, field, replace

import httpx

from .felder import adresse_teile, flaechen, zahl
from .seite import lies, nach

KENNUNG = "Mozilla/5.0 (compatible; Flaechenabgleich/1.0)"
PAUSE_SEKUNDEN = 0.3


class QuelleUnlesbar(RuntimeError):
    """Die Liste ließ sich nicht vollständig lesen."""


@dataclass(frozen=True)
class Angebot:
    quelle: str
    url: str
    objekt: str                       # „Neubau Logistikimmobilie Soest“, „CTPark KREFELD“
    einheit: str = ""                 # „01“, „Warehouse 1“ – leer, wenn die Quelle nur das Objekt nennt
    strasse: str = ""
    hausnummer: str = ""
    plz: str = ""
    ort: str = ""
    halle: float | None = None        # m² Halle, Lager oder Produktion
    buero: float | None = None
    buero_mit_mezzanine: bool = False  # CTP nennt Büro und Mezzanine in einer Zahl
    mezzanine: float | None = None
    teilbar_ab: float | None = None
    hoehe: str = ""
    boden: str = ""
    tore: str = ""
    verfuegbar: str = ""              # Wortlaut der Quelle
    in_entwicklung: bool = False
    hinweise: tuple[str, ...] = field(default=())

    @property
    def schluessel(self) -> str:
        return f"{self.url}#{self.einheit}" if self.einheit else self.url

    @property
    def anschrift(self) -> str:
        return ", ".join(t for t in (" ".join(t for t in (self.strasse, self.hausnummer) if t),
                                     " ".join(t for t in (self.plz, self.ort) if t)) if t)


class Netz:
    """Abrufe mit Pause und Wiederholung. Nur öffentliche Seiten, keine Anmeldung."""

    def __init__(self, client: httpx.Client | None = None, pause: float = PAUSE_SEKUNDEN):
        self._client = client or httpx.Client(timeout=40.0, follow_redirects=True, headers={"User-Agent": KENNUNG})
        self._pause = pause

    def _rufe(self, art: str, url: str, **kw) -> httpx.Response:
        letzter = ""
        for versuch in range(3):
            try:
                antwort = self._client.request(art, url, **kw)
                if antwort.status_code == 200:
                    time.sleep(self._pause)
                    return antwort
                letzter = f"HTTP {antwort.status_code}"
                if antwort.status_code < 500 and antwort.status_code != 429:
                    break
            except httpx.HTTPError as exc:
                letzter = type(exc).__name__
            time.sleep(self._pause * 5 * (versuch + 1))
        raise QuelleUnlesbar(f"{url}: {letzter}")

    def hole(self, url: str) -> str:
        return self._rufe("GET", url).text

    def sende(self, url: str, daten: dict, kopf: dict) -> dict:
        return self._rufe("POST", url, json=daten, headers=kopf).json()


# --- GARBE ------------------------------------------------------------------------------------

GARBE_LISTE = "https://www.garbe-industrial.de/mietflaechen/"
_GARBE_HALLE = re.compile(r"(?:halle|produktion|lager|logistik)", re.IGNORECASE)
_GARBE_NICHT_HALLE = re.compile(r"höhe|belast|büro|andienung|beleuchtung|grundst|temperatur|beheiz|tragkraft|boden", re.IGNORECASE)


def _garbe_kacheln(liste: str) -> list[dict]:
    kacheln = []
    for block in liste.split('<div class="property-box"')[1:]:
        url = re.search(r'href="(https://www\.garbe-industrial\.de/mietflaechen/[^"]+)"', block)
        kopf = re.search(r"<h3>([^<]*)</h3>\s*</a>\s*<p>([^<]*)</p>", block)
        anschrift = re.search(r'class="adresse">\s*<p>([^<]*)</p>', block)
        art = re.search(r'data-type="([^"]*)"', block)
        if not url or not kopf:
            raise QuelleUnlesbar("GARBE: Kachel ohne Link oder Titel – Aufbau der Seite geändert?")
        kacheln.append({
            "url": url.group(1),
            "titel": html_modul.unescape(kopf.group(1)).strip(),
            "ort": html_modul.unescape(kopf.group(2)).strip(),
            "anschrift": html_modul.unescape(anschrift.group(1)).replace("\u200b", "").strip() if anschrift else "",
            "neubau": bool(art and art.group(1) == "neubauprojekt"),
            "tabelle": {z[0].rstrip(":"): z[1] for t in lies("<div" + block)[1] for z in t if len(z) >= 2},
        })
    return kacheln


# Mehrere Einheiten in einer Zelle: „Unit 1: ca. 7.189 m² Unit 2: ca. 9.264 m²“ (Kamen, Ludwigsau),
# „Bestand: ca. 13.848 m² (Unit 1-5) Neubau: ca. 3.633 m²“ (Bremen)
_TEIL = re.compile(r"((?:Unit|Halle)\s?\d+|Bestand|Neubau)\s*:\s*(.*?)(?=(?:(?:Unit|Halle)\s?\d+|Bestand|Neubau)\s*:|$)")


def _teile(text: str) -> dict[str, str]:
    return {m.group(1): m.group(2).strip() for m in _TEIL.finditer(text)}


def garbe_angebote(kachel: dict, detail: str) -> list[Angebot]:
    _, tabellen = lies(detail)
    werte = [(z[0].rstrip(": "), z[1]) for t in tabellen for z in t if len(z) >= 2]

    def wert(*muster: str) -> str:
        return next((v for m in muster for k, v in werte if re.search(m, k, re.IGNORECASE)), "")

    def erste(text: str) -> float | None:
        return next(iter(flaechen(text)), None)

    strasse, nummer, plz, ort = adresse_teile(kachel["anschrift"])
    buero, mezzanine = wert(r"büro"), wert(r"mezzanin")
    verfuegbar = wert(r"verfügbar ab", r"^verfügbarkeit", r"^verfügbar$", r"bezug")
    grund = dict(
        quelle="GARBE", url=kachel["url"], objekt=f"{kachel['titel']} {kachel['ort']}".strip(),
        strasse=strasse, hausnummer=nummer, plz=plz, ort=ort or kachel["ort"],
        hoehe=wert(r"^hallenhöhe", r"höhe"), boden=wert(r"bodenbelast", r"bodentrag"), tore=wert(r"toren?\b", r"andienung"),
        in_entwicklung=kachel["neubau"],
    )
    # Verfügbare Fläche vor der Gesamtfläche
    zeilen = [(k, v) for k, v in werte if _GARBE_HALLE.search(k) and not _GARBE_NICHT_HALLE.search(k) and flaechen(v)]
    zeilen = [z for z in zeilen if "verfügbar" in z[0].casefold()] or zeilen
    laut_kachel = next((zahl(v) for k, v in kachel["tabelle"].items()
                        if _GARBE_HALLE.search(k) and not _GARBE_NICHT_HALLE.search(k)), None)

    # 1. Mehrere Einheiten in einer Zelle
    if zeilen and len(teile := _teile(zeilen[0][1])) > 1:
        return [Angebot(**grund, einheit=name, halle=erste(text), buero=erste(_teile(buero).get(name, "")),
                        mezzanine=erste(_teile(mezzanine).get(name, "")), verfuegbar=_teile(verfuegbar).get(name, verfuegbar))
                for name, text in teile.items()]
    # 2. Eine Zeile je Halle: „Hallenfläche Halle 1“ … (Fehrbellin); Büro und Mezzanine stehen jeweils darunter
    je_halle = [(i, m.group(0)) for i, (k, _) in enumerate(werte) if (m := re.search(r"Halle \d+$", k)) and "fläche" in k.casefold()]
    if len(je_halle) > 1:
        out = []
        for n, (i, name) in enumerate(je_halle):
            darunter = werte[i + 1: je_halle[n + 1][0] if n + 1 < len(je_halle) else i + 3]
            out.append(Angebot(**grund, einheit=name, halle=erste(werte[i][1]), verfuegbar=verfuegbar,
                               buero=next((erste(v) for k, v in darunter if "büro" in k.casefold()), None),
                               mezzanine=next((erste(v) for k, v in darunter if "mezzanin" in k.casefold()), None)))
        return out
    # 3. Eine Fläche; Geschosse zählen zusammen (Cargo City Süd: EG 9.190 + OG 6.000 m²)
    hinweise = []
    halle = teilbar = None
    if zeilen:
        geschosse = [z for z in zeilen if re.search(r"\b(?:EG|\d?\.?\s?OG|UG)\b", z[0])]
        genommen = geschosse if len(geschosse) > 1 else zeilen[:1]
        halle = sum(flaechen(v)[0] for _, v in genommen)
        if len(genommen) > 1:
            hinweise.append("Halle auf mehreren Geschossen: " + ", ".join(f"{k} {v}" for k, v in genommen))
        text = " ".join(v for _, v in genommen)
        if re.search("teilbar", text, re.IGNORECASE) and len(f := flaechen(text)) > len(genommen):
            teilbar = min(f)
    if halle is None:
        halle = laut_kachel
    elif laut_kachel and abs(laut_kachel - halle) > 0.1 * max(laut_kachel, halle):
        hinweise.append(f"Übersicht nennt {laut_kachel:.0f} m² Halle, Detailseite {halle:.0f} m²")
    return [Angebot(**grund, halle=halle, teilbar_ab=teilbar or erste(wert(r"^teilbar")), buero=erste(buero),
                    mezzanine=erste(mezzanine), verfuegbar=verfuegbar, hinweise=tuple(hinweise))]


def garbe(netz: Netz) -> list[Angebot]:
    kacheln = _garbe_kacheln(netz.hole(GARBE_LISTE))
    if len(kacheln) < 20:
        raise QuelleUnlesbar(f"GARBE: nur {len(kacheln)} Objekte in der Übersicht (22.12.2026: 53)")
    return [a for k in kacheln if "(AT)" not in k["ort"] for a in garbe_angebote(k, netz.hole(k["url"]))]


# --- P3 ---------------------------------------------------------------------------------------

P3_SITEMAP = "https://www.p3parks.com/sitemap.xml"


def p3_park(url: str, seite: str) -> list[Angebot]:
    """Je Gebäude mit freier Halle ein Angebot. P3 nennt keinen Termin."""
    texte, tabellen = lies(seite)
    if "Currently Available Space" not in texte:
        raise QuelleUnlesbar(f"{url}: Block „Currently Available Space“ fehlt")
    strasse = nummer = plz = ort = ""
    if "Address" in texte:
        i = texte.index("Address")
        strasse, nummer, plz, ort = adresse_teile(", ".join(texte[i + 1:i + 3]))
    name = next((t for t in texte if t.startswith("P3 ") and "Logistic Parks" not in t), url.rsplit("/", 1)[-1])
    ohne_anschrift = not plz                                     # Zörbig, Pegnitz, Ebermannsdorf … (22.12.2026)
    if ohne_anschrift:
        ort = re.sub(r"^P3\s+|\s+I+$", "", name)
    gebaeude = next((t for t in tabellen if t and t[0][:1] == ["Building"]), None)
    if gebaeude is None:
        # Ötigheim hat keine Tabelle (22.12.2026) – unschädlich, solange dort nichts frei ist
        i = texte.index("Currently Available Space")
        if any(zahl(t) for t in (texte[i + 1], texte[i + 3], texte[i + 5])):
            raise QuelleUnlesbar(f"{url}: freie Fläche ohne Gebäudetabelle")
        return []
    kopf = gebaeude[0]
    try:
        spalte = {k: kopf.index(k) for k in ("Available development space", "Available warehouse space", "Available office space")}
    except ValueError as exc:
        raise QuelleUnlesbar(f"{url}: Spalten der Gebäudetabelle geändert ({kopf})") from exc
    hoehe = next((t for t in texte if re.search(r"clear height", t, re.IGNORECASE) and re.search(r"\d", t)), "")
    boden = next((t for t in texte if re.search(r"load capacity", t, re.IGNORECASE) and re.search(r"\d", t)), "")
    tore = next((t for t in texte if re.search(r"dock", t, re.IGNORECASE) and re.search(r"\d", t) and len(t) < 120), "")
    out = []
    for zeile in gebaeude[1:]:
        if len(zeile) <= max(spalte.values()) or zeile[0].casefold() == "total":
            continue
        halle = zahl(zeile[spalte["Available warehouse space"]]) or 0
        if not halle:
            continue
        out.append(Angebot(
            quelle="P3", url=url, objekt=name, einheit=zeile[0], strasse=strasse, hausnummer=nummer, plz=plz, ort=ort,
            halle=halle, buero=zahl(zeile[spalte["Available office space"]]) or None, hoehe=hoehe, boden=boden, tore=tore,
            in_entwicklung=bool(zahl(zeile[spalte["Available development space"]])),
            hinweise=("P3 nennt keine Anschrift, der Ort stammt aus dem Parknamen",) if ohne_anschrift else (),
        ))
    return out


def p3(netz: Netz) -> list[Angebot]:
    parks = sorted({u for u in re.findall(r"<loc>([^<]+)</loc>", netz.hole(P3_SITEMAP)) if "/our-locations/germany/" in u})
    if len(parks) < 50:
        raise QuelleUnlesbar(f"P3: nur {len(parks)} deutsche Parks im Seitenverzeichnis (22.12.2026: 97)")
    return [a for url in parks for a in p3_park(url, netz.hole(url))]


# --- CTP --------------------------------------------------------------------------------------

CTP_LISTE = "https://ctportfolio.de/immobilien/"


_CTP_HALLE = re.compile(r"halle|produktion|lager", re.IGNORECASE)


def ctp_park(url: str, seite: str, in_entwicklung: bool, gesamt: float | None = None) -> list[Angebot]:
    """Je Einheit mit Halle ein Angebot. Die Spalten wechseln: „Unit | Hallenfläche | Büro/Mezzanin …“,
    „Produktion/Lager | Büro | Gesamt“ (Bremen Nord), „ebäude | Hallenfläche …“ (Wittingen, so geschrieben).
    Parks in Planung haben gar keine Tabelle (Dinslaken, Düsseldorf) – dann zählt die Fläche der Übersicht."""
    texte, tabellen = lies(seite)
    start = next((i for i, t in enumerate(texte) if re.fullmatch(r"CTP(?:ark)?\s.+", t)
                  and i + 2 < len(texte) and re.match(r"\d{5}\s", texte[i + 2])), None)
    if start is None:
        raise QuelleUnlesbar(f"{url}: Kopf mit Name und Anschrift nicht gefunden")
    strasse, nummer, plz, ort = adresse_teile(f"{texte[start + 1]}, {texte[start + 2]}")
    i_verf = next((i for i, t in enumerate(texte) if t == "Verfügbar"), None)
    hoehen = [t for t in texte if re.search(r"\bUKB\b|Hallenhöhe", t) and re.search(r"\d", t)]
    grund = dict(
        quelle="CTP", url=url, objekt=texte[start], strasse=strasse, hausnummer=nummer, plz=plz, ort=ort,
        hoehe=" / ".join(hoehen[:3]), boden=next((t for t in texte if t.startswith("Bodentragkraft")), ""),
        verfuegbar=texte[i_verf - 1] if i_verf else "",
    )
    einheiten = next((t for t in tabellen if t and any(_CTP_HALLE.search(k) for k in t[0])), None)
    if einheiten is None:
        if not gesamt:
            raise QuelleUnlesbar(f"{url}: weder Tabelle noch Gesamtfläche")
        return [Angebot(**grund, halle=gesamt, in_entwicklung=in_entwicklung,
                        hinweise=("CTP nennt nur die Gesamtfläche, keine Einheiten",))]
    kopf = einheiten[0]
    halle_spalte = next(i for i, k in enumerate(kopf) if _CTP_HALLE.search(k))

    def spalte(zeile: list[str], muster: str) -> str:
        i = next((i for i, k in enumerate(kopf) if re.search(muster, k, re.IGNORECASE)), None)
        return zeile[i] if i is not None and i < len(zeile) else ""

    out = []
    for zeile in einheiten[1:]:
        halle = zahl(zeile[halle_spalte]) if halle_spalte < len(zeile) else None
        if not halle or zeile[0].casefold() in ("gesamt", "summe"):
            continue                                            # reine Büroeinheit
        out.append(Angebot(
            **grund, einheit=zeile[0] if halle_spalte else "", halle=halle, buero=zahl(spalte(zeile, "büro")),
            buero_mit_mezzanine=bool(re.search("mezz", " ".join(kopf), re.IGNORECASE)),
            teilbar_ab=zahl(spalte(zeile, "teilbar")),
            in_entwicklung=in_entwicklung or "neubau" in " ".join(zeile).casefold(),
        ))
    if not out:
        raise QuelleUnlesbar(f"{url}: Tabelle ohne lesbare Hallenfläche ({kopf})")
    summe = sum(a.halle for a in out)
    if gesamt and summe > 1.1 * gesamt:                         # Solingen: Übersicht 8.700, Einheiten 22.700 m²
        hinweis = f"CTP widerspricht sich: Übersicht {gesamt:.0f} m², Einheiten zusammen {summe:.0f} m² Halle"
        out = [replace(a, hinweise=(*a.hinweise, hinweis)) for a in out]
    return out


def ctp(netz: Netz) -> list[Angebot]:
    liste = netz.hole(CTP_LISTE)
    texte, _ = lies(liste)
    urls = list(dict.fromkeys(re.findall(r'https://ctportfolio\.de/immobilien/ctp[^"/]*/', liste)))
    anzahl = next((int(m.group(1)) for t in texte if (m := re.search(r"Wir haben (\d+) Ergebnis", t))), None)
    if anzahl is None or anzahl != len(urls):
        raise QuelleUnlesbar(f"CTP: Übersicht nennt {anzahl} Objekte, gelesen {len(urls)}")
    # „in Entwicklung“ steht in der Übersicht unmittelbar vor dem Namen, dahinter Ort und Gesamtfläche
    entwicklung, gesamt = set(), {}
    for i, t in enumerate(texte[:-2]):
        if re.fullmatch(r"CTP(?:ark)?\s.+", t) and re.match(r"\d{5}\s", texte[i + 1]):
            gesamt[t.casefold()] = zahl(texte[i + 2])
            if i and texte[i - 1] == "in Entwicklung":
                entwicklung.add(t.casefold())
    out = []
    for url in urls:
        seite = netz.hole(url)
        name = next((t.casefold() for t in lies(seite)[0] if re.fullmatch(r"CTP(?:ark)?\s.+", t) and t.casefold() in gesamt), "")
        out += ctp_park(url, seite, name in entwicklung, gesamt.get(name))
    return out


# --- Sirius -----------------------------------------------------------------------------------

SIRIUS_PORTAL = "https://makler.siriusfacilities.com/"
_SIRIUS_HALLE = re.compile(r"Lager|Halle|Produktion|Logistik|Werkstatt", re.IGNORECASE)


def _sirius_karten(html: str) -> list[tuple[str, str, str]]:
    """(Adresse der Detailseite, Flächenart, Ort) je Karte."""
    karten = []
    for block in html.split("<article data-flaechenkarte")[1:]:
        url = re.search(r'href="(https://makler\.siriusfacilities\.com/flaeche/[^"]+)"', block)
        art = re.search(r'<span class="[^"]*uppercase[^"]*">([^<]+)</span>', block)
        if not url or not art:
            raise QuelleUnlesbar("Sirius: Karte ohne Link oder Flächenart – Aufbau der Seite geändert?")
        texte, _ = lies("<article" + block)
        i = texte.index(html_modul.unescape(art.group(1)).strip())
        karten.append((url.group(1), texte[i], texte[i + 2] if i + 2 < len(texte) else ""))
    return karten


def sirius_alle_karten(netz: Netz) -> list[tuple[str, str, str]]:
    """Die Startseite zeigt 6 Karten; „Alle Flächen ansehen“ lädt den Rest nach. Derselbe Aufruf wie
    der Knopf (live 22.12.2026: 217 Karten)."""
    start = netz.hole(SIRIUS_PORTAL)
    abbild = next((html_modul.unescape(s) for s in re.findall(r'wire:snapshot="([^"]*)"', start) if "oeffentlich.startseite" in s), None)
    marke = re.search(r'data-csrf="([^"]+)"|name="csrf-token" content="([^"]+)"|name="_token" value="([^"]+)"', start)
    ziel = re.search(r'https://makler\.siriusfacilities\.com/livewire-[0-9a-z]+/update', start)
    if not abbild or not marke or not ziel:
        raise QuelleUnlesbar("Sirius: Startseite ohne die Angaben zum Nachladen – Aufbau geändert?")
    antwort = netz.sende(ziel.group(0), {
        "_token": next(g for g in marke.groups() if g),
        "components": [{"snapshot": abbild, "updates": {}, "calls": [{"method": "alleAnzeigen", "params": [], "metadata": {}}]}],
    }, {"X-Livewire": "1", "Referer": SIRIUS_PORTAL})
    try:
        html = antwort["components"][0]["effects"]["html"]
    except (KeyError, IndexError, TypeError) as exc:
        raise QuelleUnlesbar(f"Sirius: Antwort beim Nachladen nicht lesbar ({json.dumps(antwort)[:120]})") from exc
    karten = _sirius_karten(html)
    texte, _ = lies(html)
    laut_seite = next((int(m.group(1)) for i, t in enumerate(texte[:-1]) if t == "Alle" and (m := re.fullmatch(r"\((\d+)\)", texte[i + 1]))), None)
    if laut_seite is None or laut_seite != len(karten):
        raise QuelleUnlesbar(f"Sirius: Portal nennt {laut_seite} Flächen, gelesen {len(karten)}")
    return karten


def sirius_flaeche(url: str, seite: str, ort_karte: str = "") -> Angebot:
    texte, _ = lies(seite)
    try:
        i = texte.index("Alle Flächen")
        park, anschrift = texte[i + 2], texte[i + 3]
        ende = texte.index("Fläche", i + 3)
    except (ValueError, IndexError) as exc:
        raise QuelleUnlesbar(f"{url}: Aufbau der Detailseite geändert") from exc
    halle = zahl(texte[ende + 1])
    if not halle:
        raise QuelleUnlesbar(f"{url}: Fläche nicht lesbar ({texte[ende + 1]})")
    strasse, nummer, plz, ort = adresse_teile(anschrift)
    rest = texte[i + 4:ende]
    if not plz:                                                 # Bochum: ohne Anschrift (22.12.2026)
        strasse, nummer, ort, rest = "", "", ort_karte, texte[i + 3:ende]
    titel, merkmale = (rest[0] if rest else ""), rest[1:]
    return Angebot(
        quelle="Sirius", url=url, objekt=park, einheit=titel, strasse=strasse, hausnummer=nummer, plz=plz, ort=ort, halle=halle,
        hoehe=next((m for m in merkmale if re.search(r"höhe|UKB", m, re.IGNORECASE) and re.search(r"\d", m)), ""),
        tore=next((m for m in merkmale if re.search(r"\btor|rampe", m, re.IGNORECASE)), ""),
        verfuegbar=nach(texte, "Verfügbar") or "", hinweise=tuple(merkmale),
    )


def sirius(netz: Netz) -> list[Angebot]:
    return [sirius_flaeche(url, netz.hole(url), ort) for url, art, ort in sirius_alle_karten(netz) if _SIRIUS_HALLE.search(art)]


# Nachweisliche Fehler auf den Seiten der Eigentümer. Ohne Korrektur hieße der Titel „Logistikhalle in (03) Löbichau“.
KORREKTUREN: dict[str, dict[str, str]] = {
    "https://ctportfolio.de/immobilien/ctpark-dresden-nord/": {"hausnummer": "4, 4a–c"},                     # Seite: „4 4a–c“
    "https://ctportfolio.de/immobilien/ctp-loebichau/": {"plz": "04626"},                                    # Seite: 03626 (OpenStreetMap, 22.12.2026)
    "https://makler.siriusfacilities.com/flaeche/216-sirius-business-park-luebeck-b-eg-eg": {"ort": "Lübeck"},   # Seite: „Lübek“
}


def berichtige(angebote: list[Angebot]) -> list[Angebot]:
    return [replace(a, **k, hinweise=(*a.hinweise, "Postleitzahl, Ort oder Hausnummer gegenüber der Webseite berichtigt"))
            if (k := KORREKTUREN.get(a.url)) else a for a in angebote]


QUELLEN: dict[str, Callable[[Netz], list[Angebot]]] = {"GARBE": garbe, "P3": p3, "CTP": ctp, "Sirius": sirius}
