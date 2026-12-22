"""Flächenlisten der Eigentümer mit Propstack abgleichen.

    python -m eigentuemer_listen.main                          # nur lesen, Bericht auf die Konsole
    python -m eigentuemer_listen.main --quelle GARBE --anlegen --hoechstens 1

Ohne --anlegen wird nichts geschrieben. Ein Fehler – Quelle nicht lesbar, Anlage gescheitert – steht im
Bericht und macht den Lauf rot; die übrigen Quellen laufen trotzdem.
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import sys
from concurrent.futures import ThreadPoolExecutor
from datetime import date
from pathlib import Path

import httpx

from . import anlage, propstack
from .abgleich import Ergebnis, bestand_aus, vergleiche
from .bericht import bericht, neue_standorte
from .quellen import QUELLEN, Angebot, Netz, QuelleUnlesbar, berichtige

logger = logging.getLogger("eigentuemer_listen")

MCP_URL = "https://propstack-mcp.kromeichpartner.workers.dev/mcp"
BETREUER = 347158            # wie der Bestand von GARBE, P3 und Sirius
HOECHSTENS = 5               # neue Standorte je Lauf; mehr auf einmal ist eher ein Lesefehler als der Markt


def lies_quellen(namen: list[str], fehler: list[str]) -> dict[str, list[Angebot]]:
    """Alle Quellen gleichzeitig, jede für sich mit Pause zwischen den Abrufen."""
    def eine(name: str) -> tuple[str, list[Angebot] | None, str]:
        try:
            return name, berichtige(QUELLEN[name](Netz())), ""
        except QuelleUnlesbar as exc:
            return name, None, f"{name}: {exc}"
        except Exception as exc:                    # eine kaputte Seite darf die anderen Quellen nicht mitreißen
            logger.exception("Quelle %s", name)
            return name, None, f"{name}: {type(exc).__name__}: {exc}"

    with ThreadPoolExecutor(len(namen)) as pool:
        ergebnisse = list(pool.map(eine, namen))
    fehler += [f for *_, f in ergebnisse if f]
    return {name: angebote for name, angebote, _ in ergebnisse if angebote is not None}


def vorhaben(ergebnisse: list[Ergebnis], heute: date, fehler: list[str]) -> list[anlage.Vorhaben]:
    out = []
    for erg in ergebnisse:
        for teile in neue_standorte(erg):
            if plan := anlage.plane(teile, f"{heute:%d.%m.%Y}"):
                out.append(plan)
            else:
                logger.warning("%s: ohne vollständige Anschrift, wird nur gemeldet", teile[0].objekt)
    return out


def lege_alle_an(plaene: list[anlage.Vorhaben], hoechstens: int, protokoll: list[dict], fehler: list[str]) -> None:
    if not plaene:
        return
    if len(plaene) > hoechstens:
        fehler.append(f"{len(plaene)} neue Standorte auf einmal, erlaubt sind {hoechstens}: nichts angelegt. Liste prüfen, dann mit höherer Grenze von Hand starten.")
        return
    secret = os.environ.get("PROPSTACK_MCP_SERVICE_SECRET", "")
    if len(secret) < 32:
        fehler.append("PROPSTACK_MCP_SERVICE_SECRET fehlt oder ist kürzer als 32 Zeichen: nichts angelegt")
        return
    for plan in plaene:
        try:
            token = anlage.service_token(secret, BETREUER)
            if os.environ.get("GITHUB_ACTIONS") == "true":
                print(f"::add-mask::{token}", flush=True)
            anlage.lege_an(anlage.Connector(os.environ.get("PROPSTACK_MCP_URL") or MCP_URL, token), plan, protokoll)
        except (anlage.ConnectorFehler, httpx.HTTPError) as exc:
            # Nicht weitermachen: Erst klären, was entstanden ist (Protokoll), sonst vervielfacht sich der Fehler
            fehler.append(f"Anlage {plan.objekt}: {type(exc).__name__}: {exc}")
            return
    fehler += [f"{p['objekt']} ({p['art']} {p['id']}): nicht vollständig gespeichert: {p['fehlgeschlagen']}" for p in protokoll if p.get("fehlgeschlagen")]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--quelle", action="append", choices=list(QUELLEN), help="nur diese Quelle (mehrfach möglich)")
    ap.add_argument("--anlegen", action="store_true", help="neue Standorte über den Connector anlegen (Vorbereitung)")
    ap.add_argument("--hoechstens", type=int, default=HOECHSTENS, help="so viele neue Standorte höchstens, sonst nichts")
    ap.add_argument("--plan", help="geplante Anlagen als JSON in diese Datei")
    ap.add_argument("--bericht", help="Bericht zusätzlich in diese Datei")
    arg = ap.parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    logging.getLogger("httpx").setLevel(logging.WARNING)

    heute, fehler, protokoll = date.today(), [], []
    key = os.environ.get("PROPSTACK_API_KEY") or os.environ.get("PROPSTACK_API_V1")
    if not key:
        print("PROPSTACK_API_KEY fehlt", file=sys.stderr)
        return 2
    listen = lies_quellen(arg.quelle or list(QUELLEN), fehler)
    bestand = bestand_aus(propstack.einheiten(key))
    ergebnisse = [vergleiche(name, angebote, bestand) for name, angebote in listen.items()]
    plaene = vorhaben(ergebnisse, heute, fehler)
    if arg.plan:
        Path(arg.plan).write_text(json.dumps([{"quelle": p.quelle, "objekt": p.objekt, "projekt": p.projekt, "einheiten": p.einheiten}
                                              for p in plaene], ensure_ascii=False, indent=1), encoding="utf-8")
    if arg.anlegen:
        lege_alle_an(plaene, arg.hoechstens, protokoll, fehler)

    text = bericht(ergebnisse, fehler, protokoll, heute)
    for ziel in (arg.bericht, os.environ.get("GITHUB_STEP_SUMMARY")):
        if ziel:
            with open(ziel, "a", encoding="utf-8") as datei:
                datei.write(text)
    print(text)
    return 1 if fehler else 0


if __name__ == "__main__":
    raise SystemExit(main())
