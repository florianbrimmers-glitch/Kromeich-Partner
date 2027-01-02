extends SceneTree

# Gegner auf der Weltkarte (It. 94):
#
#   godot --headless --path game/ --script tools/test_ai_moves.gd
#
# Ein Spieler meldete "bis Tag 14 gar nicht angegriffen". Drei Fehler steckten
# dahinter, jeder hat hier seine Pruefung: festgefahren vor Passwaechtern,
# sitzen geblieben in eroberten Staedten, tot nach dem ersten verlorenen
# Kampf.

var _fails: int = 0
var _done: Array = []


func _init() -> void:
	await _test_guard_is_wall()
	await _test_captured_city()
	await _test_hero_returns()
	await _test_stronger_heroes()
	await _test_any_hero_attacked()
	await _test_empty_army()
	await _test_city_messages()
	await _test_save()
	await _test_nobody_stuck()
	_test_marks()
	print("KI-Zug-Tests: %s" % ("ALLE CHECKS GRUEN" if _fails == 0
		else "%d CHECK(S) ROT" % _fails))
	quit(0 if _fails == 0 else 1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


func _test_marks() -> void:
	_done.append("_test_marks")
	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(), "alle Tests liefen durch (abgebrochen: %s)" % str(missing))


# Leere Wiese, ein Gegner, der Spieler unten rechts, alles aufgedeckt.
func _field(turn: int = 20) -> Node:
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	wm.walk_step_sec = 0.0
	root.add_child(wm)
	await process_frame
	wm._start(5, 1)
	for i in range((wm._map["tiles"] as Array).size()):
		wm._map["tiles"][i] = 0
	wm._objects.clear()
	wm._monsters.clear()
	wm._enemies.resize(1)
	wm._turn_number = turn
	for c in wm._cities:
		c["owner"] = wm.OWNER_NEUTRAL
		c["garrison_army"] = {"men_spearman": 9999}
	var last: Vector2i = Vector2i(wm.MAP_WIDTH - 1, wm.MAP_HEIGHT - 1)
	_city(wm, 0, last, wm.OWNER_HERO, {"men_spearman": 9999})
	wm._hero.position = last
	var e: Dictionary = wm._enemies[0]
	e["hero"].army = {"ork_goblin": 10}
	e["hero"].wallet = Wallet.new()
	e["fog"].fill(wm.FOG_EXPLORED)
	e["player_last_seen_pos"] = Vector2i(-1, -1)
	return wm


func _city(wm, i: int, p: Vector2i, owner: int, gar: Dictionary) -> Dictionary:
	var c: Dictionary = wm._cities[i]
	c["pos"] = p
	c["owner"] = owner
	c["garrison_army"] = gar
	c["buildings"] = []
	c["pools"] = {}
	return c


func _overlay(wm) -> Node:
	for ch in wm.get_children():
		if ch.has_signal("battle_finished") and not ch.is_queued_for_deletion():
			return ch
	return null


func _test_guard_is_wall() -> void:
	# Ein Gebirge mit einem Durchlass, darin ein zu starker Waechter. Dahinter
	# das nahe Ziel, davor ein fernes.
	var wm = await _field()
	var eh = wm._enemies[0]["hero"]
	eh.position = Vector2i(3, 3)
	for x in range(wm.MAP_WIDTH):
		if x != 3:
			wm._map["tiles"][5 * wm.MAP_WIDTH + x] = MapGen.TILE_MOUNTAIN
	wm._monsters.append({"pos": Vector2i(3, 5), "strength": 500, "unit": "nec_skeleton",
		"pass_guard": true})
	wm._objects.append({"pos": Vector2i(3, 7), "kind": wm.OBJECT_TREASURE, "gold": 500})
	wm._objects.append({"pos": Vector2i(12, 1), "kind": wm.OBJECT_TREASURE, "gold": 700})
	for d in range(3):
		var a: Callable = wm._enemy_march(0)
		if a.is_valid():
			a.call()
	_check(wm._objects.size() == 1 and wm._objects[0]["pos"] == Vector2i(3, 7),
		"vor dem Passwaechter umgekehrt und die ferne Truhe geholt (steht %s)" % eh.position)
	_check(int(eh.gold) == 700, "und nur diese (%d Gold)" % int(eh.gold))
	# Stark genug: dann kaempft er sich durch.
	eh.army = {"ork_goblin": 5000}
	for d in range(4):
		var a: Callable = wm._enemy_march(0)
		if a.is_valid():
			a.call()
	_check(wm._monsters.is_empty() and wm._objects.is_empty(),
		"mit grosser Armee geht er durch den Pass")
	wm.queue_free()
	_done.append("_test_guard_is_wall")


func _test_captured_city() -> void:
	var wm = await _field()
	var e: Dictionary = wm._enemies[0]
	var eh = e["hero"]
	var oid: int = int(e["owner_id"])
	# Fremde Fraktion, volle Kasse, Nachwuchs da: kaufen.
	var c: Dictionary = _city(wm, 1, Vector2i(2, 2), oid, {})
	c["faction"] = (int(e["primary_faction"]) + 1) % 4
	c["buildings"] = ["kaserne"]
	var t1: String = UnitType.starter_id_for_faction(int(c["faction"]))
	c["pools"] = {t1: 8}
	eh.position = Vector2i(2, 2)
	eh.gold = 5000
	eh.army = {}
	wm._enemy_economy_for(0)
	_check(int(eh.army.get(t1, 0)) == 8,
		"in einer eroberten Stadt wird deren Truppe gekauft (%s)" % str(eh.army))
	# Hier nichts mehr zu holen, in der anderen Stadt schon: hingehen.
	c["pools"] = {}
	var home: Dictionary = _city(wm, 2, Vector2i(9, 2), oid, {})
	home["faction"] = int(e["primary_faction"])
	home["buildings"] = ["kaserne"]
	home["pools"] = {UnitType.starter_id_for_faction(int(home["faction"])): 60}
	eh.gold = 9000
	for d in range(3):
		wm._enemy_march(0)
	_check(eh.position == Vector2i(9, 2),
		"und er geht dorthin, wo es Nachschub gibt (steht %s)" % eh.position)
	wm.queue_free()
	_done.append("_test_captured_city")


func _test_hero_returns() -> void:
	var wm = await _field()
	var e: Dictionary = wm._enemies[0]
	_city(wm, 1, Vector2i(2, 2), int(e["owner_id"]), {})
	e["hero"].gold = 900
	wm._ai_hero_falls(0)
	_check(e["hero"] == null and wm._ai_treasury(e).get_amount("gold") == 900,
		"das Gold des gefallenen Helden bleibt der KI")
	var days: int = 0
	while e["hero"] == null and days < 20:
		wm._enemy_economy_for(0)
		days += 1
	_check(e["hero"] != null and days == int(ceil((2500.0 - 900.0) / wm.CITY_INCOME)),
		"ein neuer Held kommt, sobald er bezahlt ist (Tag %d)" % days)
	_check(e["hero"] != null and e["hero"].position == Vector2i(2, 2)
		and e["hero"].total_count() >= wm.HERO_HIRE_UNITS, "in der eigenen Stadt, mit Truppe")
	wm._ai_hero_falls(0)
	wm._cities[1]["owner"] = wm.OWNER_HERO
	wm._ai_treasury(e).add("gold", 99999)
	wm._enemy_economy_for(0)
	_check(e["hero"] == null, "ohne Stadt kommt keiner mehr - das Spiel bleibt gewinnbar")
	wm.queue_free()
	_done.append("_test_hero_returns")


func _test_stronger_heroes() -> void:
	var wm = await _field()
	var e: Dictionary = wm._enemies[0]
	var eh = e["hero"]
	eh.position = Vector2i(2, 2)
	wm._hero.position = Vector2i(4, 2)
	# Zehn Goblins (400 G) gegen vier Oger (1600 G): weniger Koepfe, aber
	# weit staerker.
	wm._hero.army = {"ork_ogre": 4}
	wm._objects.append({"pos": Vector2i(7, 2), "kind": wm.OBJECT_TREASURE, "gold": 100})
	_check(wm._ai_walls(0).has(Vector2i(4, 2)), "ein staerkerer Spielerheld wird gemieden")
	var a: Callable = wm._enemy_march(0)
	# Seit It. 114 laeuft er ihm auch nicht mehr vor die Fuesse: die Truhe
	# liegt dort, wo ihn der Staerkere morgen einholt.
	_check(not wm._enemy_attacks and eh.position != Vector2i(7, 2),
		"und er holt keine Truhe unter dessen Augen (%s)" % eh.position)
	eh.position = Vector2i(2, 2)
	wm._hero.army = {"ork_ogre": 1}
	eh.army = {"ork_goblin": 40}
	wm._objects.clear()
	a = wm._enemy_march(0)
	_check(wm._enemy_attacks and a.is_valid(), "ein schwaecherer wird angegriffen")
	wm._turn_number = 3
	eh.position = Vector2i(2, 2)
	a = wm._enemy_march(0)
	_check(not wm._enemy_attacks, "nicht in der Schonzeit der ersten Woche")
	wm.queue_free()
	_done.append("_test_stronger_heroes")


func _test_any_hero_attacked() -> void:
	var wm = await _field()
	var eh = wm._enemies[0]["hero"]
	eh.position = Vector2i(2, 2)
	eh.army = {"ork_goblin": 40}
	var second := Hero.new(Vector2i(4, 2), 40)
	second.army = {"men_spearman": 2}
	wm._heroes.append(second)
	var a: Callable = wm._enemy_march(0)
	_check(wm._enemy_attacks, "auch ein nicht ausgewaehlter Held wird angegriffen")
	if a.is_valid():
		a.call()
	_check(wm._hero == second and _overlay(wm) != null,
		"und SEINE Armee steht im Kampf, nicht die des ausgewaehlten")
	wm.queue_free()
	_done.append("_test_any_hero_attacked")


func _test_empty_army() -> void:
	# Vorher: Endlosschleife im Kampf-Screen (Stack overflow).
	# Held ohne Truppen in einer Stadt ohne Garnison.
	var wm = await _field()
	var got: Array = []
	wm._open_battle("Belagerer", 5, false, 0, func(r: Dictionary) -> void: got.append(r),
		{"player_army": {}, "enemy_army": {"ork_goblin": 5}})
	_check(got.size() == 1 and got[0]["outcome"] == "defeat" and _overlay(wm) == null,
		"ohne Truppen ist der Kampf sofort verloren (%s)" % str(got))
	_check(got.size() == 1 and got[0]["enemy_remaining"] == {"ork_goblin": 5},
		"und der Angreifer behaelt seine Truppen")
	wm._hero.army = {"men_spearman": 3}
	got.clear()
	wm._open_battle("Stadt", 0, true, 0, func(r: Dictionary) -> void: got.append(r),
		{"enemy_army": {}})
	_check(got.size() == 1 and got[0]["outcome"] == "victory",
		"gegen niemanden sofort gewonnen")
	wm.queue_free()
	_done.append("_test_empty_army")


func _test_city_messages() -> void:
	var wm = await _field()
	var e: Dictionary = wm._enemies[0]
	var eh = e["hero"]
	var c: Dictionary = _city(wm, 1, Vector2i(4, 2), wm.OWNER_HERO, {})
	eh.position = Vector2i(9, 2)
	wm._recompute_fog_player()
	wm._fog_player.fill(wm.FOG_VISIBLE)
	_check("Gegner vor deiner Stadt" in wm._city_warning(), "Warnung vor dem Gegner am Tor")
	c["garrison_army"] = {"ork_ogre": 50}
	_check(wm._city_warning() == "", "keine Warnung bei starker Wache")
	c["garrison_army"] = {}
	eh.position = Vector2i(3, 2)
	wm._on_end_turn()
	_check(int(c["owner"]) == int(e["owner_id"]) and "verloren" in wm._combat_label.text,
		"der Verlust einer leeren Stadt wird gemeldet (%s)" % wm._combat_label.text)
	# Ein Held IN der Stadt verteidigt sie auch ohne Garnison.
	c["owner"] = wm.OWNER_HERO
	eh.army = {"ork_goblin": 90}
	eh.position = Vector2i(3, 2)
	wm._hero.position = Vector2i(4, 2)
	wm._hero.army = {"men_spearman": 5}
	var a: Callable = wm._enemy_march(0)
	if a.is_valid():
		a.call()
	_check(_overlay(wm) != null and int(c["owner"]) == wm.OWNER_HERO,
		"Held in der Stadt ohne Garnison: Kampf statt stiller Einnahme")
	wm.queue_free()
	_done.append("_test_city_messages")


func _test_save() -> void:
	var wm = await _field()
	wm._enemies[0]["hero"].gold = 1234
	wm._ai_hero_falls(0)
	var d: Dictionary = JSON.parse_string(JSON.stringify(wm._capture_state()))
	_check(wm._restore_state(d) and wm._enemies[0]["hero"] == null
		and wm._ai_treasury(wm._enemies[0]).get_amount("gold") == 1234,
		"Schatzkammer uebersteht Speichern und Laden")
	for ed in d["enemies"]:
		ed.erase("treasury")
		ed.erase("player_last_seen_army")
	_check(wm._restore_state(d) and wm._ai_treasury(wm._enemies[0]).get_amount("gold") == 0,
		"alter Spielstand ohne Schatzkammer laedt")
	wm.queue_free()
	_done.append("_test_save")


func _test_nobody_stuck() -> void:
	# Die Beobachtung selbst: vor It. 94 standen auf diesen Karten Gegner
	# wochenlang auf demselben Feld und horteten fuenfstellig Gold.
	for sd in [4711, 99]:
		var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
		wm.walk_step_sec = 0.0
		root.add_child(wm)
		await process_frame
		wm._start(sd, 1)
		var best: int = 0
		for d in range(16):
			wm._on_end_turn()
			var ov: Node = _overlay(wm)
			if ov != null:
				ov.emit_signal("battle_finished", {"outcome": "defeat", "casualties": {}})
			await process_frame
		for e in wm._enemies:
			if e["hero"] != null:
				best = maxi(best, wm._threat_gold(e["hero"].army))
		_check(best >= 3000, "Karte %d: an Tag 16 hat ein Gegner eine echte Armee (%d Gold)"
			% [sd, best])
		wm.queue_free()
		await process_frame
	_done.append("_test_nobody_stuck")
