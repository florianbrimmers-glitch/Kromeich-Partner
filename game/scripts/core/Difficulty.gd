extends RefCounted

# Schwierigkeit (It. 97): EIN Hebel, offen angesagt - das Goldeinkommen der
# Gegner. Alle anderen Regeln gelten fuer sie wie fuer den Spieler.
#
# Gemessen mit dem Test-Spieler (Menschen, 16 Karten, 24 Tage): bei 100 %
# gewinnt er 14, bei 150 % 6, bei 200 % 4.
#
# Rein statisch, Einbindung per preload (Android-class_name-Falle). Der
# Index steht im Spielstand: neue Stufen nur ANHAENGEN.

const LEVELS := [
	{"name": "Normal", "income": 100, "hint": "Gegner verdienen so viel wie du"},
	{"name": "Schwer", "income": 150, "hint": "Gegner verdienen die Hälfte mehr als du"},
	{"name": "Sehr schwer", "income": 200, "hint": "Gegner verdienen doppelt so viel wie du"},
]


static func clamped(level: int) -> int:
	return clampi(level, 0, LEVELS.size() - 1)


static func name_of(level: int) -> String:
	return String(LEVELS[clamped(level)]["name"])


static func hint_of(level: int) -> String:
	return String(LEVELS[clamped(level)]["hint"])


static func ai_income(gold: int, level: int) -> int:
	return gold * int(LEVELS[clamped(level)]["income"]) / 100
