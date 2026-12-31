extends SceneTree

# Rueckmeldung nach dem ersten Sieg gegen die klugen Gegner (It. 99): Burg
# antippen heisst hinlaufen, Minen liegen vor der Haustuer und tragen Namen,
# jedes Volk nennt seine Gebaeude anders, die Gegner bekriegen einander und
# nutzen den Markt.

const BldNames := preload("res://scripts/core/BuildingNames.gd")

var _fails: int = 0
var _done: Array = []
const EXPECTED := ["_test_tap_own_city", "_test_home_mines", "_test_mine_tags",
	"_test_names", "_test_rivals", "_test_ai_market", "_test_victory_hero"]


func _init() -> void:
	await process_frame
	await _test_tap_own_city()
	await _test_home_mines()
	await _test_mine_tags()
	await _test_names()
	await _test_rivals()
	await _test_ai_market()
	await _test_victory_hero()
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


func _test_tap_own_city() -> void:
	var wm = _world(3)
	await process_frame
	var home: Vector2i = wm._hero.position
	# Ein Feld, von dem der Heimweg laenger als ein Tag dauert.
	var away: Vector2i = home
	for k in wm._costs.keys():
		if int(wm._costs[k]) > 24 and wm._city_at(k) < 0 and wm._object_at(k) < 0 \
				and wm._monster_at(k) < 0 and int(wm._costs[k]) <= 40:
			away = k
	wm._hero.position = away
	wm._hero.mp = 12
	wm._recompute_fog_player()
	wm._recompute_costs()
	_check(int(wm._costs[home]) > wm._hero.mp, "die Burg ist heute nicht zu erreichen")
	wm._handle_tap(wm._pixel_of_tile(home))
	_check(not wm._city_screen.visible, "ein Tipp darauf oeffnet sie NICHT mehr")
	_check(wm._plan_target() == home, "sondern plant den Weg")
	_check(wm._info_city_btn.visible, "die Auskunft bietet STADT OEFFNEN an")
	wm._handle_tap(wm._pixel_of_tile(home))
	_check(wm._hero.position != away and not wm._city_screen.visible,
		"der zweite Tipp laeuft los (%s -> %s)" % [away, wm._hero.position])
	wm._show_info(home)
	wm._info_city_btn.pressed.emit()
	_check(wm._city_screen.visible, "der Knopf oeffnet sie aus der Ferne")
	wm._hide_city()
	wm._hero.position = home
	wm._recompute_costs()
	wm._handle_tap(wm._pixel_of_tile(home))
	_check(wm._city_screen.visible, "wer darin steht, oeffnet sie mit einem Tipp")
	wm._hide_city()
	# Eine fremde Stadt hat keinen Knopf.
	for c in wm._cities:
		if int(c["owner"]) != wm.OWNER_HERO:
			wm._show_info(Vector2i(c["pos"]))
			_check(not wm._info_city_btn.visible, "fremde Staedte haben keinen Knopf")
			break
	wm.queue_free()
	await process_frame
	_done.append("_test_tap_own_city")


func _test_home_mines() -> void:
	var wm = _world(1)
	await process_frame
	var far: Array = []
	var missing: Array = []
	for sd in [1, 2, 3, 7, 42, 99, 777, 1337]:
		wm._start(sd, 1)
		var spots: Dictionary = {}
		for o in wm._objects:
			if spots.has(Vector2i(o["pos"])):
				missing.append("Seed %d: zwei Dinge auf %s" % [sd, o["pos"]])
			spots[Vector2i(o["pos"])] = true
		for c in wm._cities:
			if int(c["owner"]) == wm.OWNER_NEUTRAL:
				continue
			var steps: Dictionary = wm._steps_from(Vector2i(c["pos"]), wm._map["tiles"],
				wm._gate_map())
			for res in ["wood", "ore"]:
				var best: int = 999
				for o in wm._objects:
					if int(o["kind"]) == wm.OBJECT_MINE and String(o["resource"]) == res:
						best = mini(best, int(steps.get(Vector2i(o["pos"]), 999)))
				if best > 14:
					missing.append("Seed %d Besitzer %d %s" % [sd, c["owner"], res])
				elif best > 9:
					far.append("Seed %d Besitzer %d %s: %d" % [sd, c["owner"], res, best])
	_check(missing.is_empty(), "jede Startburg hat Saegewerk und Erzgrube %s" % str(missing))
	_check(far.size() <= 4, "fast immer hoechstens einen Tagesmarsch weit %s" % str(far))
	wm.queue_free()
	await process_frame
	_done.append("_test_home_mines")


func _test_mine_tags() -> void:
	var wm = _world(3)
	await process_frame
	wm._fog_player.fill(wm.FOG_VISIBLE)
	var tags: Dictionary = wm._mine_tags()
	var mines: Array = wm._objects.filter(func(o): return int(o["kind"]) == wm.OBJECT_MINE)
	_check(tags.size() == mines.size() and mines.size() >= 12,
		"jede Mine hat ein Schild (%d)" % mines.size())
	var m: Dictionary = mines[0]
	var free: Color = tags[Vector2i(m["pos"])]["color"]
	m["owner"] = wm.OWNER_HERO
	var own: Color = wm._mine_tags()[Vector2i(m["pos"])]["color"]
	m["owner"] = wm.OWNER_AI_MIN
	var foe: Color = wm._mine_tags()[Vector2i(m["pos"])]["color"]
	_check(own != free and foe != free and own != foe, "die Farbe zeigt den Besitzer")
	wm._fog_player.fill(wm.FOG_HIDDEN)
	_check(wm._mine_tags().is_empty(), "im Unerforschten verraet kein Schild etwas")
	wm.queue_free()
	await process_frame
	_done.append("_test_mine_tags")


func _test_names() -> void:
	var wm = _world(3)
	await process_frame
	for b in wm.BUILDINGS:
		var row: Dictionary = {}
		for f in range(4):
			row[BldNames.of(String(b["id"]), f)] = true
		_check(row.size() == 4, "%s heisst in jedem Volk anders %s" % [b["id"], str(row.keys())])
	for f in range(4):
		var seen: Dictionary = {}
		for b in wm.BUILDINGS:
			seen[BldNames.of(String(b["id"]), f)] = true
		_check(seen.size() == wm.BUILDINGS.size(), "kein Name doppelt in Volk %d" % f)
	wm._cities[0]["faction"] = 2
	var ctx: Dictionary = wm._city_ctx(0)
	var names: Array = (ctx["buildings"] as Array).map(func(d): return d["name"])
	_check(names.has("Friedhof") and not names.has("Kaserne"), "die Stadt bekommt sie gereicht")
	_check(String(wm.BUILDINGS[0]["name"]) == "Kaserne", "die Vorlage bleibt unberuehrt")
	wm._cities[0]["buildings"] = []
	wm._show_city(0)
	for def in wm._city_ctx(0)["buildings"]:
		if String(def["id"]) == "zitadelle":
			_check(wm._city_screen._missing_requires(def) == ["Lich-Turm", "Knochenwall"],
				"auch BRAUCHT nennt die Namen des Volkes %s"
				% str(wm._city_screen._missing_requires(def)))
	wm.queue_free()
	await process_frame
	_done.append("_test_names")


func _test_rivals() -> void:
	var wm = _world(3)
	await process_frame
	var a: Dictionary = wm._enemies[0]
	var b: Dictionary = wm._enemies[1]
	var ah = a["hero"]
	wm._monsters.clear()
	wm._objects.clear()
	(wm._map["tiles"] as Array).fill(0)
	(a["fog"] as Array).fill(2)
	ah.army = {"men_crusader": 60}
	b["hero"] = null
	# Zwei Staedte fuer B: eine nah bei A, eine weit weg.
	var home: Vector2i = ah.position
	var side: int = 1 if home.x < 9 else -1
	var near: Dictionary = {}
	var keep: Array = []
	for c in wm._cities:
		var o: int = int(c["owner"])
		if o == int(b["owner_id"]) or o == int(a["owner_id"]) or o == wm.OWNER_HERO:
			keep.append(c)
		elif near.is_empty():
			near = c
			keep.append(c)
	wm._cities = keep
	near["pos"] = home + Vector2i(4 * side, 0)
	near["owner"] = int(b["owner_id"])
	near["garrison_army"] = {}
	wm._turn_number = 3
	_check(not _takes(wm, ah, near, home, a), "in der ersten Woche lassen sie einander in Ruhe")
	wm._turn_number = wm.AI_RIVAL_TRUCE_DAYS
	_check(_takes(wm, ah, near, home, a), "danach nimmt der eine dem anderen eine Stadt ab")
	_check(wm._turn_rumor != "", "und der Spieler hoert davon")
	near["owner"] = int(b["owner_id"])
	for c in wm._cities:
		if c != near and int(c["owner"]) == int(b["owner_id"]):
			c["owner"] = wm.OWNER_NEUTRAL
			c["garrison_army"] = {"men_angel": 500}
	_check(not _takes(wm, ah, near, home, a), "die LETZTE Stadt bleibt bis Tag 21 verschont")
	wm._turn_number = wm.AI_RIVAL_SPARE_DAYS
	_check(_takes(wm, ah, near, home, a), "ab dann nicht mehr")
	wm.queue_free()
	await process_frame
	_done.append("_test_rivals")


func _takes(wm, ah, city: Dictionary, home: Vector2i, a: Dictionary) -> bool:
	ah.position = home
	ah.mp = 40
	var arrive: Callable = wm._enemy_march(0)
	if arrive.is_valid():
		arrive.call()
	return int(city["owner"]) == int(a["owner_id"])


func _test_ai_market() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = wm._enemies[0]
	var oid: int = int(e["owner_id"])
	var purse = e["hero"].wallet
	purse.add("wood", 50)
	var wood: int = purse.get_amount("wood")
	var gold: int = purse.get_amount("gold")
	wm._ai_trade(oid, purse, wm.AI_KEEP_RAW)
	_check(purse.get_amount("wood") == wood, "ohne Markt kein Handel")
	for c in wm._cities:
		if int(c["owner"]) == oid:
			c["buildings"].append("markt")
	wm._ai_trade(oid, purse, wm.AI_KEEP_RAW)
	_check(purse.get_amount("wood") == 12, "mit Markt verkauft sie, was sie nicht braucht")
	_check(purse.get_amount("gold") >= gold + (wood - 12) * int(wm.MARKET_SELL["wood"]),
		"zum Kurs des Spielers")
	# Held gefallen, Kasse knapp, Lager voll: sie kauft sich einen neuen.
	wm._ai_hero_falls(0)
	var tr = wm._ai_treasury(e)
	tr.pay({"gold": tr.get_amount("gold")})
	tr.add("gold", 1000)
	tr.add("ore", 60)
	_check(wm._ai_hire_hero(e) != null, "Rohstoffe werden zu einem neuen Helden")
	wm.queue_free()
	await process_frame
	_done.append("_test_ai_market")


func _test_victory_hero() -> void:
	var wm = _world(3)
	await process_frame
	var strong = wm._hero
	strong.level = 9
	var second = strong.get_script().new(strong.position + Vector2i(1, 0), 40)
	wm._heroes.append(second)
	wm._active_hero = 1
	wm._show_victory_panel()
	var txt: String = (wm._victory_panel.get_node("VB/Stats") as Label).text
	_check(txt.contains("Stufe 9") and txt.contains("Woche"),
		"die Siegtafel zeigt den besten Helden und den Tag (%s)" % txt.split("\n")[0])
	wm.queue_free()
	await process_frame
	_done.append("_test_victory_hero")
