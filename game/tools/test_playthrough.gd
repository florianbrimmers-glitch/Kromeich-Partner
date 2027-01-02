extends SceneTree

# Durchspiel-Test (It. 38):
#
#   godot --headless --path game/ --script tools/test_playthrough.gd
#
# WARUM DIESE SUITE: es gab 17 Suiten und KEINE hat das Spiel gespielt.
# test_ai_smoke druckt 30 Mal "Tag beenden" - der Spieler tut dabei
# nichts: er baut nicht, rekrutiert nicht, laeuft nicht, kaempft nicht.
# Jeder Teil war einzeln geprueft, die KETTE nie:
#   Weltkarte -> Kampf-Overlay -> Callback -> Weltkarte
# Genau in dieser Kette sitzen die Fehler, die ein Spieler als
# "haengt" erlebt.
#
# Der Test spielt selbst: bauen und rekrutieren in der eigenen Stadt,
# dann zum naechsten erreichbaren Ziel laufen (Objekt, Monster, fremde
# Stadt), Kaempfe im Overlay ausspielen, Tag beenden. Danach wird
# FORTSCHRITT verlangt, nicht nur Abwesenheit von Abstuerzen.
#
# Die Kampf-Heuristik ist absichtlich dumm (angreifen was nebendran
# steht, sonst hinlaufen, sonst warten) - sie soll den Kampf ZU ENDE
# bringen, nicht gut spielen.

const MO := preload("res://scripts/core/MapObjects.gd")
const DEBUG_BATTLES := false
const MAX_TURNS := 40
const MAX_BATTLE_STEPS := 400
const MAX_ACTIONS := 12      # je Held und Tag
const FIGHT_FROM := 1.3
# Zwei Seeds fuer die CI (rund 5 s). Breiter pruefen von Hand: SEEDS auf
# [1, 42, 777, 4711, 90210, 123456] und MAX_TURNS auf 60 - so wurden die
# Fehler aus It. 38 und 39 gefunden.
#
# It. 78: von [4711, 90210] auf [42, 90210] gewechselt. Mit 44 statt 26
# Kartenobjekten sehen alle Karten anders aus, UND die KI loescht keine
# Bonus-Gebaeude mehr (sie lief vorher zu jedem Schrein und nahm ihn als
# "Schatz" von der Karte - ein Fehler, der sie zugleich bremste). Breit
# gemessen ueber acht Seeds: vorher 1 Sieg / 0 Niederlagen, nachher
# 1 Sieg / 3 Niederlagen - die KI ist zielstrebiger geworden, der
# Test-Spieler nicht. 4711 gewinnt der Test-Spieler nicht mehr, 42 schon.
#
# It. 94: auf [2, 1]. Gegner stecken nicht mehr fest und kommen nach einer
# Niederlage wieder; der Test-Spieler kauft dafuer richtig ein. 2 gewinnt er,
# auf 1 wird er mehrfach angegriffen.
#
# It. 99: auf [2, 4]. Die Gegner verkaufen Ueberschuss am Markt und kaufen
# damit Truppen; breit gemessen (12 Seeds) gewinnt der Test-Spieler noch 4, 5
# und 7. Auf 4 siegt er, auf 2 wird er ueberrannt - beide Enden sind dabei.
#
# It. 100: auf [2, 13]. Mit der Magiergilde (16 Karten: 3 Siege, 4 offen, 9
# Niederlagen; der klueger marschierende Mess-Spieler steht 15 zu 9). 13
# gewinnt er mit und ohne Gilde.
# It. 101: [2, 4] - lockere Aufstellung im Kampf, 13 geht seitdem verloren.
# It. 114: [13, 2]. Kluegere Gegner und gesperrte Felder; von 18 Karten
# gewinnt dieser schlechte Kaempfer noch 8, 9 und 13.
const SEEDS := [13, 2]

# Ein DRITTER Durchgang mit eingeschalteter raeumlicher Ansicht (It. 60).
# Er beweist, was kein Standbild beweisen kann: dass sich das Spiel in 3D
# auch spielen laesst - Tipp auf ein Feld, Kampf, Rueckkehr zur Karte.
# Derselbe Seed wie der erste Durchgang, damit ein Unterschied im Ergebnis
# nur an der Ansicht liegen kann.
const SEED_3D := 13

var _fails: int = 0
var _done: Array = []
# Ergebnisse aus dem Kampf-Signal. Feld, nicht lokal: GDScript-Lambdas
# fangen Locals als KOPIE (Lehrgeld aus It. 23).
var _battles: int = 0
var _battle_wins: int = 0
var _outcomes: Array = []
# Flucht/Kapitulation (It. 42) - kein Sieg, aber auch keine Niederlage.
var _retreats: int = 0
var _tot_retreats: int = 0
var _deadlocks: Array = []
# Kaempfe, die die KI angefangen hat (Pflichtkampf gegen den Helden ODER
# Verteidigung der eigenen Stadt). Hiess zuerst _defense_battles - das war
# falsch beschriftet, und die Zahl hat mich in die Irre gefuehrt: ich hielt
# einen Pflichtkampf gegen einen KI-Helden fuer einen Stadtangriff.
var _ai_initiated: int = 0
# Summen ueber ALLE Seeds. Einzelne Durchlaeufe duerfen unglueklich
# laufen - ein dummer Test-Spieler darf verlieren. Was NICHT passieren
# darf: dass ueberhaupt kein Kampf gewinnbar ist (genau das war der
# Zustand, den It. 38 aufgedeckt hat).
var _tot_battles: int = 0
var _tot_wins: int = 0
var _tot_xp: int = 0
var _tot_ai: int = 0
# Seeds, die wirklich GEWONNEN wurden (It. 45).
var _tot_games_won: int = 0

# Ergebnis des ZULETZT gespielten Durchgangs - fuer den Vergleich zwischen
# flacher und raeumlicher Ansicht (It. 60).
var _turns_last: int = 0
var _turns_by_seed: Dictionary = {}
var _xp_last: int = 0


func _init() -> void:
	# Breiter pruefen von Hand: SEEDS=1,42,777 in der Umgebung.
	var seeds: Array = SEEDS
	if OS.get_environment("SEEDS") != "":
		seeds = Array(OS.get_environment("SEEDS").split(","))
	for sd in seeds:
		await _play(int(sd))
	# Der Vergleichswert ist der Durchgang MIT DEMSELBEN SEED, nicht der
	# zuletzt gespielte. Der erste Anlauf verglich 4711 in 3D gegen 90210
	# flach und war zurecht rot - der Test hat sich selbst widerlegt.
	var flat_turns: int = int(_turns_by_seed.get(SEED_3D, -1))
	await _play(SEED_3D, true)
	_check(_battles > 0,
		"in der raeumlichen Ansicht wurde gekaempft (%d Kaempfe)" % _battles)
	# Der Durchgang muss nicht Zug fuer Zug gleich verlaufen - die Ansicht
	# aendert nichts an der Logik, aber der Tipp landet ueber den Strahl auf
	# demselben Feld, also SOLLTE er es. Weicht er ab, ist das ein Befund
	# und kein Rauschen.
	_check(_turns_last == flat_turns,
		"gleich viele Zuege wie im flachen Durchgang (%d vs %d)"
			% [_turns_last, flat_turns])
	_test_totals()
	_test_marks()

	print("")
	if _fails == 0:
		print("Durchspiel-Tests: ALLE CHECKS GRUEN")
		quit(0)
	else:
		print("Durchspiel-Tests: %d CHECK(S) ROT" % _fails)
		quit(1)


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
	print(("[OK]   " if cond else "[FAIL] ") + msg)


# Die eigentliche Aussage der Suite, ueber alle Seeds zusammen.
func _test_totals() -> void:
	print("")
	print("== Summe ueber alle Seeds ==")
	print("        %d Kaempfe, %d gewonnen, %d XP, %d von der KI angefangen"
		% [_tot_battles, _tot_wins, _tot_xp, _tot_ai])
	_check(_tot_battles > 0, "es wurde ueberhaupt gekaempft (%d)" % _tot_battles)
	# DAS ist der Kern: Kaempfe muessen gewinnbar sein. Vor der Korrektur
	# der Prognose (Gold statt Stueckzahl) gewann der Test-Spieler NULL
	# Kaempfe, weil die Karte aussichtslose Kaempfe als machbar anzeigte.
	_check(_tot_wins > 0, "Kaempfe sind gewinnbar (%d von %d gewonnen)"
		% [_tot_wins, _tot_battles])
	# Gegner, die nie angreifen, sind Kulisse (Rueckmeldung zu It. 93: "gar
	# nicht angegriffen" bis Tag 14).
	_check(_tot_ai > 0, "die Gegner greifen von sich aus an (%d Mal)" % _tot_ai)
	_check(_tot_xp > 0, "der Held hat XP verdient (%d)" % _tot_xp)
	# DIE END-ZU-ENDE-EIGENSCHAFT: das Spiel ist GEWINNBAR, und zwar ueber
	# die echte Kette - erobern, KI-Helden schlagen, Siegprüfung am
	# Tagesende, Sieg-Panel. Keine Suite hat das vorher geprueft; bis It. 45
	# lief kein einziger Durchlauf jemals in einen Sieg, und niemand haette
	# gemerkt, wenn er unerreichbar geworden waere.
	#
	# In den SUMMEN und nicht pro Seed, aus demselben Grund wie "es wurde
	# gekaempft": ob ein einzelner Seed gewinnbar ist, haengt an der
	# Kartenverteilung. Wird das hier rot, ist die Frage nicht "welcher
	# Seed", sondern "kann man das Spiel noch beenden".
	_check(_tot_games_won > 0,
		"mindestens ein Spiel wurde GEWONNEN (%d von %d Seeds)"
		% [_tot_games_won, SEEDS.size()])
	_done.append("_test_totals")


func _test_marks() -> void:
	# Eigene Marke ZUERST: der erste Anlauf setzte sie am Ende und der
	# Check darueber sah sie deshalb nie - die Suite war rot, obwohl alles
	# gelaufen war. Ein Pruefer, der sich selbst nicht bestehen kann, ist
	# kaputt.
	_done.append("_test_marks")
	var missing: Array = []
	for m in get_method_list():
		var mn: String = String(m["name"])
		if mn.begins_with("_test") and not _done.has(mn):
			missing.append(mn)
	_check(missing.is_empty(),
		"jede Test-Funktion lief bis zum Ende durch (abgebrochen: %s)" % str(missing))


# --- ein Durchlauf ---------------------------------------------------------

func _play(seed_value: int, in_3d: bool = false) -> void:
	print("")
	print("== Durchspielen, Seed %d ==" % seed_value)
	var scene := load("res://scenes/WorldMap.tscn") as PackedScene
	var wm = scene.instantiate()
	root.add_child(wm)
	await process_frame
	wm.call("_start", seed_value, 1)
	await process_frame
	wm.set("walk_step_sec", 0.0)
	if not in_3d:
		wm.call("_toggle_view3d")
	else:
		# Zwei Bilder, damit Kamera und Aufbau stehen: der Tipp wird
		# danach ueber den Strahl der Kamera zurueckgerechnet.
		await process_frame
		await process_frame
		print("        (raeumliche Ansicht aktiv)")

	# Gold liegt seit M13a im Spieler-Beutel, nicht im Helden.
	var purse: Wallet = wm.get("_purse")
	var gold0: int = purse.get_amount("gold")
	# XP und Armee werden ueber ALLE Helden summiert und JEDES MAL frisch
	# aus wm gelesen. Ein am Anfang gemerktes Hero-Objekt waere ein Fehler:
	# faellt gerade dieser Held, ist er aus _heroes verschwunden und der
	# Test wuerde die Zahlen einer Leiche vergleichen (M13b).
	var xp0: int = _total_xp(wm)
	var army0: int = _total_army(wm)
	var fog0: int = _explored(wm)
	var own0: int = _own_cities(wm)
	_battles = 0
	_battle_wins = 0
	_outcomes.clear()
	_retreats = 0
	_ai_initiated = 0
	# Pro Seed leeren: sonst schleppt der Bericht die Meldungen des
	# vorherigen Seeds mit und man sucht den Fehler an der falschen Stelle.
	_deadlocks.clear()

	var turns_played: int = 0
	for t in range(MAX_TURNS):
		if bool(wm.get("_game_won")) or bool(wm.get("_game_lost")):
			break
		# JEDER Held zieht, nicht immer derselbe: _hero_acts arbeitet
		# am aktiven Helden, also wird ueber die Liste rotiert. Genau das
		# deckt den Weg auf, den ein Spieler mit drei Helden geht - und
		# _switch_hero ist der Pfad, der die Reichweite neu rechnet.
		for hi in range((wm.get("_heroes") as Array).size()):
			if bool(wm.get("_game_won")) or bool(wm.get("_game_lost")):
				break
			# Die Liste kann WAEHREND der Runde kuerzer werden: faellt ein
			# Held im Kampf, verschwindet er sofort. Darum jedes Mal neu
			# gegen die aktuelle Groesse pruefen.
			if hi >= (wm.get("_heroes") as Array).size():
				break
			wm.call("_switch_hero", hi)
			for _k in range(MAX_ACTIONS):
				if bool(wm._game_won) or bool(wm._game_lost) or hi >= wm._heroes.size():
					break
				_manage_city(wm)
				if hi >= wm._heroes.size():
					break
				wm._switch_hero(hi)
				var h: Hero = wm._hero
				var mp0: int = h.mp
				var pos0: Vector2i = h.position
				await _hero_acts(wm, seed_value, t)
				if wm._hero != h or (h.mp == mp0 and h.position == pos0):
					break
		if bool(wm.get("_game_won")) or bool(wm.get("_game_lost")):
			break
		wm.call("_on_end_turn")
		await process_frame
		# WICHTIG: auch NACH dem Tagesende nachsehen. Greift eine KI eine
		# eigene Stadt an, oeffnet der Weltkarten-Screen einen
		# Verteidigungskampf und suspendiert die KI-Phase, bis der Spieler
		# ihn ausgespielt hat (M9b). Ohne diesen Aufruf blieb das Overlay
		# stehen, die Stadt fiel und das Spiel war verloren - und genau
		# dieser Pfad war in keiner Suite abgedeckt.
		var before: int = _battles
		await _resolve_overlay(wm, seed_value, t)
		if _battles > before:
			_ai_initiated += 1
		turns_played += 1
		_turns_last = turns_played
		if not in_3d:
			_turns_by_seed[seed_value] = turns_played

	var won: bool = bool(wm.get("_game_won"))
	var lost: bool = bool(wm.get("_game_lost"))
	print("        %d Zuege, %d Kaempfe (%d gewonnen: %s), Ausgang: %s"
		% [turns_played, _battles, _battle_wins, str(_outcomes),
			"Sieg" if won else ("Niederlage" if lost else "laeuft")])
	# Endstand der Gegenseite: die eine Zahl, die sagt, ob das Spiel noch
	# offen ist. Der Sieg braucht 0 Staedte UND 0 Helden bei der KI.
	var ai_cities: int = 0
	var ai_heroes: int = 0
	var ai_power: int = 0
	for c9 in (wm.get("_cities") as Array):
		if int(c9["owner"]) > 0:
			ai_cities += 1
	for e9 in (wm.get("_enemies") as Array):
		if e9["hero"] != null:
			ai_heroes += 1
			ai_power += int(wm.call("_threat_gold", (e9["hero"] as Hero).army))
	var own_power: int = 0
	for h9 in (wm.get("_heroes") as Array):
		own_power += int(wm.call("_threat_gold", (h9 as Hero).army))
	print("        KI-Rest: %d Staedte, %d Helden (%d G) - eigene Helden %d G"
		% [ai_cities, ai_heroes, ai_power, own_power])
	print("        davon %d von der KI angefangen (Stadtangriff oder Ueberfall), %d Mal ausgewichen"
		% [_ai_initiated, _retreats])

	# 1. Die Kette darf nicht haengen: jeder Zug muss durchgelaufen sein.
	_check(turns_played >= MAX_TURNS or won or lost,
		"alle %d Zuege gespielt oder Spiel entschieden (waren %d)"
		% [MAX_TURNS, turns_played])
	_check(_deadlocks.is_empty(),
		"kein Kampf blieb offen haengen (%s)" % str(_deadlocks))

	# 2. FORTSCHRITT. Ein Spiel, in dem nach 40 Zuegen nichts passiert
	#    ist, ist kaputt - auch wenn es nicht abstuerzt.
	var gold1: int = purse.get_amount("gold")
	var xp1: int = _total_xp(wm)
	var fog1: int = _explored(wm)
	print("        Gold %d -> %d, XP %d -> %d, Armee %d -> %d, erkundet %d -> %d, Staedte %d -> %d, Helden %d"
		% [gold0, gold1, xp0, xp1, army0, _total_army(wm),
			fog0, fog1, own0, _own_cities(wm), (wm.get("_heroes") as Array).size()])
	# Pro Seed nur das, was IMMER gelten muss: die Wirtschaft laeuft und
	# die Karte wird aufgedeckt. Beides haengt nicht am Kampfglueck.
	# Vermoegen statt Kasse (It. 98): wer sein Gold in Truppen steckt, steht mit
	# leerer Kasse und sieben Staedten da - und hat gewonnen.
	var wealth: int = gold1
	for wh in wm.get("_heroes"):
		wealth += int(wm._threat_gold(wh.army))
	# Wer verloren hat, besitzt nichts mehr - dann sagt die Zahl nichts ueber
	# die Wirtschaft (It. 99).
	_check(lost or wealth > gold0, "Gold samt Truppen ist gewachsen (%d -> %d)" % [gold0, wealth])
	_check(fog1 > fog0, "Karte wurde erkundet (%d -> %d Felder)" % [fog0, fog1])
	# "es wurde gekaempft" steht in den Summen, NICHT hier: weicht der
	# Test-Spieler ueberlegenen KI-Helden aus, kann ein einzelner Seed
	# voellig friedlich verlaufen (im breiten Lauf war Seed 777 so). Eine
	# Pruefung, die von der Kartenverteilung abhaengt, wird sonst irgendwann
	# rot ohne dass etwas kaputt ist.
	_tot_battles += _battles
	_tot_wins += _battle_wins
	_tot_xp += (xp1 - xp0)
	_tot_ai += _ai_initiated
	if won:
		_tot_games_won += 1
	_tot_retreats += _retreats

	wm.queue_free()
	await process_frame


func _stack_text(stacks: Array) -> String:
	var parts: Array = []
	for st in stacks:
		parts.append("%dx%s" % [int(st["count"]), String(st["type"])])
	return "[" + ", ".join(parts) + "]"


# Goldwert einer Stack-Liste des Kampf-Screens. Gold ist das Mass fuer
# Kampfkraft (It. 38), nicht die Kopfzahl.
func _stack_gold(stacks: Array) -> int:
	var n: int = 0
	for st in stacks:
		n += UnitType.cost_of(String(st["type"])) * int(st["count"])
	return n


# Gibt es in dieser Stadt etwas zu rekrutieren, das der Spieler bezahlen
# kann? Genau die Frage, die einen Heimweg lohnend macht.
func _has_affordable_recruit(wm, city: Dictionary) -> bool:
	var purse: Wallet = wm.get("_purse")
	var pools: Dictionary = city.get("pools", {}) as Dictionary
	for uid in pools.keys():
		if int(pools[uid]) <= 0:
			continue
		if purse.can_afford(UnitType.cost_dict_of(String(uid))):
			return true
	return false


# Summen ueber alle lebenden Helden des Spielers.
func _total_xp(wm) -> int:
	var n: int = 0
	for h in (wm.get("_heroes") as Array):
		n += int((h as Hero).xp)
	return n


func _total_army(wm) -> int:
	var n: int = 0
	for h in (wm.get("_heroes") as Array):
		n += int((h as Hero).total_count())
	return n


# Bauen und rekrutieren, wenn der Held auf einer eigenen Stadt steht.
func _manage_city(wm) -> void:
	var hero = wm.get("_hero")
	var idx: int = int(wm.call("_city_at", hero.position))
	if idx < 0 or int((wm.get("_cities") as Array)[idx]["owner"]) != int(wm.get("OWNER_HERO")):
		return
	# Der Reihe nach alles kaufen, was geht - _buy_building prueft selbst
	# Kosten und Voraussetzungen.
	var blds: Array = wm.get("BUILDINGS")
	for b in range(blds.size()):
		if String(blds[b]["id"]) != "gilde":
			wm.call("_buy_building", idx, b)
	# Rekrutieren: alles, was der Pool hergibt.
	var city: Dictionary = (wm.get("_cities") as Array)[idx]
	var pools: Dictionary = city.get("pools", {}) as Dictionary
	for uid in pools.keys():
		# ALLES kaufen, was Gold und Nachwuchs hergeben, wie ein Mensch. Bis
		# It. 94 kaufte der Test-Spieler EINE Einheit je Sorte und Besuch -
		# gegen Gegner, die nicht mehr feststecken, war das kein Spieler.
		for k in range(int(pools[uid])):
			var had: int = int(pools[uid])
			wm.call("_recruit_unit", idx, String(uid))
			if int(pools[uid]) == had:
				break
	# Die Gilde (und ihr Ausbau) NACH den Truppen, mit dem, was uebrig ist
	# (It. 100). Vor ihnen gekauft, kostete sie den Test-Spieler das Heer.
	if (wm.get("_purse") as Wallet).get_amount("gold") >= 2500:
		for b in range(blds.size()):
			if String(blds[b]["id"]) == "gilde":
				wm.call("_buy_building", idx, b)
	# Held anwerben, wenn Gold und Platz da sind (M13b). Damit laeuft der
	# Mehr-Helden-Pfad durch die ECHTE Zugkette - test_multi_hero prueft
	# ihn nur isoliert. _on_hire_hero liest die Stadt aus _selected_city,
	# genau wie der Knopf im Stadtschirm.
	var purse: Wallet = wm.get("_purse")
	if purse.can_afford(wm.get("HERO_HIRE_COST") as Dictionary) \
			and (wm.get("_heroes") as Array).size() < int(wm.get("MAX_HEROES")):
		var keep: int = int(wm.get("_selected_city"))
		wm.set("_selected_city", idx)
		wm.call("_on_hire_hero")
		wm.set("_selected_city", keep)
	# GARNISON MITNEHMEN (It. 45). Was in der Stadt steht, kaempft nicht -
	# und der Langlauf hat gezeigt, was das kostet: der Test-Spieler stand
	# nach 200 Zuegen mit 406 Einheiten da, aber sein aktiver Held trug nur
	# 3920 Gold davon; gegen einen KI-Helden mit 6295 kam er damit nie auf
	# den doppelten Vorsprung, den er fuer einen Angriff verlangt. Ein
	# Mensch sammelt fuer den Schlussangriff ein - also tut der Test es
	# auch, ueber den ECHTEN Weg (_move_garrison).
	#
	# ARBEITSTEILUNG (It. 45): Held 0 ist die HAUPTARMEE und nimmt alles
	# mit, was in der Stadt steht. Die anderen legen ihre Truppen dort ab.
	# Damit sammelt sich die Kraft an einem Ort, statt sich auf drei
	# gleich schwache Helden zu verteilen - der Langlauf hatte 75.800 Gold
	# Armee, aber nur 3.920 davon beim aktiven Helden, und griff deshalb
	# einen KI-Helden mit 6.295 nie an.
	#
	# Beides laeuft ueber den ECHTEN Weg (_move_garrison), damit der Test
	# den Umschlag prueft, den der Spieler auch benutzt.
	var gar: Dictionary = (city.get("garrison_army", {}) as Dictionary).duplicate()
	if int(wm.get("_active_hero")) == 0:
		for guid in gar.keys():
			wm.call("_move_garrison", idx, String(guid), false, true)
	else:
		var own: Dictionary = (wm.get("_hero").army as Dictionary).duplicate()
		for huid in own.keys():
			wm.call("_move_garrison", idx, String(huid), true, true)



# Kampfkraft eines Gegner-Helden, samt Stadtwache, wenn er zu Hause steht.
func _foe_power(wm, e) -> int:
	var ci: int = wm._city_at(e.hero.position)
	return wm._hero_power(e.hero, int(e.owner_id)) \
		+ (0 if ci < 0 else wm._threat_gold(wm._cities[ci].get("garrison_army", {})))


# EINE Aktion des Helden, wie ein flotter Mensch sie waehlt (It. 96): Staedte
# und Gegner zuerst, Minen und Schaetze am Weg, Kaempfe ab 1,3-fachem
# Vorsprung. Der Vorgaenger lief EIN Ziel am Tag an; gegen Gegner, die ihren
# ganzen Tag nutzen, verlor er - und er war so langsam, dass er nie zeigte, wie
# leicht das Spiel fuer einen echten Spieler war.
func _hero_acts(wm, sd, t) -> void:
	var h = wm._hero; var costs = wm._costs; var eff = wm._player_gold_power()
	var best = 1 << 30; var goal = Vector2i(-1, -1)
	var c_list = []
	for c in wm._cities:
		if int(c.owner) != 0: c_list.append([c.pos, 80 if int(c.owner) > 0 else 50, wm._threat_gold(c.get("garrison_army", {}))])
		elif c.pos != h.position:
			var worth = 0
			for u in c.pools: if wm._purse.can_afford(UnitType.cost_dict_of(String(u))): worth += int(c.pools[u]) * UnitType.cost_of(String(u))
			worth = mini(worth, wm._purse.get_amount("gold")) + (wm._threat_gold(c.get("garrison_army", {})) if wm._active_hero == 0 else 0)
			if worth > maxi(1200, eff / 3): c_list.append([c.pos, 30, 0])
	for e in wm._enemies:
		if e.hero != null and wm._fog_get(wm._fog_player, e.hero.position) == 2: c_list.append([e.hero.position, 70, _foe_power(wm, e)])
	for o in wm._objects:
		var k = int(o.kind)
		if k == wm.OBJECT_MINE:
			if int(o.get("owner", -1)) != 0: c_list.append([o.pos, 25, _threat_at(wm, o.pos)])
		elif k == wm.OBJECT_TREASURE or k == wm.OBJECT_PILE or MO.is_pickup(k): c_list.append([o.pos, 12, _threat_at(wm, o.pos)])
	for m in wm._monsters: c_list.append([m.pos, 5, _threat_at(wm, m.pos)])
	for c in c_list:
		var p = c[0]
		if p == h.position or not costs.has(p) or wm._hero_index_at(p) >= 0: continue
		if wm._fog_get(wm._fog_player, p) == 0: continue
		if c[2] > 0 and eff < c[2] * FIGHT_FROM: continue
		var r = int(costs[p]) - c[1]
		if r < best: best = r; goal = p
	if goal.x < 0:
		for p in costs:
			if wm._fog_get(wm._fog_player, p) == 0 and int(costs[p]) < best: best = int(costs[p]); goal = p
	if goal.x < 0: return
	var tgt = goal
	if int(costs[goal]) > h.mp: tgt = _step_towards(wm, costs, h, goal, eff, 1.0)
	if tgt.x < 0 or tgt == h.position: return
	var pos = wm._pixel_of_tile(tgt)
	wm._handle_tap(pos)
	if wm._plan_target() == tgt: wm._handle_tap(pos)
	await process_frame
	await _resolve_overlay(wm, sd, t)
	for pnl in [wm._hero_panel, wm._xchg_panel, wm._art_panel]: if pnl != null: pnl.visible = false


# Ein Tagesmarsch in Richtung `goal`: das erreichbare Feld, das dem Ziel am
# naechsten liegt. Greedy, aber die Karte ist offen genug - und es ist
# derselbe Griff, den der Kampf-Test fuer die Annaeherung benutzt.
func _step_towards(wm, costs: Dictionary, hero, goal: Vector2i,
		eff: int, safe: float) -> Vector2i:
	var here: Vector2i = hero.position
	# Erst den ECHTEN Weg probieren: vom Ziel rueckwaerts immer zum
	# billigsten Nachbarn, bis das Feld in Tagesreichweite liegt. Die
	# Luftlinie allein liess den Test-Spieler in Sackgassen stehen (It. 78:
	# 33 Zuege in einer Kartenecke, weil der Ausgang erst "weg vom Ziel"
	# fuehrte).
	if costs.has(goal):
		var cur: Vector2i = goal
		var guard_n: int = 0
		while int(costs[cur]) > int(hero.mp) and guard_n < 200:
			guard_n += 1
			var nxt: Vector2i = cur
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var q: Vector2i = cur + (d as Vector2i)
				if costs.has(q) and int(costs[q]) < int(costs[nxt]):
					nxt = q
			if nxt == cur:
				break
			cur = nxt
		if cur != here and int(costs[cur]) <= int(hero.mp) \
				and int(wm.call("_hero_index_at", cur)) < 0 \
				and not _ai_hero_danger(wm, cur, eff, safe):
			return cur
	var best_cell := Vector2i(-1, -1)
	var best_d: int = absi(here.x - goal.x) + absi(here.y - goal.y)
	for cell in costs.keys():
		var cv: Vector2i = cell
		if cv == here or int(costs[cv]) > int(hero.mp):
			continue
		# Nicht auf einen eigenen Helden treten: dort oeffnet der Tap den
		# Armee-Tausch (It. 44) statt zu laufen.
		if int(wm.call("_hero_index_at", cv)) >= 0:
			continue
		# UND die Gefahren-Regel gilt auch auf dem Marsch. Der erste Anlauf
		# hat sie nur bei der Zielwahl geprueft: der Test-Spieler marschierte
		# dem KI-Helden vor die Fuesse, kapitulierte, marschierte wieder hin
		# - 161 Kapitulationen in 200 Zuegen. Eine Regel, die nur an einer
		# von zwei Stellen gilt, gilt nicht.
		if _ai_hero_danger(wm, cv, eff, safe):
			continue
		var d: int = absi(cv.x - goal.x) + absi(cv.y - goal.y)
		if d < best_d:
			best_d = d
			best_cell = cv
	return best_cell


# Sucht ein offenes Kampf-Overlay und spielt es aus. Genau hier wuerde
# ein Bruch in der Kette Weltkarte -> Kampf -> Callback auffallen: das
# Overlay bliebe stehen und der naechste Zug prallte ab.
func _resolve_overlay(wm, seed_value: int, turn: int) -> void:
	var bs = _find_overlay(wm)
	if bs == null:
		return
	_battles += 1
	bs.fx_speed = 0.0
	# Ausgang aus dem SIGNAL nehmen, nicht aus dem Zustand danach: der
	# Weltkarten-Trichter raeumt das Overlay bei JEDEM Ausgang ab (Sieg,
	# Niederlage, Flucht), also ist der Knoten hinterher weg. Der erste
	# Anlauf zaehlte deshalb 0 Siege, auch wenn welche dabei waren.
	bs.battle_finished.connect(_on_battle_done)
	# AUSSICHTSLOS? Dann raus (It. 42). Genau dafuer gibt es Flucht und
	# Kapitulation: der Pflichtkampf gegen einen ueberlegenen KI-Helden hat
	# vorher in 3 von 6 Seeds das Spiel in Woche 1 beendet. Kapitulieren
	# ist die bessere Wahl (die Armee bleibt), Fliehen der Notausgang.
	var own_gold: int = _stack_gold(bs.get("_p_stacks"))
	var foe_gold: int = _stack_gold(bs.get("_e_stacks"))
	var safe: float = float(wm.get("THREAT_SAFE_FACTOR"))
	if DEBUG_BATTLES:
		print("        [Kampf] eigen=%d G %s  gegner=%d G %s  flucht=%s/kap=%s"
			% [own_gold, _stack_text(bs.get("_p_stacks")),
				foe_gold, _stack_text(bs.get("_e_stacks")),
				str(bs.get("_allow_flee")), str(bs.get("_allow_surrender"))])
	if foe_gold > int(float(own_gold) * safe):
		if bool(bs.get("_allow_surrender")):
			bs.call("_on_surrender")
			_retreats += 1
			await process_frame
			return
		if bool(bs.get("_allow_flee")):
			bs.call("_on_flee")
			_retreats += 1
			await process_frame
			return
	# AUFSTELLUNGSPHASE (Taktik, M7 Teil 2). Ohne diesen Aufruf steht der
	# Kampf still: sobald der Held den Skill hat, oeffnet JEDER Kampf in
	# der Aufstellung und wartet auf "Kampf beginnen". Der Test hat
	# stattdessen 400 Mal versucht anzugreifen und den Kampf als
	# haengengeblieben gemeldet - Runde 1, beide Armeen vollzaehlig. Die
	# Aufstellung selbst wird nicht genutzt (Standardposition reicht), aber
	# die Phase MUSS beendet werden.
	if bool(bs.get("_tactics_phase")):
		bs.call("_end_tactics")
		await process_frame
	var steps: int = 0
	# is_instance_valid ist Pflicht: verliert der Spieler, raeumt der
	# Weltkarten-Screen das Overlay im Callback ab (Niederlage-Panel), und
	# der naechste Zugriff auf den freien Knoten laesst Godot mit
	# Signal 11 abstuerzen. Der erste Anlauf dieses Tests tat genau das.
	while is_instance_valid(bs) and not bool(bs.get("_finished")) \
			and steps < MAX_BATTLE_STEPS:
		steps += 1
		var order: Array = bs.get("_turn_order")
		var slot: int = int(bs.get("_active_slot"))
		if order.is_empty() or slot >= order.size():
			bs.call("_next_round")
			continue
		if int(order[slot]["side"]) != 0:
			# KI ist dran - der Screen zieht selbst weiter; passiert nur,
			# wenn die Kette haengt.
			await process_frame
			continue
		# Zustand VOR der Aktion merken. Der Screen darf eine Aktion
		# ablehnen (z.B. "Ausser Reichweite", ohne den Zug zu verbrauchen);
		# fuer einen Menschen ist das richtig, fuer eine Schleife toedlich.
		# Aendert sich nichts, wird gewartet - das verbraucht den Zug
		# garantiert.
		var before_slot: int = int(bs.get("_active_slot"))
		var before_pos: Variant = (bs.call("_active_stack") as Dictionary).get("pos", null)
		var before_round: int = int(bs.get("_round"))
		if not _player_acts(bs):
			bs.call("_on_wait")
		await process_frame
		if is_instance_valid(bs) and not bool(bs.get("_finished")) \
				and int(bs.get("_active_slot")) == before_slot \
				and int(bs.get("_round")) == before_round \
				and (bs.call("_active_stack") as Dictionary).get("pos", null) == before_pos:
			bs.call("_on_wait")
			await process_frame
	if not is_instance_valid(bs):
		# Normalfall: der Weltkarten-Trichter hat das Overlay nach dem
		# Signal abgeraeumt.
		return
	if not bool(bs.get("_finished")):
		# Mit Armeen und Runde: ohne die beiden Angaben ist ein
		# haengengebliebener Kampf nicht zu diagnostizieren (It. 42 - die
		# Meldung "Runde 1, beide Armeen vollzaehlig" war der Hinweis).
		_deadlocks.append("Seed %d Zug %d: Kampf nach %d Schritten offen (Runde %d) eigen=%s gegner=%s"
			% [seed_value, turn, steps, int(bs.get("_round")),
				_stack_text(bs.get("_p_stacks")), _stack_text(bs.get("_e_stacks"))])
		# Nicht haengen lassen: fliehen beendet den Kampf regulaer.
		bs.call("_on_flee")
		await process_frame
	await process_frame
	await process_frame


# Eine Aktion fuer den aktiven Spieler-Stack. Rueckgabe false = nichts
# gefunden (dann wartet der Aufrufer).
func _on_battle_done(result: Dictionary) -> void:
	var outcome: String = String(result.get("outcome", "?"))
	_outcomes.append(outcome)
	if outcome == "victory":
		_battle_wins += 1


func _player_acts(bs) -> bool:
	var active: Dictionary = bs.call("_active_stack")
	if active.is_empty():
		return false
	var apos: Vector2i = active["pos"]
	var e_stacks: Array = bs.get("_e_stacks")
	# 1. Schuss oder Nahkampf auf einen erreichbaren Gegner.
	for i in range(e_stacks.size()):
		var es: Dictionary = e_stacks[i]
		if int(es["count"]) <= 0:
			continue
		var epos: Vector2i = es["pos"]
		# NACHBARSCHAFT AUS DEM SCREEN, keine eigene Kopie. Der Test hatte
		# hier `abs(dx) <= 1 and abs(dy) <= 1` - also mit Diagonalen -,
		# waehrend _adj im Kampf orthogonal rechnet (|dx| + |dy| == 1). Bei
		# einem diagonal stehenden Gegner hat der Test deshalb "angreifen"
		# gesagt, der Screen "ausser Reichweite" - und der Zug wurde NICHT
		# verbraucht. Ergebnis: 400 Schleifendurchlaeufe in Runde 1 und die
		# Meldung "Kampf haengt". Dieselbe Fehlerart wie die doppelten
		# Zahlen in den Vorschau-Werkzeugen (It. 36/37).
		if bool(bs.call("_adj", apos, epos)) or bool(bs.call("_can_shoot", active)):
			bs.call("_try_attack_enemy", i)
			return true
	# 2. Sonst auf das Feld ziehen, das dem naechsten Gegner am naechsten
	#    liegt.
	var reach: Dictionary = bs.get("_reachable")
	var goal := Vector2i(-1, -1)
	var bestd: int = 1 << 30
	for i2 in range(e_stacks.size()):
		if int(e_stacks[i2]["count"]) <= 0:
			continue
		var ep: Vector2i = e_stacks[i2]["pos"]
		for cell in reach.keys():
			var cv: Vector2i = cell
			var d: int = abs(cv.x - ep.x) + abs(cv.y - ep.y)
			if d < bestd:
				bestd = d
				goal = cv
	if goal.x >= 0 and goal != apos:
		var g: Array = bs.call("_geom")
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = true
		# Derselbe Bildpunkt, den die aktive Ansicht zeigt (3D seit It. 101).
		ev.position = bs.call("_cell_center", goal, g[0], float(g[1]))
		bs.call("_on_grid_input", ev)
		return true
	return false


# Wie stark ist die Verteidigung dieses Feldes? Dieselben Zahlen, die die
# Karte in ihre Prognose-Farbe umrechnet.
# Steht ein ueberlegener KI-Held in Reichweite dieses Feldes?
func _ai_hero_danger(wm, p: Vector2i, own_gold: int, safe: float) -> bool:
	for e in (wm.get("_enemies") as Array):
		var eh = e["hero"]
		if eh == null:
			continue
		var d: int = abs(eh.position.x - p.x) + abs(eh.position.y - p.y)
		var reach: int = int(eh.max_mp) / int(wm.get("MONSTER_GOLD_PER_STRENGTH")) * 0 \
			+ 10   # rund 10 Felder pro Tag, siehe Movement.UNIT
		if d > reach:
			continue
		var g: int = int(wm.call("_army_gold", eh.army))
		if float(own_gold) < float(g) * safe:
			return true
	return false


func _threat_at(wm, p: Vector2i) -> int:
	for m in (wm.get("_monsters") as Array):
		if Vector2i(m["pos"]) == p:
			return int(wm.call("_threat_gold_of_monster", m))
	for obj in (wm.get("_objects") as Array):
		if Vector2i(obj["pos"]) == p:
			return int(wm.call("_army_gold", wm.call("_object_guard_army", obj)))
	for c in (wm.get("_cities") as Array):
		if Vector2i(c["pos"]) == p:
			return int(wm.call("_army_gold",
				c.get("garrison_army", {}) as Dictionary))
	return 0


func _find_overlay(wm):
	for ch in wm.get_children():
		if ch.has_method("set_battle") and ch.has_method("_active_stack"):
			return ch
	return null


func _explored(wm) -> int:
	var fog: Array = wm.get("_fog_player")
	var hidden: int = int(wm.get("FOG_HIDDEN"))
	var n: int = 0
	for v in fog:
		if int(v) != hidden:
			n += 1
	return n


func _own_cities(wm) -> int:
	var n: int = 0
	for c in (wm.get("_cities") as Array):
		if int(c["owner"]) == int(wm.get("OWNER_HERO")):
			n += 1
	return n
