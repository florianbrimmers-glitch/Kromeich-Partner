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
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			_check(false, "%s ist durchgelaufen" % mn)
	print("Fehler: %d" % _fails)
	quit(1 if _fails > 0 else 0)


func _make(seed_value: int = 4711):
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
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
