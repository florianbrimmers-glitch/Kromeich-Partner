extends SceneTree

# Die Gegner spielen besser (It. 98) - ohne Bonus, nach den Regeln des
# Spielers. Geprueft wird Verhalten: Zielwahl und Zauber im Kampf, Zielwahl
# auf der Karte, Erfahrung, Verluste und das Ende der Schonfrist.

const BattleAI := preload("res://scripts/core/BattleAI.gd")
const AiPlan := preload("res://scripts/core/AiPlan.gd")

var _fails: int = 0
var _done: Array = []
const EXPECTED := ["_test_battle_target", "_test_blocked_archer", "_test_enemy_hero_counts",
	"_test_enemy_casts", "_test_plan_numbers", "_test_value_not_distance",
	"_test_learns", "_test_keeps_losses", "_test_home_guard", "_test_provoked",
	"_test_regroups", "_test_retreats", "_test_gives_up"]


func _init() -> void:
	await process_frame
	_test_battle_target()
	_test_blocked_archer()
	await _test_enemy_hero_counts()
	await _test_enemy_casts()
	_test_plan_numbers()
	await _test_value_not_distance()
	await _test_learns()
	await _test_keeps_losses()
	await _test_home_guard()
	await _test_provoked()
	await _test_regroups()
	await _test_retreats()
	await _test_gives_up()
	for t in EXPECTED:
		_check(_done.has(t), "%s lief bis zum Ende" % t)
	print("== FERTIG: %d Fehler ==" % _fails)
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	print(("OK   " if cond else "FAIL ") + msg)
	if not cond:
		_fails += 1


func _st(uid: String, n: int, pos: Vector2i, side: int) -> Dictionary:
	return {"type": uid, "count": n, "count_start": n, "top_hp": UnitType.hp_of(uid),
		"side": side, "pos": pos, "shots_left": UnitType.shots_of(uid), "status": {},
		"retaliations": 0}


func _hit(a: Dictionary, d: Dictionary, pen: bool, shot: bool, steps: int) -> float:
	return CombatMath.expected(a, d, pen, 0, 0, {"tiles_moved": steps, "shooting": shot})


func _free(_a: Vector2i, _b: Vector2i) -> Dictionary:
	return {"blocked": false, "halve": false}


func _far(_s: Dictionary) -> int:
	return 3


func _test_battle_target() -> void:
	# 20 Goblins (800 Gold) gegen zwei Kavaliere (2000 Gold): der Schuss gehoert
	# auf die Kavaliere. Die alte Regel zaehlte Koepfe und nahm die Goblins.
	var me: Dictionary = _st("men_archer", 30, Vector2i(6, 3), 1)
	var few: Dictionary = _st("men_cavalier", 2, Vector2i(1, 1), 0)
	var many: Dictionary = _st("ork_goblin", 20, Vector2i(1, 5), 0)
	var act: Dictionary = BattleAI.choose(me, [many, few], {Vector2i(6, 3): 0}, 2, 1,
		false, _hit, _free, _far)
	_check(String(act["do"]) == "shoot", "Schuetzen schiessen (%s)" % act["do"])
	var best: float = BattleAI.shot_value(me, act["foe"], _free(Vector2i.ZERO, Vector2i.ZERO), _hit)
	_check(best >= BattleAI.shot_value(me, many, _free(Vector2i.ZERO, Vector2i.ZERO), _hit)
		and best >= BattleAI.shot_value(me, few, _free(Vector2i.ZERO, Vector2i.ZERO), _hit),
		"auf das Ziel, das den Gegner am meisten Gold kostet")
	# Zwei Nachbarn, einer faellt mit diesem Schlag ganz: der ist dran.
	var ogre: Dictionary = _st("ork_ogre", 3, Vector2i(3, 3), 1)
	var weak: Dictionary = _st("men_archer", 2, Vector2i(2, 3), 0)
	var strong: Dictionary = _st("men_crusader", 12, Vector2i(3, 2), 0)
	var a2: Dictionary = BattleAI.choose(ogre, [strong, weak], {Vector2i(3, 3): 0}, 0, 1,
		false, _hit, _free, _far)
	_check(String(a2["do"]) == "melee" and is_same(a2["foe"], weak),
		"lieber zwei Schuetzen ausschalten als in zwoelf Kreuzritter laufen")
	_done.append("_test_battle_target")


func _test_blocked_archer() -> void:
	# Stein vor dem ersten Ziel: der Schuetze nimmt das andere.
	var me: Dictionary = _st("men_archer", 10, Vector2i(6, 3), 1)
	var hidden: Dictionary = _st("men_angel", 1, Vector2i(1, 3), 0)
	var open: Dictionary = _st("men_spearman", 5, Vector2i(1, 0), 0)
	var line := func(_a: Vector2i, b: Vector2i) -> Dictionary:
		return {"blocked": b.y == 3, "halve": false}
	var act: Dictionary = BattleAI.choose(me, [hidden, open], {Vector2i(6, 3): 0}, 2, 1,
		false, _hit, line, _far)
	_check(String(act["do"]) == "shoot" and is_same(act["foe"], open),
		"Stein im Weg: er schiesst auf ein anderes Ziel")
	# Gar keine freie Linie: er sucht ein Feld mit Sicht, statt mit dem Bogen
	# in den Nahkampf zu rennen.
	var from_top := func(a: Vector2i, _b: Vector2i) -> Dictionary:
		return {"blocked": a.y != 1, "halve": false}
	var a2: Dictionary = BattleAI.choose(me, [hidden],
		{Vector2i(6, 3): 0, Vector2i(6, 2): 1, Vector2i(6, 1): 2, Vector2i(5, 1): 3}, 2, 1,
		false, _hit, from_top, _far)
	_check(String(a2["do"]) == "move" and Vector2i(a2["cell"]) == Vector2i(6, 1),
		"ohne Sicht rueckt er auf ein Feld mit Sicht (%s)" % str(a2))
	_done.append("_test_blocked_archer")


func _battle(ctx: Dictionary) -> Node:
	var bs = (load("res://scenes/TacticalBattle.tscn") as PackedScene).instantiate()
	bs.fx_speed = 0.0
	root.add_child(bs)
	bs.set_battle(ctx)
	return bs


func _test_enemy_hero_counts() -> void:
	var base: Dictionary = {
		"player_stacks": [{"type": "men_griffin", "count": 10}],
		"enemy_stacks": [{"type": "men_spearman", "count": 10}], "seed": 3}
	var plain = _battle(base.duplicate())
	var with: Dictionary = base.duplicate()
	with.merge({"enemy_att": 6, "enemy_def": 6, "enemy_offense_pct": 25})
	var led = _battle(with)
	await process_frame
	var pe: Dictionary = plain._e_stacks[0]
	var pp: Dictionary = plain._p_stacks[0]
	_check(led._expected_hit(led._e_stacks[0], led._p_stacks[0], false, false, 0)
		> plain._expected_hit(pe, pp, false, false, 0) * 1.4, "seine Werte und Fertigkeiten treffen")
	_check(led._expected_hit(led._p_stacks[0], led._e_stacks[0], false, false, 0)
		< plain._expected_hit(pp, pe, false, false, 0), "und er schuetzt seine Truppen")
	plain.queue_free()
	led.queue_free()
	await process_frame
	_done.append("_test_enemy_hero_counts")


func _test_enemy_casts() -> void:
	var bs = _battle({
		"player_stacks": [{"type": "men_griffin", "count": 10}, {"type": "men_spearman", "count": 4}],
		"enemy_stacks": [{"type": "men_spearman", "count": 40}],
		"enemy_mana": 12, "enemy_spell_power": 3, "enemy_spells": ["magic_arrow"], "seed": 3})
	await process_frame
	var cost: int = bs.Spl.cost_of("magic_arrow")
	# Der Greif ist schneller, der Held war also noch nicht dran.
	_check(bs._e_mana == 12, "vor dem ersten Zug seiner Truppen noch kein Zauber")
	bs._on_wait()
	bs._on_wait()
	_check(bs._e_mana == 12 - cost, "er zaubert, einmal je Runde (%d Mana)" % bs._e_mana)
	_check(int(bs._p_stacks[0]["count"]) < 10 or int(bs._p_stacks[0]["top_hp"]) \
		< UnitType.hp_of("men_griffin"), "auf den wertvollsten Stapel")
	_check(bs._p_mana == 0, "das Mana des Spielers bleibt unberuehrt")
	var res: Array = []
	bs.connect("battle_finished", func(r: Dictionary) -> void: res.append(r))
	bs._on_flee()
	_check(not res.is_empty() and int(res[0]["enemy_mana_left"]) == bs._e_mana,
		"verbrauchtes Mana geht mit zurueck")
	bs.queue_free()
	await process_frame
	# Kein Zauber zweimal auf denselben Stapel, solange er wirkt.
	var own: Array = [_st("men_angel", 2, Vector2i(5, 1), 1)]
	var foe: Array = [_st("ork_goblin", 1, Vector2i(1, 1), 0)]
	_check(String(BattleAI.choose_spell(["bless"], 0, own, foe).get("spell", "")) == "bless",
		"Segen auf den Engel")
	own[0]["status"] = {"gesegnet": 2}
	_check(BattleAI.choose_spell(["bless"], 0, own, foe).is_empty(), "aber nicht doppelt")
	_done.append("_test_enemy_casts")


func _test_plan_numbers() -> void:
	_check(AiPlan.beats(1300, 1000) and not AiPlan.beats(1299, 1000), "gekaempft wird ab 1,3-fach")
	_check(is_equal_approx(AiPlan.loss_share(2000, 1000), 0.125), "doppelte Kraft kostet ein Achtel")
	_check(AiPlan.loss_share(1000, 1000) <= AiPlan.LOSS_MAX
		and AiPlan.loss_share(5000, 1000) < 0.03, "knapp ist teuer, haushoch fast umsonst")
	_check(AiPlan.power(1000, 4, 4) == 1200 and AiPlan.power(1000, 0, 0) == 1000,
		"Heldenwerte heben die Kampfkraft")
	_check(AiPlan.pick_skill(["scouting", "offense"]) == "offense", "sie waehlt die bessere Fertigkeit")
	_done.append("_test_plan_numbers")


func _world(sd: int) -> Node:
	var wm = (load("res://scenes/WorldMap.tscn") as PackedScene).instantiate()
	wm.walk_step_sec = 0.0
	root.add_child(wm)
	wm._start(sd, 1)
	return wm


# Ein Gegner allein auf offener Wiese: keine Wachen, keine Objekte, alles
# gesehen. Rueckgabe: sein Eintrag.
func _meadow(wm) -> Dictionary:
	wm._monsters.clear()
	wm._objects.clear()
	(wm._map["tiles"] as Array).fill(0)
	while wm._enemies.size() > 1:
		wm._enemies.pop_back()
	for c in wm._cities:
		if int(c["owner"]) > 0 and int(c["owner"]) != int(wm._enemies[0]["owner_id"]):
			c["owner"] = wm.OWNER_NEUTRAL
		c["pools"] = {}
	var e: Dictionary = wm._enemies[0]
	(e["fog"] as Array).fill(2)
	return e


func _test_value_not_distance() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var eh = e["hero"]
	# Nur EINE neutrale Stadt bleibt, vier Felder weg; eine Truhe zwei daneben.
	var home: Vector2i = eh.position
	var side: int = 1 if home.x + 5 < wm.MAP_WIDTH else -1
	var left: Array = []
	for c in wm._cities:
		if int(c["owner"]) != wm.OWNER_NEUTRAL:
			left.append(c)
		elif left.filter(func(x): return int(x["owner"]) == wm.OWNER_NEUTRAL).is_empty():
			c["pos"] = home + Vector2i(4 * side, 0)
			c["garrison_army"] = {}
			left.append(c)
	wm._cities = left
	wm._objects.append({"kind": wm.OBJECT_TREASURE, "pos": home + Vector2i(-2 * side, 0)
		if home.x - 2 * side >= 0 and home.x - 2 * side < wm.MAP_WIDTH else home + Vector2i(0, 2),
		"gold": 500, "resource": "gold", "guard": 0})
	var arrive: Callable = wm._enemy_march(0)
	_check(eh.position == home + Vector2i(4 * side, 0),
		"die Stadt schlaegt die naehere Truhe (%s -> %s)" % [home, eh.position])
	if arrive.is_valid():
		arrive.call()
	_check(int(wm._cities.filter(func(x): return Vector2i(x["pos"]) == eh.position)[0]["owner"])
		== int(e["owner_id"]), "und gehoert jetzt ihm")
	wm.queue_free()
	await process_frame
	_done.append("_test_value_not_distance")


func _test_learns() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var eh = e["hero"]
	eh.army = {"men_crusader": 20}
	# Nur seine eigene Stadt: sonst lockt ihn eine andere am Monster vorbei.
	wm._cities = wm._cities.filter(func(c): return Vector2i(c["pos"]) == eh.position)
	var gold0: int = eh.gold
	wm._monsters.append({"pos": eh.position + Vector2i(1 if eh.position.x < 9 else -1, 0),
		"strength": 6, "unit": "ork_goblin"})
	wm._enemy_march(0)
	_check(wm._monsters.is_empty(), "er schlaegt das Monster nebenan")
	_check(eh.gold == gold0 + int(wm.MONSTER_VICTORY_GOLD) and eh.xp > 0, "und bekommt Gold und Erfahrung")
	wm._ai_gain_xp(0, 400)
	_check(eh.level >= 4 and not eh.skills.is_empty()
		and eh.att_base + eh.def_base + eh.spell_power_base + eh.knowledge_base == eh.level - 1,
		"Stufe %d: je Stufe ein Wert und eine Fertigkeit" % eh.level)
	_check(wm._hero_power(eh, int(e["owner_id"])) > wm._threat_gold(eh.army),
		"die Karte zeigt seine Staerke samt Werten")
	# Zu stark: er laesst es.
	eh.army = {"ork_goblin": 1}
	wm._monsters.append({"pos": eh.position + Vector2i(1 if eh.position.x < 9 else -1, 0),
		"strength": 30, "unit": "ork_goblin"})
	wm._enemy_march(0)
	_check(wm._monsters.size() == 1, "ein zu starkes laesst er stehen")
	wm.queue_free()
	await process_frame
	_done.append("_test_learns")


func _test_keeps_losses() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var eh = e["hero"]
	eh.position = Vector2i(eh.position.x, clampi(eh.position.y + 1, 0, wm.MAP_HEIGHT - 1)) \
		if eh.position.y + 1 < wm.MAP_HEIGHT else eh.position + Vector2i(0, -1)
	eh.army = {"men_crusader": 20}
	wm._foe_keeps(0, {"enemy_remaining": {"men_crusader": 7}, "enemy_mana_left": 2})
	_check(eh.army == {"men_crusader": 7}, "nach dem Kampf fehlen ihm seine Gefallenen")
	_check(eh.mana == 2, "und sein Mana")
	wm.queue_free()
	await process_frame
	_done.append("_test_keeps_losses")


func _test_home_guard() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var eh = e["hero"]
	var ci: int = wm._city_at(eh.position)
	_check(ci >= 0, "der Gegner startet in seiner Stadt")
	eh.army = {"men_crusader": 5}
	wm._cities[ci]["garrison_army"] = {"men_archer": 9}
	wm._hero.army = {"men_angel": 5}
	var step := Vector2i(1 if eh.position.x < 9 else -1, 0)
	wm._hero.position = eh.position + step
	wm._recompute_fog_player()
	wm._recompute_costs()
	var info: Dictionary = wm._info_at(eh.position)
	_check(str(info).contains("Stadtwache hilft"), "die Auskunft nennt die Stadtwache")
	wm._hero.mp = 40
	wm._move_hero_to(eh.position) if wm.has_method("_move_hero_to") else _tap(wm, eh.position)
	var o = null
	for c in wm.get_children():
		if c.has_signal("battle_finished"):
			o = c
	_check(o != null, "der Angriff loest einen Kampf aus")
	if o != null:
		var kinds: Array = []
		for s in o._e_stacks:
			kinds.append(String(s["type"]))
		_check(kinds.has("men_archer") and kinds.has("men_crusader"),
			"Held und Stadtwache kaempfen zusammen (%s)" % str(kinds))
		_check(bool(e.get("provoked", false)), "wer angegriffen wird, darf zurueckschlagen")
		wm._foe_keeps(0, {"enemy_remaining": {"men_crusader": 2, "men_archer": 4}})
		_check(eh.army == {"men_crusader": 2}
			and wm._cities[ci]["garrison_army"] == {"men_archer": 4},
			"danach hat jeder seine eigenen Leute zurueck")
	wm.queue_free()
	await process_frame
	_done.append("_test_home_guard")


func _tap(wm, cell: Vector2i) -> void:
	var px: Vector2 = wm._pixel_of_tile(cell)
	wm._handle_tap(px)
	if wm._plan_target() == cell:
		wm._handle_tap(px)


func _test_provoked() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = wm._enemies[0]
	_check(wm._at_grace(e), "erste Woche: Schonfrist")
	wm._provoke(int(e["owner_id"]))
	_check(not wm._at_grace(e) and wm._at_grace(wm._enemies[1]),
		"sie endet nur fuer den, der angegriffen wurde")
	var mine: Array = wm._cities.filter(func(c): return int(c["owner"]) == wm.OWNER_HERO)
	var last: Vector2i = Vector2i(mine[0]["pos"])
	_check(mine.size() == 1 and wm._ai_walls(0).has(last), "die letzte Stadt bleibt in Woche 1 tabu")
	var day: int = wm._turn_number
	wm._turn_number = wm.AI_GRACE_DAYS
	wm._hero.position = last + Vector2i(1, 0)
	_check(not wm._ai_walls(0).has(last), "danach nicht mehr")
	wm._turn_number = day
	var st: Dictionary = wm._capture_state()
	var old: Dictionary = st.duplicate(true)
	for x in old["enemies"]:
		x.erase("provoked")
	old["difficulty"] = 2
	wm._restore_state(st)
	_check(not wm._at_grace(wm._enemies[0]), "und das uebersteht Speichern und Laden")
	wm._restore_state(old)
	_check(wm._at_grace(wm._enemies[0]), "alte Staende (auch mit Schwierigkeit) laden weiter")
	wm.queue_free()
	await process_frame
	_done.append("_test_provoked")


# --- Kluegere Gegner (It. 114) ---

# Ohne Held: erst Truppen in die Stadt, dann ein neuer Held, der sie uebernimmt
# und wartet, bis er etwas ausrichten kann.
func _test_regroups() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var oid: int = int(e["owner_id"])
	var home: Dictionary = wm._cities.filter(func(c): return int(c["owner"]) == oid)[0]
	home["buildings"] = ["kaserne", "markt"]
	var uid: String = ""
	for u in UnitType.recruitable_ids_for_faction(int(home["faction"])):
		if UnitType.building_for(String(u)) == "kaserne":
			uid = String(u)
	home["pools"] = {uid: 60}
	wm._turn_number = 20
	wm._hero.position = Vector2i(wm.MAP_WIDTH - 1, wm.MAP_HEIGHT - 1)
	wm._ai_hero_falls(0)
	wm._ai_treasury(e).set_amount("gold", 1500)
	wm._enemy_economy_for(0)
	_check(e["hero"] == null and wm._threat_gold(home["garrison_army"]) > 0,
		"ohne Held bewaffnet er seine Stadt (%d)" % wm._threat_gold(home["garrison_army"]))
	var days: int = 0
	while e["hero"] == null and days < 20:
		wm._enemy_economy_for(0)
		days += 1
	_check(wm._threat_gold(home["garrison_army"]) >= wm.AI_HOME_FORCE or e["hero"] != null,
		"und spart erst danach")
	_check(e["hero"] != null, "dann kommt ein neuer Held (nach %d Tagen)" % days)
	var eh = e["hero"]
	var at: Vector2i = eh.position
	wm._ai_spend(0)
	_check(int(eh.army.get(uid, 0)) > wm.HERO_HIRE_UNITS, "er uebernimmt die Truppen der Stadt (%s)" % str(eh.army))
	_check(not (home["garrison_army"] as Dictionary).is_empty(), "und laesst eine Wache da")
	eh.army = {uid: 2}
	e["muster_until"] = wm._turn_number + 5
	(e["fog"] as Array).fill(0)
	wm._enemy_march(0)
	_check(eh.position == at, "zu schwach: er sammelt noch")
	eh.army = {"men_angel": 9}
	wm._enemy_march(0)
	_check(eh.position != at, "stark genug: er zieht los")
	wm.queue_free()
	await process_frame
	_done.append("_test_regroups")


func _test_retreats() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var oid: int = int(e["owner_id"])
	var eh = e["hero"]
	wm._turn_number = 20
	for c in wm._cities:
		if int(c["owner"]) == oid:
			c["pos"] = Vector2i(3, 3)
			c["garrison_army"] = {"men_crusader": 3}
		else:
			c["pos"] = Vector2i(17, 25 - wm._cities.find(c) * 2)
			c["garrison_army"] = {"men_spearman": 9999}
	eh.position = Vector2i(6, 3)
	eh.army = {"men_spearman": 5}
	eh.mp = eh.max_mp
	wm._hero.position = Vector2i(11, 3)
	wm._hero.army = {"men_angel": 5}
	wm._objects.append({"kind": wm.OBJECT_TREASURE, "pos": Vector2i(8, 3), "gold": 900,
		"resource": "gold", "guard": 0})
	wm._enemy_march(0)
	_check(eh.position == Vector2i(3, 3), "vor einem Staerkeren geht er in seine Stadt (%s)" % eh.position)
	# Ohne Stadt in Reichweite flieht er NICHT in den Nebel - und die Truhe vor
	# den Fuessen des Staerkeren laesst er liegen.
	_check(wm._objects.size() == 1, "die Truhe im Gefahrenbereich laesst er liegen")
	# Ist er selbst der Staerkere, kuemmert ihn das nicht.
	eh.position = Vector2i(6, 3)
	eh.mp = eh.max_mp
	eh.army = {"men_angel": 9}
	e["player_last_seen_pos"] = Vector2i(-1, -1)
	wm._enemy_march(0)
	_check(eh.position != Vector2i(3, 3), "wer staerker ist, weicht nicht (%s)" % eh.position)
	wm.queue_free()
	await process_frame
	_done.append("_test_retreats")


# Dieselbe Frist wie beim Spieler, und am Ende muss niemand suchen.
func _test_gives_up() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = _meadow(wm)
	var oid: int = int(e["owner_id"])
	(wm._fog_player as Array).fill(0)
	var hint: String = wm._last_foe_hint()
	var home: Vector2i = Vector2i(wm._cities.filter(func(c): return int(c["owner"]) == oid)[0]["pos"])
	_check(hint.contains("letzte gegnerische Stadt") and wm._fog_get(wm._fog_player, home) == wm.FOG_EXPLORED,
		"die letzte Stadt der Gegner wird gemeldet und aufgedeckt")
	_check(wm._last_foe_hint() == "", "aber nur einmal")
	for c in wm._cities:
		if int(c["owner"]) == oid:
			c["owner"] = wm.OWNER_HERO
	wm._enemy_economy_for(0)
	_check(wm._last_foe_hint().contains("gibt in %d Tagen auf" % wm.LOSS_GRACE_DAYS), "ohne Stadt laeuft die Frist")
	wm._turn_number += wm.LOSS_GRACE_DAYS
	wm._enemy_economy_for(0)
	_check(e["hero"] == null, "nach der Frist gibt er auf")
	wm.queue_free()
	await process_frame
	_done.append("_test_gives_up")
