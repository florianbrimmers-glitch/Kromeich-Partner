extends RefCounted

# Bewegungskosten auf der Weltkarte (M7 Teil 2).
#
# Reine statische Regelschicht wie Abilities/Morale/HeroSkills, eingebunden
# per `preload` (NICHT `class_name` - das ist im Android-Export
# unzuverlaessig).
#
# WARUM DIESES MODUL: die Kostenzahlen standen DREIMAL im Baum - in
# MapGen.terrain_cost, in Pathfinder.compute_costs und als Integer-Literale
# in WorldMapScreen._dijkstra (dort absichtlich inline, aus Angst vor
# class_name-Aufrufen im Export). Der Skill Wegfindung muss aber genau
# diese Zahl aendern; drei Kopien haetten garantiert auseinandergelaufen.
#
# FEINERE EINHEIT: vorher kostete ein flaches Feld 1 Punkt und ein raues 2.
# Ein prozentualer Abschlag auf einen Aufschlag von 1 ist in ganzen Zahlen
# nicht darstellbar - "-25 %" waere entweder nichts oder alles. Deshalb
# zaehlt ein flaches Feld jetzt UNIT (4) Punkte; der Aufschlag fuer raues
# Gelaende ist damit 4 und laesst sich vierteln. Die Bewegungspunkte des
# Helden sind mitskaliert (BASE_MAX_MP 10 -> 40), also aendert sich die
# Reichweite ohne Skill nicht: 40 / 4 = 10 flache Felder wie vorher.
# Alte Spielstaende bekommen ihre Punkte in SaveManager._migrate_3_to_4
# hochskaliert.

const UNIT := 4
const IMPASSABLE := -1

# Gelaende-IDs wie MapGen: 0=Gras, 1=Wald, 2=Wasser, 3=Berg, 4=Sand,
# 5=Sumpf. Wald und Sumpf sind "rau" - sie kosten doppelt, und genau
# diesen Aufschlag greift die Wegfindung ab.
static func base_cost(t: int) -> int:
	match t:
		0: return UNIT          # Gras
		4: return UNIT          # Sand
		1: return UNIT * 2      # Wald
		5: return UNIT * 2      # Sumpf
		2: return IMPASSABLE    # Wasser
		3: return IMPASSABLE    # Berg
	return UNIT


# Abschlag auf den Gelaende-AUFSCHLAG je Wegfindungs-Stufe (skills.json:
# rough_terrain_cost_-25pct / -50pct / ignored). Stufe 3 macht raues
# Gelaende so billig wie flaches - nicht schneller.
const ROUGH_REDUCTION_PCT := [0, 25, 50, 100]


static func step_cost(t: int, pathfinding_tier: int = 0) -> int:
	var base: int = base_cost(t)
	if base <= 0:
		return IMPASSABLE
	var extra: int = base - UNIT
	if extra <= 0 or pathfinding_tier <= 0:
		return base
	var pct: int = int(ROUGH_REDUCTION_PCT[clampi(pathfinding_tier, 0, 3)])
	# Ganzzahlig abgerundet: der Spieler bekommt nie mehr als versprochen.
	return UNIT + (extra - int(extra * pct / 100))


static func is_passable(t: int) -> bool:
	return base_cost(t) > 0


# Fuer die Anzeige: wie viele flache Felder stecken in den Punkten.
static func tiles_of(points: int) -> int:
	return int(points) / UNIT


# Der WEG zu einem Feld, rueckwaerts aus der Kostenkarte gelesen (It. 87).
# Liefert die Felder von `start` bis `target` einschliesslich, oder [] wenn
# es keinen gibt.
#
# Kein zweiter Suchlauf: `costs` kommt aus demselben Dijkstra, der die
# Reichweite rechnet. Ein eigener Wegfinder koennte einen Weg zeigen, der
# etwas anderes kostet als das, was abgezogen wird.
#
# `blocked`: Felder, die man betreten, aber nicht DURCHQUEREN darf
# (Monster). Sie stehen in `costs`, werden dort aber nicht weiter
# ausgebreitet - als Zwischenfeld waeren sie also falsch.
static func path_from_costs(costs: Dictionary, start: Vector2i, target: Vector2i,
		tiles: Array, width: int, pathfinding_tier: int = 0,
		blocked: Dictionary = {}) -> Array:
	if not costs.has(start) or not costs.has(target):
		return []
	var out: Array = [target]
	var cur: Vector2i = target
	while cur != start:
		var step: int = step_cost(int(tiles[cur.y * width + cur.x]), pathfinding_tier)
		var found := false
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = cur + (d as Vector2i)
			if not costs.has(n) or (n != start and blocked.has(n)):
				continue
			if step > 0 and int(costs[n]) + step == int(costs[cur]):
				cur = n
				found = true
				break
		if not found:
			return []
		out.append(cur)
	out.reverse()
	return out


# An welchem Tag wird welches Feld des Weges erreicht? 0 = heute (It. 90).
# Gleiche Regel wie beim Laufen: reicht der Rest nicht fuer das naechste
# Feld, ist der Tag zu Ende und der Rest verfaellt.
static func days_along(path: Array, tiles: Array, width: int,
		pathfinding_tier: int, mp: int, max_mp: int) -> Array:
	var out: Array = []
	var day: int = 0
	var left: int = mp
	for i in range(path.size()):
		if i > 0:
			var c: Vector2i = path[i]
			var step: int = step_cost(int(tiles[c.y * width + c.x]), pathfinding_tier)
			if step > left:
				day += 1
				left = maxi(max_mp, step)
			left -= step
		out.append(day)
	return out
