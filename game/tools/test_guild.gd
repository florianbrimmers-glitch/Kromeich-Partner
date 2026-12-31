extends SceneTree

# Magiergilde (It. 100): der Held lernt neue Zauber.

const Guild := preload("res://scripts/core/Guild.gd")
const Spells := preload("res://scripts/core/HeroSpells.gd")
const Battle := preload("res://scripts/ui/TacticalBattleScreen.gd")

var _fails: int = 0
var _done: Array = []
const EXPECTED := ["_test_offers", "_test_learn", "_test_upgrade", "_test_wisdom",
	"_test_town_gate", "_test_mana", "_test_ai", "_test_save", "_test_texts"]


func _init() -> void:
	await process_frame
	_test_offers()
	await _test_learn()
	await _test_upgrade()
	await _test_wisdom()
	await _test_town_gate()
	await _test_mana()
	await _test_ai()
	await _test_save()
	await _test_texts()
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


func _home(wm) -> int:
	for i in range(wm._cities.size()):
		if int(wm._cities[i]["owner"]) == wm.OWNER_HERO:
			return i
	return -1


func _rich(wallet) -> void:
	for r in ["gold", "wood", "ore", "gems", "crystal", "sulfur", "mercury"]:
		wallet.set_amount(r, 9000 if r == "gold" else 50)


func _test_offers() -> void:
	var bad: Array = []
	var seen: Dictionary = {}
	for f in range(4):
		var own: Array = Spells.schools_for_faction(f)
		for sd in range(1, 60):
			var o: Array = Guild.offers(sd, Vector2i(sd % 18, sd % 23), f)
			if o.size() != 3 or o[0].size() != 3 or o[1].size() != 2 or o[2].size() != 3:
				bad.append("Menge %s" % str(o))
			var flat: Dictionary = {}
			for lst in o:
				for s in lst:
					flat[s] = true
					seen[s] = true
					if not (Spells.IMPLEMENTED.has(s) or Spells.ADVENTURE.has(s)):
						bad.append("wirkungslos: " + s)
					if s == "animate_dead" and f != 2 and not own.has("tod"):
						bad.append("Untote erwecken fuer Volk %d" % f)
			if flat.size() != 8:
				bad.append("doppelt %s" % str(o))
			for s in o[0]:
				if own.has(Spells.school_of(s)):
					bad.append("Stufe I lehrt Bekanntes: %s, Volk %d" % [s, f])
	_check(bad.is_empty(), "3 + 2 + 3 Zauber, alle wirksam, keiner doppelt %s" % str(bad.slice(0, 3)))
	_check(seen.size() == Spells.IMPLEMENTED.size() + Spells.ADVENTURE.size(),
		"jeder Zauber des Spiels ist irgendwo zu lernen (%d)" % seen.size())
	_check(Guild.offers(7, Vector2i(3, 4), 1) == Guild.offers(7, Vector2i(3, 4), 1),
		"dieselbe Stadt lehrt immer dasselbe")
	_done.append("_test_offers")


func _test_learn() -> void:
	var wm = _world(3)
	await process_frame
	_rich(wm._purse)
	var ci: int = _home(wm)
	var before: Array = wm._known_spells_of(wm._hero)
	wm._show_city(ci)
	_check(wm._known_spells_of(wm._hero) == before, "ohne Gilde lernt niemand etwas")
	wm._on_city_build("gilde")
	var offer: Array = wm._guild_offers(wm._cities[ci])[0]
	var after: Array = wm._known_spells_of(wm._hero)
	_check(after.size() == before.size() + 3, "gebaut: der Held darin lernt drei Zauber")
	_check(offer.all(func(s): return after.has(s)), "naemlich die angebotenen")
	_check(wm._city_screen._status.text.contains(Spells.display_name(String(offer[0]))),
		"und die Stadt sagt es (%s)" % wm._city_screen._status.text)
	wm._show_city(ci)
	_check(wm._known_spells_of(wm._hero).size() == after.size(), "zweimal lernt er nichts doppelt")
	# Ein Held anderswo geht leer aus.
	var far = wm._hero.get_script().new(wm._hero.position + Vector2i(3, 0), 40)
	wm._heroes.append(far)
	wm._show_city(ci)
	_check(far.extra_spells.is_empty(), "wer nicht da ist, lernt nichts")
	far.position = wm._hero.position
	wm._show_city(ci)
	_check(far.extra_spells.size() == 3, "der zweite Held lernt, sobald er einkehrt")
	_check(wm._hero_stats_text().contains(Spells.display_name(String(offer[0]))),
		"das Heldenblatt nennt die Zauber")
	wm.queue_free()
	await process_frame
	_done.append("_test_learn")


func _test_upgrade() -> void:
	var wm = _world(3)
	await process_frame
	_rich(wm._purse)
	var ci: int = _home(wm)
	var c: Dictionary = wm._cities[ci]
	var cs = wm._city_screen
	wm._show_city(ci)
	wm._on_city_build("gilde")
	cs.build_lock_ms = 0
	cs._open_build_panel("gilde")
	_check(cs._build_panel.visible and cs._build_btn.visible and cs._build_btn.text == "Ausbauen",
		"die stehende Gilde bietet den Ausbau an")
	var gold: int = wm._purse.get_amount("gold")
	cs._build_btn.pressed.emit()
	_check(Guild.level_of(c) == 2 and wm._purse.get_amount("gold") == gold - 1000,
		"Ausbau auf II kostet einmal")
	_check((c["buildings"] as Array).count("gilde") == 1, "sie steht nur einmal in der Liste")
	_check(wm._hero.extra_spells.size() == 5, "zwei weitere Zauber, ohne Weisheit")
	wm._purse.set_amount("sulfur", 0)
	cs._open_build_panel("gilde")
	_check(cs._build_btn.disabled, "ohne Schwefel kein Ausbau auf III")
	wm._on_city_build("gilde")
	_check(Guild.level_of(c) == 2, "auch nicht hintenherum")
	wm._purse.set_amount("sulfur", 9)
	wm._on_city_build("gilde")
	cs._open_build_panel("gilde")
	_check(Guild.level_of(c) == 3 and not cs._build_btn.visible, "auf III ist Schluss")
	gold = wm._purse.get_amount("gold")
	wm._on_city_build("gilde")
	_check(Guild.level_of(c) == 3 and wm._purse.get_amount("gold") == gold, "und kostet nichts mehr")
	# Passt der volle Text ins Fenster? Schlimmster Fall: Stufe II ohne Geld.
	c["guild_level"] = 2
	for r in ["gold", "wood", "ore", "crystal", "sulfur"]:
		wm._purse.set_amount(r, 0)
	wm._show_city(ci)
	cs._open_build_panel("gilde")
	for i in range(3):
		await process_frame
	var need: float = (cs._build_panel.get_node("VB") as Control).get_combined_minimum_size().y
	_check(need <= cs._build_panel.size.y - 64.0, "das Fenster laeuft nicht ueber (%d von %d)"
		% [need, cs._build_panel.size.y - 64.0])
	wm.queue_free()
	await process_frame
	_done.append("_test_upgrade")


func _test_wisdom() -> void:
	var wm = _world(3)
	await process_frame
	var ci: int = _home(wm)
	var c: Dictionary = wm._cities[ci]
	c["buildings"].append("gilde")
	c["guild_level"] = 3
	var h = wm._hero
	h.skills = {}
	wm._guild_teach(h, c)
	_check(h.extra_spells.all(func(s): return Spells.level_of(s) <= 2),
		"ohne Weisheit nichts ueber Stufe 2")
	h.skills = {"wisdom": 2}
	wm._guild_teach(h, c)
	_check(h.extra_spells.any(func(s): return Spells.level_of(s) == 3)
		or wm._known_spells_of(h).any(func(s): return Spells.level_of(s) == 3),
		"Weisheit II oeffnet Stufe 3")
	_check(not h.extra_spells.any(func(s): return Spells.level_of(s) == 4), "aber nicht Stufe 4")
	h.skills = {"wisdom": 3}
	wm._guild_teach(h, c)
	var all: Array = wm._all_spells_of(h)
	_check((wm._guild_offers(c)[2] as Array).all(func(s): return all.has(s)),
		"Weisheit III lernt alles")
	wm.queue_free()
	await process_frame
	_done.append("_test_wisdom")


func _test_town_gate() -> void:
	var wm = _world(3)
	await process_frame
	var h = wm._hero
	h.extra_spells = ["town_gate"]
	_check(not wm._known_spells_of(h).has("town_gate"), "Stadttor steht nicht im Kampf-Zauberbuch")
	_check(wm._adventure_spells_of(h).has("town_gate"), "aber im Heldenblatt")
	h.mana = 50
	var home: Vector2i = h.position
	for k in wm._costs.keys():
		if wm._city_at(k) < 0 and wm._object_at(k) < 0 and wm._monster_at(k) < 0:
			h.position = k
			break
	wm._cast_adventure("town_gate")
	_check(h.position == home, "und wirkt")
	wm.queue_free()
	await process_frame
	_done.append("_test_town_gate")


func _test_mana() -> void:
	var wm = _world(3)
	await process_frame
	var h = wm._hero
	h.knowledge = 5
	h.mana = 0
	wm._regen_mana()
	_check(h.mana == 1, "ohne Gilde +1 Mana am Tag")
	wm._cities[_home(wm)]["buildings"].append("gilde")
	wm._regen_mana()
	_check(h.mana == wm._hero_max_mana(), "eine Nacht in der Stadt mit Gilde: volles Mana")
	h.mana = 0
	h.position += Vector2i(1, 0)
	wm._regen_mana()
	_check(h.mana == 1, "vor den Toren nicht")
	wm.queue_free()
	await process_frame
	_done.append("_test_mana")


func _test_ai() -> void:
	var wm = _world(3)
	await process_frame
	var e: Dictionary = wm._enemies[0]
	var eh = e["hero"]
	var fid: int = int(e["primary_faction"])
	var city: Dictionary = {}
	for c in wm._cities:
		if int(c["owner"]) == int(e["owner_id"]):
			city = c
	eh.position = Vector2i(city["pos"])
	_rich(eh.wallet)
	var before: int = wm._known_spells_of(eh, fid).size()
	wm._ai_spend(0)
	_check(Guild.level_of(city) >= 1, "die KI baut eine Gilde (Stufe %d)" % Guild.level_of(city))
	_check(wm._known_spells_of(eh, fid).size() > before, "und ihr Held lernt darin")
	var foe: Dictionary = wm._foe_hero_ctx(wm._foe_ctx(0))
	_check((foe["enemy_spells"] as Array).size() == wm._known_spells_of(eh, fid).size(),
		"im Kampf hat er sie dabei")
	wm.queue_free()
	await process_frame
	_done.append("_test_ai")


func _test_save() -> void:
	var wm = _world(3)
	await process_frame
	var ci: int = _home(wm)
	wm._cities[ci]["buildings"].append("gilde")
	wm._cities[ci]["guild_level"] = 2
	wm._guild_teach(wm._hero, wm._cities[ci])
	var learned: Array = wm._hero.extra_spells.duplicate()
	var offer: Array = wm._guild_offers(wm._cities[ci])
	var d: Dictionary = JSON.parse_string(JSON.stringify(wm._capture_state()))
	_check(wm._restore_state(d), "Spielstand geht durch JSON")
	_check(Guild.level_of(wm._cities[ci]) == 2 and wm._guild_offers(wm._cities[ci]) == offer,
		"Ausbaustufe und Angebot bleiben")
	_check(wm._hero.extra_spells == learned, "gelernte Zauber bleiben")
	# Alter Stand: Gebaeude ohne Stufe.
	for c in d["cities"]:
		(c as Dictionary).erase("guild_level")
	wm._restore_state(d)
	_check(Guild.level_of(wm._cities[ci]) == 1, "fehlt die Stufe, gilt I")
	wm.queue_free()
	await process_frame
	_done.append("_test_save")


# Jeder Zauber sagt mit einer Zahl oder einem Satz, was er tut - und die Zeile
# passt auf den Knopf im Zauberbuch.
func _test_texts() -> void:
	var font: Font = ThemeDB.fallback_font
	var bad: Array = []
	for s in Spells.IMPLEMENTED + Spells.ADVENTURE:
		var line: String = Spells.book_line(String(s), 12)
		if line.split("  -  ").size() < 3 or line.contains("  -  ,"):
			bad.append(line)
		if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x > 980.0:
			bad.append("zu lang: " + line)
	_check(bad.is_empty(), "jeder Zauber erklaert sich %s" % str(bad))
	# Fuellt ein Held das ganze Zauberbuch, muss es auf den Schirm passen.
	root.size = Vector2i(1080, 1920)
	var b = Battle.new()
	root.add_child(b)
	await process_frame
	b.size = Vector2(1080, 1920)
	b._p_spells = Spells.IMPLEMENTED.duplicate()
	b._p_mana = 99
	b._casts_left = 1
	b.call("_open_spell_book")
	for i in range(3):
		await process_frame
	var vb: Control = b._spell_panel.get_node("VB")
	_check(vb.get_combined_minimum_size().y <= 1920.0 - 280.0,
		"alle %d Zauber passen auf den Schirm (%d von 1640)"
			% [b._p_spells.size(), vb.get_combined_minimum_size().y])
	b.queue_free()
	await process_frame
	_done.append("_test_texts")
