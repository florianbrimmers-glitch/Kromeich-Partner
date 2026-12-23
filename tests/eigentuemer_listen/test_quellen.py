"""Die Leser an Ausschnitten der echten Seiten vom 22.12.2026 (gekürzt, Aufbau und Wortlaut unverändert)."""
import json

import httpx
import pytest

from eigentuemer_listen import quellen as q
from eigentuemer_listen.felder import adresse_teile, flaechen, ort_wort, strasse_wort, zahl
from eigentuemer_listen.seite import lies


@pytest.mark.parametrize("text, soll", [
    ("Bei Rölkers Wiesen 12, 49565 Bramsche", ("Bei Rölkers Wiesen", "12", "49565", "Bramsche")),
    ("Neuer Höltigbaum, 6., 22143, Hamburg", ("Neuer Höltigbaum", "6", "22143", "Hamburg")),
    ("Victoriaring, (Baufeld 4), 22143, Hamburg", ("Victoriaring", "Baufeld 4", "22143", "Hamburg")),
    ("Neugrabenweg 4,, 66123 Saarbrücken", ("Neugrabenweg", "4", "66123", "Saarbrücken")),
])
def test_anschriften(text, soll):
    assert adresse_teile(text) == soll


def test_strasse_ort_und_zahlen():
    assert strasse_wort("Heltorfer Straße 4-22") == strasse_wort("Heltorferstraße 22")
    assert ort_wort("Drei Gleichen (Seebergen)") == "drei gleichen" and ort_wort("Mittenwalde-Ragow") == "mittenwalde"
    assert flaechen("ca. 10.880 m², teilbar ab ca. 3.410 m²") == [10880, 3410]
    assert zahl("12.677,15 m²") == 12677.15


def test_leere_zellen_bleiben_stehen():
    """Bei CTP ist „Büro“ oft leer; fiele die Zelle weg, rutschte „teilbar ab“ in die Bürospalte."""
    _, tabellen = lies("<table><tr><td>01</td><td></td><td>5</td></tr></table>")
    assert tabellen == [[["01", "", "5"]]]


def _garbe(zeilen: str) -> str:
    return "<table>" + "".join(f"<tr><td>{k}</td><td>{v}</td></tr>" for k, v in (z.split("|") for z in zeilen.split("\n"))) + "</table>"


KACHEL = {"url": "https://www.garbe-industrial.de/mietflaechen/x/", "titel": "Neubau Logistikimmobilie", "ort": "Kamen",
          "anschrift": "Henry-Everling-Straße 5, 59174 Kamen", "neubau": True, "tabelle": {}}


def test_garbe_mehrere_einheiten_in_einer_zelle():
    """Kamen, 22.12.2026. Ohne Trennung stünde nur Unit 1 mit 7.189 m² da."""
    zwei = q.garbe_angebote(KACHEL, _garbe("Hallenfläche:|Unit 1: ca. 7.189 m² Unit 2: ca. 9.264 m²\nHallenhöhe:|ca. 12,20 m UKB"))
    assert [(a.einheit, a.halle, a.hoehe) for a in zwei] == [("Unit 1", 7189, "ca. 12,20 m UKB"), ("Unit 2", 9264, "ca. 12,20 m UKB")]


def test_garbe_abweichung_zwischen_uebersicht_und_detail():
    kachel = {**KACHEL, "tabelle": {"Hallenfläche": "ca. 5.000 m²"}}
    [a] = q.garbe_angebote(kachel, _garbe("Hallenfläche:|ca. 7.189 m²"))
    assert a.halle == 7189 and "Übersicht nennt 5000 m²" in a.hinweise[0]


P3 = """<h1>P3 Bielefeld</h1><h3>Address</h3><p>Friedrich-Hagemann-Straße 34</p><p>33719 Bielefeld</p>
<h3>Currently Available Space</h3><p>Warehouse</p><p>13,791 m²</p>
<table><tr><th>Building</th><th>Available development space</th><th>Available warehouse space</th><th>Available office space</th></tr>
<tr><td>Unit 1</td><td>0 m²</td><td>6,772 m²</td><td>519 m²</td></tr><tr><td>Unit 4</td><td>0 m²</td><td>0 m²</td><td>0 m²</td></tr>
<tr><td>Total</td><td>0 m²</td><td>6,772 m²</td><td>519 m²</td></tr></table>"""


def test_p3_nur_freie_gebaeude_ohne_summenzeile():
    [a] = q.p3_park("https://www.p3parks.com/our-locations/germany/p3-bielefeld", P3)
    assert (a.einheit, a.halle, a.buero, a.strasse, a.plz) == ("Unit 1", 6772, 519, "Friedrich-Hagemann-Straße", "33719")


def test_p3_ohne_anschrift_ort_aus_dem_namen():
    seite = P3.replace("<h3>Address</h3><p>Friedrich-Hagemann-Straße 34</p><p>33719 Bielefeld</p>", "").replace("P3 Bielefeld", "P3 Zörbig II")
    [a] = q.p3_park("https://www.p3parks.com/our-locations/germany/p3-zorbig", seite)
    assert (a.plz, a.ort) == ("", "Zörbig") and "keine Anschrift" in a.hinweise[0]


def test_p3_geaenderte_seite_ist_ein_fehler():
    for kaputt in (P3.replace("Currently Available Space", "Space"), P3.replace("Available warehouse space", "Warehouse")):
        with pytest.raises(q.QuelleUnlesbar):
            q.p3_park("https://www.p3parks.com/x", kaputt)


CTP = """<h1>CTPark SCHLEIZ</h1><p>Industriestraße 11</p><p>07907 Schleiz</p><p>ab sofort</p><p>Verfügbar</p><li>Hallenhöhe (UKB): 10,50 m</li>
<table><tr><th>Unit</th><th>Hallenfläche</th><th>Büro/Mezzanin</th><th>teilbar ab</th></tr>
<tr><td>01</td><td>7.567 m²</td><td>288 m²</td><td></td></tr><tr><td>02</td><td>7.075 m²</td><td></td><td></td></tr>
<tr><td>Büro</td><td></td><td>500 m²</td><td></td></tr></table>"""


def test_ctp_einheiten_und_widerspruch():
    zwei = q.ctp_park("https://ctportfolio.de/immobilien/ctpark-schleiz/", CTP, False)
    assert [(a.einheit, a.halle, a.buero) for a in zwei] == [("01", 7567, 288), ("02", 7075, None)]
    assert zwei[0].verfuegbar == "ab sofort" and zwei[0].buero_mit_mezzanine and not zwei[0].hinweise
    # Solingen: Übersicht 8.700 m², Einheiten zusammen 22.700 m²
    assert "widerspricht sich" in q.ctp_park("https://ctportfolio.de/immobilien/x/", CTP, False, gesamt=8000)[0].hinweise[0]


def test_ctp_park_in_planung_ohne_tabelle():
    [a] = q.ctp_park("https://ctportfolio.de/immobilien/ctpark-dinslaken/", CTP.split("<table>")[0], True, gesamt=5610)
    assert a.halle == 5610 and a.in_entwicklung
    with pytest.raises(q.QuelleUnlesbar):
        q.ctp_park("https://ctportfolio.de/immobilien/ctpark-dinslaken/", CTP.split("<table>")[0], True)


def _netz(antworten: dict) -> q.Netz:
    def handler(anfrage):
        inhalt = antworten.get(str(anfrage.url))
        return httpx.Response(404) if inhalt is None else httpx.Response(200, text=inhalt)
    return q.Netz(httpx.Client(transport=httpx.MockTransport(handler)), pause=0)


def test_ctp_unvollstaendige_uebersicht_ist_ein_fehler():
    """Kommt die Übersicht nur halb an, sähe der Rest aus wie „nicht mehr genannt“."""
    with pytest.raises(q.QuelleUnlesbar, match="nennt 22 Objekte, gelesen 1"):
        q.ctp(_netz({q.CTP_LISTE: '<p>Wir haben 22 Ergebnisse</p><a href="https://ctportfolio.de/immobilien/ctpark-schleiz/">x</a>'}))


def _karte(nr: int, art: str) -> str:
    return (f'<article data-flaechenkarte><a href="https://makler.siriusfacilities.com/flaeche/{nr}-x">'
            f'<span class="text-xs uppercase">{art}</span></a><h3>Titel</h3><p>Ort {nr}</p></article>')


SIRIUS_START = ('<meta name="csrf-token" content="marke"><div wire:snapshot="{&quot;name&quot;:&quot;oeffentlich.startseite&quot;}"></div>'
                '<script src="https://makler.siriusfacilities.com/livewire-ab12/update"></script>')


def test_sirius_laedt_alle_karten_nach_und_zaehlt_sie():
    gesendet = []

    def handler(anfrage):
        if anfrage.method == "GET":
            return httpx.Response(200, text=SIRIUS_START)
        gesendet.append(json.loads(anfrage.content))
        html = "<span>Alle</span><span>(2)</span>" + _karte(1, "Lager") + _karte(2, "Büro")
        return httpx.Response(200, json={"components": [{"effects": {"html": html}}]})

    karten = q.sirius_alle_karten(q.Netz(httpx.Client(transport=httpx.MockTransport(handler)), pause=0))
    assert [k[1] for k in karten] == ["Lager", "Büro"]
    assert gesendet[0]["components"][0]["calls"][0]["method"] == "alleAnzeigen" and gesendet[0]["_token"] == "marke"


def test_berichtigungen():
    a = q.Angebot(quelle="CTP", url="https://ctportfolio.de/immobilien/ctp-loebichau/", objekt="CTP LÖBICHAU", plz="03626", ort="Löbichau", halle=7400)
    b = q.Angebot(quelle="CTP", url="https://ctportfolio.de/immobilien/ctpark-schleiz/", objekt="CTPark SCHLEIZ", plz="07907", ort="Schleiz", halle=1)
    neu = q.berichtige([a, b])
    assert neu[0].plz == "04626" and "berichtigt" in neu[0].hinweise[0] and neu[1] == b
