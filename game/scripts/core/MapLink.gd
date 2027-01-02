extends RefCounted

# Verbundene Landmasse auf der Weltkarte (It. 96).
#
# WARUM: Wasser und Gebirge wachsen zufaellig, und niemand pruefte, ob danach
# noch jeder zu jedem kommt. Auf gut der Haelfte der Karten war mindestens ein
# Gegner eingeschlossen: er konnte nie angreifen, und die Partie war nicht zu
# gewinnen.
#
# Rein statisch, Einbindung per preload (Android-class_name-Falle).

const Move := preload("res://scripts/core/Movement.gd")

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const WATER := 2
const GRASS := 0
const SAND := 4


# Oeffnet so wenig Felder wie moeglich, bis jedes Feld aus `must` vom ersten
# aus erreichbar ist: Wasser wird zur Furt (Sand), Berg zum Durchgang (Gras).
# `closed` wird weder geoeffnet noch betreten (Gebirgsriegel, Grenztore) - der
# Weg durch einen Riegel bleibt also der Pass. Aendert `tiles` direkt und
# meldet die geoeffneten Felder.
#
# `solid` (It. 113): Felder, die man betreten, aber nicht durchqueren kann -
# Gebaeude und Staedte. Sie duerfen Ziel sein, nie Zwischenstation; steht
# eines im einzigen Durchgang, wird daneben geoeffnet.
static func connect_all(tiles: Array, w: int, h: int, must: Array,
		closed: Dictionary, solid: Dictionary = {}) -> Array:
	var opened: Array = []
	if must.is_empty():
		return opened
	var search: Dictionary = _search(tiles, w, h, must[0], closed, solid)
	for m in must:
		var cell: Vector2i = m
		var cost: Dictionary = search["cost"]
		if not cost.has(cell) or int(cost[cell]) == 0:
			continue
		var from: Dictionary = search["from"]
		while from.has(cell):
			var i: int = cell.y * w + cell.x
			if not Move.is_passable(int(tiles[i])):
				tiles[i] = SAND if int(tiles[i]) == WATER else GRASS
				opened.append(cell)
			cell = from[cell]
		search = _search(tiles, w, h, must[0], closed, solid)
	return opened


# Kosten je Feld = Zahl der Felder, die man dafuer oeffnen muesste. Zwei
# Listen statt Vorrangschlange: offene Felder kosten nichts und kommen zuerst.
static func _search(tiles: Array, w: int, h: int, start: Vector2i,
		closed: Dictionary, solid: Dictionary = {}) -> Dictionary:
	var cost: Dictionary = {start: 0}
	var from: Dictionary = {}
	var now: Array = [start]
	var level: int = 0
	while not now.is_empty():
		var later: Array = []
		while not now.is_empty():
			var c: Vector2i = now.pop_back()
			if int(cost[c]) != level or (c != start and solid.has(c)):
				continue
			for d in DIRS:
				var n: Vector2i = c + (d as Vector2i)
				if n.x < 0 or n.y < 0 or n.x >= w or n.y >= h or closed.has(n):
					continue
				var free: bool = Move.is_passable(int(tiles[n.y * w + n.x]))
				var nc: int = level + (0 if free else 1)
				if cost.has(n) and int(cost[n]) <= nc:
					continue
				cost[n] = nc
				from[n] = c
				if free:
					now.append(n)
				else:
					later.append(n)
		now = later
		level += 1
	return {"cost": cost, "from": from}
