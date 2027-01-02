extends SceneTree

# Zwei-Finger-Zoom und laufender Held auf der Weltkarte (It. 87).
#
# Aufruf: godot --headless --path game/ --script tools/test_world_touch.gd
#
# MIT ECHTEN BERUEHRUNGEN ueber Input.parse_input_event, nicht ueber direkte
# Aufrufe: der heikle Teil ist gerade die Reihenfolge von nachgeahmter Maus
# und Touch. Ein Test, der `_on_map_touch` selbst ruft, haette den
# Losmarsch nach jedem Zoom nicht gesehen.

const Move := preload("res://scripts/core/Movement.gd")

var _fails: int = 0
var _done: Array = []


func _check(ok: bool, what: String) -> void:
	print(("[OK]   " if ok else "[FAIL] ") + what)
	if not ok:
		_fails += 1


func _init() -> void:
	_test_path_rule()
	await _test_every_field_has_a_path()
	await _test_pan_and_pinch()
	await _test_walk()
	await _test_walk_into_battle()
	await _test_walk_equals_jump()
	await _test_enemy_walks()
	await _test_enemy_attack()
	await _test_enemy_turns_equal()
	await _test_enemy_pays_like_player()
	await _test_day_ends_after_defeat()
	_test_days_rule()
	await _test_plan()
	await _test_plan_far()
	await _test_info()
	await _test_resource_bar()
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			_check(false, "%s ist durchgelaufen" % mn)
	print("Fehler: %d" % _fails)
	quit(1 if _fails > 0 else 0)


func _make(seed_value: int = 4711):
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	wm.plan_first = false
	root.add_child(wm)
	await process_frame
	wm.call("_start", seed_value, 1)
	await process_frame
	await process_frame
	return wm


func _touch(wm, finger: int, at: Vector2, down: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = finger
	ev.position = root.get_final_transform() * (wm._map_area.global_position + at)
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _drag(wm, finger: int, at: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = finger
	ev.position = root.get_final_transform() * (wm._map_area.global_position + at)
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


# Weitestes Feld in Reichweite, auf dem nichts wartet.
func _free_target(wm) -> Vector2i:
	var best := Vector2i(-1, -1)
	var bc: int = 0
	for k in wm._costs.keys():
		var c: int = int(wm._costs[k])
		if c <= wm._hero.mp and c > bc and wm._monster_at(k) < 0 \
				and wm._object_at(k) < 0 and wm._city_at(k) < 0 \
				and wm._ai_index_at(k) < 0:
			best = k
			bc = c
	return best


func _test_path_rule() -> void:
	print("== Weg aus der Kostenkarte ==")
	# 4x2: oben Gras-Wald-Gras-Gras, unten Gras-Gras-Gras-Wasser.
	var tiles: Array = [0, 1, 0, 0, 0, 0, 0, 2]
	var s := Vector2i(0, 0)
	var u: int = Move.UNIT
	var costs: Dictionary = {s: 0, Vector2i(1, 0): 2 * u, Vector2i(0, 1): u,
		Vector2i(1, 1): 2 * u, Vector2i(2, 1): 3 * u, Vector2i(2, 0): 3 * u,
		Vector2i(3, 0): 4 * u}
	var p: Array = Move.path_from_costs(costs, s, Vector2i(3, 0), tiles, 4)
	_check(p.size() > 0 and p[0] == s and p[-1] == Vector2i(3, 0),
		"Weg beginnt am Start und endet am Ziel %s" % str(p))
	var sum: int = 0
	for i in range(1, p.size()):
		_check((p[i] as Vector2i - p[i - 1] as Vector2i).length() == 1.0, "Schritt %d ist ein Nachbarfeld" % i)
		sum += Move.step_cost(int(tiles[p[i].y * 4 + p[i].x]))
	_check(sum == 4 * u, "der gezeigte Weg kostet, was abgezogen wird (%d)" % sum)
	# Mit Monster im Wald laufen die Kosten unten herum.
	costs[Vector2i(2, 0)] = 4 * u
	costs[Vector2i(3, 0)] = 5 * u
	p = Move.path_from_costs(costs, s, Vector2i(3, 0), tiles, 4, 0,
		{Vector2i(1, 0): true})
	_check(not p.has(Vector2i(1, 0)) and p.size() == 6, "um ein Monster herum (%s)" % str(p))
	_check(Move.path_from_costs(costs, s, Vector2i(3, 1), tiles, 4).is_empty(),
		"unerreichbar -> kein Weg")
	_done.append("_test_path_rule")


# Ohne Weg SPRAENGE der Held still, statt zu laufen. Auf echten Karten.
func _test_every_field_has_a_path() -> void:
	print("== Jedes erreichbare Feld hat einen Weg ==")
	for sd in [1, 42, 4711]:
		var wm = await _make(sd)
		var blocked: Dictionary = {}
		for m in wm._monsters:
			blocked[Vector2i(m["pos"])] = true
		var bad: Array = []
		for k in wm._costs.keys():
			var p: Array = Move.path_from_costs(wm._costs, wm._hero.position, k,
				wm._map["tiles"], 18, 0, blocked)
			if p.is_empty():
				bad.append(k)
		_check(bad.is_empty() and wm._costs.size() > 20,
			"Seed %d: %d Felder, ohne Weg %s" % [sd, wm._costs.size(), str(bad)])
		wm.queue_free()
		await process_frame
	_done.append("_test_every_field_has_a_path")


func _test_pan_and_pinch() -> void:
	print("== Ziehen und Zoomen ==")
	for in_3d in [true, false]:
		var tag: String = "3D" if in_3d else "2D"
		var wm = await _make()
		if not in_3d:
			wm.call("_toggle_view3d")
		var area: Vector2 = wm._map_area.size
		var mid: Vector2 = area * 0.5
		wm._center_view_on(Vector2i(9, 13))
		var hero0: Vector2i = wm._hero.position
		var mp0: int = wm._hero.mp

		# DER PUNKT UNTER DEM FINGER BLEIBT UNTER DEM FINGER. In 3D blieb er
		# bis It. 86 senkrecht zurueck.
		var p0: Vector2 = wm._map_point_at(mid)
		_touch(wm, 0, mid, true)
		_drag(wm, 0, mid + Vector2(40, 60))
		_drag(wm, 0, mid + Vector2(60, 90))
		var p1: Vector2 = wm._map_point_at(mid + Vector2(60, 90))
		_check(p0.distance_to(p1) < 0.05, "%s: Karte klebt am Finger (%s -> %s)" % [tag, p0, p1])
		_touch(wm, 0, mid + Vector2(60, 90), false)

		# Auseinander = naeher.
		var a := mid + Vector2(-100, -40)
		var b := mid + Vector2(100, 40)
		var ts0: float = wm._tile_size
		var anchor: Vector2 = wm._map_point_at(mid)
		_touch(wm, 0, a, true)
		_touch(wm, 1, b, true)
		_check(wm._pinch_active, "%s: zwei Finger werden erkannt" % tag)
		_drag(wm, 0, mid + Vector2(-150, -60))
		_drag(wm, 1, mid + Vector2(150, 60))
		_check(absf(wm._tile_size / ts0 - 1.5) < 0.02,
			"%s: anderthalbfacher Abstand = anderthalbfache Groesse (%.2f)" % [tag, wm._tile_size / ts0])
		_check(anchor.distance_to(wm._map_point_at(mid)) < 0.05,
			"%s: der Punkt zwischen den Fingern bleibt stehen" % tag)
		# Loslassen, ZWEITER Finger zuerst - und umgekehrt. Beides kein Tipp.
		_touch(wm, 1, mid + Vector2(150, 60), false)
		_touch(wm, 0, mid + Vector2(-150, -60), false)
		_touch(wm, 0, a, true)
		_touch(wm, 1, b, true)
		_touch(wm, 0, a, false)
		_touch(wm, 1, b, false)
		_check(wm._hero.position == hero0 and wm._hero.mp == mp0 and not wm._walking,
			"%s: nach dem Zoomen marschiert niemand los" % tag)
		_check(wm._touches.is_empty() and not wm._pinch_active and not wm._pan_active,
			"%s: keine Finger uebrig" % tag)

		# Grenzen.
		wm._zoom_to(1.0, Vector2(9, 13), mid)
		_check(absf(area.x / wm._tile_size - 18.0) < 0.01, "%s: weiteste Stufe zeigt die ganze Breite" % tag)
		wm._zoom_to(9999.0, Vector2(9, 13), mid)
		_check(absf(area.x / wm._tile_size - wm.MIN_TILES_ACROSS) < 0.01, "%s: engste Stufe" % tag)

		# Jede Randspalte und -zeile ist ganz zu sehen, auf JEDER Stufe
		# (It. 112: herangezoomt blieb die aeusserste Spalte abgeschnitten).
		var cut: Array = []
		for across in [4.5, 6.0, 9.0, 13.0]:
			wm._zoom_to(area.x / across, Vector2(9, 13), mid)
			for corner in [Vector2i(0, 0), Vector2i(wm.MAP_WIDTH - 1, wm.MAP_HEIGHT - 1)]:
				wm._center_view_on(corner)
				var lo: Vector2 = wm._map_point_at(Vector2.ZERO)
				var hi: Vector2 = wm._map_point_at(area)
				if lo.x > corner.x + 0.01 or lo.y > corner.y + 0.01 \
						or hi.x < corner.x + 0.99 or hi.y < corner.y + 0.99:
					cut.append("%s bei %.1f" % [corner, across])
		_check(cut.is_empty(), "%s: am Rand ist kein Feld abgeschnitten (%s)" % [tag, str(cut)])

		# Verlorenes Loslassen (App-Wechsel): der naechste Finger ist ein
		# normaler Finger, kein halber Zoom.
		_touch(wm, 1, b, true)
		wm.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
		_check(wm._touches.is_empty(), "%s: App-Wechsel vergisst die Finger" % tag)
		_touch(wm, 1, b, false)
		wm.queue_free()
		await process_frame
	_done.append("_test_pan_and_pinch")


func _test_walk() -> void:
	print("== Der Held laeuft ==")
	var wm = await _make()
	_check(wm.walk_step_sec > 0.0, "Laufen ist im Spiel an (%.2f s je Feld)" % wm.walk_step_sec)
	var h = wm._hero
	var from: Vector2i = h.position
	var mp0: int = h.mp
	var target: Vector2i = _free_target(wm)
	var cost: int = int(wm._costs[target])
	wm._center_view_on(target)
	var px: Vector2 = wm._pixel_of_tile(target)
	_touch(wm, 0, px, true)
	_touch(wm, 0, px, false)
	_check(wm._walking, "ein Tipp startet den Lauf %s -> %s" % [from, target])
	_check(h.position == from and h.mp == mp0, "unterwegs ist der Spielstand unveraendert")
	var last := Vector2(from)
	var jump: float = 0.0
	var n: int = 0
	while wm._walking and n < 4000:
		n += 1
		await process_frame
		if wm._walking:
			jump = maxf(jump, last.distance_to(wm._walk_pos))
			last = wm._walk_pos
	_check(n > 10 and jump < 0.6, "er laeuft, er springt nicht (%d Bilder, groesster Schritt %.2f)" % [n, jump])
	_check(h.position == target and h.mp == mp0 - cost, "angekommen, Kosten abgezogen")
	_check(wm._walk_hero == null, "Anzeige und Spielstand sind wieder eins")
	var seen: Vector2 = wm._pixel_of_tile(target)
	_check(Rect2(Vector2.ZERO, wm._map_area.size).has_point(seen), "die Kamera ist mitgekommen")

	# Tipp unterwegs = sofort da. Ende Tag unterwegs = erst ankommen.
	h.mp = h.max_mp
	wm._recompute_costs()
	var t2: Vector2i = _free_target(wm)
	wm._handle_tap(wm._pixel_of_tile(t2))
	await process_frame
	wm._handle_tap(wm._pixel_of_tile(target))
	_check(h.position == t2 and not wm._walking, "zweiter Tipp bringt ihn ans Ziel, nicht woandershin")
	h.mp = h.max_mp
	wm._recompute_costs()
	var t3: Vector2i = _free_target(wm)
	var day: int = wm._turn_number
	wm._handle_tap(wm._pixel_of_tile(t3))
	(wm.get_node(wm.end_turn_button_path) as Button).pressed.emit()
	wm._enemy_skip()
	_check(h.position == t3 and wm._turn_number == day + 1, "Ende Tag unterwegs: Zug zaehlt, Tag endet")
	wm.queue_free()
	await process_frame
	_done.append("_test_walk")


func _test_walk_into_battle() -> void:
	print("== Laufen in den Kampf ==")
	for win in [true, false]:
		var wm = await _make()
		var h = wm._hero
		# Ein Monster zwei Felder neben den Helden stellen.
		var target := Vector2i(-1, -1)
		for k in wm._costs.keys():
			var p: Array = Move.path_from_costs(wm._costs, h.position, k,
				wm._map["tiles"], 18)
			if p.size() == 3 and wm._object_at(k) < 0 and wm._city_at(k) < 0 and wm._monster_at(k) < 0:
				target = k
		wm._monsters.append({"pos": target, "strength": 1})
		wm._recompute_costs()
		wm._handle_tap(wm._pixel_of_tile(target))
		_check(wm._walking and _battle(wm) == null, "erst laufen, dann kaempfen")
		var n: int = 0
		while wm._walking and n < 4000:
			n += 1
			await process_frame
		var o = _battle(wm)
		_check(o != null, "am Ziel beginnt der Kampf")
		_check(Vector2i(wm._walk_pos) != target, "der Held steht VOR dem Monster")
		# Knoepfe sind waehrend des Kampfs tot.
		var day: int = wm._turn_number
		(wm.get_node(wm.end_turn_button_path) as Button).pressed.emit()
		_check(wm._turn_number == day, "Ende Tag beendet den Tag nicht unter dem Kampf")
		if o != null:
			o.emit_signal("battle_finished", {"outcome": "victory" if win else "flee",
				"casualties": {}, "player_remaining": h.army.duplicate()})
		n = 0
		while wm._walking and n < 4000:
			n += 1
			await process_frame
		if win:
			_check(h.position == target and n > 0, "gewonnen: er tritt auf das Feld")
		else:
			_check(h.position != target, "geflohen: er steht nicht auf dem Feld")
		_check(wm._walk_hero == null, "keine haengende Anzeige danach")
		wm.queue_free()
		await process_frame
	_done.append("_test_walk_into_battle")


func _battle(wm):
	for c in wm.get_children():
		if c.has_signal("battle_finished") and not c.is_queued_for_deletion():
			return c
	return null


# Mit und ohne Animation muss DASSELBE herauskommen, samt Nebel - sonst
# prueft der Durchspiel-Test (Laufen aus) ein anderes Spiel als das echte.
func _test_walk_equals_jump() -> void:
	print("== Mit und ohne Animation derselbe Spielstand ==")
	var states: Array = []
	for step in [0.0, 0.01]:
		var wm = await _make(7)
		wm.walk_step_sec = step
		for k in range(3):
			wm._handle_tap(wm._pixel_of_tile(_free_target(wm)))
			var n: int = 0
			while wm._walking and n < 4000:
				n += 1
				await process_frame
			wm._hero.mp = wm._hero.max_mp
			wm._recompute_costs()
		states.append(JSON.stringify([wm._hero.position, wm._fog_player]))
		wm.queue_free()
		await process_frame
	_check(states[0] == states[1], "Position und Nebel sind gleich")
	_done.append("_test_walk_equals_jump")


# Gegner 0 so stellen, dass er ein festes Ziel hat: ein Schatz `far` Felder
# weiter auf seinem Weg. Liefert [Start, Ziel] oder [].
func _stage_enemy(wm, seen: bool) -> Array:
	# Alle anderen Ziele weg, damit nur EIN Gegner und EIN Schatz bleiben.
	for i in range(1, wm._enemies.size()):
		wm._enemies[i]["hero"] = null
	wm._monsters.clear()
	wm._objects.clear()
	wm._cities = wm._cities.filter(func(c): return int(c["owner"]) == wm.OWNER_HERO)
	wm._recompute_costs()
	var h = wm._hero
	var eh = wm._enemies[0]["hero"]
	eh.gold = 0
	var path: Array = []
	for k in wm._costs.keys():
		if wm._city_at(k) >= 0 or absi(k.x - h.position.x) + absi(k.y - h.position.y) < 2:
			continue
		var p: Array = Move.path_from_costs(wm._costs, h.position, k, wm._map["tiles"], 18)
		if p.size() == 7:
			path = p
			break
	if path.is_empty():
		return []
	var from: Vector2i = path[6]
	var to: Vector2i = path[2]
	eh.position = from
	wm._objects.append({"pos": to, "kind": wm.OBJECT_TREASURE, "owner": -1,
		"guard": 0, "gold": 100, "resource": "gold"})
	for i in range(wm._fog_player.size()):
		wm._fog_player[i] = 2 if seen else 0
	wm._center_view_on(to)
	return [from, to]


func _test_enemy_walks() -> void:
	print("== Gegner laufen sichtbar, im Nebel unsichtbar ==")
	for seen in [true, false]:
		var wm = await _make()
		var st: Array = _stage_enemy(wm, seen)
		_check(st.size() == 2, "Aufstellung steht")
		var eh = wm._enemies[0]["hero"]
		var day: int = wm._turn_number
		var btn := wm.get_node(wm.end_turn_button_path) as Button
		btn.pressed.emit()
		if not seen:
			_check(not wm._walking and wm._turn_number == day + 1,
				"im Nebel: kein Lauf, keine Verzoegerung, kein Hinweis")
			wm.queue_free()
			await process_frame
			continue
		_check(wm._walking and wm._walk_is_enemy and wm._walk_hero == eh, "der Gegner laeuft")
		_check(wm._turn_number == day, "der Tag endet erst nach seinem Zug")
		_check(wm._objects.size() == 1, "der Schatz liegt noch, solange er unterwegs ist")
		var last: Vector2 = wm._walk_pos
		var jump: float = 0.0
		var n: int = 0
		while wm._walk_hero == eh and wm._walking and n < 4000:
			n += 1
			await process_frame
			if wm._walk_hero == eh:
				jump = maxf(jump, last.distance_to(wm._walk_pos))
				last = wm._walk_pos
		_check(n > 10 and jump < 0.8, "Schritt fuer Schritt (%d Bilder, groesster %.2f)" % [n, jump])
		_check(wm._objects.is_empty() and wm._turn_number == day + 1,
			"am Ziel eingesammelt, danach endet der Tag (%d Objekte, Tag %d -> %d, Gegner %s, Ziel %s)"
				% [wm._objects.size(), day, wm._turn_number, eh.position, st[1]])
		_check(wm._walk_hero == null and not wm._walk_is_enemy, "keine haengende Anzeige")
		# Doppelter Druck auf Ende Tag = EIN Tag.
		_stage_enemy(wm, true)
		day = wm._turn_number
		btn.pressed.emit()
		_check(wm._walking and wm._walk_is_enemy, "naechste Runde: er laeuft wieder")
		btn.pressed.emit()
		_check(wm._turn_number == day + 1 and not wm._walking,
			"zweiter Druck ueberspringt den Lauf, aber keinen Tag")
		# Und ein Tipp auf die Karte bewegt dabei nicht den eigenen Helden.
		_stage_enemy(wm, true)
		var hp: Vector2i = wm._hero.position
		btn.pressed.emit()
		wm._handle_tap(wm._pixel_of_tile(_free_target(wm)))
		_check(not wm._walking and wm._hero.position == hp, "Tipp ueberspringt nur")
		wm.queue_free()
		await process_frame
	_done.append("_test_enemy_walks")


func _test_enemy_attack() -> void:
	print("== Angriff auf den Spieler: erst laufen, dann kaempfen ==")
	var wm = await _make()
	_stage_enemy(wm, true)
	wm._objects.clear()
	wm._turn_number = 60
	var h = wm._hero
	var eh = wm._enemies[0]["hero"]
	# Held weg von seiner Stadt, damit der Angriff IHM gilt.
	h.position = _side_facing(wm, eh.position)
	wm._recompute_costs()
	eh.army = {"goblin": 5000} if eh.army.is_empty() else {eh.army.keys()[0]: 5000}
	wm._enemies[0]["fog"].fill(2)
	wm._fog_player.fill(2)
	wm._center_view_on(Vector2i(17, 25))
	var btn := wm.get_node(wm.end_turn_button_path) as Button
	btn.pressed.emit()
	var walked: bool = wm._walking and wm._walk_is_enemy
	_check(walked and _battle(wm) == null, "der Angreifer laeuft erst heran")
	_check(Rect2(Vector2.ZERO, wm._map_area.size).has_point(
		wm._pixel_of_point(wm._walk_pos + Vector2(0.5, 0.5))), "die Kamera zeigt den Angriff")
	var n: int = 0
	while wm._walking and n < 4000:
		n += 1
		await process_frame
	var o = _battle(wm)
	_check(o != null, "dann beginnt der Kampf")
	var day: int = wm._turn_number
	if o != null:
		o.emit_signal("battle_finished", {"outcome": "victory", "casualties": {},
			"player_remaining": h.army.duplicate()})
	wm._enemy_skip()
	_check(wm._turn_number == day + 1, "nach dem Kampf geht die Runde zu Ende")
	wm.queue_free()
	await process_frame
	_done.append("_test_enemy_attack")


# Zehn Tage Gegnerphase, mit und ohne Animation: derselbe Spielstand.
func _test_enemy_turns_equal() -> void:
	print("== Gegnerphase mit und ohne Animation gleich ==")
	var states: Array = []
	var longest: int = 0
	var walks: int = 0
	for step in [0.0, 0.14]:
		var wm = await _make(7)
		wm.walk_step_sec = step
		for d in range(10):
			# Alles sichtbar, damit jeder Marsch wirklich abgespielt wird.
			wm._fog_player.fill(2)
			wm._zoom_to(1.0, Vector2(9, 13), wm._map_area.size * 0.5)
			wm._on_end_turn()
			longest = maxi(longest, wm._enemy_trail.size() - 1)
			while wm._walking or _battle(wm) != null:
				if wm._walking:
					walks += 1
					await process_frame
					wm._walk_finish()
				else:
					_battle(wm).emit_signal("battle_finished", {"outcome": "flee"})
					await process_frame
		var snap: Array = [wm._turn_number, wm._purse.get_amount("gold"), wm._objects.size()]
		for e in wm._enemies:
			var eh = e["hero"]
			snap.append([] if eh == null else [eh.position, eh.gold, eh.army])
		for c in wm._cities:
			snap.append(c["owner"])
		states.append(JSON.stringify(snap))
		wm.queue_free()
		await process_frame
	print("        laengster Marsch: %d Felder" % longest)
	_check(walks > 3, "Maersche wurden abgespielt (%d)" % walks)
	_check(states[0] == states[1], "gleicher Spielstand nach zehn Tagen")
	_done.append("_test_enemy_turns_equal")


# Gegner zahlen dieselben Wegkosten wie der Spieler (It. 89). Vorher 1 statt
# 4 je Feld: bis zu 35 Felder am Tag.
func _test_enemy_pays_like_player() -> void:
	print("== Gegner zahlen dieselben Wegkosten ==")
	var longest: int = 0
	var bad: Array = []
	for sd in [1, 7, 42]:
		var wm = await _make(sd)
		wm.walk_step_sec = 0.0
		for d in range(10):
			for i in range(wm._enemies.size()):
				wm._enemy_economy_for(i)
				var eh = wm._enemies[i]["hero"]
				var a: Callable = wm._enemy_march(i)
				if eh == null:
					continue
				var cost: int = 0
				for k in range(1, wm._enemy_trail.size()):
					var c: Vector2i = wm._enemy_trail[k]
					cost += Move.step_cost(int(wm._map["tiles"][c.y * 18 + c.x]))
				longest = maxi(longest, wm._enemy_trail.size() - 1)
				if cost > eh.max_mp:
					bad.append([sd, d, i, cost, eh.max_mp])
				if a.is_valid() and not wm._enemy_attacks:
					a.call()
			wm._turn_number += 1
		wm.queue_free()
		await process_frame
	_check(bad.is_empty(), "kein Marsch ueber die Tagespunkte (%s)" % str(bad))
	_check(longest >= 5, "sie kommen trotzdem voran (laengster Marsch %d)" % longest)
	_done.append("_test_enemy_pays_like_player")


# Freies Feld neben der Stadt, auf der Seite des Gegners. Steht der Held
# dahinter, nimmt der Gegner auf dem Weg zuerst die leere Stadt (It. 96).
func _side_facing(wm, foe: Vector2i) -> Vector2i:
	var from_foe: Dictionary = wm._dijkstra(foe, false)
	var best: Vector2i = wm._hero.position
	for k in wm._costs.keys():
		if wm._city_at(k) < 0 and int(wm._costs[k]) <= Move.UNIT * 2 \
				and (best == wm._hero.position or int(from_foe[k]) < int(from_foe[best])):
			best = k
	return best


# Faellt der Held bei einem Angriff und das Spiel geht weiter, muss der Tag
# trotzdem enden (It. 89).
func _test_day_ends_after_defeat() -> void:
	print("== Niederlage gegen einen Angreifer beendet den Tag ==")
	var wm = await _make()
	_stage_enemy(wm, true)
	wm._objects.clear()
	wm._turn_number = 60
	wm._hero.position = _side_facing(wm, wm._enemies[0]["hero"].position)
	var eh = wm._enemies[0]["hero"]
	eh.army = {eh.army.keys()[0]: 5000}
	# Die Stadt haelt, sonst nimmt er zuerst sie (It. 98).
	for c in wm._cities:
		if int(c["owner"]) == int(wm.OWNER_HERO):
			c["garrison_army"] = {"men_angel": 5000}
	wm._enemies[0]["fog"].fill(2)
	wm.walk_step_sec = 0.0
	wm._on_end_turn()
	var o = _battle(wm)
	_check(o != null, "der Angriff loest einen Kampf aus")
	if o != null:
		o.emit_signal("battle_finished", {"outcome": "defeat", "casualties": {}})
	_check(not wm._game_lost, "mit eigener Stadt geht es weiter")
	await process_frame
	_check(wm._turn_number == 61, "und der Tag ist zu Ende (Tag %d)" % wm._turn_number)
	wm.queue_free()
	await process_frame
	_done.append("_test_day_ends_after_defeat")


func _test_days_rule() -> void:
	print("== Tage entlang des Weges ==")
	var u: int = Move.UNIT
	# Gras, Gras, Wald, Gras, Gras
	var tiles: Array = [0, 0, 1, 0, 0]
	var path: Array = []
	for x in range(5):
		path.append(Vector2i(x, 0))
	_check(Move.days_along(path, tiles, 5, 0, 5 * u, 5 * u) == [0, 0, 0, 0, 0], "alles heute")
	_check(Move.days_along(path, tiles, 5, 0, 2 * u, 3 * u) == [0, 0, 1, 1, 2],
		"Wald passt nicht mehr: Rest verfaellt, morgen weiter")
	_check(Move.days_along(path, tiles, 5, 0, 0, 3 * u)[1] == 1, "ohne Punkte beginnt es morgen")
	_done.append("_test_days_rule")


func _test_plan() -> void:
	print("== Lauflinie: erst zeigen, dann laufen ==")
	for in_3d in [true, false]:
		var wm = await _make()
		_check((load("res://scripts/ui/WorldMapScreen.gd").new()).plan_first, "im Spiel ist die Linie an")
		wm.plan_first = true
		if not in_3d:
			wm._toggle_view3d()
		var h = wm._hero
		var from: Vector2i = h.position
		var mp0: int = h.mp
		var a: Vector2i = _free_target(wm)
		wm._center_view_on(a)
		var px: Vector2 = wm._pixel_of_tile(a)
		_touch(wm, 0, px, true)
		_touch(wm, 0, px, false)
		_check(h.position == from and h.mp == mp0 and not wm._walking, "erster Tipp kostet nichts")
		_check(wm._plan_path.size() > 1 and wm._plan_path[-1] == a, "der Weg ist da: %s" % wm._plan_label())
		var rest: int = int(wm._plan_label().get_slice("Rest ", 1))
		# Anderes Ziel: neuer Plan, kein Lauf.
		var b := Vector2i(-1, -1)
		for k in wm._costs.keys():
			if int(wm._costs[k]) == Move.UNIT and wm._object_at(k) < 0 and wm._city_at(k) < 0 and wm._monster_at(k) < 0:
				b = k
		wm._handle_tap(wm._pixel_of_tile(b))
		_check(wm._plan_path[-1] == b and not wm._walking, "Tipp woandershin plant um")
		wm._handle_tap(wm._pixel_of_tile(from))
		_check(wm._plan_path.is_empty(), "Tipp auf den Helden verwirft den Plan")
		wm._handle_tap(px)
		wm._handle_tap(px)
		_check(wm._walking, "zweiter Tipp laeuft los")
		var n: int = 0
		while wm._walking and n < 4000:
			n += 1
			await process_frame
		_check(h.position == a and wm._plan_path.is_empty(), "angekommen, Linie weg")
		_check(Move.tiles_of(h.mp) == rest, "der angekuendigte Rest stimmt (%d)" % rest)
		wm.queue_free()
		await process_frame
	_done.append("_test_plan")


func _test_plan_far() -> void:
	print("== Lauflinie ueber mehrere Tage ==")
	var wm = await _make()
	wm.plan_first = true
	wm.walk_step_sec = 0.0
	for i in range(wm._enemies.size()):
		wm._enemies[i]["hero"] = null
	var h = wm._hero
	# Unerforschtes Fernziel: keine Auskunft.
	var far := Vector2i(-1, -1)
	for k in wm._costs.keys():
		if int(wm._costs[k]) > h.max_mp and wm._object_at(k) < 0 and wm._city_at(k) < 0 \
				and wm._monster_at(k) < 0 and wm._fog_player[k.y * 18 + k.x] == 0:
			far = k
	_check(far.x >= 0, "es gibt ein Ziel, das mehrere Tage braucht")
	wm._handle_tap(wm._pixel_of_tile(far))
	_check(wm._plan_path.is_empty(), "im Nebel wird nichts verraten")
	wm._fog_player.fill(1)
	wm._handle_tap(wm._pixel_of_tile(far))
	var days: int = wm._plan_days[-1]
	_check(days >= 1 and wm._plan_label() == ("Morgen" if days == 1 else "In %d Tagen" % days), "Ansage: %s" % wm._plan_label())
	var from: Vector2i = h.position
	wm._handle_tap(wm._pixel_of_tile(far))
	_check(h.position != from and wm._plan_target() == far, "laeuft heute so weit es geht, Ziel bleibt")
	_check(wm._object_at(h.position) < 0 and wm._city_at(h.position) < 0, "haelt auf einem leeren Feld")
	var p: Vector2i = h.position
	wm._handle_tap(wm._pixel_of_tile(far))
	_check(h.mp >= 0 and h.mp <= h.max_mp, "Punkte bleiben gueltig (%d)" % h.mp)
	# Neuer Tag: EIN Tipp genuegt.
	wm._game_won = false
	wm._on_end_turn()
	p = h.position
	_check(wm._plan_target() == far and not wm._plan_path.is_empty(), "am naechsten Tag steht die Linie noch")
	# Steht dort ploetzlich ein Monster, muss neu bestaetigt werden.
	wm._monsters.append({"pos": far, "strength": 1})
	wm._recompute_costs()
	wm._handle_tap(wm._pixel_of_tile(far))
	_check(h.position == p, "neuer Gegner am Ziel: erst neu bestaetigen")
	wm._monsters.pop_back()
	wm._recompute_costs()
	wm._handle_tap(wm._pixel_of_tile(far))
	var used: int = 0
	while h.position != far and used < 12:
		used += 1
		wm._handle_tap(wm._pixel_of_tile(far))
		if h.position != far:
			wm._game_won = false
			wm._on_end_turn()
	_check(h.position == far and wm._plan_path.is_empty(), "kommt an (nach %d weiteren Zuegen)" % used)
	wm.queue_free()
	await process_frame
	_done.append("_test_plan_far")


func _info_words(wm, c: Vector2i) -> String:
	var i: Dictionary = wm._info_at(c)
	if i.is_empty():
		return ""
	var out: String = String(i["title"]) + "|"
	for l in i["lines"]:
		out += String(l[0]) + "|"
	return out


func _test_info() -> void:
	print("== Auskunft: was steht da? ==")
	var wm = await _make(7)
	wm.plan_first = true
	# Verdeckt darf nichts verraten werden.
	var leaks: Array = []
	for o in wm._objects:
		var p: Vector2i = o["pos"]
		if wm._fog_player[p.y * 18 + p.x] == 0 and not _info_words(wm, p).begins_with("Unerforscht"):
			leaks.append(p)
	_check(leaks.is_empty(), "im Nebel nur 'Unerforscht' (%s)" % str(leaks))
	# Erkundet, aber ausser Sicht: MIT und OHNE Wache derselbe Satz.
	wm._fog_player.fill(1)
	var ob: Dictionary = {}
	for o in wm._objects:
		if int(o["kind"]) == wm.OBJECT_TREASURE:
			ob = o
	var keep: int = int(ob.get("guard", 0))
	ob["guard"] = 0
	var t0: String = _info_words(wm, ob["pos"])
	ob["guard"] = 3
	_check(t0 == _info_words(wm, ob["pos"]), "ausser Sicht verraet er die Wache nicht (%s)" % t0)
	ob["guard"] = keep
	wm._fog_player.fill(2)
	var kinds: Dictionary = {}
	var bad: Array = []
	for o in wm._objects:
		var i: Dictionary = wm._object_info(o["pos"], o)
		kinds[int(o["kind"])] = true
		if String(i["title"]) in ["", "?"] or String(i["lines"][0][0]).length() < 12:
			bad.append([o["kind"], i])
	_check(bad.is_empty() and kinds.size() >= 25, "alle %d Arten erklaeren sich (%s)" % [kinds.size(), str(bad)])
	for k in range(0, 32):
		if not kinds.has(k):
			var i2: Dictionary = wm._object_info(Vector2i(0, 0), {"kind": k, "pos": Vector2i(0, 0), "gold": 1, "resource": "wood"})
			_check(String(i2["lines"][0][0]).length() >= 12, "Art %d auch: %s" % [k, i2["title"]])
	for c in wm._cities:
		if not _info_words(wm, c["pos"]).contains("Stadt ("):
			# Monster oder Gegner auf der Stadt gehen vor.
			_check(wm._monster_at(c["pos"]) >= 0 or wm._ai_index_at(c["pos"]) >= 0, "Stadt erklaert sich")
	# Der echte Tipp: Tafel da, Ziel frei, zweiter Tipp raeumt sie weg.
	for in_3d in [true, false]:
		if not in_3d:
			wm._toggle_view3d()
		for ay in [0.25, 0.75]:
			for o in wm._objects:
				if wm._city_at(o["pos"]) < 0 and wm._hero_index_at(o["pos"]) < 0:
					wm._zoom_to(208.0, Vector2(o["pos"]) + Vector2(0.5, 0.5),
						Vector2(wm._map_area.size.x * 0.5, wm._map_area.size.y * ay))
					var px: Vector2 = wm._pixel_of_tile(o["pos"])
					wm._handle_tap(px)
					await process_frame
					await process_frame
					var r: Rect2 = wm._info_panel.get_global_rect()
					var g: Vector2 = wm._map_area.global_position + px
					if not wm._info_panel.visible or r.grow(20.0).has_point(g) \
							or not wm._map_area.get_global_rect().grow(1.0).encloses(r):
						bad.append([o["pos"], r, g])
					break
	_check(bad.is_empty(), "Tafel sichtbar, im Bild, Ziel bleibt frei (%s)" % str(bad))
	wm.walk_step_sec = 0.0
	var a: Vector2i = _free_target(wm)
	wm._show_info(wm._cities[0]["pos"])
	wm._handle_tap(wm._pixel_of_tile(a))
	_check(not wm._info_panel.visible, "leeres Feld: keine Tafel")
	wm.queue_free()
	await process_frame
	_done.append("_test_info")


func _test_resource_bar() -> void:
	print("== Rohstoffleiste ==")
	var wm = await _make()
	wm._purse.res = {"gold": 700}
	wm._update_labels()
	_check(wm._res_strip.text().contains("0 Holz") and wm._res_strip.text().contains("0 Erz"),
		"die Null steht da: %s" % wm._res_strip.text())
	for r in Wallet.RESOURCE_IDS:
		wm._purse.res[r] = 999
	wm._purse.res["gold"] = 99999
	wm._update_labels()
	await process_frame
	var lay: Dictionary = wm._res_strip.layout()
	_check((lay["lines"] as Array).size() == 1 and int(lay["fs"]) >= 18,
		"alle sieben passen in eine Zeile (Schrift %d, mit Namen: %s)" % [lay["fs"], lay["named"]])
	_check(wm._map_area.position.y >= wm._res_strip.position.y + wm._res_strip.size.y, "Leiste liegt ueber der Karte")
	wm.queue_free()
	await process_frame
	_done.append("_test_resource_bar")
