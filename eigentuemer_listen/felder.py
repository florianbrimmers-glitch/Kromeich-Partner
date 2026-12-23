"""Kleine Helfer: Feldwerte, Zahlen, Orte, Straßen.

Bewusst ohne Abhängigkeit zu den anderen Paketen (gespiegelt statt gekoppelt): `skalar`, `custom`,
`zahl` und `plz5` entsprechen angebots_radar/felder.py.
"""
from __future__ import annotations

import re


def skalar(value):
    """Viele Felder kommen als {label, value} – der Wert darin, sonst der Wert selbst."""
    return value["value"] if isinstance(value, dict) and "value" in value else value


def custom(row: dict, key: str):
    fields = row.get("custom_fields")
    return skalar(fields.get(key)) if isinstance(fields, dict) else None


def zahl(value) -> float | None:
    """7575.0, „7.575 m²“, „6.858,32 m²“, „15,079 m²“ (P3), „ca. 7,021 m²“ (GARBE), „12,20 m UKB“."""
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return float(value)
    if not isinstance(value, str):
        return None
    m = re.search(r"\d[\d.,]*", value)
    if not m:
        return None
    raw = m.group().rstrip(".,")
    if re.fullmatch(r"\d{1,3}(\.\d{3})+(,\d+)?", raw):
        return float(raw.replace(".", "").replace(",", "."))
    if re.fullmatch(r"\d{1,3}(,\d{3})+(\.\d+)?", raw):
        return float(raw.replace(",", ""))
    try:
        return float(raw.replace(",", "."))
    except ValueError:
        return None


def flaechen(text: str | None) -> list[float]:
    """Alle Quadratmeterangaben eines Texts: „ca. 10.880 m², teilbar ab ca. 3.410 m²“ → [10880, 3410]."""
    return [z for m in re.finditer(r"(\d[\d.,]*)\s*(?:m²|m2|qm)", text or "") if (z := zahl(m.group(1)))]


def plz5(text: str | None) -> str:
    roh = (text or "").strip()
    if re.fullmatch(r"\d{4}", roh):
        return "0" + roh
    m = re.search(r"(?<!\d)(\d{5})(?!\d)", roh)
    return m.group(1) if m else ""


def ort_wort(ort: str | None) -> str:
    """Erstes tragendes Wort des Orts, zum Vergleichen: „Drei Gleichen (Seebergen)“ → „drei gleichen“,
    „Mülheim an der Ruhr“ → „mülheim“, „Mittenwalde-Ragow“ → „mittenwalde“, „Neu-Ulm“ → „neu-ulm“."""
    text = re.split(r"\s*[(/,]|\s+(?:an der|am|bei|b\.|im|in|ob der|a\.)\s", (ort or "").strip().casefold())[0]
    teile = text.split("-")
    if len(teile) > 1 and teile[0] not in {"neu", "alt", "bad", "groß", "klein", "sankt", "st"}:
        text = teile[0]
    return text.strip()


def strasse_wort(strasse: str | None) -> str:
    """Straßenname ohne Hausnummer und Schreibweise: „Heltorfer Straße 4-22“ und „Heltorferstraße 22“
    ergeben beide „heltorfer“, „Hamborner Str.“ ergibt „hamborner“."""
    text = (strasse or "").casefold().replace("ß", "ss").replace("´", "").replace("'", "").replace("’", "")
    text = re.split(r"[/,(]|\d", text)[0]                       # Hausnummer und alles dahinter
    text = re.sub(r"[\s-]*(?:strasse|str\.?)\s*$", "", text.strip())
    return re.sub(r"[^a-zäöü]", "", text)


def hausnummer(strasse: str | None) -> str:
    m = re.search(r"\d.*$", (strasse or "").strip())
    return re.sub(r"\s+", " ", m.group()).strip(" .,") if m else ""


def adresse_teile(text: str | None) -> tuple[str, str, str, str]:
    """(Straße, Hausnummer, PLZ, Ort) aus „Bei Rölkers Wiesen 12, 49565 Bramsche“, auch in den Fassungen
    von GARBE („Neuer Höltigbaum, 6., 22143, Hamburg“, „Victoriaring, (Baufeld 4), 22143, Hamburg“)
    und Sirius („Neugrabenweg 4,, 66123 Saarbrücken“)."""
    text = " ".join((text or "").split())
    m = re.search(r"(?<!\d)(\d{4,5})(?!\d)[\s,]*([^\d,]*)[^,]*$", text)
    if not m:
        return text.strip(" ,"), "", "", ""
    vorn = re.sub(r"\s*,[\s,]*", " ", text[:m.start()]).strip(" .,")
    zusatz = re.search(r"\(([^)]*)\)", vorn)
    vorn = re.sub(r"\s*\([^)]*\)", "", vorn).strip()
    nummer = hausnummer(vorn)
    strasse = vorn[: len(vorn) - len(re.search(r"\d.*$", vorn).group())].strip(" .,") if nummer else vorn
    if zusatz and not nummer:
        nummer = zusatz.group(1)
    return strasse, nummer, m.group(1), m.group(2).strip(" .,")
