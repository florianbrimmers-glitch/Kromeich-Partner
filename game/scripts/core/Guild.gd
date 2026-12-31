extends RefCounted
# Magiergilde (It. 100): wo ein Held neue Zauber lernt.
#
# Bis It. 99 kannte ein Held vom ersten Tag an alles, was sein Volk ihm gibt,
# und lernte ausser an Schreinen nie etwas dazu - Weisheit war der einzige Weg
# und sagte es nicht. Jetzt hat jede Stadt eine Gilde mit drei Ausbaustufen.
#
# ANGEBOT WIRD GERECHNET, NICHT GESPEICHERT: Kartenzahl + Stadtfeld ergeben
# immer dieselbe Liste. Alte Spielstaende haben damit sofort eine Gilde, und
# im Stand steht nur die Ausbaustufe (city["guild_level"]).
#
# Stufe I lehrt nur Zauber FREMDER Schulen - die eigenen kennt der Held schon,
# und eine Gilde, die nichts Neues weiss, waere ein schlechter Witz.
#
# Kein class_name: laeuft ueber preload (Android-Regel).

const Spells := preload("res://scripts/core/HeroSpells.gd")
const DetRng := preload("res://scripts/core/DeterministicRng.gd")

const BUILDING := "gilde"
const MAX_LEVEL := 3
# Ausbaukosten der Stufen II und III; Stufe I steht in BUILDINGS.
const UPGRADE_COST := {
	2: {"gold": 1000, "wood": 5, "ore": 5, "gems": 2},
	3: {"gold": 1500, "wood": 5, "ore": 5, "crystal": 3, "sulfur": 3},
}
# Bis zu dieser Zauberstufe lehrt die Gilde jeden, darueber braucht es Weisheit.
const FREE_SPELL_LEVEL := 2


static func level_of(city: Dictionary) -> int:
	if not (city.get("buildings", []) as Array).has(BUILDING):
		return 0
	return clampi(int(city.get("guild_level", 1)), 1, MAX_LEVEL)


static func upgrade_cost(level: int) -> Dictionary:
	return UPGRADE_COST.get(level + 1, {}) as Dictionary


# Was die Gilde dieser Stadt auf jeder Stufe lehrt: drei Listen.
static func offers(map_seed: int, pos: Vector2i, faction: int) -> Array:
	var rr := DetRng.new(map_seed * 131 + pos.x * 977 + pos.y * 7919 + 11)
	var own: Array = Spells.schools_for_faction(faction)
	var by_level: Dictionary = {1: [], 2: [], 3: [], 4: []}
	for sid in Spells.IMPLEMENTED + Spells.ADVENTURE:
		var s: String = String(sid)
		var lv: int = Spells.level_of(s)
		if not by_level.has(lv):
			continue
		if lv == 1 and own.has(Spells.school_of(s)):
			continue
		# Untote erwecken nuetzt nur, wer Untote fuehrt.
		if Spells.undead_only(s) and not own.has("tod"):
			continue
		(by_level[lv] as Array).append(s)
	return [
		_draw(rr, by_level[1], 3),
		_draw(rr, by_level[2], 2),
		_draw(rr, by_level[3], 2) + _draw(rr, by_level[4], 1),
	]


static func _draw(rr, pool: Array, n: int) -> Array:
	var left: Array = pool.duplicate()
	var out: Array = []
	while out.size() < n and not left.is_empty():
		out.append(left.pop_at(rr.next_int(0, left.size() - 1)))
	return out


# Weisheit, die ein Held fuer diesen Zauber in der Gilde braucht (0 = keine).
static func wisdom_needed(spell: String) -> int:
	var lv: int = Spells.level_of(spell)
	return 0 if lv <= FREE_SPELL_LEVEL else lv - Spells.BASE_SPELL_LEVEL


# Was ein Held mit dieser Weisheit hier jetzt noch lernen kann.
static func lessons(offer: Array, level: int, known: Array, wisdom_tier: int) -> Array:
	var out: Array = []
	for i in range(mini(level, offer.size())):
		for sid in offer[i]:
			var s: String = String(sid)
			if not known.has(s) and wisdom_needed(s) <= wisdom_tier:
				out.append(s)
	return out
