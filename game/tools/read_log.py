#!/usr/bin/env python3
"""Spielprotokoll lesen (It. 103): Text zeigen, Spielstand herausziehen.

    python3 tools/read_log.py protokoll.txt [spielstand.json]

Der Spielstand laesst sich als user://saves/autosave.json laden.
"""
import base64
import gzip
import json
import re
import sys

HEAD = "== SPIELSTAND (gzip, base64) =="

text = open(sys.argv[1], encoding="utf-8").read()
body, _, pack = text.partition(HEAD)
if not pack:
    print(body)
    sys.exit("Kein Spielstand im Protokoll")
# Ein Chat bricht lange Zeilen gern um.
save = json.loads(gzip.decompress(base64.b64decode(re.sub(r"[^A-Za-z0-9+/=]", "", pack))))
if len(sys.argv) > 2:
    json.dump(save, open(sys.argv[2], "w"), ensure_ascii=False)
else:
    print(body)
print("Spielstand: Karte %d, Zug %d, %d Helden, %d Staedte" % (
    save["seed"], save["turn_number"], len(save["heroes"]), len(save["cities"])), file=sys.stderr)
