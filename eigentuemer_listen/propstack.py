"""Bestand aus Propstack lesen. Nur GET – geschrieben wird ausschließlich über den Connector (anlage.py)."""
from __future__ import annotations

import time

import httpx

BASIS = "https://api.propstack.de/v1"
SEITE = 100
MINDESTENS = 2000          # 22.12.2026: 2.561 Einheiten. Deutlich weniger heißt: Antwort unvollständig, sonst wäre alles „neu“


class BestandUnvollstaendig(RuntimeError):
    pass


def einheiten(key: str) -> list[dict]:
    sitzung = httpx.Client(timeout=90.0, headers={"X-API-KEY": key, "Accept": "application/json"})
    alle: dict[int, dict] = {}
    for seite in range(1, 200):
        for versuch in range(4):
            antwort = sitzung.get(f"{BASIS}/units", params={"expand": 1, "per": SEITE, "page": seite, "sort_by": "created_at", "order": "asc"})
            if antwort.status_code not in (429, 500, 502, 503, 504):
                break
            time.sleep(2 ** versuch * 2)
        antwort.raise_for_status()
        daten = antwort.json()
        zeilen = daten.get("data", daten) if isinstance(daten, dict) else daten
        if not zeilen:
            break
        alle.update({z["id"]: z for z in zeilen})
        if len(zeilen) < SEITE:
            break
    if len(alle) < MINDESTENS:
        raise BestandUnvollstaendig(f"nur {len(alle)} Einheiten aus Propstack gelesen (erwartet mindestens {MINDESTENS})")
    return list(alle.values())
