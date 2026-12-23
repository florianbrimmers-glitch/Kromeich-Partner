"""Vorlagen und Schreibweg. Die Antworten des Connectors sind die der Probe vom 22.12.2026 (Einheit 6983240)."""
import base64
import json
from datetime import date

import httpx
import pytest

from eigentuemer_listen import anlage as an
from eigentuemer_listen import main as m
from eigentuemer_listen.quellen import Angebot


def ctp(einheit, halle, **k):
    return Angebot(**{**dict(quelle="CTP", url="https://ctportfolio.de/immobilien/ctpark-schleiz/", objekt="CTPark SCHLEIZ", einheit=einheit,
                             strasse="Industriestraße", hausnummer="11", plz="07907", ort="Schleiz", halle=halle, buero_mit_mezzanine=True,
                             hoehe="Hallenhöhe (UKB): 10,50 m", boden="Bodentragkraft Hallen: 5 t/m²", verfuegbar="ab sofort"), **k})


RITTERHUDE = Angebot(quelle="GARBE", url="https://www.garbe-industrial.de/mietflaechen/neubau-gewerbehalle-ritterhude/",
                     objekt="Neubau Gewerbeimmobilie Ritterhude", strasse="Max-Planck-Straße", plz="27721", ort="Ritterhude", halle=12238.0,
                     buero=766.0, mezzanine=835.0, hoehe="bis 12,00 m UKB", boden="5 t/m²",
                     tore="13 Überladebrücken sowie 2 ebenerdiges Sektionaltor", verfuegbar="Q4 2027")


def test_einzelobjekt_wie_die_probe():
    v = an.plane([RITTERHUDE], "22.12.2026")
    [e] = v.einheiten
    assert v.projekt is None and v.offen == ()
    assert (e["title"], e["status_id"], e["owner_contact_id"]) == ("Logistikhalle in (27) Ritterhude", 163673, 17958647)
    assert (e["hall_height"], e["floor_load"], e["dock_doors"], e["ground_level_doors"]) == (12.0, 5000.0, 13, 2)
    assert e["custom_fields"]["objekt_webseiten_url"] == RITTERHUDE.url and e["hide_address"] is True
    assert "active" not in e and "keine Online-Veröffentlichung" in e["internal_note"]
    # Exposé-Text: kein Eigentümer, keine Adresse
    assert "GARBE" not in e["description_note"] and "Max-Planck" not in e["description_note"]


def test_park_wird_projekt_mit_einheiten():
    v = an.plane([ctp("01", 7567.0, buero=288.0), ctp("02", 7075.0)], "22.12.2026")
    assert v.projekt["name"] == "Logistikpark in (07) Schleiz" and v.flaeche == 14642
    assert [e["unit_id"] for e in v.einheiten] == ["Unit 01", "Unit 02"]
    assert v.einheiten[0]["free_from"] == "sofort" and "street" not in v.einheiten[0]
    assert "Büro- und Mezzaninefläche" in v.projekt["description_note"] and "nur zusammen" in v.projekt["review_notes"][0]


def test_unklare_werte_bleiben_draussen():
    assert an.hoehe("Hallenhöhe (UKB): 7 – 8 m") is None and an.hoehe("ca. 12,20 m UKB") == 12.2
    # Drei Gleichen 01: 1.850 m² Halle, „teilbar ab 1.900 m²“
    v = an.plane([ctp("01", 1850.0, teilbar_ab=1900.0, hoehe="Hallenhöhe (UKB): 4,50 bis 16,00 m")], "22.12.2026")
    assert "hall_divisible_from" not in v.einheiten[0] and "hall_height" not in v.einheiten[0]
    assert "4,50 bis 16,00 m" in v.einheiten[0]["furnishing_note"] and any("Teilbar ab" in o for o in v.offen)


def test_ort_steht_nicht_im_namen():
    """GARBE Gallin trug im August 2026 die Anschrift von Ritterhude."""
    from dataclasses import replace
    v = an.plane([replace(RITTERHUDE, objekt="Neubau Logistikhalle Gallin", url="https://www.garbe-industrial.de/mietflaechen/neubau-logistikhalle-gallin/")], "x")
    assert "Anschrift prüfen" in v.einheiten[0]["internal_note"]


def test_ohne_anschrift_kein_vorhaben():
    assert an.plane([ctp("", 12677.0, quelle="Sirius", strasse="", plz="", ort="Bochum I")], "x") is None


class FakeConnector:
    """Spricht das Protokoll wie der echte Connector (lokal geprüft am 22.12.2026): SSE, Sitzungskennung."""

    def __init__(self, antworten):
        self.antworten, self.rufe = antworten, []

    def client(self):
        return httpx.Client(transport=httpx.MockTransport(self))

    def __call__(self, anfrage):
        d = json.loads(anfrage.content)
        if d["method"] == "notifications/initialized":
            return httpx.Response(202)
        if d["method"] == "initialize":
            ergebnis, kopf = {"protocolVersion": "2025-06-18"}, {"mcp-session-id": "s1"}
        else:
            assert anfrage.headers["mcp-session-id"] == "s1"
            self.rufe.append((d["params"]["name"], d["params"]["arguments"]))
            antwort = self.antworten[d["params"]["name"]]
            antwort = antwort(d["params"]["arguments"]) if callable(antwort) else antwort
            ergebnis = {"content": [{"type": "text", "text": json.dumps(antwort, ensure_ascii=False)}], "isError": isinstance(antwort, str)}
            kopf = {}
        text = f"event: message\ndata: {json.dumps({'jsonrpc': '2.0', 'id': d['id'], 'result': ergebnis}, ensure_ascii=False)}\n\n"
        return httpx.Response(200, content=text.encode(), headers={"Content-Type": "text/event-stream", **kopf})


def _schreibe(antworten, vorhaben):
    f, protokoll = FakeConnector(antworten), []
    try:
        an.lege_an(an.Connector("https://test/mcp", "svc.x.y", f.client()), vorhaben, protokoll)
        return f.rufe, protokoll, None
    except an.ConnectorFehler as exc:
        return f.rufe, protokoll, str(exc)


PARK = an.plane([ctp("01", 7567.0), ctp("02", 7075.0)], "22.12.2026")


def test_projekt_dann_einheiten_und_zuruecklesen():
    gut = {"create_project": {"created": True, "id": 7, "fehlgeschlagen": []},
           "create_object": lambda a: {"created": True, "id": 100 + int(a["unit_id"][-1]), "fehlgeschlagen": []},
           "get_object": lambda a: {"id": a["id"], "industrial_area": {101: 7567, 102: 7075}[a["id"]], "status": "Vorbereitung"}}
    rufe, protokoll, fehler = _schreibe(gut, PARK)
    assert fehler is None and [r[0] for r in rufe] == ["create_project", "create_object", "get_object", "create_object", "get_object"]
    assert rufe[1][1]["project_id"] == 7 and [p["id"] for p in protokoll] == [7, 101, 102]


def test_fehlende_lage_steht_im_protokoll():
    """Antworten vom 23.12.2026: Dresden (Adresse unbekannt, `fehlgeschlagen` leer) und Hanau (Länge blieb auf 9 stehen)."""
    dresden = {"fehlgeschlagen": [], "coordinates": {"source": "keine", "verified": False, "note": "Adresse nicht gefunden (OpenStreetMap) – Koordinaten bitte nachtragen."}}
    hanau = {"fehlgeschlagen": [{"grund": "nicht übernommen", "schritt": "Koordinaten"}],
             "coordinates": {"lat": 50.098291, "lng": 9, "verified": False, "precision": "Hausnummer", "source": "OpenStreetMap"}}
    assert [x["schritt"] for x in an._luecken(dresden)] == ["Koordinaten"] and "nicht gefunden" in an._luecken(dresden)[0]["grund"]
    assert an._luecken(hanau) == hanau["fehlgeschlagen"]
    assert an._luecken({"fehlgeschlagen": [], "coordinates": {"lat": 52.4, "lng": 8.05, "verified": True}}) == []


def test_dublette_bricht_ab_und_protokoll_bleibt():
    schlecht = {"create_project": {"created": True, "id": 7}, "create_object": {"created": False, "duplicate": [{"id": 5}]}}
    _, protokoll, fehler = _schreibe(schlecht, PARK)
    assert "nicht angelegt" in fehler and [p["id"] for p in protokoll] == [7]


def test_anders_gespeichert_ist_ein_fehler():
    falsch = {"create_object": {"created": True, "id": 1}, "get_object": {"industrial_area": 12238, "status": "Vermarktung"}}
    assert "steht nach dem Anlegen anders" in _schreibe(falsch, an.plane([RITTERHUDE], "x"))[2]


def test_token_format_fuer_den_connector():
    _, inhalt, _ = an.service_token("s" * 40, 347158, jetzt=1797952869).split(".")
    daten = json.loads(base64.urlsafe_b64decode(inhalt + "=" * (-len(inhalt) % 4)))
    assert daten == {"sub": "eigentuemer-listen", "broker_id": 347158, "ts": "1797952869.000000", "iat": 1797952869, "exp": 1797954369}


def test_zu_viele_neue_auf_einmal_schreibt_nichts(monkeypatch):
    monkeypatch.setattr(an, "Connector", lambda *a: pytest.fail("darf nicht schreiben"))
    fehler: list[str] = []
    m.lege_alle_an([PARK] * 6, 5, [], fehler)
    assert "nichts angelegt" in fehler[0]


def test_ohne_secret_kein_stiller_erfolg(monkeypatch):
    monkeypatch.delenv("PROPSTACK_MCP_SERVICE_SECRET", raising=False)
    fehler: list[str] = []
    m.lege_alle_an([PARK], 5, [], fehler)
    assert "nichts angelegt" in fehler[0]


def _lauf(monkeypatch, capsys, quellen, *argumente):
    monkeypatch.setattr(m, "QUELLEN", quellen)
    monkeypatch.setattr(m, "vergleiche", lambda name, a, b: __import__("eigentuemer_listen.abgleich", fromlist=["x"]).vergleiche("GARBE", a, b))
    monkeypatch.setattr(m.propstack, "einheiten", lambda key: [])
    monkeypatch.setenv("PROPSTACK_API_KEY", "x")
    monkeypatch.delenv("GITHUB_STEP_SUMMARY", raising=False)
    ende = m.main(list(argumente))
    return ende, capsys.readouterr().out


def test_eine_kaputte_quelle_macht_den_lauf_rot_die_andere_laeuft(monkeypatch, capsys):
    def kaputt(netz):
        raise m.QuelleUnlesbar("Seite geändert")
    ende, text = _lauf(monkeypatch, capsys, {"GARBE": lambda netz: [RITTERHUDE], "P3": kaputt})
    assert ende == 1 and "P3: Seite geändert" in text and "Ritterhude" in text


def test_ohne_anlegen_wird_nie_geschrieben(monkeypatch, capsys):
    monkeypatch.setattr(m, "lege_alle_an", lambda *a: pytest.fail("darf nicht schreiben"))
    ende, text = _lauf(monkeypatch, capsys, {"GARBE": lambda netz: [RITTERHUDE]})
    assert ende == 0 and f"{date.today():%d.%m.%Y}" in text
