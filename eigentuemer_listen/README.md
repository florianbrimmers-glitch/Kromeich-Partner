# Eigentümer-Listen: freie Flächen von GARBE, P3, CTP und Sirius nach Propstack

Auftrag Florian (22.12.2026): „bring GARBE, P3, Sirius und CTP automatisch rein“ – damit die Flächen schon da sind,
wenn ein Gesuch kommt. Der Ablauf liest die Flächenlisten der vier Eigentümer, vergleicht sie mit dem Bestand und
legt an, was dort ganz fehlt. Ohne KI: Er kostet nichts vom gemeinsamen Anthropic-Limit.

## Warum die Webseiten und nicht die Mails

Geprüft am 22.12.2026, nur gelesen:

| Eigentümer | Mail | Webseite |
|---|---|---|
| P3 | Dezember-Mail: 5 Parks | 17 Parks mit freier Halle, 37 Einheiten |
| CTP | nur einzelne Hinweise, zuletzt September | 22 Parks, 79 Einheiten |
| Sirius | keine Liste, nur Hinweis auf das Maklerportal | 217 Flächen, davon 66 Lager/Halle/Produktion |
| GARBE | monatlich eine Liste | 52 Objekte, 55 Hallen |

Die Webseite ist vollständig, aber nicht immer aktuell. Deshalb gilt weiter: **Das Update des Eigentümers geht vor.**
Die Webseite darf etwas Neues melden, aber keinen vorhandenen Datensatz ändern. Beispiele vom selben Tag: Kamen steht
online, ist aber seit 02.11.2026 vermietet; Hepberg steht online mit 10.552 m², im Newsletter vom 08.10.2026 mit 10.200 m².

## Was der Ablauf tut

1. **Lesen** (`quellen.py`): alle vier Quellen gleichzeitig, je Quelle mit Pause. Jede Quelle prüft, ob sie vollständig
   ist (CTP „Wir haben N Ergebnisse“, Sirius „Alle (N)“, Mindestzahl bei GARBE und P3). Fehlt etwas oder hat sich der
   Aufbau geändert, ist das ein Fehler, keine kürzere Liste.
2. **Abgleichen** (`abgleich.py`): Standort über Webadresse oder Anschrift, dann über die Hallenfläche.
3. **Berichten** (`bericht.py`): in der Zusammenfassung des Workflow-Laufs.
4. **Anlegen** (`anlage.py`), nur mit `--anlegen`: **ausschließlich Standorte, von denen in Propstack nichts steht.**
   Über den Connector (dieselben Prüfungen wie von Hand: Dubletten, How-to, Zurücklesen, Prüfaufgabe an Lena), immer
   in „Vorbereitung“ und inaktiv. Sind es mehr als `--hoechstens` (Standard 5), wird nichts angelegt: So viele neue
   Standorte auf einmal sind eher ein Lesefehler als der Markt.

Nur gemeldet, nie geschrieben: Einheit fehlt an bekanntem Standort · Fläche weicht ab · Webseite bietet an, Propstack
sagt vermietet · in Propstack frei, auf der Webseite nicht mehr genannt · Standort ohne vollständige Anschrift.
Neue Einheiten unter 1.000 m² Halle werden nur gezählt.

## Betrieb

```bash
python -m eigentuemer_listen.main                                   # nur lesen, Bericht auf die Konsole
python -m eigentuemer_listen.main --quelle GARBE --plan plan.json   # was angelegt würde, als Datei
```

Workflow `eigentuemer-listen.yml`, montags und donnerstags. Geplante Läufe schreiben erst, wenn die Repo-Variable
`LISTEN_ANLEGEN` auf `true` steht. Von Hand: „Run workflow“ mit `anlegen` = true und passender Obergrenze.
Voraussetzungen fürs Schreiben: der Connector kennt das Service-Subjekt `eigentuemer-listen` (seit diesem Stand im
Code, wirkt mit dem Deploy) und das Repository-Secret `SERVICE_TOKEN_SECRET` (dasselbe wie beim Objekte-Handler).

## Befunde

- **22.12.2026, nur gelesen:** 237 Halleneinheiten auf den Webseiten. 16 Standorte mit 44 Einheiten fehlen in Propstack
  ganz, 15 davon mit vollständiger Anschrift (43 Einheiten, 351.791 m² Halle). Sofort frei: Schleiz, Löbichau, Stegelitz, Drei Gleichen,
  Wittingen, Bremen Nord. Größter in NRW: Mülheim an der Ruhr, 10 Einheiten, 111.218 m², ab 2028.
- **22.12.2026, live geprüft:** Probe Ritterhude (GARBE, 12.238 m²) als Einheit 6983240 angelegt, alle Werte
  zurückgelesen, nichts fehlgeschlagen; der nächste Abgleich erkennt sie als „in Arbeit“ und legt sie nicht noch einmal an.
- **23.12.2026, live geprüft:** auf Ansage 14 Standorte mit 42 Einheiten (339.553 m² Halle) von Hand über den Connector
  angelegt, einzeln nacheinander; alle Werte zurückgelesen, keine Abweichung. Nummern und Weg zurück:
  `scripts/eigentuemer_listen_angelegt_2026-12-23.json`. Nicht darunter: Sirius Bochum (keine Anschrift auf der Seite).
- **23.12.2026, live geprüft – Koordinaten sind die Schwachstelle:** Bei allen 8 Einzelobjekten setzte Propstack sie selbst.
  Von 6 Projekten blieb bei zweien (Schleiz, Hanau) ein gerundeter Zwischenwert stehen, bei Hanau 3 km daneben, bei zweien
  (Dresden, Drei Gleichen) kannte OpenStreetMap die Adresse nicht. Die Einheiten erben die Lage vom Projekt: erst das
  Projekt berichtigen, dann die Einheiten anlegen. Der Ablauf meldet beides als Fehler (roter Lauf), berichtigt aber nichts.
- **22.12.2026, live geprüft (lokal gestarteter Connector, nur Lese-Werkzeuge):** Token, Sitzung und Antwortformat
  des Python-Clients; `update_object` und ein falsches Secret werden abgewiesen.
- **22.12.2026, nur gelesen – die P3-Mail ist keine vollständige Liste:** Sie nennt die Neuerungen des Monats und darunter
  jedes Mal dieselben fünf großen Parks (Zörbig, JadeWeserPort, Berlin Airport Park, Ebermannsdorf, Germersheim).
  September: 7 Parks, Oktober: 6, November: 7, Dezember: „no new availability“ und die fünf. Fehlt dort ein Park, belegt
  das keine Vermietung. Genau damit wurden am 07.09.2026 die drei Einheiten in **P3 Bielefeld** (5768024, 5768026,
  5768028, zusammen 19.097 m²) auf „vermietet“ gesetzt; die Webseite bietet sie heute noch an. Bei Weiterstadt
  (5288056–5288059, 11.345 m²) steht kein Grund im Vermerk. Nicht geändert – bei P3 nachfragen. Bei GARBE hat dieselbe
  Regel gestimmt (Kamen, Vermietung am 02.11.2026 bestätigt): Dort ist die Mail eine Liste.
- **CTP im Bestand:** 50 freie Einheiten, davon nur wenige gleich geschnitten wie auf der Webseite (Wolfratshausen,
  Zella-Mehlis, Schortens anders aufgeteilt; bei mehreren steht der Ort im Straßenfeld). Von Hand klären.
- **Fehler auf den Seiten:** CTP Löbichau mit PLZ 03626 (richtig 04626), Sirius „Lübek“ – berichtigt in `KORREKTUREN`.
  GARBE Gallin trug im August die Anschrift von Ritterhude; steht der Ort nicht im Namen des Objekts, weist die
  Anlage darauf hin. Koordinaten der GARBE-Seiten nicht verwenden (Bielefeld lag in Rotterdam).
- **Summen aus mehreren Einheiten** gelten nur bis 0,2 % Abweichung. Bei 3 % passte fast immer zufällig etwas
  (Wolfratshausen, Mülheim).
- **GARBE** untersagt externen Maklern die Online-Vermarktung; das steht in jeder angelegten Notiz.

## Nächste Eigentümer

981 Einheiten tragen schon eine Webadresse des Eigentümers. Mit demselben Weg ließen sich Mileway (120), Panattoni (107),
Metroloq (79), SEGRO (44), VGP (42) und Prologis (39) anschließen; keiner davon schickt eine Liste.
