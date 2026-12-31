extends RefCounted
# Kampfverstand der Gegnerseite (It. 98).
#
# Vorher nahm jeder Stapel das Ziel mit den MEISTEN KOEPFEN - ein Feld voll
# Goblins zaehlte mehr als drei Drachen -, rannte mit Bogenschuetzen in den
# Nahkampf, sobald ein Stein vor dem Wunschziel lag, und achtete nie auf den
# Gegenschlag. Jetzt wird jeder moegliche Zug in GOLD bewertet: was er dem
# Gegner nimmt, minus was der Konter kostet.
#
# Reine Logik ohne Wuerfel und ohne Bildschirm. Der Kampf-Screen reicht
# Regeln als Callable herein, damit es sie nur einmal gibt:
#   hit(angreifer, ziel, nahkampf_abzug, schuss, felder) -> erwarteter Schaden
#   line(von, nach) -> {"blocked", "halve"}
#   reach(stapel)   -> Felder je Zug
#
# Kein class_name: laeuft ueber preload (Android-Regel).

const Abil := preload("res://scripts/core/Abilities.gd")
const Fx := preload("res://scripts/core/StatusFx.gd")
const Spl := preload("res://scripts/core/HeroSpells.gd")

const SIDES := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

# Ein Stapel, der ganz faellt, schlaegt nie wieder zu.
const FINISH_BONUS := 0.25
# Schuetzen treffen jede Runde, ohne Konter zu riskieren.
const SHOOTER_WEIGHT := 1.3
# Eigene Verluste zaehlen etwas weniger als fremde: zaudern verliert auch.
const LOSS_WEIGHT := 0.8
# Ab dieser Runde wird nicht mehr auf den ersten Schlag gelauert.
const PATIENCE_ROUNDS := 4


static func gold_of(s: Dictionary) -> float:
	return float(UnitType.cost_of(String(s["type"])) * int(s["count"]))


static func shoots(s: Dictionary) -> bool:
	return UnitType.is_ranged(String(s["type"])) and int(s.get("shots_left", 0)) > 0


static func hp_of(s: Dictionary) -> int:
	return maxi(0, (int(s["count"]) - 1) * UnitType.hp_of(String(s["type"]))
		+ int(s["top_hp"]))


# Was `dmg` Schaden an diesem Stapel in Gold wert ist.
static func worth(s: Dictionary, dmg: float) -> float:
	var hp: int = hp_of(s)
	if hp <= 0:
		return 0.0
	var part: float = minf(1.0, dmg / float(hp))
	var v: float = gold_of(s) * part
	if part >= 1.0:
		v *= 1.0 + FINISH_BONUS
	return v * (SHOOTER_WEIGHT if shoots(s) else 1.0)


static func _after(s: Dictionary, dmg: float) -> Dictionary:
	var t: Dictionary = s.duplicate()
	var left: float = float(hp_of(s)) - dmg
	t["count"] = maxi(0, int(ceil(left / float(maxi(1, UnitType.hp_of(String(s["type"])))))))
	return t


static func shot_value(me: Dictionary, foe: Dictionary, line: Dictionary,
		hit: Callable) -> float:
	var near: bool = _near(Vector2i(me["pos"]), Vector2i(foe["pos"]))
	var d: float = float(hit.call(me, foe, near, true, 0))
	if bool(line["halve"]):
		d *= 0.5
	d *= float(mini(Abil.attacks_per_turn(String(me["type"]), true),
		int(me["shots_left"])))
	return worth(foe, d)


static func melee_value(me: Dictionary, foe: Dictionary, steps: int,
		hit: Callable) -> float:
	var uid: String = String(me["type"])
	var fid: String = String(foe["type"])
	var d: float = float(hit.call(me, foe, UnitType.is_ranged(uid), false, steps)) \
		* float(Abil.attacks_per_turn(uid, false))
	var v: float = worth(foe, d)
	var rest: Dictionary = _after(foe, d)
	if int(rest["count"]) > 0 and not Fx.blocks_turn(foe) \
			and Abil.retaliation_allowed(fid, uid,
				int(foe.get("retaliations", 0)), Fx.extra_retaliations(foe)):
		var back: float = 0.5 * float(hit.call(rest, me,
			UnitType.is_ranged(fid), false, 0))
		v -= worth(me, back) * LOSS_WEIGHT
	return v


# Der beste Zug:
#   {"do": "shoot", "foe": Stapel}
#   {"do": "melee", "foe": Stapel, "cell": Feld}
#   {"do": "move", "cell": Feld}      nur ruecken
#   {"do": "wait"}                     spaeter in der Runde
#   {"do": "hold"}                     stehen bleiben
#   {"do": "march", "foe": Stapel}    auf ihn zu (Weg sucht der Screen)
static func choose(me: Dictionary, foes: Array, dist: Dictionary,
		reach_now: int, round_no: int, behind_walls: bool,
		hit: Callable, line: Callable, reach: Callable) -> Dictionary:
	var pos: Vector2i = Vector2i(me["pos"])
	var alive: Array = []
	for f in foes:
		if int(f["count"]) > 0:
			alive.append(f)
	if alive.is_empty():
		return {"do": "hold"}
	var best: Dictionary = {}
	var best_v: float = -INF
	if shoots(me):
		for f in alive:
			var ln: Dictionary = line.call(pos, Vector2i(f["pos"]))
			if bool(ln["blocked"]):
				continue
			var sv: float = shot_value(me, f, ln, hit)
			if sv > best_v:
				best_v = sv
				best = {"do": "shoot", "foe": f}
		if not best.is_empty():
			return best
		# Stein vor jedem Ziel: ein Feld mit freier Sicht suchen, moeglichst
		# weit weg vom Gegner, statt mit dem Bogen in den Nahkampf zu rennen.
		var spot: Vector2i = _firing_spot(alive, dist, reach_now, line)
		if spot.x >= 0:
			return {"do": "move", "cell": spot}
	for f in alive:
		var fp: Vector2i = Vector2i(f["pos"])
		for d in SIDES:
			var c: Vector2i = fp + d
			var steps: int = int(dist.get(c, 9999))
			if c == pos:
				steps = 0
			if steps > reach_now:
				continue
			var v: float = melee_value(me, f, steps, hit)
			for g in alive:
				if not _near(c, Vector2i(g["pos"])):
					continue
				# Neben einem Schuetzen stehen halbiert dessen Schuss, neben
				# einem Nahkaempfer faengt man sich den naechsten Schlag ein.
				v += gold_of(g) * (0.05 if shoots(g) else -0.03)
			v -= float(steps) * 0.01
			if v > best_v:
				best_v = v
				best = {"do": "melee", "foe": f, "cell": c}
	if not best.is_empty() and best_v > 0.0:
		return best
	# Kein lohnender Schlag. Ein Schlag mit Verlust bleibt besser als nichts,
	# wenn der Gegner ohnehin neben uns steht.
	if not best.is_empty() and Vector2i(best["cell"]) == pos:
		return best
	# Hinter heilen Mauern wartet man, bis der Gegner kommt.
	if behind_walls:
		return {"do": "hold"}
	var goal: Dictionary = _goal(me, alive)
	if firepower(alive) <= 0.0 and round_no <= PATIENCE_ROUNDS:
		if not bool(me.get("waited", false)):
			return {"do": "wait"}
		var safe: Vector2i = _safe_step(pos, Vector2i(goal["pos"]), alive, dist,
			reach_now, reach)
		if safe.x >= 0:
			return {"do": "move", "cell": safe} if safe != pos else {"do": "hold"}
	return {"do": "march", "foe": goal}


# Was ein Status-Zauber vom Goldwert seines Ziels wert ist. Schaden und
# Wiederbeleben werden dagegen ausgerechnet.
const SPELL_SHARE := {
	"blind": 0.18, "bless": 0.12, "curse": 0.10, "prayer": 0.10,
	"stone_skin": 0.08, "weakness": 0.08, "shield": 0.07, "haste": 0.06,
	"slow": 0.05, "counterstrike": 0.05,
}


# Eile und Verlangsamen drehen seit It. 106 auch die Zugfolge um. Vor dem
# Gegner zu ziehen ist so viel wert wie ein Segen, gemessen am kleineren der
# beiden Stapel. Gebet bleibt draussen: es hebt alle zugleich.
const OVERTAKE_SHARE := 0.10


# Goldwert des wertvollsten Stapels, dessen Platz in der Zugfolge `id` auf `s`
# umdreht. `others` = die Gegenseite von `s`.
static func _overtakes(id: String, s: Dictionary, others: Array) -> float:
	if id != "haste" and id != "slow":
		return 0.0
	var before: int = UnitType.speed_of(String(s["type"])) + Fx.spd_mod(s)
	var after: int = before + (Fx.HASTE_SPD_BONUS if id == "haste" else -Fx.SLOW_SPD_MALUS)
	var best: float = 0.0
	for o in others:
		if int(o["count"]) <= 0:
			continue
		var t: int = UnitType.speed_of(String(o["type"])) + Fx.spd_mod(o)
		if (before <= t and after > t) if id == "haste" else (before >= t and after < t):
			best = maxf(best, minf(gold_of(s), gold_of(o)))
	return best


# Der lohnendste Zauber: {"spell": id, "on": Stapel} oder {} = keiner.
static func choose_spell(spells: Array, power: int, own: Array, foes: Array) -> Dictionary:
	var best: Dictionary = {}
	var best_v: float = 0.0
	for sid in spells:
		var id: String = String(sid)
		var friendly: bool = Spl.is_friendly_target(id)
		var dmg: int = Spl.damage_of(id, power)
		var back: int = Spl.revive_of(id, power)
		var st: Dictionary = Spl.status_of(id)
		var sum: float = 0.0
		for s in (own if friendly else foes):
			if int(s["count"]) <= 0:
				continue
			var v: float = 0.0
			if dmg > 0:
				v = worth(s, float(dmg) * Fx.spell_taken_factor(s, Spl.is_fire(id)))
				if Spl.is_aoe(id):
					for t in foes:
						if int(t["count"]) > 0 and _near(Vector2i(t["pos"]), Vector2i(s["pos"])):
							v += worth(t, float(dmg) * Spl.AOE_FRACTION
								* Fx.spell_taken_factor(t, Spl.is_fire(id)))
			elif back > 0:
				if Spl.undead_only(id) and not UnitType.has_ability(String(s["type"]), "undead"):
					continue
				var hp: int = UnitType.hp_of(String(s["type"]))
				var lost: int = int(s.get("count_start", 0)) * hp - hp_of(s)
				v = float(mini(back, maxi(0, lost))) / float(maxi(1, hp)) \
					* float(UnitType.cost_of(String(s["type"])))
			elif not st.is_empty() and not Fx.has(s, String(st["status"])):
				v = gold_of(s) * float(SPELL_SHARE.get(id, 0.0)) \
					+ OVERTAKE_SHARE * _overtakes(id, s, foes if friendly else own)
			if not Spl.needs_target(id):
				sum += v
				v = sum
			if v > best_v:
				best_v = v
				best = {"spell": id, "on": s}
	return best


# Fernkampfkraft einer Seite in Gold.
static func firepower(side: Array) -> float:
	var sum: float = 0.0
	for s in side:
		if int(s["count"]) > 0 and shoots(s):
			sum += gold_of(s)
	return sum


# Wohin, wenn heute niemand in Reichweite ist: zum wertvollsten Stapel je
# Feld Weg, Schuetzen bevorzugt.
static func _goal(me: Dictionary, foes: Array) -> Dictionary:
	var best: Dictionary = foes[0]
	var best_v: float = -1.0
	var pos: Vector2i = Vector2i(me["pos"])
	for f in foes:
		var fp: Vector2i = Vector2i(f["pos"])
		var way: int = maxi(1, absi(fp.x - pos.x) + absi(fp.y - pos.y))
		var v: float = gold_of(f) * (2.0 if shoots(f) else 1.0) / float(way)
		if v > best_v:
			best_v = v
			best = f
	return best


static func _firing_spot(foes: Array, dist: Dictionary, reach_now: int,
		line: Callable) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_v: float = -INF
	for k in dist.keys():
		var c: Vector2i = k
		if int(dist[c]) > reach_now:
			continue
		var sees: bool = false
		var near: int = 9999
		for f in foes:
			var fp: Vector2i = Vector2i(f["pos"])
			near = mini(near, absi(fp.x - c.x) + absi(fp.y - c.y))
			if not bool((line.call(c, fp) as Dictionary)["blocked"]):
				sees = true
		if sees and float(near) > best_v:
			best_v = float(near)
			best = c
	return best


# So weit vor, wie kein Gegner uns in seinem naechsten Zug erreicht. Wer
# zuerst zuschlaegt, bekommt nur den halben Konter zurueck. (-1,-1) = es gibt
# kein sicheres Feld.
static func _safe_step(pos: Vector2i, goal: Vector2i, foes: Array,
		dist: Dictionary, reach_now: int, reach: Callable) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d: int = 9999
	for k in dist.keys():
		var c: Vector2i = k
		if int(dist[c]) > reach_now:
			continue
		var ok: bool = true
		for f in foes:
			var fp: Vector2i = Vector2i(f["pos"])
			if absi(fp.x - c.x) + absi(fp.y - c.y) <= int(reach.call(f)) + 1:
				ok = false
				break
		if not ok:
			continue
		var d: int = absi(goal.x - c.x) + absi(goal.y - c.y)
		if d < best_d or (d == best_d and c == pos):
			best_d = d
			best = c
	return best


static func _near(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1
