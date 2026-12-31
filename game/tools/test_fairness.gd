extends SceneTree

# Faire Partien (It. 96): jede Karte ist zu gewinnen, jeder Gegner kommt zum
# Spieler, und die Gegner spielen den Tag so aus wie er.
#
# WARUM: der Spieler gewann an Tag 18, ohne je angegriffen worden zu sein.
# Auf gut der Haelfte der Karten war ein Gegner von Wasser und Bergen
# eingeschlossen, ihre Staedte standen leer, und nach dem ersten Ziel des
# Tages blieben sie stehen.

const MapLink := preload("res://scripts/core/MapLink.gd")
const Move := preload("res://scripts/core/Movement.gd")

var _fails: int = 0
var _done: Array = []
const EXPECTED := ["_test_link_rule", "_test_maps", "_test_old_save", "_test_full_day",
	"_test_guards", "_test_far_building", "_test_truce", "_test_end_panel"]


func _init() -> void:
	await process_frame
	_test_link_rule()
	await _test_maps()
	await _test_old_save()
	await _test_full_day()
	await _test_guards()
	await _test_far_building()
	await _test_truce()
	await _test_end_panel()
	for t in EXPECTED:
		_check(_done.has(t), "%s lief bis zum Ende" % t)
	print("== FERTIG: %d Fehler ==" % _fails)
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	print(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		_fails += 1


func _world(sd: int) -> Node:
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	wm.walk_step_sec = 0.0
	root.add_child(wm)
	wm._start(sd, 1)
	return wm


func _test_link_rule() -> void:
	# 5x3: links Gras, dann zwei Reihen Wasser/Berg, rechts Gras.
	var tiles: Array = [
		0, 2, 3, 2, 0,
		0, 3, 3, 3, 0,
		0, 2, 2, 2, 0]
	var opened: Array = MapLink.connect_all(tiles, 5, 3,
		[Vector2i(0, 0), Vector2i(4, 0)], {Vector2i(2, 0): true})
	_check(opened.size() == 3, "genau drei Felder geoeffnet (%d)" % opened.size())
	_check(int(tiles[2]) == 3, "gesperrtes Feld bleibt zu")
	for o in opened:
		_check(Move.is_passable(int(tiles[o.y * 5 + o.x])), "Feld %s ist offen" % o)
	var before: Array = tiles.duplicate()
	_check(MapLink.connect_all(tiles, 5, 3, [Vector2i(0, 0), Vector2i(4, 0)], {}).is_empty()
		and tiles == before, "schon verbunden: nichts aendert sich")
	_done.append("_test_link_rule")


func _test_maps() -> void:
	var wm = _world(1)
	await process_frame
	var bad: Array = []
	var ridge_bad: Array = []
	for sd in range(1, 41):
		wm._start(sd, sd % 4)
		# Die KI geht nie durch Grenztore: das ist die strengere Frage.
		var from_me: Dictionary = wm._dijkstra(wm._hero.position, false)
		for c in wm._cities:
			if not from_me.has(c["pos"]):
				bad.append("%d:%s" % [sd, c["pos"]])
		for e in wm._enemies:
			if not from_me.has(e["hero"].position):
				bad.append("%d:KI%d" % [sd, e["owner_id"]])
		for r in wm._ridge_cells:
			if int(wm._map["tiles"][r.y * wm.MAP_WIDTH + r.x]) != 3:
				ridge_bad.append("%d:%s" % [sd, r])
	_check(bad.is_empty(), "40 Karten: jede Stadt und jeder Gegner erreichbar %s" % str(bad))
	_check(ridge_bad.is_empty(), "40 Karten: Gebirgsriegel sind zu geblieben %s" % str(ridge_bad))
	wm.queue_free()
	await process_frame
	_done.append("_test_maps")


func _test_old_save() -> void:
	# Karte 4: der Schluesselmeister, die Staedte und die Wachen muessen da
	# stehen, wo sie in einem Spielstand von vorher stehen.
	var wm = _world(4)
	await process_frame
	var d: Dictionary = JSON.parse_string(JSON.stringify(wm._capture_state()))
	var pos: Array = []
	for c in wm._cities:
		pos.append(c["pos"])
	_check(wm._restore_state(d), "Spielstand laedt")
	var pos2: Array = []
	for c in wm._cities:
		pos2.append(c["pos"])
	_check(pos == pos2, "Staedte am selben Ort")
	d.erase("ridges")
	_check(wm._restore_state(d) and (wm._map["passes"] as Array).is_empty(),
		"Stand ohne Riegel laedt weiter ohne Riegel")
	wm.queue_free()
	await process_frame
	_done.append("_test_old_save")


# Freies Feld: nur Gras, ein Gegner, keine Objekte und Wachen.
func _field(turn: int) -> Node:
	var wm = _world(42)
	await process_frame
	for i in range((wm._map["tiles"] as Array).size()):
		wm._map["tiles"][i] = 0
	wm._objects.clear()
	wm._monsters.clear()
	wm._enemies.resize(1)
	wm._turn_number = turn
	for c in wm._cities:
		c["owner"] = -1
		c["garrison_army"] = {"men_spearman": 999}
	for i in range(wm._cities.size()):
		wm._cities[i]["pos"] = Vector2i(17, 25 - i * 3)
	wm._hero.position = Vector2i(17, 0)
	var e: Dictionary = wm._enemies[0]
	e["hero"].position = Vector2i(2, 2)
	e["hero"].army = {"men_spearman": 20}
	e["hero"].wallet.set_amount("gold", 0)
	for i in range((e["fog"] as Array).size()):
		e["fog"][i] = 2
	return wm


func _pile(p: Vector2i, gold: int) -> Dictionary:
	return {"pos": p, "kind": 1, "owner": -1, "guard": 0, "guard_unit": "",
		"gold": gold, "resource": "gold", "amount": 0}


func _test_full_day() -> void:
	var wm = await _field(3)
	var kind: int = int(wm.OBJECT_TREASURE)
	for x in [4, 6, 8]:
		var o: Dictionary = _pile(Vector2i(x, 2), 100)
		o["kind"] = kind
		wm._objects.append(o)
	wm._advance_ai_phase(0)
	await process_frame
	_check(wm._objects.is_empty(), "drei Truhen auf dem Weg: alle am selben Tag (%d uebrig)"
		% wm._objects.size())
	wm.queue_free()
	await process_frame
	_done.append("_test_full_day")


func _own_city(wm, p: Vector2i, buildings: Array, pools: Dictionary) -> Dictionary:
	var c: Dictionary = wm._cities[0]
	c["pos"] = p
	c["owner"] = int(wm._enemies[0]["owner_id"])
	c["faction"] = 1
	c["garrison_army"] = {}
	c["buildings"] = buildings
	c["pools"] = pools
	return c


func _test_guards() -> void:
	var wm = await _field(10)
	var uid: String = String(UnitType.recruitable_ids_for_faction(1)[0])
	var all: Array = []
	for b in wm.BUILDINGS:
		all.append(b["id"])
	var c: Dictionary = _own_city(wm, Vector2i(10, 10), all, {uid: 30})
	var eh = wm._enemies[0]["hero"]
	eh.wallet.set_amount("gold", 5000)
	# Kein Ueberschuss: sonst verkauft sie ihn erst am Markt (It. 99).
	eh.wallet.set_amount("wood", 0)
	eh.wallet.set_amount("ore", 0)
	wm._ai_spend(0)
	var worth: int = wm._threat_gold(c["garrison_army"])
	var want: int = wm._threat_gold(eh.army) * int(wm.AI_GUARD_PCT) / 100
	_check(worth >= want and worth <= want + 200, "Held unterwegs: Stadtwache gekauft (%d, Ziel %d)" % [worth, want])
	_check(int(eh.gold) == 5000 - worth, "zum vollen Preis (%d Gold uebrig)" % int(eh.gold))
	_check(int(c["pools"][uid]) == 30 - int(c["garrison_army"][uid]), "aus dem Vorrat der Stadt")
	wm.queue_free()
	await process_frame
	_done.append("_test_guards")


func _test_far_building() -> void:
	var wm = await _field(10)
	var c: Dictionary = _own_city(wm, Vector2i(10, 10), [], {})
	var eh = wm._enemies[0]["hero"]
	var men: int = eh.total_count()
	eh.wallet.set_amount("gold", 700)
	eh.wallet.set_amount("wood", 20)
	wm._ai_spend(0)
	_check((c["buildings"] as Array).has("kaserne"), "baut auch aus der Ferne, wie der Spieler")
	_check(not (c["buildings"] as Array).has("mauer"), "Mauer erst, wenn Gold uebrig ist")
	_check(eh.total_count() == men, "Truppen fuer den Helden gibt es nur vor Ort")
	wm.queue_free()
	await process_frame
	_done.append("_test_far_building")


func _test_truce() -> void:
	for turn in [5, 30]:
		var wm = await _field(turn)
		var c: Dictionary = wm._cities[0]
		c["pos"] = Vector2i(5, 2)
		c["owner"] = int(wm._enemies[0]["owner_id"]) + 1
		c["garrison_army"] = {}
		wm._advance_ai_phase(0)
		await process_frame
		var taken: bool = int(c["owner"]) == int(wm._enemies[0]["owner_id"])
		_check(taken == (turn == 30), "Tag %d: Nachbar-KI %s" % [turn, "erobert" if taken else "in Ruhe gelassen"])
		wm.queue_free()
		await process_frame
	_done.append("_test_truce")


func _test_end_panel() -> void:
	# Bildschirmfoto des Nutzers: mit vielen Fertigkeiten war die Tafel
	# breiter als der Schirm, die Knoepfe liefen rechts hinaus.
	var wm = _world(42)
	await process_frame
	wm._hero.skills = {}
	for sid in wm.Skills.all_secondary_ids():
		if wm._hero.skills.size() < 8:
			wm._hero.skills[sid] = 1
	for won in [true, false]:
		if won:
			wm._show_victory_panel()
		else:
			wm._show_defeat_panel()
		await process_frame
		await process_frame
		var vb: Control = wm._victory_panel.get_node("VB")
		var room: Rect2 = wm._victory_panel.get_global_rect()
		var ok: bool = true
		for n in vb.get_children():
			if n is Control and not room.encloses((n as Control).get_global_rect()):
				ok = false
		_check(ok, "Schlusstafel passt in den Schirm (%s)" % ("Sieg" if won else "Niederlage"))
		var sub: String = (vb.get_node("Sub") as Label).text
		_check(sub.contains("Gegner") == won, "Untertitel passt: %s" % sub)
	wm.queue_free()
	await process_frame
	_done.append("_test_end_panel")
