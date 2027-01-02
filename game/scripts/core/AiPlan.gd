extends RefCounted
# Wie ein Gegner auf der Karte abwaegt (It. 98).
#
# Reine Zahlen ohne Bildschirm. Vorher ging jede KI zum NAECHSTEN Ziel - eine
# Truhe zwei Felder weiter schlug die Stadt vier Felder weiter -, verglich
# KOEPFE statt Kampfkraft und sammelte nie Erfahrung. Jetzt rechnet sie wie
# ein flotter Spieler: Weg minus Wert, und Kaempfe nach Goldwert.
#
# Kein class_name: laeuft ueber preload (Android-Regel).

# Was ein Ziel an Umweg wert ist, in Bewegungspunkten (4 = ein Feld).
const PULL := {
	"city_foe": 80, "hero": 70, "city": 50, "home": 30, "key": 20, "mine": 25,
	"bank": 25, "bonus": 16, "treasure": 12, "monster": 5,
}

# Vorsprung in Prozent, ab dem gegen Wachen, Monster und neutrale Staedte
# gekaempft wird. Gemessen: 3 von 4 Kaempfen gewonnen.
const FIGHT_MARGIN_PCT := 30

# Verlust eines Siegers: LOSS_K / Vorsprung^2, hoechstens LOSS_MAX. An echten
# Kaempfen gemessen (je 200): 1,3-fach 25 %, 1,6-fach 17 %, 2-fach 12 %,
# 3-fach 4 %.
const LOSS_K := 0.5
const LOSS_MAX := 0.3

# Ein Punkt Angriff oder Verteidigung hebt Schaden bzw. Zaehigkeit um 5 %,
# die Kampfkraft also um rund die Haelfte davon.
const STAT_POWER := 0.025

# Fertigkeiten, die der KI etwas bringen, die besten zuerst.
const SKILLS := ["offense", "armorer", "logistics", "archery", "leadership",
	"estates", "wisdom", "necromancy", "mysticism", "pathfinding", "tactics",
	"scouting"]


static func pull(kind: String) -> int:
	return int(PULL.get(kind, 0))


static func beats(mine: int, foe: int, margin_pct: int = FIGHT_MARGIN_PCT) -> bool:
	return foe <= 0 or mine * 100 >= foe * (100 + margin_pct)


# Anteil der Armee, den ein Sieg kostet (0..LOSS_MAX).
static func loss_share(mine: int, foe: int) -> float:
	if foe <= 0 or mine <= 0:
		return 0.0
	var lead: float = float(mine) / float(foe)
	return minf(LOSS_MAX, LOSS_K / (lead * lead))


# Kampfkraft einer Armee samt Werten ihres Helden.
static func power(army_gold: int, att: int, def_val: int) -> int:
	return int(round(float(army_gold)
		* (1.0 + STAT_POWER * float(maxi(0, att + def_val)))))


static func pick_skill(offer: Array) -> String:
	for s in SKILLS:
		if offer.has(s):
			return String(s)
	return String(offer[0]) if not offer.is_empty() else ""
