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

const AiPlan := preload("res://scripts/core/AiPlan.gd")
var _fails: int = 0
var _done: Array = []
const EXPECTED := ["_test_levels", "_test_keys", "_test_blocking", "_test_ways", "_test_link_rule", "_test_maps", "_test_old_save", "_test_full_day",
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
	await _test_blocking()
	await _test_ways()
	await _test_keys()
	await _test_levels()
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
	var want: int = wm._threat_gold(eh.army) * int(wm._ai_level("guard")) / 100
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


# Ein Feld, eine Sache (It. 113): hin ja, hindurch nein - fuer alle gleich.
func _test_blocking() -> void:
	var wm = await _field(20)
	wm.walk_step_sec = 0.0
	wm.plan_first = false
	# Ein Gebirge ueber die ganze Breite mit EINEM Pass bei x = 5.
	for x in range(wm.MAP_WIDTH):
		if x != 5:
			wm._map["tiles"][10 * wm.MAP_WIDTH + x] = 3
	var h = wm._hero
	h.position = Vector2i(5, 7)
	h.army = {"men_angel": 3}
	h.mp = 40
	(wm._fog_player as Array).fill(2)
	wm._recompute_costs()
	var beyond := Vector2i(5, 13)
	_check(wm._costs.has(beyond), "freier Pass: man kommt hindurch")
	for what in ["Saegewerk", "Truhe", "Stadt", "Monster", "eigener Held", "Gegner"]:
		var keep: Array = [wm._objects.duplicate(), wm._monsters.duplicate(), wm._heroes.duplicate()]
		var city0: Vector2i = wm._cities[0]["pos"]
		var foe0: Vector2i = wm._enemies[0]["hero"].position
		match what:
			"Saegewerk": wm._objects.append({"pos": Vector2i(5, 10), "kind": wm.OBJECT_MINE, "resource": "wood", "gold": 2, "owner": 0})
			"Truhe": wm._objects.append({"pos": Vector2i(5, 10), "kind": wm.OBJECT_TREASURE, "gold": 2, "resource": "gold"})
			"Stadt": wm._cities[0]["pos"] = Vector2i(5, 10)
			"Monster": wm._monsters.append({"pos": Vector2i(5, 10), "strength": 1, "unit": "ork_goblin"})
			"eigener Held": wm._heroes.append(Hero.new(Vector2i(5, 10), 40))
			"Gegner": wm._enemies[0]["hero"].position = Vector2i(5, 10)
		wm._recompute_costs()
		_check(wm._costs.has(Vector2i(5, 10)) and not wm._costs.has(beyond),
			"%s im Pass: hin ja, hindurch nein" % what)
		wm._objects = keep[0]
		wm._monsters = keep[1]
		wm._heroes = keep[2]
		wm._cities[0]["pos"] = city0
		wm._enemies[0]["hero"].position = foe0
	# Der Spieler sperrt den Pass: der schwaechere Gegner kommt nicht vorbei.
	h.position = Vector2i(5, 10)
	var eh = wm._enemies[0]["hero"]
	eh.position = Vector2i(5, 14)
	eh.army = {"men_spearman": 2}
	eh.mp = eh.max_mp
	wm._objects.append({"pos": Vector2i(5, 5), "kind": wm.OBJECT_TREASURE, "gold": 900, "resource": "gold", "guard": 0})
	wm._enemy_march(0)
	_check(eh.position.y > 10 and not wm._enemy_attacks, "ein schwacher Gegner kommt am Pass nicht vorbei (%s)" % eh.position)
	eh.position = Vector2i(5, 14)
	eh.army = {"men_angel": 30}
	eh.mp = eh.max_mp
	wm._enemy_march(0)
	_check(wm._enemy_attacks, "ein starker muss kaempfen")
	# Ein Gegner im Nebel verraet sich nicht durch einen Umweg - man laeuft auf
	# ihn zu und haelt davor.
	wm._objects.clear()
	h.position = Vector2i(5, 7)
	h.mp = 40
	eh.position = Vector2i(5, 10)
	(wm._fog_player as Array).fill(1)
	wm._recompute_costs()
	_check(wm._costs.has(beyond), "im Nebel ist er noch nicht zu ahnen")
	wm._walk_to(beyond, false, wm._arrive.bind(beyond, int(wm._costs[beyond]), -1))
	_check(h.position == Vector2i(5, 9) and h.mp == 32, "vor ihm ist Schluss (%s, Rest %d)" % [h.position, h.mp])
	wm.queue_free()
	await process_frame
	_done.append("_test_blocking")


# Kein Gebaeude schneidet etwas ab, und Laden ergibt dieselbe Karte.
func _test_ways() -> void:
	var wm = _world(1)
	await process_frame
	var bad: Array = []
	var differs: Array = []
	for sd in range(1, 26):
		wm._start(sd, sd % 4)
		var fixed: Dictionary = wm._fixed_cells()
		var seen: Dictionary = wm._dijkstra(wm._hub(fixed), false, 0, {}, fixed)
		for p in wm._cut_off(seen):
			if wm._monster_at(p) < 0:
				bad.append("%d:%s" % [sd, p])
		var spots: Dictionary = {}
		for o in wm._objects:
			if spots.has(o["pos"]):
				bad.append("%d: zwei auf %s" % [sd, o["pos"]])
			spots[o["pos"]] = true
		var tiles: Array = (wm._map["tiles"] as Array).duplicate()
		var state: String = JSON.stringify(wm._capture_state())
		wm._restore_state(JSON.parse_string(state))
		if tiles != wm._map["tiles"] or JSON.stringify(wm._capture_state()) != state:
			differs.append(sd)
	_check(bad.is_empty(), "25 Karten: jede Stadt und jedes Gebaeude ist zu erreichen (%s)" % str(bad))
	_check(differs.is_empty(), "und nach dem Laden ist die Karte dieselbe (%s)" % str(differs))
	wm._start(310, 2)
	_check(wm._city_cut_off(), "Karte 310 hat eine eingeschlossene Stadt und wird erkannt")
	wm.queue_free()
	await process_frame
	_done.append("_test_ways")


# Schluessel gelten je Partei, fuer alle ihre Helden (It. 115).
func _test_keys() -> void:
	var wm = await _field(20)
	for x in range(wm.MAP_WIDTH):
		if x != 5:
			wm._map["tiles"][10 * wm.MAP_WIDTH + x] = 3
	wm._objects.append({"pos": Vector2i(5, 10), "kind": wm.OBJECT_BORDER_GATE, "resource": "rot"})
	wm._objects.append({"pos": Vector2i(4, 2), "kind": wm.OBJECT_KEYMASTER, "resource": "rot", "guard": 0})
	wm._objects.append({"pos": Vector2i(5, 12), "kind": wm.OBJECT_TREASURE, "gold": 900, "resource": "gold", "guard": 0})
	var e: Dictionary = wm._enemies[0]
	var eh = e["hero"]
	wm._hero.position = Vector2i(17, 9)
	wm._hero.army = {"men_spearman": 1}
	var second := Hero.new(Vector2i(14, 9), 40)
	wm._heroes.append(second)
	# Der Gegner holt ihn sich - der Spieler hat davon nichts.
	var a: Callable = wm._enemy_march(0)
	if a.is_valid():
		a.call()
	_check((e.get("keys", []) as Array) == ["rot"] and eh.position == Vector2i(4, 2),
		"der Gegner holt sich den Schluessel (%s)" % str(e.get("keys", [])))
	_check(wm._keys.is_empty(), "der Spieler hat ihn damit noch nicht")
	wm._recompute_costs()
	_check(not wm._costs.has(Vector2i(5, 12)), "fuer ihn bleibt das Tor zu")
	for k in 3:
		a = wm._enemy_march(0)
		if a.is_valid():
			a.call()
	_check(eh.position.y > 10, "und geht durch das Tor (%s)" % eh.position)
	# Einmal geholt, offen fuer JEDEN eigenen Helden.
	wm._visit_bonus_object(wm._objects[1])
	for h in [wm._heroes[0], second]:
		wm._active_hero = wm._heroes.find(h)
		wm._recompute_costs()
		_check(wm._costs.has(Vector2i(5, 11)), "das Tor ist fuer Held %d offen" % (wm._active_hero + 1))
	var state: Dictionary = JSON.parse_string(JSON.stringify(wm._capture_state()))
	_check(state["enemies"][0]["keys"] == ["rot"], "der Schluessel steht im Spielstand")
	wm.queue_free()
	await process_frame
	_done.append("_test_keys")


# Schwierigkeit (It. 116): anderes Verhalten, aber kein geschenktes Gold.
func _test_levels() -> void:
	var power: Array = []
	for lv in range(3):
		var wm = await _field(20)
		wm._difficulty = lv
		var e: Dictionary = wm._enemies[0]
		var eh = e["hero"]
		# Wie in der zweiten Partie mit Protokoll: sechs Arten, darunter
		# schwache, volle Kasse, die Stadt voller besserer Truppen.
		eh.army = {"elf_dwarf": 7, "men_archer": 22, "men_griffin": 16,
			"men_crusader": 10, "ork_goblin": 5, "ork_wolfrider": 4}
		eh.gold = 30000
		var city: Dictionary = {"pos": eh.position, "faction": 2, "owner": int(e["owner_id"]),
			"buildings": ["kaserne", "schmiede", "reiterei", "markt", "spaeher", "gilde", "mauer",
				"zitadelle", "kapelle"],
			"pools": {"nec_wight": 23, "nec_vampire": 12}, "garrison_army": {}}
		wm._cities = wm._cities.filter(func(c): return int(c["owner"]) != int(e["owner_id"]))
		wm._cities.append(city)
		# Rohstoffe zuerst verkaufen, damit nur noch Gold zaehlt.
		wm._ai_trade(int(e["owner_id"]), eh.wallet, wm.AI_KEEP_RAW)
		var purse: int = int(eh.gold)
		var all := func() -> int:
			# Preise, nicht Kampfkraft: die rechnet Regeneration hinzu.
			var sum: int = 0
			for a in [eh.army, city["garrison_army"]]:
				for uid in a.keys():
					sum += UnitType.cost_of(String(uid)) * int(a[uid])
			return sum
		var had: int = all.call()
		wm._ai_spend(0)
		power.append(wm._threat_gold(eh.army))
		_check(eh.army.size() <= Hero.MAX_ARMY_SLOTS, "Stufe %d: hoechstens sechs Arten" % lv)
		_check(all.call() - had == purse - int(eh.gold),
			"Stufe %d: jede Truppe ist bezahlt (Zuwachs %d, ausgegeben %d)" % [
				lv, all.call() - had, purse - int(eh.gold)])
		var state: Dictionary = JSON.parse_string(JSON.stringify(wm._capture_state()))
		wm._difficulty = 0
		wm._restore_state(state)
		_check(wm._difficulty == lv, "Stufe %d steht im Spielstand" % lv)
		state.erase("difficulty")
		wm._restore_state(state)
		_check(wm._difficulty == 0, "ein alter Spielstand bleibt auf Leicht")
		wm.queue_free()
		await process_frame
	# Auf Schwer ist in Woche 2 noch Ruhe zwischen den Gegnern.
	_check(int(AiPlan.level(2)["truce"]) > int(AiPlan.level(1)["truce"])
		and int(AiPlan.level(0)["truce"]) == int(AiPlan.level(1)["truce"]),
		"nur auf Schwer schonen sie einander laenger")
	_check(power[1] > power[0] * 3 / 2, "Normal macht aus Gold ein Heer (%s)" % str(power))
	_done.append("_test_levels")
