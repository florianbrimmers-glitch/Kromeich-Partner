extends RefCounted

# Spielanleitung (It. 46).
#
# WARUM ES DIESE DATEI GIBT: bis It. 46 erklaerte das Spiel sich nirgends.
# Der Titelschirm hiess "MVP", der Knopf zum Spielen "Weltkarte" und der
# dritte Knopf fuehrte in ein Entwickler-Werkzeug. Wer HoMM3 nicht kennt,
# hatte keine Chance - und wer es kennt, kennt UNSERE Abweichungen nicht
# (Schonfrist bei Stadtverlust, drei Helden, Flucht kostet die Armee).
#
# DIE WICHTIGSTE REGEL AN DIESER DATEI: sie enthaelt KEINE eigenen Zahlen.
# Jede Zahl kommt als Wert herein, aus der Konstante, die sie im Spiel
# auch bestimmt. Eine Anleitung, die ihre Zahlen selbst schreibt, ist
# nach der ersten Balance-Aenderung eine Luege - dieselbe Lehre wie bei
# den Vorschau-Werkzeugen (It. 36/37), nur schlimmer, weil der SPIELER
# sie liest.
#
# Rein statisch, Einbindung per preload (Android-class_name-Falle, siehe
# Kopf von TacticalBattleScreen.gd).


# Benannter Bauplan fuer das Zahlen-Buendel. Die SCHLUESSEL leben damit an
# EINER Stelle - die Werte reicht jeder Aufrufer aus seinen eigenen
# Konstanten herein.
#
# Warum nicht hier selbst nachschlagen: dazu muesste dieses Modul den
# WorldMapScreen preloaden, und der preloadet die Anleitung - ein
# Preload-Kreis, den GDScript nicht sauber aufloest.
static func numbers(max_heroes: int, hire_gold: int, grace_days: int,
		army_slots: int, grid_cols: int, grid_rows: int, casts: int) -> Dictionary:
	return {
		"max_heroes": max_heroes,
		"hire_gold": hire_gold,
		"grace_days": grace_days,
		"army_slots": army_slots,
		"grid_cols": grid_cols,
		"grid_rows": grid_rows,
		"casts": casts,
	}


# `n` liefert die Zahlen. Fehlt eine, steht ein "?" im Text - lieber
# sichtbar unvollstaendig als still falsch.
static func _v(n: Dictionary, key: String) -> String:
	return str(n[key]) if n.has(key) else "?"


static func sections(n: Dictionary) -> Array:
	return [
		["Ziel des Spiels", "\n".join([
			"Du gewinnst, wenn keine Gegner-Fraktion mehr eine Stadt",
			"besitzt UND kein Gegner-Held mehr lebt.",
			"Neutrale Städte und Minen musst du dafür nicht einnehmen.",
		])],
		["Bewegung", "\n".join([
			"Ein Feld antippen: eine Linie zeigt den Weg und was er",
			"kostet. Nochmal antippen: der Held läuft los. Grün schafft",
			"er heute, Rot erst an den nächsten Tagen - dann läuft er so",
			"weit er kommt, und das Ziel bleibt gemerkt.",
			"Wald und Sumpf kosten mehr als Wiese; Wasser und Berge",
			"sind unpassierbar. Der Skill Wegfindung senkt den Aufschlag.",
			"Zwei Gebirgsriegel teilen die Karte. Über jeden führen zwei",
			"Pässe: einer mit Grenztor (den Schlüssel gibt der",
			"Schlüsselmeister derselben Farbe), einer mit Passwächter.",
			"Ein Schlüssel gilt für alle deine Helden. Auch die Gegner",
			"holen sich ihre Schlüssel.",
			"Auf jedem Feld steht nur eine Sache. Gebäude, Funde,",
			"Kreaturen und Helden versperren den Weg - auch für die",
			"Gegner. Wer in einem Pass steht, hält ihn.",
			"Ein Finger zieht die Karte, zwei Finger zoomen. Läuft der",
			"Held oder ein Gegner, beendet ein Tipp den Marsch sofort.",
		])],
		["Rohstoffe", "\n".join([
			"Sie stehen oben über der Karte. Gebäude kosten neben Gold",
			"auch Holz und Erz, starke Kreaturen und die Zitadelle",
			"seltene Rohstoffe.",
			"Gold bringen Städte, Minen und Truhen. Holz und Erz kommen",
			"aus Sägewerk und Erzgrube - beide liegen nahe bei deiner",
			"Burg -, aus Vorräten oder durch Tausch am Markt.",
			"Minen einmal betreten, dann liefern sie jeden Tag. Das",
			"Schild ist grün, wenn sie dir gehören.",
			"Ein Tipp auf ein Ding auf der Karte sagt, was es ist, was es",
			"bringt und wie stark seine Wache ist.",
		])],
		["Kampf", "\n".join([
			"Gitter %s x %s. Du bist links, der Gegner rechts." % [
				_v(n, "grid_cols"), _v(n, "grid_rows")],
			"Deinen Stack antippen ist nicht nötig - wer am Zug ist,",
			"leuchtet. Gegner antippen = angreifen, freies Feld = laufen.",
			"WARTEN schiebt den Stack ans Ende der Runde.",
			"Die Bilder oben zeigen, wer als Nächstes zieht: links der",
			"Aktive, Gold gehört dir, Rot dem Gegner, nach dem Strich",
			"beginnt die nächste Runde. Schnelle Truppen ziehen zuerst,",
			"EILE und VERLANGSAMEN ändern die Reihenfolge sofort.",
			"Tippe ein Bild an, um die Werte zu sehen.",
			"ZAUBER: %s pro Runde, Mana wird nicht im Kampf nachgefüllt." % _v(n, "casts"),
			"SOFORT AUSWERTEN erscheint, wenn du klar überlegen bist:",
			"deine Truppen kämpfen selbst zu Ende, ohne zu zaubern.",
			"FLIEHEN: der Held überlebt, verliert aber seine GANZE Armee.",
			"KAPITULIEREN: kostet Gold in Höhe deiner Armee, dafür",
			"bleiben die Überlebenden bei dir.",
			"Beides braucht eine eigene Stadt als Rückzugsziel, beendet",
			"den Tag des Helden - und geht NICHT, wenn du deine eigene",
			"Stadt verteidigst.",
		])],
		["Stadt", "\n".join([
			"Eine Stadt antippen: der Held läuft hin wie zu jedem Ziel.",
			"Steht er darin, öffnet ein Tipp sie. Aus der Ferne geht das",
			"mit dem Knopf STADT ÖFFNEN in der Auskunft.",
			"Gebäude antippen zum Bauen; ein gebautes Militärgebäude",
			"bietet Einheiten an. Jedes Volk nennt seine Gebäude anders.",
			"Der Vorrat wächst jede Woche nach.",
			"GARNISON: Einheiten, die die Stadt verteidigen. Steht dein",
			"Held in der Stadt, kämpft er mit.",
			"MARKT: Ressourcen gegen Gold tauschen.",
		])],
		["Helden", "\n".join([
			"Bis zu %s Helden. Anwerben in einer eigenen Stadt für" % _v(n, "max_heroes"),
			"%s Gold - die Einheiten kommen aus der Fraktion DIESER Stadt." % _v(n, "hire_gold"),
			"Einen ANDEREN eigenen Helden antippen: er wird der aktive.",
			"Steht er direkt daneben, öffnet sich statt dessen der",
			"Armee-Tausch.",
			"Ein Held trägt höchstens %s verschiedene Einheiten-Typen;" % _v(n, "army_slots"),
			"ein Stapel selbst darf beliebig groß werden.",
			"Gold gehört DIR, nicht dem Helden - alle geben aus demselben",
			"Beutel aus.",
		])],
		["Stufenaufstieg und Zauber", "\n".join([
			"Jede Stufe gibt einen Primärwert und die Wahl aus zwei",
			"Skills. Wissen hebt das Mana-Maximum, Zauberkraft die",
			"Wirkung.",
			"Neue Zauber lernt dein Held in der Magiergilde: bauen, dann",
			"in die Stadt gehen. Zweimal ausgebaut lehrt sie stärkere.",
			"Übernachtet er dort, hat er morgens volles Mana.",
			"Für die Zauber der dritten Stufe braucht er Weisheit. Auch",
			"Schreine lehren Zauber. Alle stehen im Heldenblatt.",
			"Der Zauber Stadttor wirkt auf der Karte: Knopf im",
			"Heldenblatt, bringt Held samt Armee in die nächste eigene",
			"Stadt.",
		])],
		["Niederlage", "\n".join([
			"Fällt dein letzter Held, zieht er sich mit kleiner Truppe in",
			"die nächste eigene Stadt zurück. Verloren ist erst, wenn",
			"dabei keine Stadt mehr bleibt.",
			"In der ersten Woche greift dich kein Gegner an - außer du",
			"greifst ihn zuerst an, dann schlägt er zurück. Auch die",
			"Gegner untereinander führen ab der zweiten Woche Krieg,",
			"auf SCHWER erst ab der dritten.",
			"Gegnerische Helden sammeln Erfahrung, lernen Fähigkeiten",
			"und zaubern wie du. Tippe sie an, um ihre Werte zu sehen.",
			"Verlierst du alle Städte, läuft eine Frist von %s Tagen -" % _v(n, "grace_days"),
			"erobere in der Zeit eine Stadt, geht es weiter.",
		])],
		["Schwierigkeit", "\n".join([
			"Du wählst sie bei NEUES SPIEL. Kein Gegner bekommt auf",
			"irgendeiner Stufe mehr Gold als du.",
			"LEICHT: Die Gegner lassen viel Gold liegen.",
			"NORMAL: Sie geben es aus, für größere Heere und stärkere",
			"Stadtwachen.",
			"SCHWER: Dazu lassen sie einander zwei Wochen lang in Ruhe",
			"und greifen dich schon mit kleinerem Vorsprung an.",
		])],
		["Speichern", "\n".join([
			"Am Ende jedes Tages wird automatisch gespeichert.",
			"Im Titelmenü führt FORTSETZEN zurück ins laufende Spiel.",
			"Nach Sieg oder Niederlage wird der Spielstand gelöscht.",
		])],
	]


# Ein Fliesstext aus allen Abschnitten - fuer Tests und fuer eine
# einfache Anzeige ohne eigene Ueberschriften-Logik.
static func text(n: Dictionary) -> String:
	var parts: Array = []
	for sec in sections(n):
		parts.append("%s\n%s" % [String(sec[0]), String(sec[1])])
	return "\n\n".join(parts)
