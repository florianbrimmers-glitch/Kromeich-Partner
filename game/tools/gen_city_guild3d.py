#!/usr/bin/env python3
"""Magiergilde als 3D-Modell (It. 100): vier Voelker und die Baustelle.

    python tools/gen_city_guild3d.py -- assets/models/city_guild.glb

Eigene Datei statt city.glb neu zu erzeugen: ein neues Gebaeude soll die
neun vorhandenen nicht um eine Rundung verschieben. Bauplan und Stil kommen
aus city_buildings3d.py, die Breite aus gen_city_buildings.RECIPES.
"""

import os
import sys

import bpy

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import blender_kit as bk  # noqa: E402
import gen_city3d as g3  # noqa: E402

if __name__ == "__main__":
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for fac in g3.FACTIONS:
        g3.build_one("gilde", fac)
    g3.build_site("gilde")
    bk.export(sys.argv[sys.argv.index("--") + 1])
