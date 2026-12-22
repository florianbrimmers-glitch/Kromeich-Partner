"""Abgleich an den Fällen, die am 22.12.2026 im echten Bestand standen."""
from eigentuemer_listen import abgleich as g
from eigentuemer_listen.bericht import bericht, neue_standorte
from eigentuemer_listen.quellen import Angebot

VERMARKTUNG, VORBEREITUNG, ABGESCHLOSSEN = (163674, "Vermarktung"), (163673, "Vorbereitung"), (163676, "Abgeschlossen")


def einheit(nr, titel, strasse, plz, ort, halle, eigentuemer="GARBE Industrial GmbH & Co. KG", status=VERMARKTUNG, url="", rented=False, projekt=None):
    """So liefert `GET /v1/units?expand=1` die Zeile: Standardfelder teils, Custom-Felder immer als {value, …}."""
    werte = {"lagerflache": halle, "eigentumer": eigentuemer, "objekt_webseiten_url": url}
    return {"id": nr, "title": {"label": "Titel", "value": titel}, "street": strasse, "zip_code": plz, "city": ort, "project_id": projekt,
            "rented": {"label": "Vermietet", "value": rented}, "property_status": {"id": status[0], "name": status[1]} if status else None,
            "custom_fields": {k: {"value": v, "pretty_value": str(v)} for k, v in werte.items() if v}}


def angebot(objekt, strasse, plz, ort, halle, quelle="GARBE", einheit="", url=None):
    return Angebot(quelle=quelle, url=url or f"https://www.garbe-industrial.de/mietflaechen/{objekt.lower()}/", objekt=objekt, einheit=einheit,
                   strasse=strasse, hausnummer="1", plz=plz, ort=ort, halle=halle)


def vergleiche(angebote, units, quelle="GARBE"):
    return g.vergleiche(quelle, angebote, g.bestand_aus(units))


def test_gleiche_flaeche_gleiche_strasse():
    e = vergleiche([angebot("Soest", "Sälzerweg", "59494", "Soest", 16890)], [einheit(1, "Halle", "Sälzerweg", "59494", "Soest", 16900)])
    assert len(e.bestaetigt) == 1 and not e.neu and not e.nicht_genannt


def test_probe_aus_dem_ersten_lauf_wird_wiedererkannt():
    """Einheit 6983240 (Ritterhude), am 22.12.2026 angelegt: Vorbereitung – darf nie ein zweites Mal entstehen."""
    url = "https://www.garbe-industrial.de/mietflaechen/neubau-gewerbehalle-ritterhude/"
    e = vergleiche([angebot("Ritterhude", "Max-Planck-Straße", "27721", "Ritterhude", 12238, url=url)],
                   [einheit(6983240, "Logistikhalle in (27) Ritterhude", "Max-Planck-Straße", "27721", "Ritterhude", 12238, status=VORBEREITUNG, url=url)])
    assert len(e.in_arbeit) == 1 and neue_standorte(e) == []


def test_eine_zahl_dort_mehrere_einheiten_hier():
    """Gallin: Webseite 16.400 m², Propstack zweimal 8.200 m² ohne Straße."""
    e = vergleiche([angebot("Gallin", "Am Heisterbusch", "19258", "Gallin", 16400)],
                   [einheit(1, "Unit 1", None, "19258", "Gallin", 8200), einheit(2, "Unit 2", None, "19258", "Gallin", 8200)])
    assert len(e.anders_aufgeteilt) == 1 and not e.neu and not e.nicht_genannt


def test_zufaellige_summe_zaehlt_nicht():
    """Wolfratshausen: 1.665 + 186 + 147 = 1.998 m² ist nicht die Einheit mit 2.040 m² (2 % daneben)."""
    units = [einheit(i, "Halle", "Wolfratshausen", "82515", "Wolfratshausen", f, "CTP Invest Germany GmbH") for i, f in enumerate((1665, 186, 147), 1)]
    e = vergleiche([angebot("CTPark", "Pfaffenrieder Straße", "82515", "Wolfratshausen", 2040, "CTP")], units, "CTP")
    assert not e.anders_aufgeteilt
    # Der Ort im Straßenfeld ist keine Straße: Der Standort gilt als bekannt und wird nicht angelegt
    assert len(e.neu) == 1 and len(e.neu[0][1]) == 3 and neue_standorte(e) == []


def test_ganzer_park_unter_anderer_strasse():
    """CTP Düsseldorf: Am Röhrenwerk 1 mit 232.000 m² = 19 Einheiten am Rather Kreuzweg, zusammen 232.009 m²."""
    units = [einheit(i, "Halle", "Rather Kreuzweg", "40472", "Düsseldorf", f, "CTP Invest Germany GmbH") for i, f in enumerate((131530, 100479), 1)]
    e = vergleiche([angebot("CTPark", "Am Röhrenwerk", "40472", "Düsseldorf", 232000, "CTP")], units, "CTP")
    assert len(e.anders_aufgeteilt) == 1 and not e.neu and not e.nicht_genannt


def test_vermietet_wird_gemeldet_nie_geoeffnet():
    """Kamen: vermietet seit 02.11.2026, am 22.12. noch auf der Webseite."""
    e = vergleiche([angebot("Kamen", "Henry-Everling-Straße", "59174", "Kamen", 7189)],
                   [einheit(5032776, "Kamen", "Henry-Everling-Straße", "59174", "Kamen", 7189, status=ABGESCHLOSSEN, rented=True)])
    assert len(e.wieder_frei) == 1 and neue_standorte(e) == []


def test_haelften_ohne_eigentuemer():
    """GARBE Bielefeld (ohne Straße auf der Webseite) steht als zweimal 9.569 m² ohne Eigentümer im Bestand."""
    units = [einheit(i, "Logistikimmobilie in (33) Bielefeld", "Artur-Ladebeck-Straße", "33647", "Bielefeld", 9569, None, projekt=602) for i in (1, 2)]
    e = vergleiche([angebot("Bielefeld", "", "", "Bielefeld", 19137)], units)
    assert len(e.vielleicht) == 1 and neue_standorte(e) == []


def test_fremde_hallen_im_selben_ort_halten_einen_neuen_park_nicht_auf():
    """Mülheim, Schützenstraße: zwei Hallen der Neustadtstraße ergaben zufällig 5.372 m²."""
    units = [einheit(i, "BTS", "Neustadtstraße", "45476", "Mülheim an der Ruhr", f, None, projekt=9) for i, f in ((1, 2831), (2, 2541))]
    e = vergleiche([angebot("CTPark", "Schützenstraße", "45476", "Mülheim an der Ruhr", 5372, "CTP")], units, "CTP")
    assert len(neue_standorte(e)) == 1


def test_gleiche_halle_unter_anderem_eigentuemer():
    """Salzgitter und Neu Wulmstorf standen mit exakt gleicher Fläche unter anderem Namen."""
    e = vergleiche([angebot("Salzgitter", "Gottfried-Linke-Straße", "38239", "Salzgitter", 27728)],
                   [einheit(2777978, "Salzgitter", "Gottfried-Linke-Straße", "38239", "Salzgitter", 27728, "Andere GmbH")])
    assert len(e.bestaetigt) == 1 and not e.neu


def test_stillgelegte_dublette_zaehlt_nicht():
    units = [einheit(1, "[ZU LOESCHEN] Dublette", "Sälzerweg", "59494", "Soest", 16890)]
    assert len(neue_standorte(vergleiche([angebot("Soest", "Sälzerweg", "59494", "Soest", 16890)], units))) == 1


def test_nicht_mehr_genannt_und_nur_noch_buero():
    url = "https://www.garbe-industrial.de/mietflaechen/buero/"
    units = [einheit(1, "Duisburg", "Hamborner Straße", "47166", "Duisburg", 12200), einheit(2, "Büro", "Neuer Höltigbaum", "22143", "Hamburg", 1755, url=url)]
    e = vergleiche([angebot("Büro", "Neuer Höltigbaum", "22143", "Hamburg", None, url=url)], units)
    assert [x.id for x in e.nicht_genannt] == [1]


def test_bericht_nennt_neue_standorte_und_fehler():
    from datetime import date
    e = vergleiche([angebot("Bramsche", "Bei Rölkers Wiesen", "49565", "Bramsche", 4600)], [])
    text = bericht([e], ["P3: Seite geändert"], [], date(2026, 12, 22))
    assert "### Einheiten an neuen Standorten (1)" in text and "**4.600 m²**" in text and "P3: Seite geändert" in text
