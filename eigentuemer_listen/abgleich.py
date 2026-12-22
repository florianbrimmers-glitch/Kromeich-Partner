"""Die Liste eines Eigentümers gegen den Bestand in Propstack halten. Reine Funktionen, kein Netz.

Zugeordnet wird am Standort (gleiche Webseite oder gleiche Anschrift) und dort über die Hallenfläche:
Einheiten heißen auf beiden Seiten verschieden („Warehouse 1“ / „WH 1“), die Quadratmeter stimmen.
"""
from __future__ import annotations

import re
from collections import defaultdict
from dataclasses import dataclass, field
from itertools import combinations

from .felder import custom, ort_wort, plz5, skalar, strasse_wort, zahl
from .quellen import Angebot

STATUS_AKQUISE, STATUS_VORBEREITUNG, STATUS_VERMARKTUNG = 163672, 163673, 163674
FREI, IN_ARBEIT, NICHT_FREI = "frei", "in Arbeit", "nicht frei"
TOLERANZ = 0.03           # „ca. 19.137 m²“ und „19.140 m²“ sind dieselbe Halle
TOLERANZ_SUMME = 0.002    # Summen aus mehreren Einheiten: bei 3 % passt fast immer irgendeine Kombination zufällig
MINDESTFLAECHE = 1000.0   # m² Halle; darunter wird nichts Neues vorgeschlagen

EIGENTUEMER = {
    "GARBE": re.compile(r"\bgarbe\b", re.IGNORECASE),
    "P3": re.compile(r"\bp3\b", re.IGNORECASE),
    "CTP": re.compile(r"\bctp", re.IGNORECASE),
    "Sirius": re.compile(r"\bsirius\s+(?:facilities|real)", re.IGNORECASE),
}


@dataclass(frozen=True)
class Einheit:
    id: int
    titel: str
    strasse: str
    hausnummer: str
    plz: str
    ort: str
    eigentuemer: str
    url: str
    flaechen: tuple[float, ...]       # alles, was als Hallenfläche in Frage kommt; die verfügbare zuerst
    zustand: str
    zustand_text: str
    projekt_id: int | None = None
    projekt_titel: str = ""
    inland: bool = True

    @property
    def flaeche(self) -> float | None:
        return self.flaechen[0] if self.flaechen else None


@dataclass
class Ergebnis:
    quelle: str
    angebote: int = 0
    bestand_frei: int = 0
    bestaetigt: list[tuple[Angebot, Einheit]] = field(default_factory=list)
    anders_aufgeteilt: list[tuple[list[Angebot], list[Einheit]]] = field(default_factory=list)
    geaendert: list[tuple[Angebot, Einheit]] = field(default_factory=list)
    in_arbeit: list[tuple[Angebot, Einheit]] = field(default_factory=list)
    wieder_frei: list[tuple[Angebot, Einheit]] = field(default_factory=list)
    neu: list[tuple[Angebot, list[Einheit]]] = field(default_factory=list)   # dazu: was am Standort schon steht
    vielleicht: list[tuple[Angebot, list[Einheit]]] = field(default_factory=list)   # Ort und Fläche passen, Anschrift nicht
    zu_klein: list[Angebot] = field(default_factory=list)
    nicht_genannt: list[Einheit] = field(default_factory=list)


def _webseite(url) -> str:
    """„https://www.p3parks.com/our-locations/germany/p3-zorbig/“ → „p3parks.com/our-locations/germany/p3-zorbig“."""
    return re.sub(r"^https?://(?:www\.)?", "", str(url or "").strip().casefold()).split("?")[0].split("#")[0].rstrip("/")


def zustand(unit: dict) -> tuple[str, str]:
    """Dieselbe Regel wie angebots_radar/bestand.py (`verfuegbar_als`), hier mit Begründung."""
    status = unit.get("property_status") if isinstance(unit.get("property_status"), dict) else {}
    name = str(status.get("name") or "ohne Status")
    if skalar(unit.get("archived")) is True:
        return NICHT_FREI, "archiviert"
    if skalar(unit.get("rented")) is True:
        return NICHT_FREI, f"vermietet ({name})"
    if status.get("id") in (STATUS_VORBEREITUNG, STATUS_AKQUISE):
        return IN_ARBEIT, name
    logistik = custom(unit, "status_logistik")
    if logistik == "Inaktiv":
        return NICHT_FREI, f"Status Logistik Inaktiv ({name})"
    if status:
        return (FREI, name) if status.get("id") == STATUS_VERMARKTUNG else (NICHT_FREI, name)
    return (FREI, "Altbestand, Aktiv") if logistik == "Aktiv" else (NICHT_FREI, "Altbestand ohne Status")


def einheit_aus(unit: dict) -> Einheit:
    werte: list[float] = []
    for roh in (custom(unit, "lagerflache_verfugbar"), custom(unit, "lagerflache"), custom(unit, "lagerflache_gesamt"),
                skalar(unit.get("property_space_value"))):
        z = zahl(roh)
        if z and z not in werte:
            werte.append(z)
    art, text = zustand(unit)
    projekt = unit.get("project") if isinstance(unit.get("project"), dict) else {}
    strasse, ort = (str(skalar(unit.get(k)) or "").strip() for k in ("street", "city"))
    if strasse.casefold() == ort.casefold():
        strasse = ""                                           # „Wolfratshausen, 82515 Wolfratshausen“ (CTP, 22.12.2026)
    return Einheit(
        id=unit["id"], titel=str(skalar(unit.get("title")) or unit.get("name") or "").strip(),
        strasse=strasse, hausnummer=str(skalar(unit.get("house_number")) or "").strip(),
        plz=plz5(str(skalar(unit.get("zip_code")) or "")), ort=ort,
        eigentuemer=str(custom(unit, "eigentumer") or "").strip(), url=_webseite(custom(unit, "objekt_webseiten_url")),
        flaechen=tuple(werte), zustand=art, zustand_text=text,
        projekt_id=skalar(unit.get("project_id")), projekt_titel=str(projekt.get("title") or "").strip(),
        inland=str(skalar(unit.get("country")) or "DEU").upper() in ("DEU", "DE"),
    )


_DUBLETTE = re.compile(r"zu l(?:ö|oe)schen", re.IGNORECASE)


def bestand_aus(units: list[dict]) -> list[Einheit]:
    """Alle Einheiten außer den stillgelegten Dubletten („[ZU LOESCHEN] …“): Die sagen nichts darüber,
    ob es die Fläche in Propstack gibt."""
    return [e for e in map(einheit_aus, units) if not _DUBLETTE.search(e.titel)]


def gleicher_standort(a: Angebot, e: Einheit) -> bool:
    """Gleiche Webseite des Objekts – oder gleiche Straße in gleicher PLZ bzw. gleichem Ort. Fehlt auf
    einer Seite die Straße, muss die PLZ stimmen (oder, wo auch die fehlt, der Ort)."""
    if e.url and e.url == _webseite(a.url):
        return True
    ort_gleich = bool(ort_wort(a.ort)) and ort_wort(a.ort) == ort_wort(e.ort)
    plz_gleich = bool(a.plz) and a.plz == e.plz
    sa, se = strasse_wort(a.strasse), strasse_wort(e.strasse)
    if sa and se:
        # „Heltorferstraße“ und „Heltorfer Straße“ sind schon gleich; ein Tippfehler im Ort („Kölm“) ist mit PLZ unschädlich
        return sa == se and (plz_gleich or ort_gleich)
    return plz_gleich if a.plz and e.plz else ort_gleich


def abweichung(a: Angebot, e: Einheit) -> float:
    """Kleinster relativer Unterschied der Hallenfläche; 1.0, wenn eine Seite keine nennt."""
    # CTP und Altbestand führen Halle teils samt Büro („Gesamt“) – auch das zählt als dieselbe Einheit
    soll = [z for z in (a.halle, (a.halle or 0) + (a.buero or 0) if a.buero else None) if z]
    if not soll or not e.flaechen:
        return 1.0
    return min(abs(s - f) / max(s, f) for s in soll for f in e.flaechen)


def _anders_aufgeteilt(angebote: list[Angebot], einheiten: list[Einheit]) -> tuple[list[Angebot], list[Einheit]] | None:
    """Dieselbe Fläche, anders geschnitten: mehrere Einheiten hier ergeben zusammen eine dort."""
    def passt(x: float, y: float) -> bool:
        return abs(x - y) <= TOLERANZ_SUMME * max(x, y)

    a_frei = [a for a in angebote if a.halle]
    e_frei = [e for e in einheiten if e.flaeche]
    if a_frei and e_frei and len(a_frei) + len(e_frei) > 2 and passt(sum(a.halle for a in a_frei), sum(e.flaeche for e in e_frei)):
        return a_frei, e_frei                                   # alles zusammen passt (Brieselang: 9 Einheiten = 61.000 m²)
    for a in a_frei:
        for n in range(2, min(len(e_frei), 8) + 1):
            for wahl in combinations(e_frei[:10], n):
                if passt(a.halle, sum(e.flaeche for e in wahl)):
                    return [a], list(wahl)
    for e in e_frei:
        for n in range(2, min(len(a_frei), 8) + 1):
            for wahl in combinations(a_frei[:10], n):
                if passt(e.flaeche, sum(a.halle for a in wahl)):
                    return list(wahl), [e]
    return None


def _verdacht(a: Angebot, bestand: list[Einheit], schon: set[int]) -> list[Einheit]:
    """Letzte Bremse vor „neu“: derselbe Ort und dieselbe Fläche irgendwo im Bestand, auch auf zwei gleiche
    Hälften verteilt (GARBE Bielefeld, 19.137 m², steht als zweimal 9.569 m² ohne Eigentümer)."""
    def nah(e: Einheit) -> bool:                                # gleiche PLZ, oder eine Seite nennt keine Straße
        return (a.plz == e.plz) if a.plz and e.plz and a.strasse and e.strasse else True

    ort = [e for e in bestand if e.id not in schon and e.flaeche
           and ((a.plz and a.plz == e.plz) or (ort_wort(a.ort) and ort_wort(a.ort) == ort_wort(e.ort)))]
    if treffer := [e for e in ort if abweichung(a, e) <= (0.005 if nah(e) else 0.001)]:
        return treffer
    # Zwei Hälften nur ohne Widerspruch bei der Straße: Mülheim, Schützenstraße, passte in der Summe zufällig auf
    # zwei Hallen in der Neustadtstraße
    ort = [e for e in ort if nah(e) and (not a.strasse or not e.strasse or strasse_wort(a.strasse) == strasse_wort(e.strasse))]
    for i, x in enumerate(ort):
        for y in ort[i + 1:]:
            if x.projekt_id and x.projekt_id == y.projekt_id and abs(x.flaeche + y.flaeche - a.halle) <= 0.005 * a.halle:
                return [x, y]
    return []


def _gruppen(angebote: list[Angebot], einheiten: list[Einheit]) -> list[tuple[list[int], list[int]]]:
    """Angebote und Einheiten nach Standort bündeln. Zwei Seiten derselben Straße (GARBE Bremen,
    Ludwig-Erhard-Straße 2 und 4) landen in einem Bündel – über die Fläche trennt sie der nächste Schritt."""
    mutter = list(range(len(angebote) + len(einheiten)))

    def wurzel(i: int) -> int:
        while mutter[i] != i:
            i = mutter[i]
        return i

    for i, a in enumerate(angebote):
        for j, e in enumerate(einheiten):
            if gleicher_standort(a, e):
                mutter[wurzel(i)] = wurzel(len(angebote) + j)
        for k in range(i):
            if angebote[k].url == a.url:
                mutter[wurzel(i)] = wurzel(k)
    buendel: dict[int, tuple[list[int], list[int]]] = defaultdict(lambda: ([], []))
    for i in range(len(mutter)):
        teil = buendel[wurzel(i)]
        (teil[0].append(i) if i < len(angebote) else teil[1].append(i - len(angebote)))
    return list(buendel.values())


def vergleiche(quelle: str, angebote: list[Angebot], bestand: list[Einheit], mindestflaeche: float = MINDESTFLAECHE) -> Ergebnis:
    hallen = [a for a in angebote if a.halle]
    muster = EIGENTUEMER[quelle]
    eigene_ids = {e.id for e in bestand if muster.search(e.eigentuemer) or any(e.url == _webseite(a.url) for a in hallen)}
    # Auch Einheiten derselben Anschrift unter anderem Eigentümer: Am 22.12.2026 standen Neu Wulmstorf und
    # Salzgitter mit exakt gleicher Fläche unter einem anderen Namen in Propstack.
    dabei = [e for e in bestand if e.id in eigene_ids
             or any(a.strasse and strasse_wort(e.strasse) and gleicher_standort(a, e) for a in hallen)]
    erg = Ergebnis(quelle=quelle, angebote=len(hallen), bestand_frei=sum(e.zustand == FREI for e in dabei if e.id in eigene_ids))
    rang = {FREI: 0, IN_ARBEIT: 1, NICHT_FREI: 2}
    rest_a: list[Angebot] = []
    rest_e: list[Einheit] = []

    def buche(a: Angebot, e: Einheit) -> None:
        {FREI: erg.bestaetigt, IN_ARBEIT: erg.in_arbeit, NICHT_FREI: erg.wieder_frei}[e.zustand].append((a, e))

    def paare_nach_flaeche(offen_a: list[Angebot], offen_e: list[Einheit], passt) -> None:
        # freie Einheiten zuerst, damit ein vermieteter Altsatz nicht den Vorzug vor dem gültigen bekommt
        paare = sorted(((rang[e.zustand], abweichung(a, e), a.schluessel, e.id, a, e) for a in offen_a for e in offen_e if passt(a, e)),
                       key=lambda p: p[:4])
        for *_, a, e in paare:
            if a in offen_a and e in offen_e:
                offen_a.remove(a)
                offen_e.remove(e)
                buche(a, e)

    for a_idx, e_idx in _gruppen(hallen, dabei):
        offen_a, offen_e = [hallen[i] for i in a_idx], [dabei[i] for i in e_idx]
        # 1. Gleiche Fläche am gleichen Standort
        paare_nach_flaeche(offen_a, offen_e, lambda a, e: gleicher_standort(a, e) and abweichung(a, e) <= TOLERANZ)
        # 2. Dieselbe Fläche, anders geschnitten
        while teil := _anders_aufgeteilt(offen_a, [e for e in offen_e if e.zustand == FREI]):
            erg.anders_aufgeteilt.append(teil)
            offen_a = [a for a in offen_a if a not in teil[0]]
            offen_e = [e for e in offen_e if e not in teil[1]]
        # 3. Genau eine freie Einheit und genau ein Angebot übrig: die Fläche hat sich geändert
        frei = [e for e in offen_e if e.zustand == FREI]
        if len(offen_a) == 1 and len(frei) == 1 and abweichung(offen_a[0], frei[0]) <= 0.5:
            erg.geaendert.append((offen_a.pop(), frei[0]))
            offen_e.remove(frei[0])
        rest_a += offen_a
        rest_e += offen_e

    # 4. Straße verschieden geschrieben („Am Gewerbepark N.“ / „Am Gewerbepark Nord“): PLZ und Fläche fast genau gleich
    paare_nach_flaeche(rest_a, rest_e, lambda a, e: bool(a.plz) and a.plz == e.plz and abweichung(a, e) <= 0.005)

    # 5. Das ganze Objekt als eine Zahl, bei uns Einheit für Einheit unter anderer Straße: CTP Düsseldorf
    #    (Am Röhrenwerk 1, 232.000 m²) = 19 Einheiten am Rather Kreuzweg 106, zusammen 232.009 m²
    for a in list(rest_a):
        dort = [e for e in rest_e if e.zustand == FREI and e.flaeche and a.plz and e.plz == a.plz and e.id in eigene_ids]
        if len(dort) > 1 and abs(sum(e.flaeche for e in dort) - a.halle) <= TOLERANZ_SUMME * a.halle:
            erg.anders_aufgeteilt.append(([a], dort))
            rest_a.remove(a)
            rest_e = [e for e in rest_e if e not in dort]

    for a in rest_a:
        if a.halle < mindestflaeche:
            erg.zu_klein.append(a)
        elif verdacht := _verdacht(a, bestand, schon={e.id for _, e in erg.bestaetigt}):
            erg.vielleicht.append((a, verdacht))
        else:
            erg.neu.append((a, [e for e in dabei if gleicher_standort(a, e)]))
    # Eine Seite, die nur noch Büro anbietet, ist trotzdem eine Nennung
    bueroseiten = {_webseite(a.url) for a in angebote if not a.halle}
    erg.nicht_genannt = [e for e in rest_e if e.zustand == FREI and e.id in eigene_ids and e.inland and e.url not in bueroseiten]
    return erg
