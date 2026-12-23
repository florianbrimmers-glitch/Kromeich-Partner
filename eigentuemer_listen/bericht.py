"""Der Bericht eines Laufs als Markdown – für die Zusammenfassung in GitHub und die Datei."""
from __future__ import annotations

from collections import defaultdict
from datetime import date

from .abgleich import FREI, MINDESTFLAECHE, Einheit, Ergebnis
from .quellen import Angebot

CRM = "https://crm.propstack.de/app/portfolio/properties/"


def m2(z: float | None) -> str:
    return "–" if z is None else f"{z:,.0f}".replace(",", ".") + " m²"


def _satz(a: Angebot) -> str:
    name = f"[{a.objekt}]({a.url})" + (f" · {a.einheit}" if a.einheit else "")
    return f"{name}, {a.anschrift or 'ohne Anschrift'}: **{m2(a.halle)}**" + (f", {a.verfuegbar}" if a.verfuegbar else "")


def _einheit(e: Einheit) -> str:
    return f"[{e.id}]({CRM}{e.id}) {e.titel or e.strasse} ({m2(e.flaeche)}, {e.zustand_text})"


def _liste(titel: str, erklaerung: str, zeilen: list[str]) -> list[str]:
    return [f"### {titel} ({len(zeilen)})", "", erklaerung, "", *[f"- {z}" for z in zeilen], ""] if zeilen else []


def nach_standort(angebote: list[Angebot]) -> list[list[Angebot]]:
    gruppen: dict[str, list[Angebot]] = defaultdict(list)
    for a in angebote:
        gruppen[a.url].append(a)
    return list(gruppen.values())


def neue_standorte(erg: Ergebnis) -> list[list[Angebot]]:
    """Seiten, von denen in Propstack gar nichts steht. Nur diese legt die Automatik an."""
    bekannt = {a.url for liste in (erg.bestaetigt, erg.geaendert, erg.in_arbeit, erg.wieder_frei, erg.vielleicht) for a, _ in liste}
    bekannt |= {a.url for teile, _ in erg.anders_aufgeteilt for a in teile} | {a.url for a, dort in erg.neu if dort}
    return nach_standort([a for a, _ in erg.neu if a.url not in bekannt])


def bericht(ergebnisse: list[Ergebnis], fehler: list[str], protokoll: list[dict], heute: date) -> str:
    z = [f"# Flächenlisten der Eigentümer – {heute:%d.%m.%Y}", ""]
    if fehler:
        z += ["## Fehler", "", *[f"- {f}" for f in fehler], ""]
    z += ["| Eigentümer | Hallen auf der Webseite | frei in Propstack | bestätigt | neue Standorte | zu entscheiden |", "|---|---|---|---|---|---|"]
    for e in ergebnisse:
        neu = neue_standorte(e)
        anzahl_neu = sum(len(s) for s in neu)
        bestaetigt = len(e.bestaetigt) + sum(len(a) for a, _ in e.anders_aufgeteilt)
        offen = len(e.neu) - anzahl_neu + len(e.vielleicht) + len(e.geaendert) + len(e.wieder_frei) + len(e.nicht_genannt)
        z.append(f"| {e.quelle} | {e.angebote} | {e.bestand_frei} | {bestaetigt} | {len(neu)} ({anzahl_neu} Einheiten) | {offen} |")
    z.append("")
    if protokoll:
        z += ["## In diesem Lauf angelegt (Vorbereitung, inaktiv)", ""]
        z += [f"- {p['art']} {p['id']}: {p['objekt']}" + (f", {m2(p['halle'])}" if p.get("halle") else "")
              + (f" – **unvollständig: {', '.join(map(str, p['fehlgeschlagen']))}**" if p.get("fehlgeschlagen") else "") for p in protokoll]
        z.append("")
    for e in ergebnisse:
        neu = neue_standorte(e)
        neue_seiten = {s[0].url for s in neu}
        teile = [
            *_liste("Einheiten an neuen Standorten", "Steht so nicht in Propstack, auch nicht unter anderem Eigentümer.", [_satz(a) for s in neu for a in s]),
            *_liste("Standort bekannt, Einheit fehlt", "Oft nur anders aufgeteilt. Von Hand entscheiden: Einheit ergänzen oder vorhandene anpassen.",
                    [f"{_satz(a)} – am Standort: {'; '.join(_einheit(x) for x in dort[:4]) or 'siehe andere Einheiten dieser Seite'}" for a, dort in e.neu if a.url not in neue_seiten]),
            *_liste("Vielleicht schon da", "Ort und Fläche passen, die Anschrift nicht.", [f"{_satz(a)} – {'; '.join(_einheit(x) for x in d)}" for a, d in e.vielleicht]),
            *_liste("Fläche weicht ab", "Nicht automatisch übernommen: Ein Newsletter kann neuer sein als die Webseite (Hepberg).",
                    [f"{_satz(a)} – Propstack: {_einheit(x)}" for a, x in e.geaendert]),
            *_liste("Webseite bietet an, Propstack sagt nicht verfügbar", "Einzeln klären, nie automatisch wieder öffnen: Kamen war wirklich vermietet, P3 Bielefeld wurde nur geschlossen, weil es in einer Mail fehlte (README).",
                    [f"{_satz(a)} – Propstack: {_einheit(x)}" for a, x in e.wieder_frei]),
            *_liste("In Propstack frei, auf der Webseite nicht mehr genannt", "Beim Eigentümer nachfragen oder am letzten Newsletter prüfen.", [_einheit(x) for x in e.nicht_genannt if x.zustand == FREI]),
        ]
        if teile:
            z += [f"## {e.quelle}", "", *teile]
    klein = sum(len(e.zu_klein) for e in ergebnisse)
    if klein:
        z.append(f"Nicht aufgeführt: {klein} neue Einheiten unter {m2(MINDESTFLAECHE)} Halle.")
    return "\n".join(z) + "\n"
