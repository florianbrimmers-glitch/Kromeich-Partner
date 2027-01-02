extends Control

# Save/Load: statische Funktionen ueber preload statt Autoload-Identifier,
# damit headless Tools-Skripte (starten ohne Autoloads) die Szene laden
# koennen. Das Autoload /root/SaveManager wird nur fuer pending_load
# (Menue-Uebergabe) per get_node_or_null angesprochen.
const SaveLib := preload("res://scripts/core/SaveManager.gd")
# Helden-Skills (M7 Teil 1) per preload und ohne class_name - dieselbe
# Android-Export-Vorsicht wie bei Abilities/StatusFx im Kampf-Screen.
# Diese Schicht rechnet Skill-Stufen in Zahlen um; der Kampf-Screen
# bekommt nur Prozentwerte im Kontext und kennt keine Skills.
const Skills := preload("res://scripts/core/HeroSkills.gd")
# Zauber (M8). Loest die Formeln aus spells.json in Zahlen auf.
const Spells := preload("res://scripts/core/HeroSpells.gd")
# Wochenereignisse (M12). Leiten sich aus Seed und Wochennummer ab, es wird
# also nichts gespeichert.
const WeekFx := preload("res://scripts/core/WeekEvents.gd")
# Geraeusche (M11) ueber die statische Fassade - der Sfx-Autoload
# fehlt bei "godot --script tools/x.gd", ein direkter Aufruf wuerde
# dort zur Laufzeit scheitern und die Testfunktion abbrechen.
const Sound := preload("res://scripts/core/SfxBus.gd")
# Bewegungskosten (M7 Teil 2). EINE Tabelle fuer Karte, Pathfinder und den
# Dijkstra hier drunter; der Skill Wegfindung greift genau dort den
# Gelaende-Aufschlag ab.
const Move := preload("res://scripts/core/Movement.gd")
# Kreatur-Sprites fuers Heldenblatt (It. 29) - dieselben 28 SVGs wie im
# Kampf, aufgeloest in core/UnitArt.gd.
const UnitArt := preload("res://scripts/core/UnitArt.gd")
# Anleitung (It. 46). ManualPanel preloadet KEINEN Screen, sonst gaebe es
# hier einen Preload-Kreis.
const Artifacts := preload("res://scripts/core/Artifacts.gd")
# Abenteuer-Objekte, zweite Welle (It. 78): Katalog und reine Regeln.
const MapObj := preload("res://scripts/core/MapObjects.gd")
const MapLink := preload("res://scripts/core/MapLink.gd")
const GLog := preload("res://scripts/core/GameLog.gd")
const Manual := preload("res://scripts/core/Manual.gd")
const ManualPanel := preload("res://scripts/ui/ManualPanel.gd")
# NUR fuer die Gitter-Zahlen der Anleitung.
const TBS := preload("res://scripts/ui/TacticalBattleScreen.gd")
const Abil := preload("res://scripts/core/Abilities.gd")
const AiPlan := preload("res://scripts/core/AiPlan.gd")
const BldNames := preload("res://scripts/core/BuildingNames.gd")
const Guild := preload("res://scripts/core/Guild.gd")

# Weltkarten-Screen. Rendert eine deterministische Zufallskarte per
# _draw() und erlaubt den Helden per Tap zu bewegen. Dijkstra berechnet
# die Kosten aller erreichbaren Felder; unerreichbare werden abgedunkelt.

const MAP_WIDTH := 18
const MAP_HEIGHT := 26

const CITY_COUNT := 8
# Mindestabstand jeder Stadt zum Kartenrand in Feldern. Eine Stadt IST der
# Startpunkt des Helden, deshalb ist das keine Kosmetik.
const CITY_BORDER_MARGIN := 2
# Schonfrist ohne eigene Stadt, in Tagen (HoMM3-Regel, It. 38).
const LOSS_GRACE_DAYS := 7

# --- Helden anwerben (M13b) ----------------------------------------------
# HoMM3 laesst acht Helden zu; auf einer Handy-Karte mit 18x26 Feldern sind
# drei genug und die Oberflaeche bleibt bedienbar (Wechsel-Zeile im
# Heldenblatt, kein eigener Verwaltungsbildschirm).
const MAX_HEROES := 3
# 2500 Gold wie in der HoMM3-Taverne.
const HERO_HIRE_COST := {"gold": 2500}
# Ein angeworbener Held kommt nicht nackt: zwei Einheiten der
# Stadt-Fraktion. Ohne Truppen koennte er nur laufen und Objekte
# einsammeln, was ihn zu einem 2500 Gold teuren Boten machen wuerde.
const HERO_HIRE_UNITS := 2
const CITY_MIN_DIST := 7
const CITY_INCOME := 500
const OWNER_NEUTRAL := -1
const OWNER_HERO := 0
# Historischer Alias: OWNER_ENEMY == erste KI. Generisch wird eine KI
# ueber OWNER_AI_MIN..OWNER_AI_MAX adressiert. _is_ai_owner()/_ai_index
# kapseln die Abfrage, damit wir spaeter nicht Alle Vergleiche suchen.
const OWNER_ENEMY := 1
const OWNER_AI_MIN := 1
const OWNER_AI_MAX := 3

# Gegner-Held: Start-Werte, bewegt sich automatisch am Ende des Spielerzugs.
# Er startet mit Armee 0 und Gold 0, exakt wie der Spieler - keine
# Gratis-Resourcen. Sein Fortschritt haengt allein davon ab, was er in
# seinen Staedten baut (siehe _enemy_economy).
const ENEMY_BASE_MP := 40

# Gebaeude-Effekte
const BASE_MAX_MP := 40      # 10 Felder Flachland (Movement.UNIT = 4)
const MP_BONUS_SPAEHER := 8     # pro Spaeher in eigener Stadt (2 Felder)
const INCOME_MARKT := 200       # zusaetzlich pro Markt in eigener Stadt
const UNIT_COST := 150          # pro Einheit, benoetigt Kaserne

# Kalender (HoMM-Stil): 1 Zug = 1 Tag, 7 Tage = 1 Woche, 4 Wochen = 1
# Monat (28 Tage), 12 Monate = 1 Jahr. Anzeige im Header: "T3 W2 M1 J1".
const DAYS_PER_WEEK := 7
const WEEKS_PER_MONTH := 4
const MONTHS_PER_YEAR := 12


# Startgold: Spieler und Gegner beginnen mit diesem Betrag, damit der
# erste Zug nicht zwangslaeufig "Enter druecken und warten" ist - reicht
# genau fuer eine Kaserne (500 G).
# Reicht am ersten Tag fuer den Markt (800) ODER die Kaserne (500), nicht fuer
# beide - Wunsch des Nutzers (It. 96), gilt auch fuer die Gegner.
const STARTING_GOLD := 1000
const STARTING_UNIT_COUNT := 3

# Monster
const MONSTER_COUNT := 8
# Wandernde Monster (It. 35). Vorher war ein Monster "Staerke 1-3" und im
# Kampf 1-3 MENSCHLICHE Speertraeger - auf der Karte ein grauer Kreis mit
# Zahl. Jetzt hat jedes Monster eine echte Kreatur, deren Sprite auf der
# Karte steht und die im Kampf auch antritt.
#
# KRAFT-BUDGET IN GOLD (It. 38, korrigiert): eine Staerke entspricht
# MONSTER_GOLD_PER_STRENGTH Gold, und die Stackgroesse ergibt sich aus dem
# Preis der Kreatur. Nur Kreaturen, die EINZELN ins Budget passen (mit
# etwas Spielraum), kommen in Frage.
#
# It. 35 hat dafuer TREFFERPUNKTE genommen - das war falsch, und der
# Durchspiel-Test (It. 38) hat es aufgedeckt: der Spieler verlor in Zug 1
# seine ganze Armee an einen Kampf, den die Karte als machbar anzeigte.
# 30 HP als EIN Greif (Tier 3, Angriff 8, fliegend) schlagen 30 HP als
# drei Speertraeger (Tier 1, Angriff 4) muehelos. HP sind ueber die Tiers
# hinweg nicht vergleichbar - GOLD ist es, denn genau darauf ist die
# Balance getunt (Balance-Pass 10, data/balance_notes.md).
#
# 60 Gold = ein Speertraeger. Staerke 3 = 180 Gold entspricht also der
# Startarmee des Spielers (3 Einheiten Tier 1) - ein knapper Kampf, kein
# aussichtsloser. Teure Kreaturen fallen automatisch aus: ein Greif kostet
# 200 und passt in kein Staerke-3-Budget.
const MONSTER_GOLD_PER_STRENGTH := 60
# Spielraum bei der Kreatur-Wahl. 1.0 heisst: die Kreatur muss EINZELN ins
# Budget passen. Der erste Anlauf stand auf 1.25 - damit war ein Greif
# (200 Gold) fuer Staerke 3 (180) zulaessig, also genau der Kampf, der die
# Startarmee ausloescht. Der Test in test_new_game haelt das jetzt fest.
const MONSTER_GOLD_TOLERANCE := 1.0
const MONSTER_MAX_COUNT := 20
# Ein REGENERIERENDER Gegner darf nie als Einzelgaenger dastehen (It. 42).
#
# Der Grund ist gemessen: ein einzelnes Gespenst fuer 170 Gold hat die
# 320-Gold-Startarmee 4 von 4 Mal ausgeloescht und erst gegen 480 Gold
# verloren. Abilities.regen_hp heilt einen Anteil der max-HP der OBERSTEN
# EINHEIT - das einzelne Gespenst holt 7 von 25 HP pro Runde zurueck (28
# %), und eine kleine Armee macht weniger Schaden als das. Sie kann es
# damit GAR NICHT toeten, egal wie lange sie draufschlaegt. Bei drei
# Gespenstern gilt dieselbe Heilung fuer 75 HP, also ein Drittel so viel,
# und der Kampf ist wieder eine Frage von Kraft statt von Unbesiegbarkeit.
#
# NUR fuer Regenerierer, nicht fuer alle: der erste Anlauf hat die
# Untergrenze auf JEDE Kreatur gelegt, und prompt kostete das schwaechste
# Monster (Staerke 1, Budget 60) drei Goblins = 120 Gold - doppeltes
# Budget, und test_new_game war zu Recht rot. Der Befund war die
# Regeneration, also gehoert die Regel auch dorthin.
const MONSTER_MIN_COUNT := 3
# Kandidaten fuer wandernde Monster: bewusst aus allen vier Fraktionen,
# aber nur Kreaturen, die als Wildnis-Begegnung taugen (keine Engel,
# keine Zitadellen-Einheiten).
const MONSTER_POOL := [
	"ork_goblin", "nec_skeleton", "men_spearman", "elf_dwarf",
	"ork_wolfrider", "nec_zombie", "ork_orc", "men_archer",
	"nec_wight", "men_griffin", "elf_pegasus", "elf_archer",
]
const MONSTER_MIN_DIST := 5
const MONSTER_VICTORY_GOLD := 120

# Karten-Objekte: Goldminen (dauerhaftes Einkommen) und Schatzkisten
# (Einmal-Belohnung). Beide haben eine Wache, die vor Einnahme besiegt
# werden muss (selbe Formel wie Stadt-Wache/Monster).
const OBJECT_MINE := 0
const OBJECT_TREASURE := 1
# Ressourcen-Haufen (M3): unbewachtes/leicht bewachtes Einmal-Pickup
# einer einzelnen Ressource.
const OBJECT_PILE := 2
# Bonus-Objekte (M5). Alle unbewacht - in HoMM3 sind die Stat-Schreine
# ebenfalls frei zugaenglich; die Kosten sind die Bewegungspunkte und der
# Umweg, nicht ein Kampf.
const OBJECT_SHRINE_ATT := 3      # Soeldnerlager   -> +1 Angriff
const OBJECT_SHRINE_DEF := 4      # Wehrturm        -> +1 Verteidigung
const OBJECT_SHRINE_POWER := 5    # Sternwarte      -> +1 Zauberkraft
const OBJECT_SHRINE_KNOW := 6     # Garten          -> +1 Wissen
const OBJECT_WELL := 7            # Brunnen         -> Mana voll, 1x/Tag
const OBJECT_LEARNING := 8        # Lehrmeister     -> XP, einmalig
const OBJECT_WINDMILL := 9        # Windmuehle      -> Ressource, 1x/Woche
# Zweite Welle (It. 78), Katalog und Regeln in core/MapObjects.gd.
const OBJECT_CAMPFIRE := MapObj.CAMPFIRE
const OBJECT_ARTIFACT := MapObj.ARTIFACT
const OBJECT_WATERMILL := MapObj.WATERMILL
const OBJECT_STABLES := MapObj.STABLES
const OBJECT_OASIS := MapObj.OASIS
const OBJECT_LOOKOUT := MapObj.LOOKOUT
const OBJECT_ARENA := MapObj.ARENA
const OBJECT_FOUNTAIN := MapObj.FOUNTAIN
const OBJECT_TEMPLE := MapObj.TEMPLE
const OBJECT_TREE := MapObj.TREE
const OBJECT_WITCH_HUT := MapObj.WITCH_HUT
const OBJECT_MAGIC_SHRINE := MapObj.MAGIC_SHRINE
const OBJECT_PRISON := MapObj.PRISON
const OBJECT_TRADING_POST := MapObj.TRADING_POST
# Dritte Welle (It. 79): Behausungen und Kreaturenbanken.
const OBJECT_DWELLING := MapObj.DWELLING
const OBJECT_CRYPT := MapObj.CRYPT
const OBJECT_DWARF_TREASURY := MapObj.DWARF_TREASURY
const OBJECT_DRAGON_HOARD := MapObj.DRAGON_HOARD
# Vierte Welle (It. 80): Portale und Seherhuetten.
const OBJECT_PORTAL := MapObj.PORTAL
const OBJECT_SEER_HUT := MapObj.SEER_HUT
# Fuenfte Welle (It. 82): Paesse mit Grenztor und Schluesselmeister.
const OBJECT_BORDER_GATE := MapObj.BORDER_GATE
const OBJECT_KEYMASTER := MapObj.KEYMASTER

const MINE_COUNT := 6
const TREASURE_COUNT := 4
const PILE_COUNT := 6

# Je Bonus-Art so viele Exemplare. Die Stat-Schreine bleiben einzeln,
# damit sie sich lohnen und nicht beliebig wiederholbar wirken.
const BONUS_PLAN := {
	OBJECT_SHRINE_ATT: 1,
	OBJECT_SHRINE_DEF: 1,
	OBJECT_SHRINE_POWER: 1,
	OBJECT_SHRINE_KNOW: 1,
	OBJECT_WELL: 2,
	OBJECT_LEARNING: 2,
	OBJECT_WINDMILL: 2,
	OBJECT_CAMPFIRE: 3,
	OBJECT_ARTIFACT: 3,
	OBJECT_WATERMILL: 1,
	OBJECT_STABLES: 1,
	OBJECT_OASIS: 1,
	OBJECT_LOOKOUT: 1,
	OBJECT_ARENA: 1,
	OBJECT_FOUNTAIN: 1,
	OBJECT_TEMPLE: 1,
	OBJECT_TREE: 1,
	OBJECT_WITCH_HUT: 1,
	OBJECT_MAGIC_SHRINE: 1,
	OBJECT_PRISON: 1,
	OBJECT_TRADING_POST: 1,
	OBJECT_DWELLING: 3,
	OBJECT_CRYPT: 1,
	OBJECT_DWARF_TREASURY: 1,
	OBJECT_DRAGON_HOARD: 1,
	OBJECT_PORTAL: 4,
	OBJECT_SEER_HUT: 2,
}
# Einmalige Stat-Schreine: Art -> (Primaerwert, Anzeigename).
const SHRINE_STATS := {
	OBJECT_SHRINE_ATT: ["attack", "Söldnerlager"],
	OBJECT_SHRINE_DEF: ["defense", "Wehrturm"],
	OBJECT_SHRINE_POWER: ["spell_power", "Sternwarte"],
	OBJECT_SHRINE_KNOW: ["knowledge", "Garten der Erkenntnis"],
}
# Art -> Sprite-Name unter assets/world/objects/.
const OBJECT_SPRITES := {
	OBJECT_SHRINE_ATT: "shrine_att",
	OBJECT_SHRINE_DEF: "shrine_def",
	OBJECT_SHRINE_POWER: "shrine_power",
	OBJECT_SHRINE_KNOW: "shrine_know",
	OBJECT_WELL: "well",
	OBJECT_LEARNING: "learning",
	OBJECT_WINDMILL: "windmill",
	OBJECT_CAMPFIRE: "campfire",
	OBJECT_ARTIFACT: "artifact",
	OBJECT_WATERMILL: "watermill",
	OBJECT_STABLES: "stables",
	OBJECT_OASIS: "oasis",
	OBJECT_LOOKOUT: "lookout",
	OBJECT_ARENA: "arena",
	OBJECT_FOUNTAIN: "fountain",
	OBJECT_TEMPLE: "temple",
	OBJECT_TREE: "tree",
	OBJECT_WITCH_HUT: "witch_hut",
	OBJECT_MAGIC_SHRINE: "magic_shrine",
	OBJECT_PRISON: "prison",
	OBJECT_TRADING_POST: "trading_post",
	OBJECT_DWELLING: "dwelling",
	OBJECT_CRYPT: "crypt",
	OBJECT_DWARF_TREASURY: "dwarf_treasury",
	OBJECT_DRAGON_HOARD: "dragon_hoard",
	OBJECT_PORTAL: "portal",
	OBJECT_SEER_HUT: "seer_hut",
	OBJECT_BORDER_GATE: "border_gate",
	OBJECT_KEYMASTER: "keymaster",
}
const LEARNING_XP := 120
const WINDMILL_MIN := 3
const WINDMILL_MAX := 6
const MINE_GOLD_PER_TURN := 150
const TREASURE_GOLD_MIN := 300
const TREASURE_GOLD_MAX := 700
const OBJECT_GUARD_MIN := 2
const OBJECT_GUARD_MAX := 5
const OBJECT_MIN_DIST := 3
# Minen-Verteilung (M3): Index in dieser Liste = wievielte platzierte
# Mine. 2x Gold, je 1x Holz/Erz, 2 zufaellige Edel-Minen (Slot "rare").
const MINE_KINDS := ["gold", "gold", "wood", "ore", "rare", "rare"]
const RARE_RESOURCES := ["mercury", "sulfur", "crystal", "gems"]
# Tagesertrag je Minen-Ressource.
const MINE_YIELD := {"gold": MINE_GOLD_PER_TURN, "wood": 2, "ore": 2,
	"mercury": 1, "sulfur": 1, "crystal": 1, "gems": 1}
# Vor jeder Startburg (It. 99): erst in der Naehe suchen, dann weiter weg.
const HOME_MINES := ["wood", "ore"]
const HOME_MINE_MIN := 3
const HOME_MINE_REACH := [6, 9, 14]
# Naeher als das soll sie liegen: ein Tagesmarsch.
const HOME_MINE_NEAR := 9
# Tint-Farben fuer Haufen-Sprites und UI-Akzente je Ressource.
const RESOURCE_COLORS := {
	"gold": Color(1.0, 0.85, 0.3), "wood": Color(0.65, 0.45, 0.25),
	"ore": Color(0.62, 0.62, 0.66), "mercury": Color(0.75, 0.85, 0.95),
	"sulfur": Color(0.9, 0.85, 0.4), "crystal": Color(0.6, 0.85, 0.95),
	"gems": Color(0.85, 0.5, 0.85),
}

# Belohnung fuer Sieg ueber den Gegner-Helden (Auto-Resolve auf der Karte).
# Bewusst hoeher als ein Monster, weil er sich bewegt und zurueckschlaegt.
const ENEMY_DEFEAT_GOLD := 300
const ENEMY_DEFEAT_XP := 50

# Flucht und Kapitulation (It. 42) - die HoMM3-Tuer aus einem Kampf, den
# man nicht gewinnen kann. Der Durchspiel-Test hat gezeigt, warum sie
# fehlte: in 3 von 6 Seeds war das Spiel in Woche 1-2 vorbei, immer im
# gleichen Muster - ein KI-Held stellt den Startheld mit drei Einheiten und
# der Pflichtkampf war nicht ausschlagbar.
#
# FLUCHT ist kostenlos, kostet aber die GANZE Armee (HoMM3: der Held
# landet in der Taverne, seine Truppen sind weg). KAPITULATION kostet Gold
# in Hoehe des Armeewerts, dafuer behaelt der Held seine Truppen. Beides
# setzt eine eigene Stadt voraus - ohne Ziel gibt es kein Entkommen, und
# das ist die letzte Schlacht.
#
# Der Faktor auf den Armeewert ist die Stellschraube: 1.0 heisst "die
# Rettung kostet so viel wie die Armee neu zu kaufen".
const SURRENDER_COST_FACTOR := 1.0
const SURRENDER_COST_MIN := 250

# Stadt-Wachen: jede neutrale Stadt hat eine zufaellige Wache. Sie muss
# vor der Einnahme besiegt werden (selbe Combat-Formel wie Monster).
# Die Start-Stadt des Helden hat Garrison 0.
const GARRISON_MIN := 2
const GARRISON_MAX := 5

# Held-Progression. XP_PER_STRENGTH * Monster-Staerke = XP pro Kill.
# LEVEL_THRESHOLDS[i] ist die XP-Schwelle, um von Level i auf i+1 zu
# springen (Level 1 = Startlevel, Index 0 ungenutzt zur Klarheit).
const XP_PER_STRENGTH := 15
const LEVEL_THRESHOLDS := [0, 50, 150, 350, 700, 1200, 2000]
const LEVEL_BONUS_ARMY := 1   # sofort +1 Armee bei Level-Up
const LEVEL_BONUS_MP := 4     # +1 Feld pro Level-Up (additiv zur Basis)
# Kampfkraft-Bonus pro Level (level-1): zaehlt zur Armee im Kampf UND
# reduziert Verluste. Macht XP endlich nuetzlich: Level 3 mit 1 Armee
# schlaegt Staerke-3-Monster ohne einen einzigen Verlust.
const LEVEL_COMBAT_BONUS := 1

# Wachturm: pro eigener Stadt +1 Kampfkraft-Bonus (stapelt mit Level-Bonus).
const WACHTURM_COMBAT_BONUS := 1
# Kapelle: +XP pro Tag pro Stadt mit Kapelle.
const KAPELLE_XP_PER_TURN := 10
# Glueck im Kampf pro Kapelle (M6), gedeckelt wie in Morale.LUCK_LIMIT.
const LUCK_PER_KAPELLE := 1
const LUCK_MAX := 3
# Belagerung (M9): Pfeilturm-Schaden pro Runde, solange die Mauer steht,
# und der Faktor, mit dem eine Mauer die Garnison in der Auto-Abrechnung
# staerkt (KI-Angriffe auf Spielerstaedte laufen ohne Overlay).
const SIEGE_TOWER_DMG := 12
const SIEGE_TOWER_WACHTURM_BONUS := 8

# Monster-Aufklaerung: exakte Staerke nur sichtbar, wenn der Held in
# Manhattan-Reichweite ist. Weiter weg erscheint "?" (Info-Vorteil fuer
# Erkundung).
const MONSTER_VIEW_RANGE := 5

# Kriegsnebel: drei Stufen. HIDDEN = nie gesehen (schwarz), EXPLORED =
# schon einmal gesehen aber aktuell nicht in Sicht (gedimmt, Gelaende
# bleibt, bewegliche Einheiten nicht mehr), VISIBLE = aktuell in Sicht
# (volle Information). Sichtquellen sind Held, eigene Staedte und eigene
# Minen/Schatzfelder mit jeweils eigenem Radius (Manhattan). Der
# Ghost-Marker fuer gegnerische Helden verblasst ueber FOG_ROT_TURNS
# Zuege nach der letzten Sichtung ("Info rottet").
const FOG_HIDDEN := 0
const FOG_EXPLORED := 1
const FOG_VISIBLE := 2
const HERO_SIGHT := 6
const CITY_SIGHT := 4
const OBJECT_SIGHT := 2
const FOG_ROT_TURNS := 4

# Adaptive-KI-Parameter:
# AI_THREAT_RADIUS: Manhattan-Distanz eines feindlichen Helden zur
#   eigenen Stadt, unter der die KI defensiv umschaltet.
# AI_HUNT_SAFETY_PCT: prozentualer Vorsprung an Kampfkraft, den die KI
#   haben muss, bevor sie einen RIVALEN jagt. Fuer Wachen, Monster und
#   neutrale Staedte gilt AiPlan.FIGHT_MARGIN_PCT.
const AI_THREAT_RADIUS := 5
const AI_HUNT_SAFETY_PCT := 10
# KI etwas zurueckgedreht (It. 81). Seit die KI keine Bonus-Gebaeude mehr
# abklappert (It. 78), ist sie deutlich zielstrebiger; gemessen ueber acht
# Seeds verlor der Test-Spieler drei Partien, zwei davon in Zug 8 und 11.
# AI_GRACE_DAYS: in der ersten Woche greift die KI weder den Spieler-Helden
#   noch Spieler-Staedte an - Zeit zum Aufbauen wie in Heroes.
#   Wer selbst angreift, beendet sie fuer den Angegriffenen (It. 98): sonst
#   ueberrannte man Gegner, die eine Woche lang nicht zurueckschlagen durften.
# "hunt" in AiPlan.LEVELS: Vorsprung, den die KI fuer die Jagd auf den
#   SPIELER braucht (gegen andere KIs bleibt es AI_HUNT_SAFETY_PCT).
# "raid": dasselbe fuer bewachte Spieler-Staedte.
const AI_GRACE_DAYS := 7
# Nachschub (It. 94): ab diesem Goldwert kaufbarer Truppen lohnt der KI ein
# Heimweg.
const AI_RESUPPLY_GOLD := 1000
# Ab so viel Gold gilt er als reich (It. 116).
const AI_RICH := 5000
# So nah an der eigenen Stadt wird vor einem Gegner gewarnt (ein Tagesmarsch).
const CITY_ALARM_RADIUS := 10
# Stadtwache der KI (It. 96): je Stadt so viel Prozent vom Goldwert ihres
# Helden. Sie kauft sie wie der Spieler aus der Ferne in die Garnison.
# --- Kluegere Gegner (It. 114) ---
# Aus der ersten Partie mit Protokoll: 13 gefallene Helden, der letzte mit zwei
# Skeletten. Ein neuer kostete alles Gold, lief sofort los, und solange keiner
# da war, kaufte die KI gar nichts. KEIN Extra-Gold - nur andere Entscheidungen.
#
# AI_HOME_FORCE: ohne Held kauft sie zuerst Truppen in ihre beste Stadt, bis
#   dort so viel Goldwert steht, erst danach spart sie auf einen neuen Helden.
# AI_MUSTER_*: ein neu angeworbener Held bleibt in der Stadt, bis er 60 % so
#   stark ist wie der staerkste Gegner, den er kennt - hoechstens so viele Tage.
# AI_FEAR_PCT: so viel staerker muss jemand sein, damit sie ihm ausweicht.
#   Sie zieht sich nur IN EINE STADT zurueck, nie in den Nebel: niemand soll
#   einem fliehenden Rest hinterherlaufen.
const AI_HOME_FORCE := 2500
const AI_MUSTER_PCT := 60
const AI_MUSTER_MIN := 1500
const AI_MUSTER_DAYS := 7
const AI_FEAR_PCT := 30
# Wie lange die Gegner einander in Ruhe lassen, steht in AiPlan.LEVELS
# ("truce"). Ganz ohne Frist rieben sie sich in Woche 1 gegenseitig auf; mit
# 21 Tagen (It. 96) sah man sie nie kaempfen.
# Bis dahin nimmt kein Gegner einem anderen die LETZTE Stadt: sie schwaechen
# sich, aber keiner scheidet aus, bevor der Spieler ihm begegnet ist.
const AI_RIVAL_SPARE_DAYS := 21
# Erst Truppen, dann Bequemlichkeit: Bauten ohne Truppen kommen dran, wenn
# danach noch so viel Gold uebrig bleibt.
const AI_LUXURY_RESERVE := 1500
const AI_LUXURY := ["spaeher", "gilde", "mauer", "zitadelle"]
# Rohstoffe, die sie beim Verkaufen behaelt (It. 99), und was ihr bleibt,
# wenn sie dringend einen neuen Helden braucht.
const AI_KEEP_RAW := {"wood": 12, "ore": 12, "rare": 4}
const AI_KEEP_BROKE := {"wood": 3, "ore": 3, "rare": 0}
# Weitere Truppen-Gebaeude erst, wenn der Vorrat unter diesen Goldwert sinkt.
const AI_MORE_TROOPS := ["schmiede", "reiterei", "zitadelle"]
const AI_TROOP_STOCK := 6000
# Hoechstens so viele Ziele am Tag (It. 96) - die Schritte sind fast immer
# vorher alle; die Grenze ist nur der Notausgang aus der Schleife.
const AI_LEGS_PER_DAY := 8

# Fraktionen. Bewusst generische Namen (nicht HoMM3-IP), passt zur
# Plan-Phase 1 ("Waldvolk"/"Menschen"/"Totenreich"/"Orks").
const FACTION_NAMES := ["Waldvolk", "Menschen", "Totenreich", "Orks"]
# Verzeichnis-Slugs fuer assets/city und assets/world/cities. Muss zu
# CityScreen.FACTION_DIRS passen (selbe Reihenfolge wie FACTION_NAMES).
const FACTION_DIRS := ["waldvolk", "menschen", "totenreich", "orks"]
const FACTION_COLORS := [
	Color(0.45, 0.85, 0.45),   # Waldvolk - gruen
	Color(0.95, 0.85, 0.35),   # Menschen - gold
	Color(0.70, 0.45, 0.90),   # Totenreich - violett
	Color(0.95, 0.35, 0.30),   # Orks - rot
]

# Gebaeude: id/Name/Kosten/effect-Text. Optional "requires" = id ODER
# Liste von ids anderer Gebaeude, die vorher gebaut sein muessen (selbe
# Stadt, siehe _requires_list). Pro Stadt als Liste von ids in
# city["buildings"].
# Gebaeude-Kosten als Ressourcen-Dictionaries (M3 Teil 2). HoMM3-angelehnt,
# mild fuer Mobile. Die 4 Militaergebaeude decken die 7 Einheiten-Tiers
# ab (M4 Teil 2): kaserne T1+2, schmiede T3+4, reiterei T5+6, zitadelle T7.
const BUILDINGS := [
	{"id": "kaserne",  "name": "Kaserne",  "cost": {"gold": 500, "wood": 5}, "effect": "Rekruten Tier 1-2",
		"info": "Hier wirbst du Einheiten der Stufen 1 und 2 an."},
	{"id": "spaeher",  "name": "Späher",  "cost": {"gold": 300, "wood": 2}, "effect": "+2 max Schritte/Tag",
		"info": "Alle deine Helden laufen jeden Tag 2 Felder weiter."},
	{"id": "markt",    "name": "Markt",    "cost": {"gold": 800, "wood": 5, "ore": 2}, "effect": "+200 Gold/Tag, Markt-Tausch",
		"info": "Bringt jeden Tag %d Gold. Außerdem tauschst du hier Rohstoffe.", "info_args": [INCOME_MARKT]},
	{"id": "schmiede", "name": "Schmiede", "cost": {"gold": 700, "ore": 5}, "effect": "Rekruten Tier 3-4", "requires": "kaserne",
		"info": "Hier wirbst du Einheiten der Stufen 3 und 4 an."},
	{"id": "reiterei", "name": "Reiterei", "cost": {"gold": 1000, "wood": 5, "ore": 5}, "effect": "Rekruten Tier 5-6", "requires": "schmiede",
		"info": "Hier wirbst du Einheiten der Stufen 5 und 6 an."},
	{"id": "wachturm", "name": "Wachturm", "cost": {"gold": 400, "ore": 5}, "effect": "+1 Kampfkraft (dauerhaft)",
		"info": "Gibt deinen Helden dauerhaft +%d Kampfkraft. Steht hier auch eine Stadtmauer, schießt ihr Pfeilturm stärker (+%d Schaden).", "info_args": [WACHTURM_COMBAT_BONUS, SIEGE_TOWER_WACHTURM_BONUS]},
	{"id": "kapelle",  "name": "Kapelle",  "cost": {"gold": 500, "wood": 2, "ore": 2, "crystal": 1}, "effect": "+10 XP/Tag, +1 Glück im Kampf",
		"info": "Bringt dem aktiven Helden jeden Tag %d Erfahrung und gibt +%d Glück im Kampf (höchstens +%d).", "info_args": [KAPELLE_XP_PER_TURN, LUCK_PER_KAPELLE, LUCK_MAX]},
	{"id": "gilde",    "name": "Magiergilde", "cost": {"gold": 800, "wood": 5, "ore": 5}, "effect": "Helden lernen hier neue Zauber",
		"info": "Jeder Held, der hier einkehrt, lernt die Zauber der Gilde. Du kannst sie zweimal ausbauen, dann lehrt sie stärkere. Wer in der Stadt übernachtet, hat morgens volles Mana."},
	{"id": "mauer",    "name": "Stadtmauer", "cost": {"gold": 1200, "ore": 10, "wood": 5}, "effect": "Belagerung: +2 Verteidigung, Pfeilturm, Angreifer braucht Bresche",
		"info": "Schützt die Stadt bei Belagerung: +2 Verteidigung, ein Pfeilturm schießt mit, und Angreifer brauchen erst eine Bresche."},
	{"id": "zitadelle", "name": "Zitadelle", "cost": {"gold": 2500, "wood": 10, "ore": 10, "crystal": 1}, "effect": "Rekruten Tier 7", "requires": ["reiterei", "mauer"],
		"info": "Hier wirbst du die mächtigste Einheit deines Volkes an (Stufe 7)."},
]
# Startvorrat (Spieler UND KI), damit Tag-1-Bauten nicht an fehlendem
# Holz scheitern, bevor die erste Mine erobert ist.
const STARTING_RESOURCES := {"wood": 20, "ore": 10}
# Markt-Tauschkurse (M3 Teil 2): Kaufpreis in Gold je 1 Ressource und
# Verkaufserloes. Bewusst ungleich (Spread), wie beim HoMM3-Marktplatz.
const MARKET_BUY := {"wood": 200, "ore": 200, "mercury": 600, "sulfur": 600, "crystal": 600, "gems": 600}
const MARKET_SELL := {"wood": 50, "ore": 50, "mercury": 150, "sulfur": 150, "crystal": 150, "gems": 150}

@export var status_label_path: NodePath    = ^"TopBar/StatusLabel"
@export var mp_label_path: NodePath        = ^"TopBar/MPLabel"
@export var end_turn_button_path: NodePath = ^"BottomBar/EndTurnBtn"
@export var help_button_path: NodePath     = ^"BottomBar/HelpBtn"
@export var back_button_path: NodePath     = ^"BottomBar/BackBtn"
@export var map_area_path: NodePath        = ^"MapArea"
@export var minimap_path: NodePath         = ^"Minimap"
@export var minimap_toggle_path: NodePath  = ^"TopBar/MinimapToggleBtn"
@export var sound_toggle_path: NodePath    = ^"TopBar/SoundToggleBtn"
@export var hero_button_path: NodePath     = ^"TopBar/HeroBtn"
# UNTEN, nicht in der Kopfzeile. Dort stand er zuerst - und die Suite
# test_messages hat sofort gemeldet, dass die Statuszeile damit von 192 auf
# 104 px schrumpft und jede zweite Rueckmeldung dreizeilig wird. Die
# Kopfzeile hat keinen Platz mehr; unten ist er ausserdem mit dem Daumen
# besser zu erreichen.
@export var view3d_toggle_path: NodePath   = ^"BottomBar/View3DToggleBtn"

var _map: Dictionary

# --- Helden (M13a) --------------------------------------------------------
# Der Spieler hat eine LISTE von Helden; `_active_hero` zeigt auf den, den
# er gerade steuert. `_hero` ist nur noch ein GETTER darauf.
#
# Warum so: `_hero` kommt in dieser Datei rund 160 Mal vor, aber es gab nur
# ZWEI Schreibzugriffe auf die Variable selbst. Als Getter bleiben damit
# alle Lesestellen (position, mp, army, xp, skills, mana, ...) unveraendert
# gueltig, und der Umbau beruehrt nur die Stellen, die es wirklich angeht.
#
# In dieser Iteration existiert genau EIN Held - das Spiel muss sich
# verhalten wie vorher. Anwerben, Wechsel-Knopf und Armee-Tausch kommen in
# M13b.
var _heroes: Array = []
var _active_hero: int = 0

# ACHTUNG: In Kampf-Callbacks (die Lambdas in `_open_battle`) NICHT `_hero`
# lesen, sondern den beim Oeffnen gemerkten Helden. Der aktive Held kann
# zwischen Kampfbeginn und Callback wechseln - mit einem Helden ist das
# harmlos, ab zwei ein Fehler, der nur manchmal auftritt.
var _hero: Hero:
	get:
		if _active_hero < 0 or _active_hero >= _heroes.size():
			return null   # 16 null-Pruefungen im Code verlassen sich darauf
		return _heroes[_active_hero] as Hero

# Geldbeutel des SPIELERS, nicht des Helden (M13a). Vorher lag er in
# `Hero.wallet` - mit zwei Helden waere "welcher Held haelt das Gold" sofort
# ein Fehler. Die KI behaelt ihren Beutel im Helden: jede KI hat genau einen.
var _purse: Wallet = Wallet.new()

var _seed: int = 42
var _costs: Dictionary = {}
var _tile_size: float = 64.0
var _map_area: Control

# Raeumliche Ansicht (It. 53). ZWEITE ANSICHT, KEIN ERSATZ: sie sitzt als
# SubViewport IN der Kartenflaeche, teilt sich Pan, Zoom und Tap mit der
# 2D-Karte und liest dasselbe Modell ueber _map3d_ctx(). Ist sie aus,
# kostet sie nichts - der Aufbau passiert erst beim ersten Einschalten.
var _map3d = null
var _map3d_vp: SubViewport = null
# STANDARD SEIT It. 87. Die 2D-Karte bleibt als Rueckfall hinter dem Knopf.
var _map3d_on: bool = true
# Muss die Aufstellung neu gelesen werden? Schieben, Zoomen und Laufen
# bewegen nur die KAMERA bzw. den Laeufer - dafuer die ganze Karte neu
# aufzustellen, kostet auf dem Handy Bilder.
var _map3d_dirty: bool = true
# Der Abgleich haengt am Zeichnen der Kartenflaeche (siehe _draw_map).
# Godot fasst mehrere queue_redraw eines Bildes zusammen, also wird auch
# beim Ziehen nur einmal je Bild neu aufgestellt.
# Minimap: vollstaendig sichtbare Uebersichtskarte oben rechts. Zeichnet
# pro Kachel ein Farb-Pixel, das aktuelle Viewport-Rechteck und
# Helden-Positionen. Tap springt zum entsprechenden Feld.
var _minimap: Panel

# Scroll/Pan-State: die Karte ist potentiell groesser als _map_area.
# _view_offset ist die Pixel-Verschiebung des Karten-Origins relativ
# zu _map_area. Drag verschiebt den Offset, Tap (ohne Bewegung ueber
# DRAG_THRESHOLD) bewegt den Helden wie vorher.
# ZOOM (It. 87): `_tile_size` IST der Zoom. Es gibt keine zweite Zahl -
# 2D-Karte, 3D-Kamera, Minikarte und Tipp-Umrechnung lesen dieselbe.
# Angegeben in KACHELN QUER, damit es auf jedem Bildschirm gleich aussieht.
const START_TILES_ACROSS := 9.0
const MIN_TILES_ACROSS := 4.5
var _zoom_set: bool = false
# In 3D darf die Bildmitte bis auf so viele Kacheln an den Kartenrand;
# dahinter liegt Nebel. In 2D endet das Bild am Rand.
const EDGE_TILES := 3.0
# So viel Nebel bleibt jenseits des Randes mindestens sichtbar (It. 112).
# Ganz herangezoomt sieht man nur 2.25 Felder weit: mit festen 3 Feldern
# Abstand blieb die aeusserste Spalte abgeschnitten und nicht erreichbar.
const EDGE_PEEK := 0.9
# 18 statt 12: rund 1 mm auf dem Handy. Darunter wurde mancher Tipp als
# Ziehen gelesen und der Held blieb stehen.
const DRAG_THRESHOLD: float = 18.0
# Zwei-Finger-Zoom: Fingernummer -> Position.
var _touches: Dictionary = {}
var _pinch_active: bool = false
var _pinch_dist: float = 1.0
var _pinch_tile: float = 64.0
var _pinch_anchor: Vector2 = Vector2.ZERO

# --- Laufender Held (It. 87) ---
# NUR ANZEIGE. Der Spielstand aendert sich in einem Rutsch bei der Ankunft,
# nie unterwegs: ein halber Zug im Spielstand waere ein Zustand, den kein
# anderer Teil des Spiels kennt.
#
# `walk_step_sec` = Sekunden je Feld. 0 schaltet das Laufen ab und macht den
# Zug synchron - so laufen Tests und der Durchspiel-Test (wie `fx_speed`
# im Kampf).
# It. 109: 0.18 statt 0.14 - bei 0.14 flimmerten die Pferdebeine.
const WALK_STEP_SEC := 0.18
var walk_step_sec: float = WALK_STEP_SEC
var _walking: bool = false
var _walk_path: Array = []
var _walk_t: float = 0.0
var _walk_seen: int = 0
var _walk_then: Callable = Callable()
# Held mit abweichender Anzeigeposition. Bleibt auch WAEHREND eines Kampfes
# gesetzt: er steht dann vor dem Gegner und tritt erst nach dem Sieg vor.
var _walk_hero: Hero = null
var _walk_pos: Vector2 = Vector2.ZERO
var _walk_target: Vector2i = Vector2i(-1, -1)
# Folgt die Kamera? Nicht mehr, sobald der Spieler selbst schiebt.
var _walk_follow: bool = true
# Blickrichtung je Held (Instanz-ID -> Winkel), reine Anzeige.
var _facing: Dictionary = {}

# --- Lauflinie (It. 90) ---
# Erster Tipp zeigt den Weg, zweiter Tipp auf dasselbe Feld laeuft los.
# `plan_first` = false stellt den alten Ein-Tipp-Zug her (Tests).
var plan_first: bool = true
# Je Held (Instanz-ID): {"target": Vector2i, "fights": bool}. Das Ziel
# bleibt ueber Tage und Heldenwechsel stehen. NICHT im Spielstand - es ist
# eine Notiz, kein Zustand.
var _plans: Dictionary = {}
# Weg des aktiven Helden und der Tag je Feld, abgeleitet in _plan_refresh.
var _plan_path: Array = []
var _plan_days: Array = []

# --- Laufende Gegner (It. 88) ---
# Weg des zuletzt gezogenen KI-Helden und ob an seinem Ende ein Kampf gegen
# den Spieler wartet.
var _enemy_trail: Array = []
var _enemy_attacks: bool = false
var _walk_is_enemy: bool = false
var _walk_color: Color = Color.WHITE
# Zeigt die Karte den Laeufer gerade? Im Nebel nicht.
var _walk_shown: bool = true
var _view_offset: Vector2 = Vector2.ZERO
var _pan_active: bool = false
var _pan_start_pos: Vector2 = Vector2.ZERO
var _pan_start_offset: Vector2 = Vector2.ZERO
var _pan_moved: bool = false
# Staedte: Array aus { "pos": Vector2i, "faction": int, "owner": int,
# "buildings": Array[String] }. Faction-ID indiziert FACTION_NAMES/_COLORS.
var _cities: Array = []
# Spieler-Fraktion: Fraktion der Start-Stadt (0..3). Steuert, welche
# Boni-Einheiten der Spieler durch Level-Up und Schmiede bekommt.
var _player_faction: int = 1
var _selected_city: int = -1
# Isometrischer Stadt-Screen. Bau-/Rekrut-Logik laeuft per Signal an die
# bestehenden _buy_building/_recruit_unit zurueck (siehe _city_screen-Setup),
# damit Oekonomie an einer Stelle bleibt.
var _city_screen: CityScreen
# Monster: Array aus { "pos": Vector2i, "strength": int }.
var _monsters: Array = []
# Karten-Objekte: Array aus { "pos": Vector2i, "kind": int, "owner": int,
# "guard": int, "gold": int }. kind=OBJECT_MINE gibt Gold/Zug solange im
# Besitz; kind=OBJECT_TREASURE gibt einmalig Gold und wird entfernt.
var _objects: Array = []
# Paesse (It. 82): Schluessel des Spielers (Farben), ob die Karte Riegel
# hat (alte Spielstaende ohne Riegel laden ohne), und die reservierten
# Pass-Felder, auf die nichts Zufaelliges gestellt wird.
var _keys: Array = []
# Schwierigkeit dieser Partie (It. 116), Stelle in AiPlan.LEVELS.
var _difficulty: int = 0:
	set(v):
		_difficulty = v
		_level = AiPlan.level(v)
var _level: Dictionary = AiPlan.level(0)
var _ridges_enabled: bool = true
var _pass_tiles: Dictionary = {}
# Felder der Gebirgsriegel ohne die Paesse - bleiben immer zu (It. 96).
var _ridge_cells: Dictionary = {}
# Dauerhafte Kampf-Anzeige zwischen TopBar und MapArea. Wird NIE von
# Tap-Status ueberschrieben - bleibt stehen, bis ein neuer Kampf passiert.
var _combat_label: Label
var _victory_panel: Panel
var _victory_title: Label
var _game_won: bool = false
var _game_lost: bool = false
# Zugnummer, ab der der Spieler keine Stadt mehr hat. -1 = alles in
# Ordnung. Wird gespeichert (reine Feld-Ergaenzung, kein Versions-Bump).
var _no_city_since: int = -1
# Gegner-KIs. Jede KI ist ein Dictionary mit:
#   "hero": Hero (null wenn im Kampf gefallen)
#   "owner_id": int (1..3) - wird in city/object["owner"] gespiegelt
#   "primary_faction": int (0..3) - Heimat-Fraktion der Start-Stadt
#   "recruit_idx": int - Rotations-Index ueber
#       UnitType.recruitable_ids_for_faction(primary_faction), T1..T7
#   "fog": Array (MAP_WIDTH*MAP_HEIGHT) - eigene Sichtbarkeit
#   "player_last_seen_pos": Vector2i - wo diese KI den Spieler-Held
#       zuletzt gesehen hat (-1,-1 wenn nie)
#   "player_last_seen_turn": int
# Fuer Step 1 wird genau eine KI angelegt (owner_id = OWNER_ENEMY = 1),
# die Logik ist aber schon arrayfoermig - Schritt 3 aktiviert drei KIs.
var _enemies: Array = []
# Was der Spieler nach der Gegnerphase als Erstes wissen muss.
var _turn_alarm: String = ""
var _turn_rumor: String = ""
var _hero_bar: VBoxContainer = null
# Parallel zu _enemies: wo der SPIELER jede KI zuletzt gesichtet hat.
# {pos: Vector2i, turn: int}. pos.x < 0 = nie gesehen.
var _ai_seen_by_player: Array = []
# RNG bleibt nach _start() aktiv, damit Enemy-Turn deterministische
# Wuerfe fuer Garrison machen kann.
var _rng: DeterministicRng

# Kriegsnebel-Spielerseite. Je KI liegt ihr eigenes Fog-Array in
# _enemies[i]["fog"]. Werte aus FOG_HIDDEN/EXPLORED/VISIBLE.
# _turn_number zaehlt abgeschlossene Spielerzuege, damit der
# Ghost-Marker "Info rottet" linear verblassen kann.
var _fog_player: Array = []
var _turn_number: int = 0
# Snapshot der Spieler-Oekonomie-Werte dieser Runde, damit die Status-
# Zeile auch dann korrekt bleibt, wenn die KI-Phase durch ein
# Pflicht-Kampf-Overlay (KI greift Spieler an) suspendiert wird und
# erst nach Kampfabschluss weiterlaeuft.
var _turn_income: int = 0
var _turn_xp_gain: int = 0
var _turn_owned: int = 0


# Entwickler-Spur: geht NUR ins Protokoll (It. 50).
#
# Die 21 Schritte der Kartenerzeugung liefen bis hierher durch
# `_set_status` und standen damit auf dem Spielerschirm - "STEP 3b.4.c:
# loop start (5,18) tgt=8" ist das Erste, was ein neues Spiel anzeigte.
# Sie bleiben erhalten, weil sie beim Aufspueren von Haengern im
# Kartengenerator geholfen haben; sie gehoeren nur nicht vor den Spieler.
func _trace(s: String) -> void:
	print("[WorldMap] " + s)


func _set_status(s: String) -> void:
	GLog.line(s)
	var lbl := get_node_or_null(status_label_path) as Label
	if lbl != null:
		lbl.text = s
	# Liegt der Stadt-Screen drueber, dieselbe Meldung dort spiegeln -
	# sonst landet Feedback wie "Kein Nachschub" unsichtbar dahinter.
	if _city_screen != null and _city_screen.visible:
		_city_screen.set_status(s)
	print("[WorldMap] " + s)


func _ready() -> void:
	_trace("STEP 1: _ready")
	_map_area = get_node(map_area_path) as Control
	_map_area.gui_input.connect(_on_map_input)
	_map_area.draw.connect(_draw_map)
	_map_area.resized.connect(_on_map_resized)
	_minimap = get_node_or_null(minimap_path) as Panel
	if _minimap != null:
		_minimap.gui_input.connect(_on_minimap_input)
		_minimap.draw.connect(_draw_minimap)
	var mm_toggle := get_node_or_null(minimap_toggle_path) as Button
	if mm_toggle != null:
		mm_toggle.pressed.connect(_toggle_minimap)
	# Stumm-Knopf (M11). Auf dem Handy will man Ton abschalten koennen, ohne
	# das Spiel zu verlassen. Ohne Autoload (Tools-Skript) bleibt er
	# unsichtbar, statt einen toten Knopf anzubieten.
	var snd_toggle := get_node_or_null(sound_toggle_path) as Button
	if snd_toggle != null:
		if Sound.available():
			snd_toggle.pressed.connect(_toggle_sound)
		else:
			snd_toggle.visible = false
	# Umschalter 2D/3D (It. 53). Wie beim Ton-Knopf: fehlt er in der Szene,
	# bleibt alles beim Alten, statt beim Laden zu scheitern.
	var v3d_btn := get_node_or_null(view3d_toggle_path) as Button
	if v3d_btn != null:
		v3d_btn.pressed.connect(_toggle_view3d)
	# Heldenblatt (It. 29). get_node_or_null, damit eine aeltere Szene ohne
	# den Knopf weiter laedt - dasselbe Muster wie beim Ton-Knopf.
	var hero_btn := get_node_or_null(hero_button_path) as Button
	if hero_btn != null:
		hero_btn.pressed.connect(_on_hero_btn)
	_build_resource_bar()
	_build_combat_label()
	_build_hero_bar()
	_build_info_panel()
	_build_city_screen()
	_build_victory_panel()

	set_process(false)
	(get_node(end_turn_button_path) as Button).pressed.connect(_on_end_turn_pressed)
	if _map3d_on:
		_build_map3d()
	var help_btn := get_node_or_null(help_button_path) as Button
	if help_btn != null:
		help_btn.pressed.connect(_on_help)
	(get_node(back_button_path) as Button).pressed.connect(_on_back)
	_trace("STEP 2: Buttons verdrahtet")

	# Vom Hauptmenue angefordertes Laden? Das Autoload-Singleton traegt
	# den Save-Inhalt (get_node_or_null, damit headless Tools-Skripte ohne
	# Autoloads nicht crashen).
	var sm := get_node_or_null(^"/root/SaveManager")
	if sm != null and not (sm.pending_load as Dictionary).is_empty():
		var save: Dictionary = sm.pending_load
		sm.pending_load = {}
		if _restore_state(save):
			_log_day()
			return
		# Korruptes Save: normal starten statt crashen.
		_set_status("Laden fehlgeschlagen - neues Spiel")
	# Neues Spiel mit Wunsch-Fraktion/-Seed aus dem Hauptmenue (M2)?
	if sm != null and not (sm.pending_new_game as Dictionary).is_empty():
		var ng: Dictionary = sm.pending_new_game
		sm.pending_new_game = {}
		_difficulty = int(ng.get("difficulty", 0))
		_start(int(ng.get("seed", _seed)), int(ng.get("faction", -1)))
		# Gemessen: auf einer von 600 Karten schliessen Staedte einander ein.
		# Eine zufaellige Partie nimmt dann einfach die naechste.
		for _k in range(5):
			if not bool(ng.get("random", false)) or not _city_cut_off():
				break
			_start(_seed + 1, int(ng.get("faction", -1)))
		_log_new_game()
		return
	_start(_seed)
	_log_new_game()


func _start(seed_value: int, requested_faction: int = -1, ridges: bool = true) -> void:
	_trace("STEP 3: generiere seed=%d" % seed_value)
	_seed = seed_value
	_ridges_enabled = ridges
	_keys = []
	_game_won = false
	_game_lost = false
	_no_city_since = -1
	_enemies.clear()
	_ai_seen_by_player.clear()
	if _victory_panel != null:
		_victory_panel.visible = false
	# ALLE Panels zu, nicht nur das Sieg-Panel (It. 52). Ein offenes
	# Artefakt-Tausch-Panel ueberlebte sonst den Neustart, und ein Tipp auf
	# eine Zeile haette den alten Fund dem neuen Helden angehaengt.
	for pnl in [_hero_panel, _xchg_panel, _art_panel]:
		if pnl != null:
			(pnl as Control).visible = false
	_art_found = ""
	_art_hero = null
	_art_chest_pos = Vector2i(-1, -1)
	_walk_reset()
	_facing.clear()
	_plans.clear()
	_plan_path = []
	_rng = DeterministicRng.new(seed_value)
	var rng := _rng
	_trace("STEP 3a1: Array init")
	var tiles: Array = []
	_trace("STEP 3a2: resize %d" % (MAP_WIDTH * MAP_HEIGHT))
	tiles.resize(MAP_WIDTH * MAP_HEIGHT)
	_trace("STEP 3a3: fill grass")
	for i in range(tiles.size()):
		tiles[i] = MapGen.TILE_GRASS
	var water_clusters: int = max(2, int(float(MAP_WIDTH * MAP_HEIGHT) / 80.0))
	_trace("STEP 3b: place_water (%d Cluster)" % water_clusters)
	for ci in range(water_clusters):
		_trace("STEP 3b.%d.a: cx/cy" % (ci + 1))
		var cx := rng.next_int(0, MAP_WIDTH - 1)
		var cy := rng.next_int(0, MAP_HEIGHT - 1)
		_trace("STEP 3b.%d.b: target_size" % (ci + 1))
		var target_size := rng.next_int(8, 18)
		_trace("STEP 3b.%d.c: loop start (%d,%d) tgt=%d" % [ci + 1, cx, cy, target_size])
		var frontier: Array = [Vector2i(cx, cy)]
		var placed := 0
		var it := 0
		while placed < target_size and frontier.size() > 0 and it < 500:
			it += 1
			var idx := rng.next_int(0, frontier.size() - 1)
			var cell: Vector2i = frontier[idx]
			frontier.remove_at(idx)
			if cell.x < 0 or cell.x >= MAP_WIDTH or cell.y < 0 or cell.y >= MAP_HEIGHT:
				continue
			var ti: int = cell.y * MAP_WIDTH + cell.x
			if int(tiles[ti]) != MapGen.TILE_GRASS:
				continue
			tiles[ti] = MapGen.TILE_WATER
			placed += 1
			frontier.append(Vector2i(cell.x + 1, cell.y))
			frontier.append(Vector2i(cell.x - 1, cell.y))
			frontier.append(Vector2i(cell.x, cell.y + 1))
			frontier.append(Vector2i(cell.x, cell.y - 1))
		_trace("STEP 3b.%d.d: loop done it=%d placed=%d" % [ci + 1, it, placed])
	var mountain_clusters: int = max(3, int(float(MAP_WIDTH * MAP_HEIGHT) / 50.0))
	_trace("STEP 3c: place_mountains (%d Cluster)" % mountain_clusters)
	for ci in range(mountain_clusters):
		var cx := rng.next_int(0, MAP_WIDTH - 1)
		var cy := rng.next_int(0, MAP_HEIGHT - 1)
		var target_size := rng.next_int(4, 10)
		var frontier: Array = [Vector2i(cx, cy)]
		var placed := 0
		var it := 0
		while placed < target_size and frontier.size() > 0 and it < 500:
			it += 1
			var idx := rng.next_int(0, frontier.size() - 1)
			var cell: Vector2i = frontier[idx]
			frontier.remove_at(idx)
			if cell.x < 0 or cell.x >= MAP_WIDTH or cell.y < 0 or cell.y >= MAP_HEIGHT:
				continue
			var ti: int = cell.y * MAP_WIDTH + cell.x
			if int(tiles[ti]) != MapGen.TILE_GRASS:
				continue
			tiles[ti] = MapGen.TILE_MOUNTAIN
			placed += 1
			frontier.append(Vector2i(cell.x + 1, cell.y))
			frontier.append(Vector2i(cell.x - 1, cell.y))
			frontier.append(Vector2i(cell.x, cell.y + 1))
			frontier.append(Vector2i(cell.x, cell.y - 1))
	_trace("STEP 3d: coat_with_sand")
	var sand_changes: Array = []
	for y in range(MAP_HEIGHT):
		for x in range(MAP_WIDTH):
			var ti := y * MAP_WIDTH + x
			if int(tiles[ti]) != MapGen.TILE_GRASS:
				continue
			var has_water := false
			if x + 1 < MAP_WIDTH and int(tiles[y * MAP_WIDTH + x + 1]) == MapGen.TILE_WATER:
				has_water = true
			elif x - 1 >= 0 and int(tiles[y * MAP_WIDTH + x - 1]) == MapGen.TILE_WATER:
				has_water = true
			elif y + 1 < MAP_HEIGHT and int(tiles[(y + 1) * MAP_WIDTH + x]) == MapGen.TILE_WATER:
				has_water = true
			elif y - 1 >= 0 and int(tiles[(y - 1) * MAP_WIDTH + x]) == MapGen.TILE_WATER:
				has_water = true
			if has_water:
				sand_changes.append(ti)
	for ti in sand_changes:
		tiles[ti] = MapGen.TILE_SAND

	_trace("STEP 3d2: place_swamps")
	# Sumpf: 2-3 Inland-Cluster plus zufaellige Umwandlung von Sandfeldern
	# zu Kuesten-Sumpf. Cluster laufen wie Wasser/Gebirge (BFS-Wachstum).
	var swamp_clusters: int = max(2, int(float(MAP_WIDTH * MAP_HEIGHT) / 120.0))
	for ci in range(swamp_clusters):
		var scx := rng.next_int(0, MAP_WIDTH - 1)
		var scy := rng.next_int(0, MAP_HEIGHT - 1)
		var s_target := rng.next_int(3, 8)
		var s_frontier: Array = [Vector2i(scx, scy)]
		var s_placed := 0
		var s_it := 0
		while s_placed < s_target and s_frontier.size() > 0 and s_it < 500:
			s_it += 1
			var sidx := rng.next_int(0, s_frontier.size() - 1)
			var scell: Vector2i = s_frontier[sidx]
			s_frontier.remove_at(sidx)
			if scell.x < 0 or scell.x >= MAP_WIDTH or scell.y < 0 or scell.y >= MAP_HEIGHT:
				continue
			var sti: int = scell.y * MAP_WIDTH + scell.x
			if int(tiles[sti]) != MapGen.TILE_GRASS:
				continue
			tiles[sti] = MapGen.TILE_SWAMP
			s_placed += 1
			s_frontier.append(Vector2i(scell.x + 1, scell.y))
			s_frontier.append(Vector2i(scell.x - 1, scell.y))
			s_frontier.append(Vector2i(scell.x, scell.y + 1))
			s_frontier.append(Vector2i(scell.x, scell.y - 1))
	for ti in range(tiles.size()):
		if int(tiles[ti]) == MapGen.TILE_SAND and rng.next_int(0, 99) < 22:
			tiles[ti] = MapGen.TILE_SWAMP

	_trace("STEP 3e: place_forests")
	for i in range(tiles.size()):
		if int(tiles[i]) == MapGen.TILE_GRASS and rng.next_int(0, 99) < 20:
			tiles[i] = MapGen.TILE_FOREST

	# Gebirgsriegel mit Paessen (It. 82) - NACH dem Gelaende, damit sie
	# ueber Wasser, Wald und Sumpf hinweggehen und wirklich abriegeln.
	_trace("STEP 3e2: Gebirgsriegel und Pässe")
	_pass_tiles.clear()
	_ridge_cells.clear()
	var passes: Array = []
	if _ridges_enabled:
		passes = _carve_ridges(tiles, seed_value)
		for ps in passes:
			for pt in ((ps["tiles"] as Array) + (ps["entries"] as Array)):
				_pass_tiles[Vector2i(pt)] = true

	_trace("STEP 3f: find_spawn")
	var spawn := Vector2i(int(MAP_WIDTH / 2), int(MAP_HEIGHT / 2))
	var found := false
	var max_r: int = max(MAP_WIDTH, MAP_HEIGHT)
	for r in range(max_r):
		if found:
			break
		for dy in range(-r, r + 1):
			if found:
				break
			for dx in range(-r, r + 1):
				var sx: int = int(MAP_WIDTH / 2) + dx
				var sy: int = int(MAP_HEIGHT / 2) + dy
				if sx < 0 or sx >= MAP_WIDTH or sy < 0 or sy >= MAP_HEIGHT:
					continue
				if int(tiles[sy * MAP_WIDTH + sx]) == MapGen.TILE_GRASS:
					spawn = Vector2i(sx, sy)
					found = true
					break
	_map = {
		"width": MAP_WIDTH,
		"height": MAP_HEIGHT,
		"tiles": tiles,
		"hero_spawn": spawn,
		"passes": passes,
	}
	_trace("STEP 4: MapGen fertig, spawn %s" % str(spawn))
	_heroes = [Hero.new(spawn, BASE_MAX_MP)]
	_active_hero = 0
	# Mana startet voll (M8). Der Deckel leitet sich aus dem Wissen ab,
	# bei Stufe 1 ist das der Grundstock.
	_hero.mana = Spells.max_mana(int(_hero.knowledge))
	# Der Beutel gehoert dem Spieler (M13a), nicht dem Helden.
	_purse = Wallet.new()
	_purse.set_amount("gold", STARTING_GOLD)
	_purse.add_all(STARTING_RESOURCES)
	# Start-Einheiten haengen an der Fraktion - die ergibt sich erst,
	# wenn die Start-Stadt gewaehlt ist. Siehe player_start_idx unten.
	_trace("STEP 5: Hero erstellt")

	# Staedte platzieren: deterministisch, nur Gras-Felder, Mindestabstand
	# untereinander. Spawn-Abstand wird NICHT geprueft, weil eine der
	# Staedte selbst zum Start-Ort des Helden wird.
	_trace("STEP 5a: Städte platzieren")
	_cities.clear()
	var city_attempts := 0
	while _cities.size() < CITY_COUNT and city_attempts < 400:
		city_attempts += 1
		# Rand-Abstand (It. 34): vorher durfte eine Stadt in Reihe 0
		# liegen. Da eine der Staedte der START des Helden ist, begann ein
		# Spiel dann in der Kartenecke - der erste Bildschirm war zu rund
		# 85 % Nebel, und die halbe Sichtweite lag ausserhalb der Karte.
		var cx: int = rng.next_int(CITY_BORDER_MARGIN,
			MAP_WIDTH - 1 - CITY_BORDER_MARGIN)
		var cy: int = rng.next_int(CITY_BORDER_MARGIN,
			MAP_HEIGHT - 1 - CITY_BORDER_MARGIN)
		if int(tiles[cy * MAP_WIDTH + cx]) != 0:  # 0 = GRASS
			continue
		var candidate := Vector2i(cx, cy)
		if _pass_tiles.has(candidate):
			continue
		var too_close := false
		for existing in _cities:
			var ep: Vector2i = existing["pos"]
			if abs(candidate.x - ep.x) + abs(candidate.y - ep.y) < CITY_MIN_DIST:
				too_close = true
				break
		if too_close:
			continue
		_cities.append({
			"pos": candidate,
			"faction": _cities.size() % FACTION_NAMES.size(),
			"owner": OWNER_NEUTRAL,
			"buildings": [],
			# Echte Verteidiger statt einer Staerke-Zahl: die Einheiten
			# der Stadt-Fraktion, die man beim Erobern auch besiegt.
			"garrison_army": Garrison.synth(
				_cities.size() % FACTION_NAMES.size(),
				rng.next_int(GARRISON_MIN, GARRISON_MAX)),
			"pools": {} as Dictionary,
		})

	# Start-Stadt waehlen: eine der platzierten Staedte wird dem Helden
	# zugewiesen, Garrison auf 0, Spawn-Position = Stadt-Position. So
	# sieht man vom ersten Zug an seine eigene Stadt auf der Karte.
	# _hero wurde oben schon mit Mitten-Spawn erzeugt - Position hier
	# ueberschreiben.
	var player_start_idx: int = -1
	_player_faction = 1
	if _cities.size() > 0:
		# Fraktionswahl (M2): requested_faction 0..3 bevorzugt eine Stadt
		# dieser Fraktion (Staedte rotieren i % 4, es gibt also immer
		# welche). -1 = Zufall (bisheriges Verhalten). Der RNG wird in
		# beiden Zweigen konsumiert, damit der Rest der Generierung
		# fuer denselben Seed deterministisch bleibt, egal ob/was
		# gewaehlt wurde.
		var roll: int = rng.next_int(0, _cities.size() - 1)
		if requested_faction >= 0:
			var candidates: Array = []
			for ci in range(_cities.size()):
				if int(_cities[ci]["faction"]) == requested_faction:
					candidates.append(ci)
			if candidates.is_empty():
				player_start_idx = roll
			else:
				player_start_idx = candidates[roll % candidates.size()]
		else:
			player_start_idx = roll
		_cities[player_start_idx]["owner"] = OWNER_HERO
		_cities[player_start_idx]["garrison_army"] = {}
		spawn = _cities[player_start_idx]["pos"]
		_map["hero_spawn"] = spawn
		_hero.position = spawn
		_player_faction = int(_cities[player_start_idx]["faction"])
	# Start-Armee kommt in der Fraktion der Start-Stadt - Menschen-Schwert
	# ist nur noch der Fallback, wenn keine Stadt gesetzt werden konnte.
	var player_starter: String = UnitType.starter_id_for_faction(_player_faction)
	_hero.add_units(player_starter, STARTING_UNIT_COUNT)

	# Drei KIs: jede bekommt ihre eigene Start-Stadt. Pro KI wird die
	# Stadt gewaehlt, deren minimale Manhattan-Distanz zu allen bereits
	# vergebenen Start-Staedten (Spieler + schon gesetzte KIs) maximal
	# ist. So sitzen alle vier Fraktionen in moeglichst weit
	# auseinanderliegenden Ecken, der Rest bleibt neutral zum Erobern.
	if player_start_idx >= 0:
		var taken_idx: Array = [player_start_idx]
		var taken_pos: Array = [_cities[player_start_idx]["pos"]]
		var ai_slots: int = min(OWNER_AI_MAX - OWNER_AI_MIN + 1, _cities.size() - 1)
		for slot in range(ai_slots):
			var best_idx: int = -1
			var best_min_d: int = -1
			for i in range(_cities.size()):
				if taken_idx.has(i):
					continue
				var cp: Vector2i = _cities[i]["pos"]
				var min_d: int = -1
				for tp in taken_pos:
					var tpv: Vector2i = tp
					var d: int = abs(cp.x - tpv.x) + abs(cp.y - tpv.y)
					if min_d < 0 or d < min_d:
						min_d = d
				# Mit Gebirgsriegeln (It. 82) startet die KI moeglichst NICHT
				# in der Zone des Spielers - wie in Heroes hat jeder seine
				# Startzone, und der Weg zum Nachbarn fuehrt durch einen Pass.
				if not passes.is_empty() and _zone_of(cp) != _zone_of(spawn):
					min_d += 100
				if min_d > best_min_d:
					best_min_d = min_d
					best_idx = i
			if best_idx < 0:
				break
			var owner_id: int = OWNER_AI_MIN + slot
			_cities[best_idx]["owner"] = owner_id
			_cities[best_idx]["garrison_army"] = {}
			var ai_faction: int = int(_cities[best_idx]["faction"])
			var ai_starter: String = UnitType.starter_id_for_faction(ai_faction)
			var ai_hero := Hero.new(_cities[best_idx]["pos"], ENEMY_BASE_MP)
			ai_hero.gold = STARTING_GOLD
			ai_hero.wallet.add_all(STARTING_RESOURCES)
			ai_hero.add_units(ai_starter, STARTING_UNIT_COUNT)
			ai_hero.mana = Spells.max_mana(int(ai_hero.knowledge))
			_enemies.append({
				"hero": ai_hero,
				"owner_id": owner_id,
				"primary_faction": ai_faction,
				"recruit_idx": 0,
				"fog": [] as Array,
				"player_last_seen_pos": Vector2i(-1, -1),
				"player_last_seen_turn": -1,
				"rivals_seen": {} as Dictionary,
			})
			_ai_seen_by_player.append({"pos": Vector2i(-1, -1), "turn": -1})
			taken_idx.append(best_idx)
			taken_pos.append(_cities[best_idx]["pos"])

	# Monster platzieren: nur Gras/Wald, Mindestabstand zu Held, Staedten
	# und anderen Monstern, Staerke 1-3.
	_trace("STEP 5b: Monster platzieren")
	_monsters.clear()
	var m_attempts := 0
	while _monsters.size() < MONSTER_COUNT and m_attempts < 600:
		m_attempts += 1
		var mx: int = rng.next_int(0, MAP_WIDTH - 1)
		var my: int = rng.next_int(0, MAP_HEIGHT - 1)
		var tt: int = int(tiles[my * MAP_WIDTH + mx])
		if tt != 0 and tt != 1:  # 0 GRASS, 1 FOREST
			continue
		var mpos := Vector2i(mx, my)
		if _pass_tiles.has(mpos):
			continue
		if abs(mpos.x - spawn.x) + abs(mpos.y - spawn.y) < MONSTER_MIN_DIST:
			continue
		var blocked := false
		for c in _cities:
			if c["pos"] == mpos:
				blocked = true
				break
		if blocked:
			continue
		for m in _monsters:
			if abs((m["pos"] as Vector2i).x - mpos.x) + abs((m["pos"] as Vector2i).y - mpos.y) < 2:
				blocked = true
				break
		if blocked:
			continue
		var m_str: int = rng.next_int(1, 3)
		_monsters.append({
			"pos": mpos,
			"strength": m_str,
			# Kreatur gleich festlegen und mitspeichern - so zeigt die
			# Karte dieselbe Einheit, die im Kampf antritt.
			"unit": _pick_monster_unit(m_str, rng.next_int(0, 1 << 20)),
		})

	# Karten-Objekte platzieren: erst Minen, dann Schatzkisten. Gras/Wald
	# wie Monster, Mindestabstand zu Spawn/Staedten/Monstern/anderen
	# Objekten. Jedes Objekt hat eine zufaellige Wache (OBJECT_GUARD_*).
	_trace("STEP 5c: Objekte platzieren")
	_objects.clear()
	var o_attempts: int = 0
	# Plan statt Index-Arithmetik: die alte Form ("if idx >= MINE_COUNT +
	# TREASURE_COUNT") traegt sieben zusaetzliche Arten nicht mehr.
	var kind_plan: Array = []
	for _i in range(MINE_COUNT):
		kind_plan.append(OBJECT_MINE)
	for _i in range(TREASURE_COUNT):
		kind_plan.append(OBJECT_TREASURE)
	for _i in range(PILE_COUNT):
		kind_plan.append(OBJECT_PILE)
	for bk in BONUS_PLAN.keys():
		for _i in range(int(BONUS_PLAN[bk])):
			kind_plan.append(int(bk))
	var o_target: int = kind_plan.size()
	# 44 Objekte auf 18x26 Feldern: mehr Versuche als die 800 fuer 26.
	while _objects.size() < o_target and o_attempts < 4000:
		o_attempts += 1
		var ox: int = rng.next_int(0, MAP_WIDTH - 1)
		var oy: int = rng.next_int(0, MAP_HEIGHT - 1)
		var ot: int = int(tiles[oy * MAP_WIDTH + ox])
		if ot != 0 and ot != 1:
			continue
		var opos := Vector2i(ox, oy)
		if _pass_tiles.has(opos):
			continue
		if abs(opos.x - spawn.x) + abs(opos.y - spawn.y) < OBJECT_MIN_DIST:
			continue
		var oblocked: bool = false
		for c in _cities:
			var cpp: Vector2i = c["pos"]
			if abs(cpp.x - opos.x) + abs(cpp.y - opos.y) < OBJECT_MIN_DIST:
				oblocked = true
				break
		if oblocked:
			continue
		for m in _monsters:
			if (m["pos"] as Vector2i) == opos:
				oblocked = true
				break
		if oblocked:
			continue
		for eo in _objects:
			if abs((eo["pos"] as Vector2i).x - opos.x) + abs((eo["pos"] as Vector2i).y - opos.y) < 2:
				oblocked = true
				break
		if oblocked:
			continue
		var idx: int = _objects.size()
		var kind: int = int(kind_plan[idx]) if idx < kind_plan.size() else OBJECT_PILE
		var resource: String = "gold"
		var gold_amt: int = MINE_GOLD_PER_TURN
		var guard_amt: int = rng.next_int(OBJECT_GUARD_MIN, OBJECT_GUARD_MAX)
		var extra_amt: int = 0
		if kind == OBJECT_MINE:
			resource = String(MINE_KINDS[idx % MINE_KINDS.size()])
			if resource == "rare":
				resource = String(RARE_RESOURCES[rng.next_int(0, RARE_RESOURCES.size() - 1)])
			gold_amt = int(MINE_YIELD.get(resource, 1))
		elif kind == OBJECT_TREASURE:
			gold_amt = rng.next_int(TREASURE_GOLD_MIN, TREASURE_GOLD_MAX)
		elif kind == OBJECT_CAMPFIRE:
			# Beute gleich festlegen und mitspeichern (wie guard_unit).
			var loot: Dictionary = MapObj.campfire_loot(rng.next_int(0, 1 << 20))
			gold_amt = int(loot["gold"])
			resource = String(loot["resource"])
			extra_amt = int(loot["amount"])
			guard_amt = 0
		elif kind == OBJECT_ARTIFACT:
			gold_amt = 0
			resource = Artifacts.pick(rng.next_int(0, 1 << 20))
			guard_amt = rng.next_int(MapObj.ARTIFACT_GUARD_MIN, MapObj.ARTIFACT_GUARD_MAX)
		elif kind == OBJECT_DWELLING:
			# Die Kreatur wohnt dort UND bewacht es (wie in Heroes). In
			# `resource` steht die Kreatur, in `pool` der Vorrat.
			gold_amt = 0
			resource = MapObj.dwelling_unit(UnitType, rng.next_int(0, 1 << 20))
			guard_amt = MapObj.DWELLING_GUARD
		elif MapObj.is_bank(kind):
			gold_amt = int((MapObj.BANKS[kind] as Dictionary)["gold"])
			guard_amt = MapObj.bank_guard_count(kind)
		elif kind >= OBJECT_SHRINE_ATT:
			# Bonus-Objekte: unbewacht, kein Gold-Ertrag. Was sie geben,
			# entscheidet _visit_bonus_object beim Betreten.
			guard_amt = 0
			gold_amt = 0
		else:
			# Ressourcen-Haufen: Rotation Holz/Erz/Edel, kleine Mengen,
			# hoechstens Mini-Wache (0-1) - fruehes "Einsammel-Futter".
			var pile_cycle: int = (idx - MINE_COUNT - TREASURE_COUNT) % 3
			match pile_cycle:
				0: resource = "wood"
				1: resource = "ore"
				_: resource = String(RARE_RESOURCES[rng.next_int(0, RARE_RESOURCES.size() - 1)])
			gold_amt = rng.next_int(5, 10) if pile_cycle < 2 else rng.next_int(2, 4)
			guard_amt = rng.next_int(0, 1)
		_objects.append({
			"pos": opos,
			"kind": kind,
			"owner": OWNER_NEUTRAL,
			"guard": guard_amt,
			# Wach-Kreatur gleich festlegen (It. 35), damit Karte und Kampf
			# dasselbe zeigen. Alte Spielstaende ohne das Feld leiten sie
			# aus Position und Wachstaerke ab (_object_guard_army).
			"guard_unit": _pick_monster_unit(max(1, guard_amt),
				rng.next_int(0, 1 << 20)) if guard_amt > 0 else "",
			"gold": gold_amt,
			"resource": resource,
			# Lagerfeuer (It. 78): Menge der Ressource neben dem Gold.
			"amount": extra_amt,
		})
		var placed: Dictionary = _objects[_objects.size() - 1]
		if kind == OBJECT_DWELLING:
			placed["guard_unit"] = resource
			placed["pool"] = UnitType.growth_of(resource)
			placed["pool_week"] = GameCalendar.week_total(0)
		elif kind == OBJECT_PORTAL:
			# Paare in Platzierungsreihenfolge: 0+1, 2+3, ...
			var n_portals: int = 0
			for eo2 in _objects:
				if int(eo2["kind"]) == OBJECT_PORTAL:
					n_portals += 1
			placed["pair"] = (n_portals - 1) / 2
		elif kind == OBJECT_SEER_HUT:
			placed["quest"] = rng.next_int(0, MapObj.SEER_QUESTS.size() - 1)
		elif MapObj.is_bank(kind):
			# Feste Wache statt Staerke-Formel (It. 79).
			placed["guard_army"] = ((MapObj.BANKS[kind] as Dictionary)["army"] as Dictionary).duplicate()
			placed["guard_unit"] = String(((placed["guard_army"] as Dictionary).keys())[0])

	# Tore, Passwaechter und Schluesselmeister (It. 82).
	_place_pass_content(passes, seed_value)
	_link_land(tiles)
	# Erst Platz schaffen, dann die Startminen dorthin, wo sie nichts sperren.
	_open_ways()
	_place_home_mines(seed_value)
	_open_ways()

	_turn_number = 0
	_init_fog_arrays()
	_recompute_fog_player()
	for i in range(_enemies.size()):
		_recompute_fog_ai(i)

	_recompute_costs()
	_on_map_resized()
	_center_view_on(_hero.position)
	_update_labels()
	_set_combat("")
	# Die Statuszeile ist auf dem Geraet 218 px breit - dort passen rund 25
	# Zeichen. Entwicklerzahlen (Seed, Reichweite, Kachelgroesse) gehoeren
	# ins Protokoll, nicht vor den Spieler (It. 50).
	print("[WorldMap] Seed %d  Reach %d  Tile %.1f" % [_seed, _costs.size(), _tile_size])
	_set_status("Tag %d" % _day_num())


# --- Gebirgsriegel und Paesse (It. 82) ------------------------------------
#
# Zwei Riegel quer ueber die Karte, je zwei Felder dick, die sich um eine
# Reihe schlaengeln. Ein Sprung um EINE Reihe laesst bei orthogonaler
# Bewegung keine Luecke (die Ecke liegt nur diagonal frei). Je Riegel zwei
# Paesse: einer bekommt ein Grenztor, der andere einen Passwaechter.
#
# EIGENER Wuerfel: der Haupt-Zufall fuer Staedte, Monster und Objekte
# behaelt dieselbe Folge wie ohne Riegel.
func _carve_ridges(tiles: Array, seed_value: int) -> Array:
	var rr := DeterministicRng.new(seed_value * 31 + 7)
	var passes: Array = []
	for ri in range(MapObj.RIDGE_ROWS.size()):
		var base: int = int(MapObj.RIDGE_ROWS[ri])
		var rows: Array = []
		var r: int = base
		for x in range(MAP_WIDTH):
			r = clampi(r + rr.next_int(-1, 1), base - MapObj.RIDGE_JITTER,
				base + MapObj.RIDGE_JITTER)
			rows.append(r)
			for dy in range(2):
				tiles[(r + dy) * MAP_WIDTH + x] = MapGen.TILE_MOUNTAIN
				_ridge_cells[Vector2i(x, r + dy)] = true
		# Zwei Paesse mit Abstand, nicht am Rand.
		var x1: int = rr.next_int(2, MAP_WIDTH - 3)
		var x2: int = x1
		var tries: int = 0
		while absi(x2 - x1) < MapObj.PASS_MIN_GAP and tries < 100:
			tries += 1
			x2 = rr.next_int(2, MAP_WIDTH - 3)
		var gate_first: bool = rr.next_int(0, 1) == 0
		for pi in range(2):
			var px: int = x1 if pi == 0 else x2
			var pr: int = int(rows[px])
			var ptiles: Array = [Vector2i(px, pr), Vector2i(px, pr + 1)]
			var entries: Array = [Vector2i(px, pr - 1), Vector2i(px, pr + 2)]
			# Pass und Zugang begehbar machen - auch wenn dort vorher Wasser
			# oder ein Gebirgshaufen lag.
			for pt in ptiles + entries:
				var pv: Vector2i = pt
				if pv.y >= 0 and pv.y < MAP_HEIGHT:
					tiles[pv.y * MAP_WIDTH + pv.x] = MapGen.TILE_GRASS
					_ridge_cells.erase(pv)
			passes.append({
				"ridge": ri,
				"tiles": ptiles,
				"entries": entries,
				"gate": (pi == 0) == gate_first,
				"color": String(MapObj.KEY_COLORS[ri % MapObj.KEY_COLORS.size()]),
			})
	return passes


# Tor bzw. Passwaechter in jeden Pass, dazu je Farbe ein Schluesselmeister
# irgendwo auf der Karte (Gras/Wald, nicht auf einem Pass, Abstand zu allem).
func _place_pass_content(passes: Array, seed_value: int) -> void:
	if passes.is_empty():
		return
	var rr := DeterministicRng.new(seed_value * 53 + 11)
	var tiles: Array = _map["tiles"]
	var colors: Array = []
	for ps in passes:
		var p: Vector2i = (ps["tiles"] as Array)[0]
		var col: String = String(ps["color"])
		if bool(ps["gate"]):
			_objects.append({"pos": p, "kind": OBJECT_BORDER_GATE, "owner": OWNER_NEUTRAL,
				"guard": 0, "guard_unit": "", "gold": 0, "resource": col, "amount": 0})
			colors.append(col)
		else:
			_monsters.append({"pos": p, "strength": MapObj.PASS_GUARD_STRENGTH,
				"unit": _pick_monster_unit(MapObj.PASS_GUARD_STRENGTH, rr.next_int(0, 1 << 20)),
				"pass_guard": true})
	for col2 in colors:
		for _try in range(600):
			var q := Vector2i(rr.next_int(0, MAP_WIDTH - 1), rr.next_int(0, MAP_HEIGHT - 1))
			var tt: int = int(tiles[q.y * MAP_WIDTH + q.x])
			if tt != MapGen.TILE_GRASS and tt != MapGen.TILE_FOREST:
				continue
			if _pass_tiles.has(q) or _city_at(q) >= 0 or _monster_at(q) >= 0:
				continue
			var near: bool = false
			for o in _objects:
				var op: Vector2i = o["pos"]
				if absi(op.x - q.x) + absi(op.y - q.y) < 2:
					near = true
					break
			for c in _cities:
				var cp: Vector2i = c["pos"]
				if absi(cp.x - q.x) + absi(cp.y - q.y) < MapObj.KEYMASTER_MIN_DIST:
					near = true
					break
			if near:
				continue
			_objects.append({"pos": q, "kind": OBJECT_KEYMASTER, "owner": OWNER_NEUTRAL,
				"guard": 0, "guard_unit": "", "gold": 0, "resource": col2, "amount": 0})
			break


# Jeder kommt zu jedem (It. 96): Staedte, Objekte, Monster und Pass-Zugaenge
# haengen zusammen, ohne Grenztor. Laeuft als LETZTES, nach allem Wuerfeln -
# so stehen auf jeder Karte dieselben Dinge an derselben Stelle wie vorher,
# und alte Spielstaende bekommen nur Furten dazu.
#
# `around` (It. 113): ein zweiter Lauf, seit Staedte und Gebaeude sperren.
# Gebaeude sind da schon zur Seite gerueckt (_clear_ways); wo das nicht
# reicht, kommt neben dem Hindernis ein Weg dazu.
func _link_land(tiles: Array, around: bool = false) -> void:
	var must: Array = []
	for c in _cities:
		must.append(Vector2i(c["pos"]))
	for ps in (_map.get("passes", []) as Array):
		for pt in (ps["entries"] as Array):
			if Rect2i(0, 0, MAP_WIDTH, MAP_HEIGHT).has_point(Vector2i(pt)):
				must.append(Vector2i(pt))
	for o in _objects:
		if int(o["kind"]) != OBJECT_BORDER_GATE:
			must.append(Vector2i(o["pos"]))
	for m in _monsters:
		must.append(Vector2i(m["pos"]))
	var closed: Dictionary = _ridge_cells.duplicate()
	closed.merge(_gate_map())
	var solid: Dictionary = {}
	if around:
		solid = _fixed_cells()
		must.push_front(_hub(solid))
		# Verstopft eine Stadt den Ausgang eines Tals, darf der Riegel an ihr
		# ein Feld hergeben. Er ist zwei dick, offen ist er damit nicht.
		for c in _cities:
			for d in MapLink.DIRS:
				var side: Vector2i = Vector2i(c["pos"]) + (d as Vector2i)
				if _ridge_cells.has(side):
					closed.erase(side)
		# Steht eine Stadt genau vor einem Pass, darf er seitlich ein Feld
		# breiter werden. Am Waechter oder Tor kommt man trotzdem nicht vorbei:
		# die andere Haelfte des Riegels bleibt zu.
		for ps in (_map.get("passes", []) as Array):
			for k in range(2):
				var pt: Vector2i = Vector2i((ps["tiles"] as Array)[k])
				var out: Vector2i = Vector2i(0, k * 2 - 1)
				if _city_at(pt + out) >= 0:
					closed.erase(pt + Vector2i(1, 0))
					closed.erase(pt + Vector2i(-1, 0))
				elif _city_at(pt + out * 2) >= 0:
					closed.erase(pt + out + Vector2i(1, 0))
					closed.erase(pt + out + Vector2i(-1, 0))
	# Die geoeffneten Felder merkt sich `ways` (Feld -> Gelaende vorher), und sie
	# kommen in den Spielstand: beim Laden wird die Karte ohne die gewaehlte
	# Startstadt neu gebaut und oeffnete sonst andere. Bis It. 113 war deshalb
	# auf etwa jeder zehnten Karte nach dem Laden ein Feld Gebirge, das vorher
	# begehbar war.
	var before: Array = tiles.duplicate()
	var ways: Dictionary = _map.get("ways", {})
	for c in MapLink.connect_all(tiles, MAP_WIDTH, MAP_HEIGHT, must, closed, solid):
		var i: int = c.y * MAP_WIDTH + c.x
		_ridge_cells.erase(c)
		if not ways.has(i):
			ways[i] = int(before[i])
	_map["ways"] = ways


# Gebaeude zur Seite, Wege daneben (It. 113). Mehrmals: ein neuer Weg schafft
# auch neuen Platz zum Ausweichen.
func _open_ways() -> void:
	var tiles: Array = _map["tiles"]
	for _k in range(5):
		if _clear_ways():
			return
		_link_land(tiles, true)
	# Auf einer von hundert Karten ist alles so zugestellt, dass kein Platz zum
	# Ausweichen bleibt: dann verschwindet, was im Weg steht.
	for _k in range(20):
		var fixed: Dictionary = _fixed_cells()
		var hub: Vector2i = _hub(fixed)
		var cut: Array = _cut_off(_dijkstra(hub, false, 0, {}, fixed))
		var gone: bool = false
		for p in _buildings_between(hub, cut, fixed) + cut:
			var oi: int = _object_at(p)
			if oi >= 0 and not [OBJECT_KEYMASTER, OBJECT_PORTAL].has(int(_objects[oi]["kind"])):
				_objects.remove_at(oi)
				gone = true
				break
		if not gone:
			return


# Nach dem Laden: eigene Wege zurueck, die des Spielstands hinein.
# null = Spielstand von vor It. 113: die eigenen behalten, Gebaeude ruecken.
func _restore_ways(saved: Variant) -> void:
	if saved == null:
		_open_ways()
		return
	var tiles: Array = _map["tiles"]
	var mine: Dictionary = _map.get("ways", {})
	for i in mine.keys():
		tiles[i] = mine[i]
	_map["ways"] = {}
	for iv in saved:
		var i: int = int(iv)
		if not Move.is_passable(int(tiles[i])):
			_map["ways"][i] = int(tiles[i])
			tiles[i] = MapLink.SAND if int(tiles[i]) == MapLink.WATER else MapLink.GRASS
	_open_ways()


# Staedte, Gebaeude und Funde. Nur Monster fehlen: die raeumt man weg, und
# manche SOLLEN etwas bewachen. Funde zaehlen mit, obwohl man sie aufsammeln
# koennte - sonst war der Held am ersten Tag von Truhen eingemauert.
func _fixed_cells() -> Dictionary:
	var out: Dictionary = {}
	for c in _cities:
		out[Vector2i(c["pos"])] = true
	for o in _objects:
		if int(o["kind"]) != OBJECT_BORDER_GATE:
			out[Vector2i(o["pos"])] = true
	return out


# Kein Gebaeude darf ein Stueck Karte absperren (It. 113). Gemessen: auf fast
# der Haelfte der Karten taten es welche, meist vor einem Pass, in einer Ecke
# oder als Kette ueber Eck. Gesucht wird der Weg, der die WENIGSTEN Gebaeude
# kreuzt; genau die ruecken auf den naechsten Platz, wo sie nichts
# versperren. Laeuft auch nach dem Laden: aeltere Spielstaende
# haben ihre Gebaeude noch an der alten Stelle.
func _clear_ways() -> bool:
	if _cities.is_empty():
		return true
	for _round in range(300):
		var fixed: Dictionary = _fixed_cells()
		var start: Vector2i = _hub(fixed)
		var seen: Dictionary = _dijkstra(start, false, 0, {}, fixed)
		var cut: Array = _cut_off(seen)
		if cut.is_empty():
			return true
		var moved: bool = false
		var between: Array = _buildings_between(start, cut, fixed)
		if between.is_empty():
			# Stadt oder Riegel davor: dann zieht das Ziel selbst um.
			between = cut.filter(func(p: Vector2i) -> bool: return _object_at(p) >= 0)
		for p in between:
			var oi: int = _object_at(p)
			var to: Vector2i = _open_spot(p, _fixed_cells(), seen)
			if oi >= 0 and to.x >= 0:
				_objects[oi]["pos"] = to
				moved = true
		if not moved:
			return false
	return false


# Die Gebaeude auf dem Weg zum naechstbesten Ziel aus `cut`. Jedes zaehlt 1,
# freies Feld 0 - zwei Listen statt Vorrangschlange.
func _buildings_between(start: Vector2i, cut: Array, fixed: Dictionary) -> Array:
	var tiles: Array = _map["tiles"]
	var gates: Dictionary = _gate_map()
	var goals: Dictionary = {}
	for c in cut:
		goals[c] = true
	var from: Dictionary = {start: start}
	var now: Array = [start]
	while not now.is_empty():
		var later: Array = []
		while not now.is_empty():
			var p: Vector2i = now.pop_back()
			for d in MapLink.DIRS:
				var q: Vector2i = p + (d as Vector2i)
				if from.has(q) or q.x < 0 or q.y < 0 or q.x >= MAP_WIDTH or q.y >= MAP_HEIGHT \
						or gates.has(q) or not Move.is_passable(int(tiles[q.y * MAP_WIDTH + q.x])):
					continue
				from[q] = p
				if goals.has(q):
					var out: Array = []
					var cur: Vector2i = p
					while cur != start:
						if fixed.has(cur):
							out.append(cur)
						cur = from[cur]
					if not out.is_empty():
						return out
				# Durch eine Stadt fuehrt nie ein Weg.
				if fixed.has(q):
					if _city_at(q) < 0:
						later.append(q)
				else:
					now.append(q)
		now = later
	return []


func _city_cut_off() -> bool:
	var fixed: Dictionary = _fixed_cells()
	return _cut_off(_dijkstra(_hub(fixed), false, 0, {}, fixed)).any(
		func(p: Vector2i) -> bool: return _city_at(p) >= 0)


# Ein FREIES Feld neben einer Stadt, von dem aus man am weitesten kommt. Nicht
# die Stadt selbst: steht sie im Engpass, saehe von ihr aus beides offen aus.
func _hub(fixed: Dictionary) -> Vector2i:
	var best: Vector2i = Vector2i(_cities[0]["pos"])
	var most: int = -1
	for c in _cities:
		for d in MapLink.DIRS:
			var q: Vector2i = Vector2i(c["pos"]) + (d as Vector2i)
			if not _walkable(q, fixed) or _gate_map().has(q):
				continue
			var n: int = _dijkstra(q, false, 0, {}, fixed).size()
			if n > most:
				most = n
				best = q
		if most > MAP_WIDTH * MAP_HEIGHT / 3:
			break
	return best


# Was von `seen` aus nicht zu erreichen ist, aber muss.
func _cut_off(seen: Dictionary) -> Array:
	var out: Array = []
	for c in _cities:
		if not seen.has(Vector2i(c["pos"])):
			out.append(Vector2i(c["pos"]))
	for o in _objects:
		if int(o["kind"]) != OBJECT_BORDER_GATE and not seen.has(Vector2i(o["pos"])):
			out.append(Vector2i(o["pos"]))
	for m in _monsters:
		if not seen.has(Vector2i(m["pos"])):
			out.append(Vector2i(m["pos"]))
	return out


# Naechstes Feld, auf dem ein Gebaeude nichts versperrt - lieber eines mit
# viel Platz drumherum. Nur im erreichbaren Teil (`seen`): so ist jeder Umzug
# ein Fortschritt, und die Suche endet.
func _open_spot(from: Vector2i, fixed: Dictionary, seen: Dictionary) -> Vector2i:
	var taken: Dictionary = _solid_cells()
	var rest: Dictionary = fixed.duplicate()
	rest.erase(from)
	var tiles: Array = _map["tiles"]
	var best := Vector2i(-1, -1)
	var best_v: int = 1 << 30
	for y in range(MAP_HEIGHT):
		for x in range(MAP_WIDTH):
			var p := Vector2i(x, y)
			var t: int = int(tiles[y * MAP_WIDTH + x])
			var d: int = absi(x - from.x) + absi(y - from.y)
			if d == 0 or d * 2 >= best_v or (t != MapGen.TILE_GRASS and t != MapGen.TILE_FOREST) \
					or _pass_tiles.has(p) or taken.has(p) or not seen.has(p):
				continue
			var tight: int = _tightness(p, rest)
			if tight >= 0 and d * 2 + tight < best_v:
				best = p
				best_v = d * 2 + tight
	return best


const RING := [Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1),
	Vector2i(0, 1), Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(-1, -1)]


# Wie viele der acht Nachbarfelder sind zu? -1 = ein Gebaeude hier wuerde
# etwas abtrennen. Regel: die freien Felder ringsum haengen in EINEM Stueck
# zusammen, und kein Nachbargebaeude verliert seinen letzten Zugang.
func _tightness(p: Vector2i, fixed: Dictionary) -> int:
	var open: Array = []
	for d in RING:
		open.append(_walkable(p + (d as Vector2i), fixed))
	var parts: int = 0
	for k in range(8):
		# Ein Stueck beginnt, wo ein freies Feld auf ein gesperrtes folgt;
		# Ecken allein zaehlen nicht, ueber sie fuehrt kein Schritt zu `p`.
		if open[k] and not open[(k + 7) % 8] and (k % 2 == 0 or open[(k + 1) % 8]):
			parts += 1
	if parts > 1 or not (open[0] or open[2] or open[4] or open[6]):
		return -1
	for k in range(0, 8, 2):
		var q: Vector2i = p + (RING[k] as Vector2i)
		if not fixed.has(q):
			continue
		var ways: int = 0
		for d in MapLink.DIRS:
			if q + (d as Vector2i) != p and _walkable(q + (d as Vector2i), fixed):
				ways += 1
		if ways == 0:
			return -1
	return open.count(false)


func _walkable(q: Vector2i, fixed: Dictionary) -> bool:
	return q.x >= 0 and q.y >= 0 and q.x < MAP_WIDTH and q.y < MAP_HEIGHT \
		and not fixed.has(q) and Move.is_passable(int((_map["tiles"] as Array)[q.y * MAP_WIDTH + q.x]))



# Saegewerk und Erzgrube vor JEDER Startburg (It. 99), wie in Heroes. Bis
# dahin lagen sechs Minen irgendwo auf der Karte: das eine Saegewerk war oft
# ein Dutzend Felder weit weg, und dem Spieler fehlten Minen ganz.
#
# EIGENER Wuerfel und nach allem anderen: Karten behalten ihre uebrige Folge.
func _place_home_mines(seed_value: int) -> void:
	var rr := DeterministicRng.new(seed_value * 67 + 5)
	var tiles: Array = _map["tiles"]
	var closed: Dictionary = _gate_map()
	for m in _monsters:
		closed[Vector2i(m["pos"])] = true
	for c in _cities:
		if int(c["owner"]) == OWNER_NEUTRAL:
			continue
		# Erst Plaetze ohne Kampf auf dem Weg. Ist eine Burg von Monstern
		# umstellt, zaehlt der Weg an ihnen vorbei: lieber eine Mine hinter
		# einer Wache als gar keine.
		# Zuletzt darf sie auch auf rauhem Boden stehen.
		var past: Dictionary = _steps_from(Vector2i(c["pos"]), tiles, _gate_map())
		var ways: Array = [[_steps_from(Vector2i(c["pos"]), tiles, closed), false],
			[past, false], [past, true]]
		for res in HOME_MINES:
			var spots: Array = []
			for way in ways:
				var steps: Dictionary = way[0]
				for reach in HOME_MINE_REACH:
					for cell in steps.keys():
						var d: int = int(steps[cell])
						if d >= HOME_MINE_MIN and d <= int(reach) \
								and _monster_at(cell) < 0 and _mine_fits(cell, tiles, bool(way[1])):
							spots.append(cell)
					if not spots.is_empty():
						break
				if not spots.is_empty():
					break
			spots.sort()
			var at := Vector2i(-1, -1)
			if not spots.is_empty():
				at = spots[rr.next_int(0, spots.size() - 1)]
			if at.x < 0 or int(past.get(at, 99)) > HOME_MINE_NEAR:
				# Alles zugestellt (It. 113): die Mine nimmt den Platz eines
				# Fundes in der Naehe, der zieht um. Wo schon etwas stand,
				# versperrt sie nichts Neues.
				var swap: Vector2i = _make_room(past)
				if swap.x >= 0:
					at = swap
			if at.x < 0:
				continue
			_objects.append({
				"pos": at,
				"kind": OBJECT_MINE, "owner": OWNER_NEUTRAL,
				"guard": 0, "guard_unit": "",
				"gold": int(MINE_YIELD[res]), "resource": String(res), "amount": 0,
			})


# Raeumt den naechsten Fund, der einer Startburg im Weg liegt, und gibt dessen
# Platz zurueck.
func _make_room(steps: Dictionary) -> Vector2i:
	var best: int = -1
	var best_d: int = HOME_MINE_NEAR + 1
	for i in range(_objects.size()):
		var d: int = int(steps.get(Vector2i(_objects[i]["pos"]), 99))
		var k: int = int(_objects[i]["kind"])
		if d >= HOME_MINE_MIN and d < best_d and (k == OBJECT_PILE or k == OBJECT_TREASURE \
				or k == OBJECT_CAMPFIRE):
			best = i
			best_d = d
	if best < 0:
		return Vector2i(-1, -1)
	var at: Vector2i = Vector2i(_objects[best]["pos"])
	var fixed: Dictionary = _fixed_cells()
	var to: Vector2i = _open_spot(at, fixed, _dijkstra(_hub(fixed), false, 0, {}, fixed))
	if to.x >= 0:
		_objects[best]["pos"] = to
	else:
		_objects.remove_at(best)
	return at


# Schritte zu Fuss (ohne Gelaendekosten) von einem Feld aus.
func _steps_from(start: Vector2i, tiles: Array, closed: Dictionary) -> Dictionary:
	var out: Dictionary = {start: 0}
	var queue: Array = [start]
	while not queue.is_empty():
		var p: Vector2i = queue.pop_front()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q: Vector2i = p + d
			if q.x < 0 or q.y < 0 or q.x >= MAP_WIDTH or q.y >= MAP_HEIGHT \
					or out.has(q) or closed.has(q) \
					or Move.step_cost(int(tiles[q.y * MAP_WIDTH + q.x])) <= 0:
				continue
			out[q] = int(out[p]) + 1
			queue.append(q)
	return out


func _mine_fits(cell: Vector2i, tiles: Array, rough: bool = false) -> bool:
	var t: int = int(tiles[cell.y * MAP_WIDTH + cell.x])
	if (t != 0 and t != 1 and not rough) or _pass_tiles.has(cell):
		return false
	if _tightness(cell, _fixed_cells()) < 0:
		return false
	for o in _objects:
		var op: Vector2i = o["pos"]
		if absi(op.x - cell.x) + absi(op.y - cell.y) < 2:
			return false
	for c in _cities:
		var cp: Vector2i = c["pos"]
		if absi(cp.x - cell.x) + absi(cp.y - cell.y) < 2:
			return false
	return true


# Zone eines Feldes: 0 oberhalb des ersten Riegels, 1 dazwischen, 2 unten.
# Naeherung ueber die Grundreihe - der Riegel schlaengelt sich um eine
# Reihe, und auf ihm selbst steht nichts, also genuegt das fuer Staedte.
func _zone_of(p: Vector2i) -> int:
	var z: int = 0
	for base in MapObj.RIDGE_ROWS:
		if p.y > int(base):
			z += 1
	return z


# Feld -> Farbe aller Grenztore.
func _gate_map() -> Dictionary:
	var out: Dictionary = {}
	for o in _objects:
		if int(o["kind"]) == OBJECT_BORDER_GATE:
			out[Vector2i(o["pos"])] = String(o.get("resource", ""))
	return out


func _recompute_costs() -> void:
	# Ohne Helden gibt es keine Reichweite (M13b: der letzte kann fallen).
	if _hero == null:
		_costs = {}
		_plan_refresh()
		return
	_costs = _dijkstra(_hero.position, true, Skills.pathfinding_tier(_hero.skills),
		{}, _solid_cells(true))
	_plan_refresh()


func _init_fog_arrays() -> void:
	# Spieler-Fog + je ein Fog-Array pro KI auf HIDDEN setzen. Wird am
	# Start einer neuen Karte aufgerufen, danach nur noch per
	# _recompute_fog_player / _recompute_fog_ai gepflegt (setzt VISIBLE
	# zurueck auf EXPLORED und markiert neue Sichtfelder).
	var total: int = MAP_WIDTH * MAP_HEIGHT
	_fog_player.resize(total)
	for i in range(total):
		_fog_player[i] = FOG_HIDDEN
	for e in _enemies:
		var efog: Array = []
		efog.resize(total)
		for i in range(total):
			efog[i] = FOG_HIDDEN
		e["fog"] = efog


func _fog_mark(arr: Array, center: Vector2i, radius: int) -> void:
	# Manhattan-Scheibe um center auf VISIBLE. Randfelder (EXPLORED) bleiben
	# erst durch _recompute_fog erhalten, wenn diese Funktion vorher alles
	# VISIBLE -> EXPLORED demoted hat.
	for dy in range(-radius, radius + 1):
		var ay: int = center.y + dy
		if ay < 0 or ay >= MAP_HEIGHT:
			continue
		var remain: int = radius - abs(dy)
		for dx in range(-remain, remain + 1):
			var ax: int = center.x + dx
			if ax < 0 or ax >= MAP_WIDTH:
				continue
			arr[ay * MAP_WIDTH + ax] = FOG_VISIBLE


func _recompute_fog_player() -> void:
	# Wird nach Heldenbewegung und nach jedem KI-Zug aufgerufen. Setzt
	# erst VISIBLE zurueck auf EXPLORED, markiert dann alle aktuellen
	# Sichtquellen des Spielers (Held + eigene Staedte + eigene Minen/
	# Schatzfelder) und aktualisiert zum Schluss die Sichtungen der
	# KI-Helden (Ghost-Marker "Info rottet" im Draw).
	var arr: Array = _fog_player
	var total: int = MAP_WIDTH * MAP_HEIGHT
	for i in range(total):
		if int(arr[i]) == FOG_VISIBLE:
			arr[i] = FOG_EXPLORED
	# JEDER eigene Held deckt auf (M13a) - nicht nur der aktive. Sonst
	# sieht der Spieler beim Umschalten die Umgebung seines anderen Helden
	# nicht mehr, und der Nebel wechselt bei jedem Wechsel das Bild. Das
	# ist der Fehler, den der Save-Roundtrip-Test gefunden hat: einmal
	# aufgezeichnet mit Held A als aktivem, einmal mit B - zwei
	# verschiedene Nebelbilder.
	for h in _heroes:
		var ph: Hero = h as Hero
		if ph != null:
			_fog_mark(arr, ph.position, _hero_sight_of(ph))
	for city in _cities:
		if int(city["owner"]) == OWNER_HERO:
			_fog_mark(arr, Vector2i(city["pos"]), CITY_SIGHT)
	for obj in _objects:
		if int(obj.get("owner", OWNER_NEUTRAL)) == OWNER_HERO:
			_fog_mark(arr, Vector2i(obj["pos"]), _object_sight(obj))
	for i in range(_enemies.size()):
		var eh: Hero = _enemies[i]["hero"] as Hero
		if eh == null:
			continue
		if _fog_get(arr, eh.position) == FOG_VISIBLE:
			_ai_seen_by_player[i]["pos"] = eh.position
			_ai_seen_by_player[i]["turn"] = _turn_number


func _recompute_fog_ai(idx: int) -> void:
	# Spiegel-Funktion zu _recompute_fog_player aus Sicht einer KI. Jede
	# KI pflegt ihr eigenes Fog-Array und ihre eigene Sichtung des
	# Spieler-Helden (relevant fuer Ziel-Auswahl "Hero jagen").
	if idx < 0 or idx >= _enemies.size():
		return
	var e: Dictionary = _enemies[idx]
	var arr: Array = e["fog"]
	var oid: int = int(e["owner_id"])
	var total: int = MAP_WIDTH * MAP_HEIGHT
	for j in range(total):
		if int(arr[j]) == FOG_VISIBLE:
			arr[j] = FOG_EXPLORED
	var eh: Hero = e["hero"] as Hero
	if eh != null:
		_fog_mark(arr, eh.position, HERO_SIGHT)
	for city in _cities:
		if int(city["owner"]) == oid:
			_fog_mark(arr, Vector2i(city["pos"]), CITY_SIGHT)
	for obj in _objects:
		if int(obj.get("owner", OWNER_NEUTRAL)) == oid:
			_fog_mark(arr, Vector2i(obj["pos"]), _object_sight(obj))
	# JEDER Held des Spielers zaehlt (It. 94), gemerkt wird der schwaechste:
	# vorher sah die KI nur den gerade ausgewaehlten.
	var weakest: Hero = null
	for ph in _heroes:
		var h: Hero = ph as Hero
		if h != null and _fog_get(arr, h.position) == FOG_VISIBLE \
				and (weakest == null or _hero_power(h, OWNER_HERO) < _hero_power(weakest, OWNER_HERO)):
			weakest = h
	if weakest != null:
		e["player_last_seen_pos"] = weakest.position
		e["player_last_seen_turn"] = _turn_number
		e["player_last_seen_army"] = _hero_power(weakest, OWNER_HERO)
	# Rivalisierende KI-Helden: wenn aktuell im Sichtfeld, deren Position
	# und Runde merken. Target-Auswahl nutzt die Sichtungen genau wie
	# beim Spieler-Helden - damit greifen sich KIs im Free-for-All auch
	# untereinander an und bilden nicht automatisch eine 3v1-Front gegen
	# den Spieler.
	var rs: Dictionary = e.get("rivals_seen", {})
	for j in range(_enemies.size()):
		if j == idx:
			continue
		var rh: Hero = _enemies[j]["hero"] as Hero
		if rh == null:
			continue
		if _fog_get(arr, rh.position) == FOG_VISIBLE:
			var rid: int = int(_enemies[j]["owner_id"])
			rs[rid] = {"pos": rh.position, "turn": _turn_number}
	e["rivals_seen"] = rs


func _fog_get(arr: Array, p: Vector2i) -> int:
	if p.x < 0 or p.x >= MAP_WIDTH or p.y < 0 or p.y >= MAP_HEIGHT:
		return FOG_HIDDEN
	return int(arr[p.y * MAP_WIDTH + p.x])


func _is_ai_owner(owner: int) -> bool:
	return owner >= OWNER_AI_MIN and owner <= OWNER_AI_MAX


func _ai_index_for_owner(owner: int) -> int:
	for i in range(_enemies.size()):
		if int(_enemies[i]["owner_id"]) == owner:
			return i
	return -1


func _ai_index_at(pos: Vector2i) -> int:
	# Erste KI mit Held auf pos. Kollisionen koennen im Free-for-All
	# entstehen, wenn zwei KIs dasselbe Ziel nehmen - dann gewinnt die
	# mit niedrigerem Index (deterministisch).
	for i in range(_enemies.size()):
		var eh: Hero = _enemies[i]["hero"] as Hero
		if eh != null and eh.position == pos:
			return i
	return -1


# EINE Regel fuer alle drei Prognosen (Monster, Objekt-Wache, Garnison).
# Vorher stand die Dreifach-Abfrage dreimal im Zeichencode, jedes Mal mit
# eigenen Vergleichen - und alle drei verglichen Stueckzahlen.
#   rot  = die Verteidigung ist wertvoller als die eigene Armee
#   gelb = knapp: Sieg wahrscheinlich, aber mit Verlusten
#   gruen = mindestens doppelt so stark
const THREAT_SAFE_FACTOR := 2.0

func _threat_color(own_gold: int, threat_gold: int) -> Color:
	if threat_gold <= 0:
		return Color(0.45, 1.0, 0.45)
	if own_gold < threat_gold:
		return Color(1.0, 0.35, 0.35)
	if float(own_gold) >= float(threat_gold) * THREAT_SAFE_FACTOR:
		return Color(0.45, 1.0, 0.45)
	return Color(1.0, 0.92, 0.35)


func _ai_ring_color(owner_id: int) -> Color:
	# Ring-/Hero-Farbe pro KI-owner_id. Rot fuer die klassische "Gegner"-
	# Rolle (owner_id 1), violett und orange als Reserve fuer 2 und 3.
	match owner_id:
		1: return Color(0.85, 0.15, 0.15)
		2: return Color(0.70, 0.30, 0.85)
		3: return Color(0.95, 0.55, 0.15)
	return Color(0.85, 0.15, 0.15)


# EIN FELD, EINE SACHE (It. 113, Wunsch des Nutzers). Auf jedem dieser Felder
# steht etwas: Stadt, Gebaeude, Fund, Monster oder Held. Man kann hingehen -
# und kaempft, besucht oder nimmt es -, aber nicht hindurch. So sperrt ein
# Held einen Pass. Grenztore sind Durchgaenge und fehlen hier.
#
# Gilt fuer den Spieler und die Gegner gleich. `seen_only`: Gegner im Nebel
# zaehlen nicht - sonst verriete ein Umweg, wo sie stehen. Trifft man auf so
# einen, haelt der Held davor an (_walk_to).
func _solid_cells(seen_only: bool = false) -> Dictionary:
	var out: Dictionary = {}
	for c in _cities:
		out[Vector2i(c["pos"])] = true
	for o in _objects:
		if int(o["kind"]) != OBJECT_BORDER_GATE:
			out[Vector2i(o["pos"])] = true
	for m in _monsters:
		out[Vector2i(m["pos"])] = true
	for h in _heroes:
		out[(h as Hero).position] = true
	for e in _enemies:
		var eh: Hero = e["hero"] as Hero
		if eh != null and (not seen_only or _fog_get(_fog_player, eh.position) == FOG_VISIBLE):
			out[eh.position] = true
	return out


func _dijkstra(start: Vector2i, monsters_block: bool,
		pathfinding_tier: int = 0, walls: Dictionary = {},
		solid: Dictionary = {}, keys: Array = []) -> Dictionary:
	# Dijkstra inline: static-Calls auf class_name Pathfinder liefern
	# im Android-Export leere Dicts zurueck (gleiches Problem wie bei
	# MapGen). Also hier direkt gerechnet.
	# monsters_block: der Spielerheld - seine Schluessel oeffnen Grenztore.
	# `keys`: die der KI, fuer die gerechnet wird (It. 115). `walls`: gar nicht betretbar. `solid`: Ziel ja,
	# Zwischenstation nein (_solid_cells).
	var tiles: Array = _map["tiles"]
	var costs: Dictionary = {}
	costs[start] = 0
	# Grenztore (It. 82): offen nur mit dem Schluessel der Partei, die laeuft.
	var gates: Dictionary = _gate_map()
	# 4 Richtungen als feste Vector2i-Variablen (statt Array-Literal
	# im for-Loop), damit GDScript keine Variant-Konvertierung braucht.
	var dir_e := Vector2i(1, 0)
	var dir_w := Vector2i(-1, 0)
	var dir_s := Vector2i(0, 1)
	var dir_n := Vector2i(0, -1)
	var open: Array = [start]
	var guard := 0
	var cap: int = MAP_WIDTH * MAP_HEIGHT * 4 + 10
	while open.size() > 0 and guard < cap:
		guard += 1
		var best_idx := 0
		var best_cost: int = int(costs[open[0]])
		for i in range(1, open.size()):
			var c: int = int(costs[open[i]])
			if c < best_cost:
				best_cost = c
				best_idx = i
		var cur: Vector2i = open[best_idx]
		open.remove_at(best_idx)
		var cur_cost: int = int(costs[cur])
		# Besetztes Feld: erreichbar (steht schon in costs), aber hier ist
		# der Weg zu Ende.
		if cur != start and (solid.has(cur) or (monsters_block and _monster_at(cur) >= 0)):
			continue
		for di in range(4):
			var d: Vector2i = dir_e
			if di == 1: d = dir_w
			elif di == 2: d = dir_s
			elif di == 3: d = dir_n
			var nx: int = cur.x + d.x
			var ny: int = cur.y + d.y
			if nx < 0 or nx >= MAP_WIDTH or ny < 0 or ny >= MAP_HEIGHT:
				continue
			if not gates.is_empty() and gates.has(Vector2i(nx, ny)):
				if not (_keys if monsters_block else keys).has(String(gates[Vector2i(nx, ny)])):
					continue
			if walls.has(Vector2i(nx, ny)):
				continue
			var t: int = int(tiles[ny * MAP_WIDTH + nx])
			# Kosten aus dem preload-Modul Movement: Cross-File-Aufrufe
			# ueber class_name (MapGen.terrain_cost) koennen im
			# Android-Export 0 liefern - dann waere das ganze Grid
			# unpassierbar und Held wie KI stehen fest. preload-Module
			# haben dieses Problem nicht (gleiches Muster wie Abilities
			# im Kampf-Screen), deshalb stehen die Zahlen jetzt EINMAL
			# im Baum statt dreimal.
			var step: int = Move.step_cost(t, pathfinding_tier)
			if step <= 0:
				continue
			var next_cost: int = cur_cost + step
			var key := Vector2i(nx, ny)
			if not costs.has(key) or next_cost < int(costs[key]):
				costs[key] = next_cost
				open.append(key)
	return costs


func _on_map_resized() -> void:
	if _map.is_empty():
		return
	# Beim ersten Mal den Startzoom setzen, danach den des Spielers
	# behalten. Passt die Karte ganz hinein, zentriert _clamp_view_offset.
	if not _zoom_set and _map_area.size.x > 0.0:
		_zoom_set = true
		_tile_size = _map_area.size.x / START_TILES_ACROSS
	_tile_size = _clamp_zoom(_tile_size)
	_clamp_view_offset()
	_request_redraw()


func _clamp_view_offset() -> void:
	# _view_offset ist die Pixel-Verschiebung des Karten-Origins (oben
	# links, Feld (0,0)). Bei Karte groesser als Viewport muss er
	# zwischen (viewport - map) und 0 liegen. Bei kleinerer Karte
	# zentrieren wir fest.
	var area: Vector2 = _map_area.size
	if _is_3d():
		var c: Vector2 = _view_center()
		var half: Vector2 = area * 0.5 / _tile_size / Vector2(1.0, _view_vscale())
		var m := Vector2(minf(EDGE_TILES, half.x - EDGE_PEEK), minf(EDGE_TILES, half.y - EDGE_PEEK))
		_set_view_center(Vector2(
			clampf(c.x, m.x, float(MAP_WIDTH) - m.x),
			clampf(c.y, m.y, float(MAP_HEIGHT) - m.y)))
		return
	var map_px: Vector2 = Vector2(MAP_WIDTH, MAP_HEIGHT) * _tile_size
	if map_px.x <= area.x:
		_view_offset.x = (area.x - map_px.x) * 0.5
	else:
		_view_offset.x = clamp(_view_offset.x, area.x - map_px.x, 0.0)
	if map_px.y <= area.y:
		_view_offset.y = (area.y - map_px.y) * 0.5
	else:
		_view_offset.y = clamp(_view_offset.y, area.y - map_px.y, 0.0)


# --- Ausschnitt: EINE Umrechnung fuer beide Ansichten (It. 87) ------------
#
# Kartenpunkte in Kacheln, Feld (x, y) belegt [x, x+1) x [y, y+1).
# `_view_vscale` ist der ganze Unterschied zwischen 2D und 3D: die
# Raumkamera blickt flach, eine Kachel ist im Bild nur gut halb so hoch wie
# breit. Bis It. 86 rechneten Schieben, Riegel und Minikarte auch in 3D mit
# quadratischen Kacheln - die Karte blieb senkrecht hinter dem Finger
# zurueck.

func _is_3d() -> bool:
	return _map3d_on and _map3d != null


func _view_vscale() -> float:
	return _map3d.vertical_scale() if _is_3d() else 1.0


func _view_center() -> Vector2:
	return (_map_area.size * 0.5 - _view_offset) / _tile_size


func _set_view_center(c: Vector2) -> void:
	_view_offset = _map_area.size * 0.5 - c * _tile_size


func _map_point_at(pos: Vector2) -> Vector2:
	var d: Vector2 = (pos - _map_area.size * 0.5) / _tile_size
	return _view_center() + Vector2(d.x, d.y / _view_vscale())


func _pixel_of_point(p: Vector2) -> Vector2:
	var d: Vector2 = (p - _view_center()) * _tile_size
	return _map_area.size * 0.5 + Vector2(d.x, d.y * _view_vscale())


# Weiteste Stufe: die ganze Kartenbreite. Engste: MIN_TILES_ACROSS.
func _clamp_zoom(ts: float) -> float:
	var w: float = maxf(1.0, _map_area.size.x)
	return clampf(ts, w / float(MAP_WIDTH), w / MIN_TILES_ACROSS)


# Zoomen, ohne dass der Punkt unter den Fingern wegrutscht: `anchor` (in
# Kacheln) liegt danach unter dem Bildpunkt `at`.
func _zoom_to(ts: float, anchor: Vector2, at: Vector2) -> void:
	_tile_size = _clamp_zoom(ts)
	var d: Vector2 = (at - _map_area.size * 0.5) / _tile_size
	_set_view_center(anchor - Vector2(d.x, d.y / _view_vscale()))
	_clamp_view_offset()
	_request_view_redraw()


func _center_view_on(tile: Vector2i) -> void:
	# Viewport so verschieben, dass die Mitte der Kachel im Zentrum des
	# MapArea liegt. Danach clamp, damit wir nicht ins Leere scrollen.
	var area: Vector2 = _map_area.size
	var tile_center: Vector2 = Vector2(tile.x, tile.y) * _tile_size + Vector2(_tile_size, _tile_size) * 0.5
	_view_offset = area * 0.5 - tile_center
	_clamp_view_offset()
	_request_redraw()


# Kopfzeile. Vorher stand ALLES in einem rechtsbuendigen Label:
# "T4 W1 M1 J1 L2 0/10 G872 H15 E5 K3 1 Sk / 2 Zo / 1 Ge / 1 Va (+1) XP140".
# Auf dem Geraet war das ein Code-Streifen, den niemand lesen kann. Jetzt
# ZWEI gruppierte Zeilen, und die Armee ist ganz raus - die steht schon im
# Helden-Panel, wo Platz dafuer ist.
const TOPBAR_FONT_SIZE := 21


func _update_labels() -> void:
	_update_resource_bar()
	_update_hero_bar()
	var ml := get_node_or_null(mp_label_path) as Label
	if ml == null:
		return
	# Ohne Helden nur den Kalender zeigen (M13b: der letzte kann fallen,
	# und die Niederlage-Anzeige laeuft danach noch durch diese Funktion).
	if _hero == null:
		ml.text = "%s\nkein Held" % _calendar_long()
		return
	if ml.get_theme_font_size("font_size") != TOPBAR_FONT_SIZE:
		ml.add_theme_font_size_override("font_size", TOPBAR_FONT_SIZE)
	var bonus: int = _combat_bonus()
	var line1: Array = [
		"Stufe %d" % int(_hero.level),
		# In FELDERN, nicht in Punkten: die Punkte-Einheit ist seit M7
		# Teil 2 vierfach feiner (Movement.UNIT), und "Zug 40/40" liest
		# sich auf dem Handy wie ein Fehler.
		"Zug %d/%d" % [Move.tiles_of(int(_hero.mp)), Move.tiles_of(int(_hero.max_mp))],
	]
	# Wochenereignis (M12) nur nennen, wenn es eines gibt - "Ruhige Woche"
	# in jeder Zeile waere Rauschen.
	var wev: Dictionary = _week_event()
	if not WeekFx.is_quiet(wev):
		line1.append(String(wev.get("title", "")))
	if bonus > 0:
		line1.append("Kampf +%d" % bonus)
	# Laufende Schonfrist ohne Stadt (It. 38) - das ist die wichtigste
	# Information auf dem Bildschirm, solange sie laeuft.
	var grace: int = _grace_left()
	if grace >= 0:
		line1.append("OHNE STADT: %d Tage" % grace)
	line1.append("%d Erfahrung" % int(_hero.xp))
	ml.text = _calendar_long() + "\n" + "  ".join(line1)


# --- Kalender-Helper: duenne Delegates auf GameCalendar (core/), wo die
# Mathematik headless getestet wird (tools/test_core_logic.gd). ---
func _day_num() -> int:
	return GameCalendar.day_num(_turn_number)

func _day_of_week() -> int:
	return GameCalendar.day_of_week(_turn_number)

func _calendar_text() -> String:
	return GameCalendar.calendar_text(_turn_number)

func _calendar_long() -> String:
	return GameCalendar.calendar_long(_turn_number)


# --- Pool-Helper ---
# Wochen-Wachstum wird via Bresenham ueber 7 Tage verteilt (Mathe in
# GameCalendar.day_delta), Summe pro Woche entspricht WEEKLY_GROWTH[req].
# Pools stapeln sich - nichts verfaellt. Cap ist nur der Wochen-Durchsatz,
# kein Vorrats-Deckel.
# Ereignis der laufenden Woche. Deterministisch aus Seed und Wochennummer,
# deshalb ohne Zwischenspeicher - der Aufruf ist billig.
func _week_event() -> Dictionary:
	return WeekFx.for_week(_seed, GameCalendar.week_total(_turn_number),
		UnitType.all_ids())


# Einmalige Wirkungen zum Wochenstart. Wachstums-Faktoren laufen NICHT
# hier durch, die holt _pool_cap_for jeden Tag frisch aus _week_event().
func _apply_week_event_start() -> void:
	var ev: Dictionary = _week_event()
	if String(ev.get("kind", "")) != WeekFx.KIND_HARVEST:
		return
	var own: int = 0
	for c in _cities:
		if int(c["owner"]) == OWNER_HERO:
			own += 1
	if own <= 0:
		return
	var gold: int = own * WeekFx.HARVEST_GOLD_PER_CITY
	_purse.add("gold", gold)
	_turn_income += gold


func _pool_cap_for(uid: String) -> int:
	# M4: Wochenrate kommt aus units.json (designte Balance, z.B. 22
	# Speertraeger/Woche), nicht mehr pauschal pro Gebaeude.
	# M12: das Wochenereignis skaliert sie - EIN Ort, damit Tages-Tick und
	# Catch-up beim Neubau automatisch dasselbe rechnen.
	return WeekFx.apply_growth(_week_event(), uid, UnitType.growth_of(uid))


func _day_delta(cap: int, dow: int) -> int:
	return GameCalendar.day_delta(cap, dow)


# Alle Staedte bekommen die Tagesration fuer jedes ihrer produzierenden
# Gebaeude. Auch Neutrale/KI-Staedte ticken mit, damit Eroberung keinen
# Rueckstand auslaesst.
func _daily_pool_tick(dow: int) -> void:
	for c in _cities:
		var pools: Dictionary = c.get("pools", {}) as Dictionary
		var fid: int = int(c["faction"])
		for bid in c["buildings"]:
			for uid in UnitType.units_for_building(fid, String(bid)):
				var delta: int = _day_delta(_pool_cap_for(String(uid)), dow)
				if delta > 0:
					pools[uid] = int(pools.get(uid, 0)) + delta
		c["pools"] = pools


# Frisch gebautes Gebaeude bekommt den Catch-up dieser Woche: was waere
# bis heute geliefert worden, wenn das Gebaeude schon am Montag gestanden
# haette. So ist "Bau am Tag X" gleichwertig zu "stand schon" fuer die
# laufende Woche, ohne dass Tage nachtraeglich doppelt zaehlen.
func _prime_pool_for_building(city: Dictionary, bid: String) -> void:
	var fid: int = int(city["faction"])
	var dow: int = _day_of_week()
	var pools: Dictionary = city.get("pools", {}) as Dictionary
	for uid in UnitType.units_for_building(fid, bid):
		var catch_up: int = GameCalendar.catch_up(_pool_cap_for(String(uid)), dow)
		if catch_up > 0:
			pools[uid] = int(pools.get(uid, 0)) + catch_up
	city["pools"] = pools


# Eigene Zeile fuer die Rohstoffe (It. 93). Vorher "20 H 10 E" in der
# Kopfzeile - und eine Null fehlte ganz. Gold, Holz und Erz stehen IMMER da,
# auch mit 0: die Null ist der Grund, warum man nicht bauen kann.
# Seit It. 102 mit Symbolen (ResStrip.gd), dieselbe Leiste wie in der Stadt.
const ResStrip := preload("res://scripts/ui/ResStrip.gd")
var _res_strip: Control


func _build_resource_bar() -> void:
	var lbl := ResStrip.new()
	lbl.name = "Rohstoffe"
	lbl.anchor_right = 1.0
	lbl.offset_left = 24
	lbl.offset_right = -24
	lbl.offset_top = 104
	lbl.offset_bottom = 152
	add_child(lbl)
	_res_strip = lbl


func _update_resource_bar() -> void:
	if _res_strip != null:
		_res_strip.show_wallet(_purse)


func _build_combat_label() -> void:
	var lbl := Label.new()
	# Oben auf der Karte, unter der Rohstoffleiste. Volle Breite,
	# zentriert, damit die Sieg-Meldung nicht uebersehen wird.
	lbl.anchor_left = 0.0
	lbl.anchor_right = 1.0
	lbl.anchor_top = 0.0
	lbl.anchor_bottom = 0.0
	lbl.offset_left = 24
	lbl.offset_top = 160
	lbl.offset_right = -24
	lbl.offset_bottom = 260
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# ZWEI Zeilen mit Umbruch (It. 50). Ausgeschriebene Meldungen sind
	# laenger als die Kuerzel: "Gegner-Held besiegt! 88 Einheiten
	# gefallen, 98765 Gold und 4321 Erfahrung - Stufe 12 erreicht!" misst
	# 1538 px, die Zeile ist 1032 breit. Ohne Umbruch waere der Satz rechts
	# abgeschnitten - schlechter als jedes Kuerzel. test_messages misst das.
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 34)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lbl)
	_combat_label = lbl


# Heldenleiste am linken Kartenrand (It. 95): welche Helden habe ich, wo sind
# sie, wer kann noch ziehen? Ein Tipp waehlt den Helden UND zeigt ihn - vorher
# musste man ihn auf der Karte suchen oder das Heldenblatt kennen. Erst ab dem
# zweiten Helden, vorher gibt es nichts zu waehlen.
func _build_hero_bar() -> void:
	_hero_bar = VBoxContainer.new()
	_hero_bar.name = "Heldenleiste"
	_hero_bar.position = Vector2(32, 270)
	_hero_bar.add_theme_constant_override("separation", 10)
	_hero_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hero_bar)


func _update_hero_bar() -> void:
	if _hero_bar == null:
		return
	var n: int = _heroes.size() if _heroes.size() > 1 else 0
	while _hero_bar.get_child_count() > n:
		var old: Node = _hero_bar.get_child(_hero_bar.get_child_count() - 1)
		_hero_bar.remove_child(old)
		old.queue_free()
	while _hero_bar.get_child_count() < n:
		var b := Button.new()
		b.custom_minimum_size = Vector2(190, 96)
		b.add_theme_font_size_override("font_size", 24)
		b.pressed.connect(_on_hero_bar.bind(_hero_bar.get_child_count()))
		_hero_bar.add_child(b)
	for i in range(n):
		var h: Hero = _heroes[i] as Hero
		var btn: Button = _hero_bar.get_child(i) as Button
		btn.text = "Held %d\n%s" % [i + 1, "in der Stadt" if _city_at(h.position) >= 0
			else "Zug %d/%d" % [Move.tiles_of(int(h.mp)), Move.tiles_of(int(h.max_mp))]]
		var on: bool = i == _active_hero
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.10, 0.11, 0.15, 0.92)
		box.border_color = Color(1.0, 0.86, 0.30) if on else Color(0.35, 0.37, 0.42)
		box.set_border_width_all(4 if on else 2)
		box.set_corner_radius_all(8)
		for st in ["normal", "hover", "pressed"]:
			btn.add_theme_stylebox_override(st, box)
		btn.add_theme_color_override("font_color",
			Color(1.0, 0.86, 0.30) if on else Color(0.85, 0.87, 0.92))


func _on_hero_bar(idx: int) -> void:
	if _modal_open() or _enemy_skip() or not _walk_settled() or idx >= _heroes.size():
		return
	_switch_hero(idx)
	_center_view_on(_hero.position)


func _set_combat(msg: String) -> void:
	if msg != "":
		GLog.line("* " + msg)
	if _combat_label != null:
		_combat_label.text = msg


func _draw_map() -> void:
	# Bei aktiver 3D-Ansicht wird die 2D-Karte NICHT gezeichnet. Sie laege
	# sonst deckend darueber, und weil beide dasselbe Modell zeigen, waere
	# nicht einmal zu sehen, dass zwei Ansichten uebereinanderliegen.
	# EIN TRICHTER FUER BEIDE ANSICHTEN - dasselbe Muster wie
	# `_field3d_apply` im Kampfschirm. Jeder Weg, der die Karte aendert,
	# ruft schon `queue_redraw`; den Abgleich hier anzuhaengen heisst, dass
	# es keine Stelle gibt, an der man ihn vergessen kann.
	#
	# VORHER LIEF ER IM _process MIT EINEM SCHMUTZIG-BIT, und das war
	# falsch herum: die Zahlen ueber der 3D-Karte brauchen die KAMERA, um
	# ihre Bildpunkte zu rechnen, und die stand beim Zeichnen noch auf
	# ihrem Anfangswert. Ergebnis waren Zahlen in Schriftgroesse 567
	# irgendwo ausserhalb - und danach nie wieder ein Neuzeichnen, das sie
	# korrigiert haette. Auf dem Bild sah es aus, als gaebe es sie nicht.
	_map3d_apply()
	if _map3d_on:
		_draw_map3d_labels()
		_draw_plan()
		_draw_hero_pointer()
		return
	var tiles: Array = _map["tiles"]
	var origin := _map_origin()
	# Kampf-Prognose-Werte einmal vor den Schleifen, damit Staedte UND
	# Monster die gleiche Bonus-Logik fuer ihre Zahlen verwenden.
	var cbonus: int = _combat_bonus()
	var eff: int = _hero.total_count() + cbonus
	# Prognose-Farbe seit It. 38 ueber GOLD, nicht ueber Stueckzahlen. Der
	# Durchspiel-Test hat gezeigt, dass die alte Regel luegt: sie verglich
	# die ANZAHL eigener Einheiten mit der Monster-Staerke, und seit die
	# Monster echte Kreaturen sind, entspricht eine Staerke nicht mehr
	# einer vergleichbaren Einheit. Der Spieler verlor seine Armee an
	# einen Kampf, den die Karte gelb (= Sieg mit Verlusten) anzeigte.
	var eff_gold: int = _player_gold_power()
	var labels: Dictionary = _guard_labels()
	var mfont: Font = ThemeDB.fallback_font
	for y in range(MAP_HEIGHT):
		for x in range(MAP_WIDTH):
			var ti: int = int(tiles[y * MAP_WIDTH + x])
			var pos := origin + Vector2(x * _tile_size, y * _tile_size)
			var rect := Rect2(pos, Vector2(_tile_size - 1.0, _tile_size - 1.0))
			var key := Vector2i(x, y)
			var fog: int = _fog_get(_fog_player, key)
			if fog == FOG_HIDDEN:
				# Gewolkte Nebelkachel statt Volltonschwarz - das schwarze
				# Raster nahm im Screenshot die halbe Karte ein.
				var ftex: Texture2D = _fog_texture(x, y)
				if ftex != null:
					_map_area.draw_texture_rect(ftex, rect, false)
				else:
					_map_area.draw_rect(rect, Color(0.04, 0.04, 0.06), true)
				continue
			var reachable: bool = _costs.has(key) and int(_costs[key]) <= _hero.mp
			# Terrain: zuerst Textur, sonst Color-Fallback. Fog-/Reachability-
			# Dim laeuft als schwarzes Alpha-Overlay, damit das Texturen-Bild
			# nicht doppelt eingefaerbt wird.
			var tex: Texture2D = _terrain_texture(ti, _tile_variant(x, y, TERRAIN_VARIANTS))
			if tex != null:
				_map_area.draw_texture_rect(tex, rect, false)
				_draw_fringes(x, y, ti, rect, tiles)
				if fog == FOG_EXPLORED:
					_map_area.draw_rect(rect, Color(0, 0, 0, 0.55), true)
				elif not reachable:
					_map_area.draw_rect(rect, Color(0, 0, 0, 0.30), true)
			else:
				var col := _terrain_color(ti)
				if fog == FOG_EXPLORED:
					col = col.darkened(0.55)
				elif not reachable:
					col = col.darkened(0.3)
				_map_area.draw_rect(rect, col, true)
			if fog == FOG_VISIBLE and reachable and key != _hero.position:
				_map_area.draw_rect(rect, Color(1.0, 1.0, 1.0, 0.25), false, 2.0)

	# Staedte: farbiges Viereck pro Fraktion. Neutraler Rand dunkel,
	# eigene Stadt bekommt dicken goldenen Rand. Wache-Staerke in der
	# Mitte, farbig nach Kampf-Prognose wie bei Monstern.
	for city in _cities:
		var cp: Vector2i = city["pos"]
		var cfog: int = _fog_get(_fog_player, cp)
		if cfog == FOG_HIDDEN:
			continue
		var fid: int = int(city["faction"])
		var owner: int = int(city["owner"])
		var cpos := origin + Vector2(cp.x * _tile_size, cp.y * _tile_size)
		# Sprite-Rect deckt das ganze Tile (mit minimalem Inset, damit der
		# Owner-Ring sauber sitzt). Faellt zurueck auf Farb-Rechteck wenn
		# kein Stadt-Sprite fuer die Fraktion existiert.
		var inset: float = _tile_size * 0.06
		var crect := Rect2(
			cpos + Vector2(inset, inset),
			Vector2(_tile_size - 1.0 - 2.0 * inset, _tile_size - 1.0 - 2.0 * inset)
		)
		var city_sprite_name: String = ""
		if fid >= 0 and fid < FACTION_DIRS.size():
			city_sprite_name = "cities/%s.svg" % String(FACTION_DIRS[fid])
		var city_tex: Texture2D = _world_texture(city_sprite_name) if city_sprite_name != "" else null
		if city_tex != null:
			_map_area.draw_texture_rect(city_tex, crect, false)
			if cfog == FOG_EXPLORED:
				_map_area.draw_rect(crect, Color(0, 0, 0, 0.55), true)
		else:
			# Fallback: alte farbige Box (wenn Asset fehlt).
			var fc: Color = FACTION_COLORS[fid] if fid >= 0 and fid < FACTION_COLORS.size() else Color.WHITE
			if cfog == FOG_EXPLORED:
				fc = fc.darkened(0.45)
			_map_area.draw_rect(crect, fc, true)
		# Owner-Ring (immer, ob Sprite oder Fallback)
		if owner == OWNER_HERO:
			_map_area.draw_rect(crect, Color(1.0, 0.85, 0.2), false, 4.0)
		elif owner >= OWNER_AI_MIN:
			_map_area.draw_rect(crect, _ai_ring_color(owner), false, 4.0)
		else:
			_map_area.draw_rect(crect, Color(0.1, 0.1, 0.12), false, 2.0)
		# Text und Farbe kommen aus _guard_labels() - die Regel, WANN eine
		# Zahl steht und ob sie "?" ist, gibt es nur dort.
		if labels.has(cp):
			var gl: Dictionary = labels[cp]
			var gtxt: String = String(gl["text"])
			var gcol: Color = gl["color"] as Color
			var gsize: int = int(_tile_size * float(gl["frac"]))
			var gs := mfont.get_string_size(gtxt, HORIZONTAL_ALIGNMENT_CENTER, -1, gsize)
			var gcenter := cpos + Vector2(_tile_size * 0.5, _tile_size * 0.5)
			var gp := gcenter + Vector2(-gs.x * 0.5, gs.y * 0.3)
			# Dunkler Schatten fuer Lesbarkeit auf bunten Fraktions-Farben.
			_map_area.draw_string(mfont, gp + Vector2(2, 2), gtxt, HORIZONTAL_ALIGNMENT_CENTER, -1, gsize, Color(0, 0, 0, 0.8))
			_map_area.draw_string(mfont, gp, gtxt, HORIZONTAL_ALIGNMENT_CENTER, -1, gsize, gcol)

	# Monster: grauer Kreis mit Staerke-Zahl. Zahl UND Ring sind farbig
	# nach Kampf-Prognose:
	#   gruen = kein Verlust (Kampfkraft-Bonus deckt Schaden)
	#   gelb  = Sieg mit Verlusten
	#   rot   = Niederlage (Kampfkraft < Monster-Staerke)
	# Ausserhalb MONSTER_VIEW_RANGE erscheint "?" mit grauem Ring.
	var mfsize: int = int(_tile_size * 0.55)
	for m in _monsters:
		var mp: Vector2i = m["pos"]
		var mfog: int = _fog_get(_fog_player, mp)
		if mfog == FOG_HIDDEN:
			continue
		var mpx := origin + Vector2(mp.x * _tile_size + _tile_size * 0.5, mp.y * _tile_size + _tile_size * 0.5)
		var mrad := _tile_size * 0.36
		# Zahl und Farbe aus _guard_labels(): die Staerke steht erst unter
		# halber Held-Sichtweite fest, darueber bleibt das Monster sichtbar,
		# zeigt aber "?". Die Regel steht dort, nicht hier.
		var ml: Dictionary = labels.get(mp, {})
		var txt: String = String(ml.get("text", "?"))
		var tcol: Color = ml.get("color", Color(0.75, 0.75, 0.75)) as Color
		# Kreatur-Sprite statt abstrakter Scheibe (It. 35). Die Scheibe
		# bleibt als Untergrund - sie traegt den Prognose-Ring und hebt die
		# Figur vom Gelaende ab. Fehlt ein Sprite, bleibt es beim alten Bild.
		_map_area.draw_circle(mpx, mrad, Color(0.20, 0.20, 0.22))
		var mon_tex: Texture2D = UnitArt.texture_for(_monster_unit(m))
		if mon_tex != null:
			var msz: float = mrad * 1.72
			_map_area.draw_texture_rect(mon_tex,
				Rect2(mpx - Vector2(msz * 0.5, msz * 0.5), Vector2(msz, msz)),
				false)
			if mfog == FOG_EXPLORED:
				_map_area.draw_circle(mpx, mrad, Color(0, 0, 0, 0.5))
		_map_area.draw_arc(mpx, mrad, 0.0, TAU, 20, tcol, 4.0)
		var ts := mfont.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, mfsize)
		var tp := mpx + Vector2(-ts.x * 0.5, ts.y * 0.35)
		_map_area.draw_string(mfont, tp, txt, HORIZONTAL_ALIGNMENT_CENTER, -1, mfsize, tcol)

	# Karten-Objekte: Goldmine (gold gefuelltes Quadrat) und Schatzkiste
	# (oranges Quadrat). Besitz wird ueber Rand-Farbe markiert: neutral
	# dunkel, HERO goldener Rand, ENEMY roter Rand. Wache-Zahl in der
	# Mitte mit Kampf-Prognose-Farbe (nur sichtbar in MONSTER_VIEW_RANGE).
	for obj in _objects:
		var op: Vector2i = obj["pos"]
		var ofog: int = _fog_get(_fog_player, op)
		if ofog == FOG_HIDDEN:
			continue
		var okind: int = int(obj["kind"])
		var oowner: int = int(obj.get("owner", OWNER_NEUTRAL))
		var opos := origin + Vector2(op.x * _tile_size, op.y * _tile_size)
		var oinset: float = _tile_size * 0.10
		var orect := Rect2(
			opos + Vector2(oinset, oinset),
			Vector2(_tile_size - 1.0 - 2.0 * oinset, _tile_size - 1.0 - 2.0 * oinset)
		)
		# Sprite-basiert: Mine/Truhe/Haufen als SVG. Fallback auf alte
		# Strich-Symbole wenn das Asset fehlt. Haufen werden per Modulate
		# in der Ressourcen-Farbe getoent.
		var obj_sprite: String = "objects/chest.svg"
		var obj_tint: Color = Color.WHITE
		if okind == OBJECT_MINE:
			obj_sprite = "objects/mine.svg"
		elif okind == OBJECT_PILE:
			obj_sprite = "objects/pile.svg"
			obj_tint = RESOURCE_COLORS.get(String(obj.get("resource", "gold")), Color.WHITE)
		elif okind == OBJECT_BORDER_GATE or okind == OBJECT_KEYMASTER:
			# Je Schluesselfarbe ein eigenes Bild (It. 82).
			var kc: String = String(obj.get("resource", "rot"))
			obj_sprite = "objects/%s.svg" % (MapObj.gate_sprite(kc)
				if okind == OBJECT_BORDER_GATE else MapObj.keymaster_sprite(kc))
			if _bonus_spent(obj):
				obj_tint = Color(0.55, 0.55, 0.58)
		elif OBJECT_SPRITES.has(okind):
			obj_sprite = "objects/%s.svg" % String(OBJECT_SPRITES[okind])
			# Verbrauchte Bonus-Objekte bleiben stehen, aber blass - der
			# Spieler soll sehen, wo er schon war, ohne hinzulaufen.
			if _bonus_spent(obj):
				obj_tint = Color(0.55, 0.55, 0.58)
		var obj_tex: Texture2D = _world_texture(obj_sprite)
		if obj_tex != null:
			_map_area.draw_texture_rect(obj_tex, orect, false, obj_tint)
			if ofog == FOG_EXPLORED:
				_map_area.draw_rect(orect, Color(0, 0, 0, 0.55), true)
		else:
			# Alte Fallback-Variante.
			var ofill: Color = Color(0.95, 0.80, 0.20) if okind == OBJECT_MINE else Color(0.85, 0.50, 0.20)
			if ofog == FOG_EXPLORED:
				ofill = ofill.darkened(0.45)
			_map_area.draw_rect(orect, ofill, true)
			var sym_col := Color(0.25, 0.15, 0.05)
			if okind == OBJECT_MINE:
				var sw: float = max(2.0, _tile_size * 0.06)
				var sr1 := orect.position
				var sr2 := orect.position + orect.size
				_map_area.draw_line(sr1, sr2, sym_col, sw)
				_map_area.draw_line(Vector2(sr1.x, sr2.y), Vector2(sr2.x, sr1.y), sym_col, sw)
			else:
				var lid_y: float = orect.position.y + orect.size.y * 0.38
				_map_area.draw_line(
					Vector2(orect.position.x, lid_y),
					Vector2(orect.position.x + orect.size.x, lid_y),
					sym_col,
					max(2.0, _tile_size * 0.05)
				)
				var lock_c := Vector2(
					orect.position.x + orect.size.x * 0.5,
					lid_y + orect.size.y * 0.18
				)
				_map_area.draw_circle(lock_c, max(2.0, _tile_size * 0.07), sym_col)
		if oowner == OWNER_HERO:
			_map_area.draw_rect(orect, Color(1.0, 0.85, 0.2), false, 4.0)
		elif oowner >= OWNER_AI_MIN:
			_map_area.draw_rect(orect, _ai_ring_color(oowner), false, 4.0)
		else:
			_map_area.draw_rect(orect, Color(0.1, 0.1, 0.12), false, 2.0)
		if labels.has(op):
			var ol: Dictionary = labels[op]
			var otxt: String = String(ol["text"])
			var ocol: Color = ol["color"] as Color
			var osize: int = int(_tile_size * float(ol["frac"]))
			var oss := mfont.get_string_size(otxt, HORIZONTAL_ALIGNMENT_CENTER, -1, osize)
			var ocenter := opos + Vector2(_tile_size * 0.5, _tile_size * 0.5)
			var op2 := ocenter + Vector2(-oss.x * 0.5, oss.y * 0.3)
			_map_area.draw_string(mfont, op2 + Vector2(2, 2), otxt, HORIZONTAL_ALIGNMENT_CENTER, -1, osize, Color(0, 0, 0, 0.8))
			_map_area.draw_string(mfont, op2, otxt, HORIZONTAL_ALIGNMENT_CENTER, -1, osize, ocol)

	var tags2d: Dictionary = _mine_tags()
	for tcell in tags2d.keys():
		_draw_mine_tag(mfont, origin + (Vector2(tcell) + Vector2(0.5, 0.78)) * _tile_size,
			tags2d[tcell], _tile_size)

	# ALLE eigenen Helden zeichnen (M13a). Der aktive bekommt den gelben
	# Ring - ohne ihn waere bei mehreren Helden nicht zu sehen, wen ein Tap
	# bewegt. Die inaktiven werden leicht abgedunkelt.
	var hero_tex: Texture2D = _world_texture("units/hero.svg")
	# EIN Radius fuer alle Helden-Marker (Spieler UND KI). Er stand vor dem
	# Umbau als `radius` vor dem Spieler-Block und wurde vom KI-Block
	# mitbenutzt; in der Schleife waere er lokal und der KI-Block saehe ihn
	# nicht mehr.
	var marker_radius: float = _tile_size * 0.35
	for hi in range(_heroes.size()):
		var ph: Hero = _heroes[hi] as Hero
		if ph == null:
			continue
		var active: bool = (hi == _active_hero)
		var hero_at: Vector2 = _shown_pos(ph)
		var hero_px := origin + hero_at * _tile_size
		var center := hero_px + Vector2(_tile_size * 0.5, _tile_size * 0.5)
		if hero_tex != null:
			var hrect := Rect2(hero_px, Vector2(_tile_size - 1.0, _tile_size - 1.0))
			_map_area.draw_texture_rect(hero_tex, hrect, false,
				Color.WHITE if active else Color(0.72, 0.72, 0.76))
		else:
			_map_area.draw_circle(center, marker_radius, Color(1.0, 0.85, 0.2))
			_map_area.draw_arc(center, marker_radius, 0.0, TAU, 24,
				Color(0.2, 0.15, 0.05), 2.0)
		if active and _heroes.size() > 1:
			_map_area.draw_arc(center, marker_radius + 4.0, 0.0, TAU, 28,
				Color(1.0, 0.9, 0.3), 4.0)

	# KI-Helden: pro KI entweder voller Marker (in Sicht) oder Ghost an
	# zuletzt bekannter Position (Alpha ueber FOG_ROT_TURNS verblassend).
	# KIs tragen Ring-Farbe nach owner_id (1/2/3 -> rot/violett/orange),
	# damit man sie im Free-for-All unterscheiden kann.
	for i in range(_enemies.size()):
		var eh: Hero = _enemies[i]["hero"] as Hero
		var eoid: int = int(_enemies[i]["owner_id"])
		var efill: Color = _ai_ring_color(eoid)
		var ering: Color = efill.darkened(0.55)
		if eh != null:
			if _enemy_shown(eh):
				var epx := origin + _shown_pos(eh) * _tile_size
				var ecenter := epx + Vector2(_tile_size * 0.5, _tile_size * 0.5)
				# Gegner als Sprite mit Fraktions-Modulate.
				var enemy_tex: Texture2D = _world_texture("units/enemy.svg")
				if enemy_tex != null:
					var erect := Rect2(epx, Vector2(_tile_size - 1.0, _tile_size - 1.0))
					_map_area.draw_texture_rect(enemy_tex, erect, false, efill)
				else:
					_map_area.draw_circle(ecenter, marker_radius, efill)
					_map_area.draw_arc(ecenter, marker_radius, 0.0, TAU, 24, ering, 2.0)
				var earmy: int = eh.total_count()
				var etxt: String = str(earmy)
				var ecol: Color
				if eff < earmy:
					ecol = Color(1.0, 0.35, 0.35)
				elif earmy - cbonus <= 0:
					ecol = Color(0.45, 1.0, 0.45)
				else:
					ecol = Color(1.0, 0.92, 0.35)
				var esize: int = int(_tile_size * 0.5)
				var es := mfont.get_string_size(etxt, HORIZONTAL_ALIGNMENT_CENTER, -1, esize)
				var epos := ecenter + Vector2(-es.x * 0.5, es.y * 0.35)
				_map_area.draw_string(mfont, epos + Vector2(2, 2), etxt, HORIZONTAL_ALIGNMENT_CENTER, -1, esize, Color(0, 0, 0, 0.8))
				_map_area.draw_string(mfont, epos, etxt, HORIZONTAL_ALIGNMENT_CENTER, -1, esize, ecol)
				continue
		# Held ist tot ODER aktuell nicht in Sicht: Ghost an letzter
		# Sichtungs-Position zeichnen, solange Info nicht verrottet ist.
		var seen: Dictionary = _ai_seen_by_player[i]
		var lpos: Vector2i = seen["pos"]
		if lpos.x < 0:
			continue
		var since: int = _turn_number - int(seen["turn"])
		if since >= FOG_ROT_TURNS:
			continue
		var alpha: float = 1.0 - float(since) / float(FOG_ROT_TURNS)
		var gpx := origin + Vector2(lpos.x * _tile_size, lpos.y * _tile_size)
		var gcenter := gpx + Vector2(_tile_size * 0.5, _tile_size * 0.5)
		_map_area.draw_circle(gcenter, marker_radius, Color(efill.r, efill.g, efill.b, 0.35 * alpha))
		_map_area.draw_arc(gcenter, marker_radius, 0.0, TAU, 24, Color(efill.r, efill.g, efill.b, alpha), 2.0)
		var qsize: int = int(_tile_size * 0.5)
		var qs := mfont.get_string_size("?", HORIZONTAL_ALIGNMENT_CENTER, -1, qsize)
		var qpos := gcenter + Vector2(-qs.x * 0.5, qs.y * 0.35)
		_map_area.draw_string(mfont, qpos, "?", HORIZONTAL_ALIGNMENT_CENTER, -1, qsize, Color(1.0, 0.6, 0.6, alpha))
	_draw_plan()


func _terrain_color(t: int) -> Color:
	match t:
		MapGen.TILE_GRASS:    return Color(0.30, 0.55, 0.25)
		MapGen.TILE_FOREST:   return Color(0.15, 0.35, 0.18)
		MapGen.TILE_WATER:    return Color(0.18, 0.35, 0.65)
		MapGen.TILE_MOUNTAIN: return Color(0.45, 0.42, 0.40)
		MapGen.TILE_SAND:     return Color(0.85, 0.78, 0.48)
		MapGen.TILE_SWAMP:    return Color(0.35, 0.40, 0.22)
	return Color(0.5, 0.5, 0.5)


# Terrain-Texturen aus assets/world/terrain/<name>.svg. Liegt eine Datei,
# wird sie statt der flachen _terrain_color-Farbe gerendert. Negativ-Cache
# (null) wird gemerkt, sodass leere Slots null Kosten haben.
const TERRAIN_ASSET_PATH := "res://assets/world/terrain/%s.svg"
const TERRAIN_NAMES := {
	MapGen.TILE_GRASS:    "grass",
	MapGen.TILE_FOREST:   "forest",
	MapGen.TILE_WATER:    "water",
	MapGen.TILE_MOUNTAIN: "mountain",
	MapGen.TILE_SAND:     "sand",
	MapGen.TILE_SWAMP:    "swamp",
}
# Je Gelaendeart mehrere Kachel-Varianten (tools/gen_world_tiles.py).
# Vorher lag EINE Datei je Art - dieselbe Bluete an derselben Pixelposition
# auf jeder Wiese der Karte, auf dem Geraet ein Tapetenmuster.
const TERRAIN_VARIANTS := 6
const FOG_VARIANTS := 6
const FRINGE_SIDES := ["top", "right", "bottom", "left"]
# Deckkraft der Uebergangs-Franse. Hoeher wirkt wie ein Farbrand, niedriger
# ist auf dem Handy nicht mehr zu sehen.
# It. 34: von 0.40 auf 0.62. Die Franse selbst liegt bei 0.30/0.52
# Deckkraft in der SVG; mit 0.40 kam effektiv 0.12/0.21 heraus und die
# Gelaendegrenzen blieben in der komponierten Ansicht harte Treppen.
const FRINGE_ALPHA := 0.62
var _terrain_tex_cache: Dictionary = {}


# Variante deterministisch aus Feldkoordinate UND Karten-Seed: dieselbe
# Karte sieht nach Save/Load identisch aus, verschiedene Seeds streuen
# anders. Ganzzahl-Hash, damit kein RNG-Objekt pro Frame entsteht.
func _tile_variant(x: int, y: int, count: int) -> int:
	# Bit-Mischung ist noetig, nicht Kosmetik: mit dem rohen
	# "x*A ^ y*B ^ seed*C" wechselt die PARITAET des Hashs bei jedem Schritt
	# in x, weil A ungerade ist. Modulo 6 heisst das: waagerechte Nachbarn
	# bekamen NIE dieselbe Variante (der Test misst 0 % statt der erwarteten
	# ~17 %) - also ein verstecktes Schachbrett aus geraden und ungeraden
	# Varianten. Die zwei Shift-Multiply-Runden ziehen die hohen Bits nach
	# unten und loesen das auf.
	return absi(_mix_hash((x * 73856093) ^ (y * 19349663) ^ (_seed * 83492791))) % count


# Bit-Mischung als EIGENE Funktion (It. 35), weil sie jetzt zweimal
# gebraucht wird: fuer die Kachel-Variante und fuer die Monster-Kreatur.
# Zwei Shift-Multiply-Runden ziehen die hohen Bits nach unten.
func _mix_hash(h_in: int) -> int:
	var h: int = (h_in ^ (h_in >> 13)) * 1274126177
	return h ^ (h >> 16)


func _terrain_texture(t: int, variant: int = -1) -> Texture2D:
	var key: String = "%d:%d" % [t, variant]
	if _terrain_tex_cache.has(key):
		return _terrain_tex_cache[key] as Texture2D
	var name: String = String(TERRAIN_NAMES.get(t, ""))
	var tex: Texture2D = null
	if name != "":
		# Erst die Variante, dann die alte Datei ohne Suffix als Fallback -
		# so bleibt der Screen lauffaehig, falls der Generator nicht lief.
		var candidates: Array = []
		if variant >= 0:
			candidates.append(TERRAIN_ASSET_PATH % ("%s_%d" % [name, variant]))
		candidates.append(TERRAIN_ASSET_PATH % name)
		for path in candidates:
			if ResourceLoader.exists(String(path)):
				tex = load(String(path)) as Texture2D
				break
	_terrain_tex_cache[key] = tex
	return tex


func _fog_texture(x: int, y: int) -> Texture2D:
	var v: int = _tile_variant(x, y, FOG_VARIANTS)
	var key: String = "fog:%d" % v
	if _terrain_tex_cache.has(key):
		return _terrain_tex_cache[key] as Texture2D
	var path: String = TERRAIN_ASSET_PATH % ("fog_%d" % v)
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_terrain_tex_cache[key] = tex
	return tex


func _fringe_texture(side: String) -> Texture2D:
	var key: String = "fringe:%s" % side
	if _terrain_tex_cache.has(key):
		return _terrain_tex_cache[key] as Texture2D
	var path: String = TERRAIN_ASSET_PATH % ("fringe_%s" % side)
	var tex: Texture2D = load(path) as Texture2D if ResourceLoader.exists(path) else null
	_terrain_tex_cache[key] = tex
	return tex


# Weiche Uebergaenge: laeuft an einer Kante ein anderes Gelaende, wird die
# Franse in der Farbe des Nachbarn darueber gezeichnet - das Material des
# Nachbarn laeuft in die Kachel hinein. Vorher stiessen Gelaendearten mit
# kerzengeraden Kanten aneinander, die Karte las sich als Farbschachbrett.
func _draw_fringes(x: int, y: int, own: int, rect: Rect2, tiles: Array) -> void:
	var neighbours := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	for i in range(4):
		var nx: int = x + neighbours[i].x
		var ny: int = y + neighbours[i].y
		if nx < 0 or ny < 0 or nx >= MAP_WIDTH or ny >= MAP_HEIGHT:
			continue
		var other: int = int(tiles[ny * MAP_WIDTH + nx])
		if other == own:
			continue
		var tex: Texture2D = _fringe_texture(String(FRINGE_SIDES[i]))
		if tex == null:
			continue
		var col: Color = _terrain_color(other)
		col.a = FRINGE_ALPHA
		_map_area.draw_texture_rect(tex, rect, false, col)


# Welt-Sprite-Cache (Staedte, Helden, Objekte). Schluessel = beliebiger
# Kurzname, Wert = Texture2D oder null wenn nicht gefunden.
var _world_tex_cache: Dictionary = {}
const WORLD_ASSET_BASE := "res://assets/world/"


func _world_texture(rel_path: String) -> Texture2D:
	if _world_tex_cache.has(rel_path):
		return _world_tex_cache[rel_path] as Texture2D
	var path: String = WORLD_ASSET_BASE + rel_path
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	_world_tex_cache[rel_path] = tex
	return tex


func _terrain_name(t: int) -> String:
	match t:
		MapGen.TILE_GRASS:    return "Gras"
		MapGen.TILE_FOREST:   return "Wald"
		MapGen.TILE_WATER:    return "Wasser"
		MapGen.TILE_MOUNTAIN: return "Gebirge"
		MapGen.TILE_SAND:     return "Sand"
		MapGen.TILE_SWAMP:    return "Sumpf"
	return "Unbekannt"


func _map_origin() -> Vector2:
	# _clamp_view_offset haelt _view_offset bereits in gueltigen Grenzen
	# (zentriert oder geklemmt an Kartenrand). Draw und Tap-Transform
	# nutzen ausschliesslich diesen Wert, damit beides konsistent bleibt.
	return _view_offset


func _request_redraw() -> void:
	# Haupt-Karte und Minimap zusammen neu zeichnen. Einmal an allen
	# Aenderungspunkten (Bewegung, Fog, Stadt einnehmen, Viewport-Pan)
	# aufrufen, statt beide manuell zu koordinieren.
	_map3d_dirty = true
	_request_view_redraw()


# Nur der Ausschnitt hat sich bewegt, nicht der Inhalt.
func _request_view_redraw() -> void:
	if _map_area != null:
		_map_area.queue_redraw()
	if _minimap != null:
		_minimap.queue_redraw()



func _toggle_sound() -> void:
	var on: bool = Sound.toggle()
	var btn := get_node_or_null(sound_toggle_path) as Button
	if btn != null:
		btn.text = "Ton" if on else "Stumm"
	_set_status("Geräusche %s" % ("an" if on else "aus"))


# --- Raeumliche Ansicht (It. 53) ------------------------------------------

func _toggle_view3d() -> void:
	_map3d_on = not _map3d_on
	if _map3d_on and _map3d == null:
		_build_map3d()
	if _map3d_vp != null:
		(_map3d_vp.get_parent() as Control).visible = _map3d_on
	var btn := get_node_or_null(view3d_toggle_path) as Button
	if btn != null:
		btn.text = "2D" if _map3d_on else "3D"
	_map3d_rest()
	# Die beiden Ansichten haben verschiedene Raender.
	_clamp_view_offset()
	_request_redraw()


# Unter Kampf und Stadt ist die Karte nicht zu sehen, rechnete aber weiter
# mit: zwei 3D-Bilder je Bildwechsel, davon eins umsonst (It. 101).
var _battles_open: int = 0

func _map3d_rest() -> void:
	GLog.view("Kampf" if _battles_open > 0 else "Stadt" if _city_screen != null
		and _city_screen.visible else "Karte 3D" if _map3d_on else "Karte 2D")
	if _map3d_vp == null:
		return
	var hidden: bool = _battles_open > 0 \
		or (_city_screen != null and _city_screen.visible)
	_map3d_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED \
		if hidden else SubViewport.UPDATE_ALWAYS
	# Auch die Figuren halten still - ein besiegtes Monster faellt erst um,
	# wenn man wieder hinsieht.
	_map3d.process_mode = Node.PROCESS_MODE_DISABLED if hidden else Node.PROCESS_MODE_INHERIT


# Seit It. 87 gleich in _ready: 3D ist der Standard.
func _build_map3d() -> void:
	if _map_area == null:
		return
	var cont := SubViewportContainer.new()
	cont.stretch = true
	cont.set_anchors_preset(Control.PRESET_FULL_RECT)
	# DER TAP GEHOERT WEITER DER KARTENFLAECHE. Faengt der Container die
	# Eingabe ab, laufen Ziehen und Antippen ins Leere - und zwar still,
	# weil beides gueltige Nichtstuer sind.
	cont.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# HINTER die eigene Zeichnung der Kartenflaeche - dieselbe Reihenfolge
	# wie im Kampfschirm. Heute zeichnet die 2D-Karte in dieser Betriebsart
	# nichts mehr, aber sobald eine Ueberlagerung dazukommt (Zahlen an
	# Staedten zum Beispiel), laege sie sonst unter dem Bild.
	cont.show_behind_parent = true
	_map_area.add_child(cont)
	_map3d_vp = SubViewport.new()
	# EIGENE 3D-WELT. Ohne das teilen sich ALLE SubViewports die Welt des
	# Hauptviewports: jede Kamera sieht dann die Geometrie der anderen
	# Ansichten, und jede Ansicht bringt zwei eigene Richtungslichter mit.
	# Auf dem Geraet lag deshalb unter dem Kampfbrett die Weltkarte, im
	# Stadthof das Kartengelaende, und alles war von sechs Lichtern
	# ueberstrahlt. Gefunden hat es der Nutzer auf dem Handy - kein
	# Vorschauwerkzeug konnte es sehen, weil jedes genau EINEN Schirm baut.
	_map3d_vp.own_world_3d = true
	_map3d_vp.transparent_bg = false
	_map3d_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	cont.add_child(_map3d_vp)
	_map3d = preload("res://scripts/ui/WorldMap3D.gd").new()
	_map3d_vp.add_child(_map3d)


func _map3d_apply() -> void:
	if not _map3d_on or _map3d == null or _map.is_empty():
		return
	if _map3d_dirty:
		_map3d_dirty = false
		_map3d.refresh(_map3d_ctx())
	if _walk_hero != null and _walk_shown:
		_map3d.set_walker(_walk_hero.get_instance_id(), _walk_pos, _facing_of(_walk_hero),
			_walk_color, _hero_cloth(_walk_hero), _walk_pace() if _walking else 0.0)
	else:
		_map3d.hide_walker()
	_map3d_camera()


# Derselbe Ausschnitt wie in 2D, aus DENSELBEN Zahlen gerechnet. Eine
# eigene Kameraposition waere eine zweite Wahrheit ueber den Bildausschnitt
# - die Minikarte, der Pan-Riegel und die Zentrierung auf einen Helden
# beziehen sich alle auf _view_offset.
func _map3d_camera() -> void:
	if _map3d == null or _map_area == null or _tile_size <= 0.0:
		return
	var area: Vector2 = _map_area.size
	# Kachel im Bildmittelpunkt. In 2D belegt Feld (x,y) die Pixel
	# [x*ts, (x+1)*ts), seine Mitte liegt also bei (x+0.5)*ts; in 3D sitzt
	# dieselbe Kachel bei (x, y). Daher die halbe Kachel Versatz.
	var center: Vector2 = _view_center() - Vector2(0.5, 0.5)
	_map3d.look_at_map(center, area.x / _tile_size)


func _toggle_minimap() -> void:
	# Die Minimap liegt als Overlay oben rechts auf der Karte und fing
	# vorher Taps auf Staedte/Helden in dieser Region ab - das Panel
	# landete dann beim Minimap-Handler (Viewport zentrieren), nicht beim
	# Map-Handler. Der Umschalter blendet sie aus, damit Spieler Objekte
	# in der rechten oberen Ecke erreichen, ohne vorher panen zu muessen.
	if _minimap == null:
		return
	_minimap.visible = not _minimap.visible


func _on_minimap_input(event: InputEvent) -> void:
	# Tap auf Minimap springt mit dem Viewport zum entsprechenden Feld.
	# Drag auf der Minimap wird (noch) nicht unterstuetzt - einfacher
	# Tap-to-Jump reicht fuer Navigation.
	var pos := Vector2.ZERO
	var pressed: bool = false
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		pressed = mb.pressed
		pos = mb.position
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		pressed = st.pressed
		pos = st.position
	else:
		return
	if not pressed:
		return
	if _minimap == null:
		return
	var size: Vector2 = _minimap.size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var cell_w: float = size.x / float(MAP_WIDTH)
	var cell_h: float = size.y / float(MAP_HEIGHT)
	var tx: int = clamp(int(pos.x / cell_w), 0, MAP_WIDTH - 1)
	var ty: int = clamp(int(pos.y / cell_h), 0, MAP_HEIGHT - 1)
	_center_view_on(Vector2i(tx, ty))


func _draw_minimap() -> void:
	# Mini-Uebersicht: pro Kachel ein Farb-Rechteck (Fog dimmt EXPLORED,
	# versteckt HIDDEN), Helden-Positionen als farbige Punkte, Viewport-
	# Rechteck als heller Rahmen. Staedte bekommen einen duennen
	# Owner-farbigen Ring, damit man Machtverhaeltnisse sofort sieht.
	if _minimap == null or _map.is_empty():
		return
	var size: Vector2 = _minimap.size
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var cw: float = size.x / float(MAP_WIDTH)
	var ch: float = size.y / float(MAP_HEIGHT)
	_minimap.draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.08), true)
	var tiles: Array = _map["tiles"]
	for y in range(MAP_HEIGHT):
		for x in range(MAP_WIDTH):
			var fog: int = _fog_get(_fog_player, Vector2i(x, y))
			if fog == FOG_HIDDEN:
				continue
			var t: int = int(tiles[y * MAP_WIDTH + x])
			var col: Color = _terrain_color(t)
			if fog == FOG_EXPLORED:
				col = col.darkened(0.45)
			_minimap.draw_rect(Rect2(Vector2(x * cw, y * ch), Vector2(cw + 0.5, ch + 0.5)), col, true)
	# Staedte als kleine farbige Quadrate nach Besitzer (bzw. Faktion
	# bei neutral), damit man Konsolidierung auf einen Blick sieht.
	for city in _cities:
		var cp: Vector2i = city["pos"]
		if _fog_get(_fog_player, cp) == FOG_HIDDEN:
			continue
		var owner: int = int(city["owner"])
		var ccol: Color
		if owner == OWNER_HERO:
			ccol = Color(1.0, 0.85, 0.2)
		elif owner >= OWNER_AI_MIN:
			ccol = _ai_ring_color(owner)
		else:
			var fid: int = int(city["faction"])
			ccol = FACTION_COLORS[fid] if fid >= 0 and fid < FACTION_COLORS.size() else Color(0.6, 0.6, 0.6)
		var crect := Rect2(Vector2(cp.x * cw, cp.y * ch), Vector2(cw, ch))
		_minimap.draw_rect(crect, ccol, false, max(1.0, cw * 0.3))
	# Held als heller Punkt.
	if _hero != null:
		var hp: Vector2i = _hero.position
		var hpx := Vector2(hp.x * cw + cw * 0.5, hp.y * ch + ch * 0.5)
		_minimap.draw_circle(hpx, max(1.5, min(cw, ch) * 0.45), Color(1.0, 0.95, 0.4))
	# KI-Helden nur, wenn aktuell sichtbar (sonst waere Minimap ein
	# Aimbot). Ghost-Marker waeren overkill auf der kleinen Flaeche.
	for i in range(_enemies.size()):
		var eh: Hero = _enemies[i]["hero"] as Hero
		if eh == null:
			continue
		if not _enemy_shown(eh):
			continue
		var ep: Vector2 = (_shown_pos(eh) + Vector2(0.5, 0.5)) * Vector2(cw, ch)
		_minimap.draw_circle(ep, max(1.5, min(cw, ch) * 0.45), _ai_ring_color(int(_enemies[i]["owner_id"])))
	# Viewport-Rahmen: Ausschnitt, der aktuell in MapArea sichtbar ist.
	var area: Vector2 = _map_area.size
	var p0: Vector2 = _map_point_at(Vector2.ZERO) * Vector2(cw, ch)
	var p1: Vector2 = _map_point_at(area) * Vector2(cw, ch)
	# In 3D reicht das Bild ueber die Karte hinaus - Rahmen beschneiden.
	var vr := Rect2(p0, p1 - p0).intersection(Rect2(Vector2.ZERO, size))
	_minimap.draw_rect(vr, Color(1.0, 1.0, 1.0, 0.85), false, 2.0)


func _on_map_input(event: InputEvent) -> void:
	# Nur Mouse-Events verarbeiten. Auf Android erzeugt Godot per Default
	# aus jedem Touch zusaetzlich ein emuliertes MouseButton-Event
	# (emulate_mouse_from_touch=true) - wenn wir beide Pfade behandeln,
	# feuert jeder Tap doppelt und Kaempfe triggerten zweimal. Das
	# Projekt-Default bleibt bewusst an, damit Standard-Buttons im
	# Hauptmenue auf Touch reagieren. Der Touch-Pfad dient seit It. 87 NUR
	# dem Zwei-Finger-Zoom, denn die Maus-Nachahmung kennt bloss den ersten
	# Finger.
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_on_map_touch(event)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# Mausrad, damit man am Rechner dasselbe pruefen kann.
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var f: float = 1.12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12
			_zoom_to(_tile_size * f, _map_point_at(mb.position), mb.position)
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_begin_pan(mb.position)
		else:
			_end_pan(mb.position)
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _pan_active:
			_update_pan(mm.position)
		return


# Zwei Finger. Reihenfolge der Ereignisse bei Beruehrung: erst die
# nachgeahmte Maus, dann der Touch - beim zweiten Finger laeuft also schon
# ein Ziehen, das hier abgebrochen wird. Sein Loslassen darf danach KEIN
# Tipp sein, sonst marschiert der Held nach jedem Zoom los.
func _on_map_touch(event: InputEvent) -> void:
	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touches.has(sd.index):
			return
		_touches[sd.index] = sd.position
		if _pinch_active:
			var p: Array = _touches.values()
			var a: Vector2 = p[0]
			var b: Vector2 = p[1]
			_walk_follow = false
			_zoom_to(_pinch_tile * maxf(1.0, a.distance_to(b)) / _pinch_dist,
				_pinch_anchor, (a + b) * 0.5)
		return
	var st := event as InputEventScreenTouch
	if st.pressed and not st.canceled:
		_touches[st.index] = st.position
	else:
		_touches.erase(st.index)
	if _touches.size() == 2:
		var q: Array = _touches.values()
		_pan_active = false
		_pan_moved = false
		_pinch_active = true
		_pinch_dist = maxf(1.0, (q[0] as Vector2).distance_to(q[1]))
		_pinch_tile = _tile_size
		_pinch_anchor = _map_point_at(((q[0] as Vector2) + (q[1] as Vector2)) * 0.5)
	elif _pinch_active:
		_pinch_active = false
		# Bleibt der ERSTE Finger liegen, zieht er weiter - als Ziehen,
		# nicht als neuer Tipp. (Nur er hat eine Maus-Nachahmung.)
		if _touches.size() == 1 and _touches.has(0):
			_begin_pan(_touches[0])
			_pan_moved = true


func _touch_reset() -> void:
	_touches.clear()
	_pinch_active = false
	_pan_active = false
	_pan_moved = false


func _begin_pan(pos: Vector2) -> void:
	_pan_active = true
	_pan_moved = false
	_pan_start_pos = pos
	_pan_start_offset = _view_offset


func _update_pan(pos: Vector2) -> void:
	if not _pan_active:
		return
	var delta: Vector2 = pos - _pan_start_pos
	if not _pan_moved and delta.length() > DRAG_THRESHOLD:
		_pan_moved = true
	if _pan_moved:
		_walk_follow = false
		_view_offset = _pan_start_offset + Vector2(delta.x, delta.y / _view_vscale())
		_clamp_view_offset()
		_request_view_redraw()


func _end_pan(pos: Vector2) -> void:
	# Kein laufendes Ziehen: das Loslassen gehoert zu einem Zoom.
	if not _pan_active:
		return
	var was_drag: bool = _pan_moved
	_pan_active = false
	_pan_moved = false
	if was_drag:
		return
	_handle_tap(pos)


# Liegt ein Panel ueber der Karte, das eine Entscheidung erwartet? Dann
# erreicht KEIN Tap die Karte (It. 52).
#
# Vorher sperrte _handle_tap nur den Stadtschirm; Heldenblatt, Armee-Tausch
# und das Artefakt-Tausch-Panel verliessen sich darauf, dass ihr eigenes
# Rechteck die Taps frisst. Das kleinste davon (960x760) liess auf dem
# 1080x1920-Geraet oben und unten rund 580 px Karte frei: ein Tap dort
# bewegte den Helden, oeffnete einen Wachkampf ueber dem Panel oder
# wechselte den aktiven Helden - und der Tausch traf danach den falschen.
# Gefunden von der Code-Review zu It. 51, per Probe bestaetigt.
func _modal_open() -> bool:
	# NUR die Panels, die Karte freilassen. Stadtschirm und Skill-Wahl sind
	# vollflaechig mit MOUSE_FILTER_STOP und damit physisch modal - sie
	# gehoeren nicht hierher. Der erste Anlauf hatte den Stadtschirm mit
	# drin, und der Durchspiel-Test stand sofort still: sein Test-Spieler
	# zieht die Garnison ueber _move_garrison, das am Ende den Stadtschirm
	# oeffnet, und schliesst ihn nie.
	for pnl in [_hero_panel, _xchg_panel, _art_panel]:
		if pnl != null and (pnl as Control).visible:
			return true
	return false


# EIN Ort fuer "welches Feld liegt unter diesem Bildpunkt". Seit It. 87 fuer
# beide Ansichten dieselbe Rechnung (`_map_point_at`): die Raumkamera ist
# orthogonal, also ist auch dort alles eine Division, nur senkrecht mit
# anderem Massstab. Damit stimmt der Tipp auch, bevor das erste Bild
# gezeichnet ist. `test_world3d` haelt die Rechnung gegen den echten
# Kamerastrahl (WorldMap3D.tile_at).
func _tile_at_pixel(pos: Vector2) -> Vector2i:
	var t := Vector2i(_map_point_at(pos).floor())
	if t.x < 0 or t.x >= MAP_WIDTH or t.y < 0 or t.y >= MAP_HEIGHT:
		_set_status("Tap außerhalb (%d,%d)" % [t.x, t.y])
		return Vector2i(-1, -1)
	return t


# Die Gegenrichtung zu `_tile_at_pixel`: wo liegt dieses Feld auf dem
# Schirm? Sie wird gebraucht, wo etwas einen Tap AUSLOEST statt ihn zu
# empfangen - der Durchspiel-Test tut genau das.
#
# WARUM SIE HIER STEHT UND NICHT DORT: der Test hat sich den Bildpunkt
# bisher selbst gerechnet (`origin + (feld + 0.5) * tile_size`), also eine
# Kopie der 2D-Formel gefuehrt. In der raeumlichen Ansicht haette diese
# Kopie auf das falsche Feld gezeigt, und der Test waere mit sinnlosen
# Zuegen gruen geblieben. Dieselbe Falle wie die nachgebaute Nachbarschaft
# in It. 42.
func _pixel_of_tile(cell: Vector2i) -> Vector2:
	return _pixel_of_point(Vector2(cell) + Vector2(0.5, 0.5))


func _handle_tap(pos: Vector2) -> void:
	if _modal_open():
		return
	# Laeuft der Held gerade, heisst ein Tipp "mach hin" - er bringt ihn ans
	# Ziel, statt ein zweites zu waehlen.
	if _enemy_skip():
		return
	if _walking:
		_walk_finish()
		return
	if _tile_size <= 0.0:
		_set_status("Tap ignoriert: tile_size=0")
		return
	var target := _tile_at_pixel(pos)
	if target.x < 0:
		return
	GLog.line("Tipp %d,%d" % [target.x, target.y])

	# Tap auf einen ANDEREN eigenen Helden: umschalten statt hinlaufen
	# (M13a). Steht dort der aktive Held selbst, faellt der Tap durch - er
	# kann auf einer eigenen Stadt stehen, und dann soll das Stadt-Panel
	# aufgehen.
	var tapped_hero: int = _hero_index_at(target)
	if tapped_hero >= 0 and tapped_hero != _active_hero:
		# BENACHBART heisst Armee tauschen, FERN heisst umschalten (It. 44).
		# Dieselbe Trennung wie in HoMM3: wer auf seinen eigenen Helden
		# zieht, oeffnet den Austausch; wer ihn nur anklickt, waehlt ihn.
		# Ohne die Nachbarschafts-Bedingung koennte man Truppen ueber die
		# ganze Karte teleportieren.
		if _hero != null and _neighbours(_hero.position, target):
			_open_army_exchange(tapped_hero)
		else:
			_switch_hero(tapped_hero)
		return

	# Ein Tipp woandershin verwirft den Plan; unten wird ggf. neu geplant.
	if target != _plan_target():
		_plan_clear()
	_show_info(target)
	var target_city_idx: int = _city_at(target)
	# Eigene Stadt:
	#   - Held steht drauf            -> Panel oeffnen
	#   - es fuehrt kein Weg hin      -> Panel oeffnen
	#   - sonst                       -> unten normale Lauf-Logik
	# Bis It. 98 ging das Panel auch auf, wenn die Schritte HEUTE nicht
	# reichten: der Spieler wollte heimlaufen und stand im Baufenster. Aus
	# der Ferne oeffnet jetzt der Knopf in der Auskunft (It. 99).
	if target_city_idx >= 0 and int(_cities[target_city_idx]["owner"]) == OWNER_HERO:
		if target == _hero.position:
			_show_city(target_city_idx)
			return
		var reachable: bool = _costs.has(target) \
			and (plan_first or int(_costs[target]) <= _hero.mp)
		if not reachable:
			_show_city(target_city_idx)
			return
		# Reachable: Laufen lassen, nicht aufschnappen.
	if target == _hero.position:
		_set_status("Dein Held")
		return
	if not _costs.has(target):
		if target_city_idx >= 0:
			var fid0: int = int(_cities[target_city_idx]["faction"])
			_set_status("Stadt %s - kein Weg" % FACTION_NAMES[fid0])
		else:
			var tiles: Array = _map["tiles"]
			var tt: int = int(tiles[target.y * MAP_WIDTH + target.x])
			_set_status("Unerforscht" if _fog_get(_fog_player, target) == FOG_HIDDEN
				else "Der Weg ist versperrt" if Move.is_passable(tt)
				else "%s - kein Weg" % _terrain_name(tt))
		return
	var cost: int = int(_costs[target])
	if plan_first and not _plan_confirmed(target, target_city_idx):
		return
	if cost > _hero.mp:
		if plan_first:
			_walk_today()
		else:
			_set_status("Tap zu teuer: %d > %d Punkte" % [cost, _hero.mp])
		return

	_plan_clear()
	_walk_to(target, _fights_at(target, target_city_idx),
		_arrive.bind(target, cost, target_city_idx))


# Wartet auf dem Zielfeld ein Kampf? Dann haelt der Held DAVOR an. Dieselben
# vier Faelle wie in _arrive.
func _fights_at(target: Vector2i, city_idx: int) -> bool:
	if _monster_at(target) >= 0 or _ai_index_at(target) >= 0:
		return true
	var oi: int = _object_at(target)
	if oi >= 0:
		var o: Dictionary = _objects[oi]
		var mine_own: bool = int(o["kind"]) == OBJECT_MINE \
			and int(o.get("owner", OWNER_NEUTRAL)) == OWNER_HERO
		if not mine_own and int(o.get("guard", 0)) > 0:
			return true
	if city_idx >= 0 and int(_cities[city_idx]["owner"]) != OWNER_HERO:
		return not Garrison.is_empty(
			_cities[city_idx].get("garrison_army", {}) as Dictionary)
	return false


# Was am Zielfeld passiert: Kampf, Einsammeln, Einnehmen oder nur ankommen.
# Laeuft NACH dem Weg (oder sofort, wenn das Laufen abgeschaltet ist).
func _arrive(target: Vector2i, cost: int, target_city_idx: int) -> void:
	# Terrain-Id des Zielfelds bestimmt Obstacle-Generierung im Taktikkampf
	# (Wald -> Baumstamm/Busch, Berg -> Stein, Sumpf -> Sumpf, etc.).
	var battle_terrain: int = int((_map["tiles"] as Array)[target.y * MAP_WIDTH + target.x])

	# Monster auf Zielfeld: Taktik-Kampf-Overlay (Flucht erlaubt).
	var mon_idx: int = _monster_at(target)
	if mon_idx >= 0:
		var mstr_m: int = int(_monsters[mon_idx]["strength"])
		var mon_pos: Vector2i = _monsters[mon_idx]["pos"]
		# Echte Kreatur in den Kampf geben statt der Menschen-Synthese.
		# "enemy_army" gibt es schon fuer Belagerungen - derselbe Weg.
		var mon_ctx: Dictionary = {
			"enemy_army": _monster_army(_monsters[mon_idx]),
		}
		_open_battle("Monster", mstr_m, true, battle_terrain, func(r: Dictionary) -> void:
			_on_monster_result(r, mon_pos, target, cost)
		, mon_ctx)
		return

	# Gegner-Held auf Zielfeld: Pflichtkampf (keine Flucht), bevor wir
	# eine evtl. dort stehende Stadt einnehmen. Bei Sieg: Held tot, Stadt
	# wird im Callback direkt geclaimt (ohne zusaetzliche Garnison).
	var ai_at_target: int = _ai_index_at(target)
	if ai_at_target >= 0:
		var eh_t: Hero = _enemies[ai_at_target]["hero"] as Hero
		var ai_idx_cap: int = ai_at_target
		_provoke(int(_enemies[ai_at_target]["owner_id"]))
		# Steht er in seiner Stadt, kaempfen Stadtwache und Mauer mit (It.
		# 98) - genau wie beim Spieler. Vorher zaehlte nur sein Heer, die
		# Wache verschwand kampflos.
		var foe_ctx: Dictionary = _foe_ctx(ai_at_target)
		if target_city_idx >= 0:
			var home: Dictionary = _cities[target_city_idx]
			foe_ctx.merge(_siege_ctx_for(home))
			var guards: Dictionary = home.get("garrison_army", {}) as Dictionary
			for gk in guards.keys():
				Garrison.add(foe_ctx["enemy_army"], String(gk), int(guards[gk]))
		# allow_flee=true seit It. 42: auch der Angreifer darf abbrechen.
		_open_battle("Gegner-Held", eh_t.total_count(), true, battle_terrain, func(r: Dictionary) -> void:
			_on_enemy_hero_result(r, target, cost, target_city_idx, ai_idx_cap)
		, foe_ctx)
		return

	# Karten-Objekt auf Zielfeld: Wache (falls > 0) via Overlay, Einnahme
	# bzw. Einsammeln danach im Callback. Eigene Mine wird einfach betreten.
	var obj_idx: int = _object_at(target)
	if obj_idx >= 0:
		var obj: Dictionary = _objects[obj_idx]
		var okind: int = int(obj["kind"])
		var is_own_mine: bool = (okind == OBJECT_MINE and int(obj.get("owner", OWNER_NEUTRAL)) == OWNER_HERO)
		if not is_own_mine:
			var ogd: int = int(obj.get("guard", 0))
			if ogd > 0:
				var opos: Vector2i = target
				var guard_ctx: Dictionary = {
					"enemy_army": _object_guard_army(obj),
				}
				# Den kaempfenden Helden MERKEN: der Callback darf `_hero`
				# nicht lesen (M13a-Regel).
				var fighting: Hero = _hero
				_open_battle("Wache", ogd, true, battle_terrain, func(r: Dictionary) -> void:
					_on_object_result(r, opos, target, cost, fighting)
				, guard_ctx)
				return
			# guard == 0: direktes Betreten / Einsammeln (siehe unten)

	# Stadt-Wache: Overlay-Kampf. Bei Sieg claimt Callback die Stadt.
	if target_city_idx >= 0 and int(_cities[target_city_idx]["owner"]) != OWNER_HERO:
		var tc: Dictionary = _cities[target_city_idx]
		_provoke(int(tc["owner"]))
		var gar: Dictionary = tc.get("garrison_army", {}) as Dictionary
		if not Garrison.is_empty(gar):
			var cidx: int = target_city_idx
			var sctx: Dictionary = _siege_ctx_for(tc)
			sctx["enemy_army"] = gar
			_open_battle("Stadtwache", Garrison.total(gar), true, battle_terrain,
				func(r: Dictionary) -> void:
					_on_city_result(r, cidx, target, cost)
			, sctx)
			return

	# Kein Kampf noetig: Mine/Schatz/Stadt ohne Wache oder leeres Feld.
	# Objekt-Einnahme bzw. Schatz einsammeln, falls vorhanden.
	if obj_idx >= 0:
		var obj2: Dictionary = _objects[obj_idx]
		var okind2: int = int(obj2["kind"])
		if okind2 == OBJECT_MINE and int(obj2.get("owner", OWNER_NEUTRAL)) != OWNER_HERO:
			obj2["owner"] = OWNER_HERO
		elif okind2 == OBJECT_TREASURE:
			_set_combat(_open_chest(obj2, obj_idx, _hero))
		elif okind2 == OBJECT_PILE:
			var pres: String = String(obj2.get("resource", "gold"))
			var pamt: int = int(obj2["gold"])
			_purse.add(pres, pamt)
			_objects.remove_at(obj_idx)
			Sound.play("resource")
			_set_combat("Gefunden: +%d %s" % [pamt, Wallet.display_name(pres)])
		elif okind2 >= OBJECT_SHRINE_ATT:
			var bmsg: String = _visit_bonus_object(obj2)
			if bmsg != "":
				# "schon besucht" ist kein Erfolg - dann nur der Tap-Klick.
				Sound.play("ui_tap" if bmsg.contains("schon") else "recruit")
				_set_combat(bmsg)

	_hero.mp -= cost
	_hero.position = target
	_apply_teleport()
	var claimed := false
	if target_city_idx >= 0 and int(_cities[target_city_idx]["owner"]) != OWNER_HERO:
		_cities[target_city_idx]["owner"] = OWNER_HERO
		claimed = true
	_recompute_fog_player()
	_recompute_costs()
	_request_redraw()
	_update_labels()
	if claimed:
		var fid1: int = int(_cities[target_city_idx]["faction"])
		_set_status("Stadt %s eingenommen" % FACTION_NAMES[fid1])
		_check_victory()
	elif target_city_idx >= 0:
		var fid2: int = int(_cities[target_city_idx]["faction"])
		_set_status("Stadt %s" % FACTION_NAMES[fid2])
	else:
		_set_status("Angekommen, Rest %d" % Move.tiles_of(_hero.mp))


# --- Auskunft (It. 93) ----------------------------------------------------
# Jeder Tipp sagt zuerst, WAS dort steht: Name, Nutzen, Besitzer, Wache. Auf
# dem Geraet war nicht zu erkennen, was man einnimmt oder angreift.

var _info_panel: PanelContainer
var _info_title: Label
var _info_city_btn: Button
var _info_cell := Vector2i(-1, -1)
var _info_body: VBoxContainer


func _build_info_panel() -> void:
	var p := PanelContainer.new()
	p.name = "Auskunft"
	p.visible = false
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.anchor_right = 1.0
	p.offset_left = 40
	p.offset_right = -40
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(vb)
	_info_title = Label.new()
	_info_title.add_theme_font_size_override("font_size", 34)
	_info_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.35))
	vb.add_child(_info_title)
	_info_body = VBoxContainer.new()
	_info_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_info_body)
	# Eigene Stadt aus der Ferne verwalten, ohne hinzulaufen (It. 99).
	_info_city_btn = Button.new()
	_info_city_btn.name = "StadtOeffnen"
	_info_city_btn.text = "Stadt öffnen"
	_info_city_btn.visible = false
	_info_city_btn.custom_minimum_size = Vector2(0, 88)
	_info_city_btn.add_theme_font_size_override("font_size", 30)
	_info_city_btn.pressed.connect(_on_info_city)
	vb.add_child(_info_city_btn)
	add_child(p)
	_info_panel = p


func _on_info_city() -> void:
	if _modal_open() or _enemy_skip() or not _walk_settled():
		return
	var ci: int = _city_at(_info_cell)
	if ci < 0 or int(_cities[ci]["owner"]) != OWNER_HERO:
		return
	_plan_clear()
	Sound.play("ui_tap")
	_show_city(ci)


func _hide_info() -> void:
	if _info_panel != null:
		_info_panel.visible = false


func _show_info(cell: Vector2i) -> void:
	if _info_panel == null:
		return
	var info: Dictionary = _info_at(cell)
	if info.is_empty():
		_hide_info()
		return
	_info_title.text = String(info["title"])
	_info_cell = cell
	var own_city: int = _city_at(cell)
	_info_city_btn.visible = own_city >= 0 and int(_cities[own_city]["owner"]) == OWNER_HERO
	for c in _info_body.get_children():
		_info_body.remove_child(c)
		c.queue_free()
	var army: Dictionary = _known_army(cell)
	if not Garrison.is_empty(army):
		_info_body.add_child(UnitArt.army_row(army, 112))
	for ln in info["lines"]:
		var l := Label.new()
		l.text = String(ln[0])
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.add_theme_font_size_override("font_size", 28)
		l.add_theme_color_override("font_color", ln[1])
		# Breite VORGEBEN: sonst rechnet der Umbruch im ersten Bild mit
		# Breite 0 und die Tafel wird tausende Pixel hoch.
		l.custom_minimum_size.x = maxf(200.0, size.x - 80.0 - 64.0)
		_info_body.add_child(l)
	# Immer in der ANDEREN Bildhaelfte als das angetippte Feld - die Tafel
	# darf weder das Ziel noch das Schild der Lauflinie verdecken.
	var low: bool = _pixel_of_tile(cell).y > _map_area.size.y * 0.5
	_info_panel.anchor_top = 0.0 if low else 1.0
	_info_panel.anchor_bottom = _info_panel.anchor_top
	_info_panel.grow_vertical = Control.GROW_DIRECTION_END if low \
		else Control.GROW_DIRECTION_BEGIN
	_info_panel.offset_top = 268.0 if low else -196.0
	_info_panel.offset_bottom = _info_panel.offset_top
	_info_panel.visible = true
	# Ein Container schrumpft nicht von selbst auf kuerzeren Text zurueck.
	_info_fit.call_deferred(low)


# Welche Truppen auf diesem Feld darf der Spieler sehen? Dieselbe Regel wie
# bei den Zahlen auf der Karte: steht dort "?", gibt es auch kein Bild.
func _known_army(cell: Vector2i) -> Dictionary:
	var ai: int = _ai_index_at(cell)
	if ai >= 0 and _fog_get(_fog_player, cell) == FOG_VISIBLE and _monster_at(cell) < 0:
		return (_enemies[ai]["hero"] as Hero).army
	var lbl: Dictionary = _guard_labels().get(cell, {}) as Dictionary
	if lbl.is_empty() or String(lbl["text"]) == "?":
		return _hero.army if _hero != null and cell == _hero.position \
			and _city_at(cell) < 0 else {}
	if _monster_at(cell) >= 0:
		return _monster_army(_monsters[_monster_at(cell)])
	if _city_at(cell) >= 0:
		return _cities[_city_at(cell)].get("garrison_army", {}) as Dictionary
	return _object_guard_army(_objects[_object_at(cell)]) if _object_at(cell) >= 0 else {}


func _info_fit(low: bool) -> void:
	var h: float = _info_panel.get_combined_minimum_size().y
	_info_panel.offset_top = 268.0 if low else -196.0 - h
	_info_panel.offset_bottom = _info_panel.offset_top + h


const INFO_TEXT := Color(0.93, 0.94, 0.97)
const INFO_DIM := Color(0.70, 0.73, 0.80)


# {} = nichts Besonderes (freies, erreichbares Feld). Sagt NIE mehr, als die
# Karte an dieser Stelle schon zeigt: Wachen kommen aus _guard_labels().
func _info_at(cell: Vector2i) -> Dictionary:
	var fog: int = _fog_get(_fog_player, cell)
	if fog == FOG_HIDDEN:
		return {"title": "Unerforscht", "lines": [
			["Was hier liegt, siehst du erst, wenn ein Held in die Nähe kommt.", INFO_TEXT]]}
	var mi: int = _monster_at(cell)
	if mi >= 0:
		var seen: bool = String((_guard_labels().get(cell, {}) as Dictionary)
			.get("text", "?")) != "?"
		return {"title": _army_text(_monster_army(_monsters[mi])) if seen else "Monster",
			"lines": _guard_lines(cell, _monster_army(_monsters[mi]), "Gegner", false)}
	var ai: int = _ai_index_at(cell)
	if ai >= 0 and fog == FOG_VISIBLE:
		var eh: Hero = _enemies[ai]["hero"] as Hero
		var with: Dictionary = {}
		var at_city: int = _city_at(cell)
		if at_city >= 0:
			with = _cities[at_city].get("garrison_army", {}) as Dictionary
		return {"title": "Gegnerischer Held", "lines": [
			["Seine Armee: %s." % _army_text(eh.army), INFO_TEXT],
			["Stufe %d, Angriff %d, Verteidigung %d." % [int(eh.level),
				_combat_bonus_of(eh, int(_enemies[ai]["owner_id"])) + int(eh.att),
				_combat_bonus_of(eh, int(_enemies[ai]["owner_id"])) + int(eh.def)], INFO_DIM]]
			+ ([] if Garrison.is_empty(with) else
				[["Die Stadtwache hilft ihm: %s." % _army_text(with), INFO_TEXT]])
			+ [_threat_line(_hero_power(eh, int(_enemies[ai]["owner_id"]))
				+ _threat_gold(with))]}
	var ci: int = _city_at(cell)
	if ci >= 0:
		var c: Dictionary = _cities[ci]
		var lines: Array = [["Bringt %d Gold am Tag. Hier kannst du bauen und Truppen anwerben."
			% CITY_INCOME, INFO_TEXT], _owner_line(int(c["owner"]))]
		if int(c["owner"]) != OWNER_HERO:
			lines += _guard_lines(cell, c.get("garrison_army", {}) as Dictionary, "Garnison", true)
		return {"title": "Stadt (%s)" % FACTION_NAMES[int(c["faction"])], "lines": lines}
	var oi: int = _object_at(cell)
	if oi >= 0:
		return _object_info(cell, _objects[oi])
	if _hero != null and cell == _hero.position:
		return {"title": "Dein Held", "lines": [["Armee: %s." % _army_text(_hero.army), INFO_TEXT]]}
	if not _costs.has(cell):
		var tt: int = int((_map["tiles"] as Array)[cell.y * MAP_WIDTH + cell.x])
		return {"title": _terrain_name(tt), "lines": [
			["Hier kommt niemand durch." if Move.step_cost(tt) <= 0
				else "Zurzeit führt kein Weg dorthin.", INFO_TEXT]]}
	return {}


func _object_info(cell: Vector2i, o: Dictionary) -> Dictionary:
	var kind: int = int(o["kind"])
	var res: String = String(o.get("resource", "gold"))
	var title: String = ""
	var what: String = ""
	var lines: Array = []
	match kind:
		OBJECT_MINE:
			title = MapObj.mine_name(res)
			what = "Bringt jeden Tag %s, solange sie dir gehört." \
				% Wallet.amount_text(res, int(o["gold"]))
		OBJECT_TREASURE:
			title = "Schatztruhe"
			what = "Einmalig Gold oder ein Artefakt."
		OBJECT_PILE:
			title = "Vorrat: %s" % Wallet.display_name(res)
			what = "Einmalig zum Mitnehmen."
		OBJECT_WELL:
			title = "Brunnen"
			what = "Füllt das Mana deines Helden auf, einmal am Tag."
		OBJECT_LEARNING:
			title = "Lehrmeister"
			what = "Einmalig %d Erfahrung." % LEARNING_XP
		OBJECT_WINDMILL:
			title = "Windmühle"
			what = "Jede Woche einmal ein seltener Rohstoff."
		_:
			if SHRINE_STATS.has(kind):
				title = String(SHRINE_STATS[kind][1])
				what = "Einmalig +1 %s für deinen Helden." \
					% Skills.PRIMARY_NAMES.get(String(SHRINE_STATS[kind][0]), "")
			else:
				title = MapObj.name_of(kind)
				what = MapObj.effect_of(kind)
				if kind == OBJECT_DWELLING:
					title = "Behausung: %s" % UnitType.name_of(res)
				elif kind == OBJECT_KEYMASTER or kind == OBJECT_BORDER_GATE:
					title += " (%s)" % res
					if _keys.has(res):
						lines.append(["Den Schlüssel hast du.", Color(0.45, 1.0, 0.45)])
	lines.push_front([what, INFO_TEXT])
	if kind == OBJECT_MINE or kind == OBJECT_DWELLING:
		lines.append(_owner_line(int(o.get("owner", OWNER_NEUTRAL))))
	if bool(o.get("used", false)):
		lines.append(["Schon besucht, hier gibt es nichts mehr.", INFO_DIM])
	elif int(o.get("used_week", -1)) == GameCalendar.week_total(_turn_number):
		lines.append(["Diese Woche schon geleert.", INFO_DIM])
	elif int(o.get("used_turn", -1)) == _turn_number:
		lines.append(["Heute schon genutzt.", INFO_DIM])
	elif int(o.get("owner", OWNER_NEUTRAL)) != OWNER_HERO:
		lines += _guard_lines(cell, _object_guard_army(o), "Wache", true)
	return {"title": title, "lines": lines}


func _owner_line(owner: int) -> Array:
	if owner == OWNER_HERO:
		return ["Gehört dir.", Color(0.45, 1.0, 0.45)]
	if _is_ai_owner(owner):
		return ["Gehört einem Gegner.", _ai_ring_color(owner).lightened(0.35)]
	return ["Gehört noch niemandem.", INFO_DIM]


# `can_be_empty`: hier KANN auch niemand stehen. Ausser Sicht muss der Satz
# dann fuer beides gleich lauten, sonst verriete sein Fehlen die Antwort.
func _guard_lines(cell: Vector2i, army: Dictionary, word: String,
		can_be_empty: bool) -> Array:
	var lbl: Dictionary = _guard_labels().get(cell, {}) as Dictionary
	if lbl.is_empty():
		if can_be_empty and _fog_get(_fog_player, cell) != FOG_VISIBLE:
			return [["Gerade nicht in Sicht. Ob jemand Wache hält, siehst du aus der Nähe.", INFO_DIM]]
		return [["Unbewacht.", Color(0.45, 1.0, 0.45)]] if can_be_empty else []
	if String(lbl["text"]) == "?":
		return [["%s: Stärke erst aus der Nähe zu erkennen." % word, INFO_DIM]]
	return [["%s: %s." % [word, _army_text(army)], INFO_TEXT],
		_threat_line(_threat_gold(army))]


# Dieselbe Regel wie die Farbe der Zahl auf der Karte, in Worten.
func _threat_line(threat: int) -> Array:
	var own: int = _player_gold_power()
	var col: Color = _threat_color(own, threat)
	if own < threat:
		return ["Stärker als du - Finger weg!", col]
	if float(own) >= float(threat) * THREAT_SAFE_FACTOR:
		return ["Leicht zu schlagen.", col]
	return ["Knapp - rechne mit Verlusten.", col]


func _army_text(army: Dictionary) -> String:
	var parts: Array = []
	for uid in army.keys():
		if int(army[uid]) > 0:
			parts.append("%d %s" % [int(army[uid]), UnitType.name_of(String(uid))])
	return ", ".join(parts) if not parts.is_empty() else "keine Truppen"


# --- Lauflinie (It. 90) ---------------------------------------------------

func _plan_target() -> Vector2i:
	if _hero == null:
		return Vector2i(-1, -1)
	return (_plans.get(_hero.get_instance_id(), {}) as Dictionary).get(
		"target", Vector2i(-1, -1))


func _plan_clear() -> void:
	if _hero != null:
		_plans.erase(_hero.get_instance_id())
	_plan_path = []
	_plan_days = []
	_request_view_redraw()


# true = dieser Tipp bestaetigt den gezeigten Weg. Sonst wird er geplant.
#
# `fights` gehoert zum Plan: ein Ziel von gestern, auf dem heute ein Gegner
# steht, braucht eine NEUE Bestaetigung. Sonst loeste ein einzelner Tipp
# einen Kampf aus, den es beim Planen nicht gab.
func _plan_confirmed(target: Vector2i, city_idx: int) -> bool:
	var fights: bool = _fights_at(target, city_idx)
	var old: Dictionary = _plans.get(_hero.get_instance_id(), {})
	if old.get("target", Vector2i(-1, -1)) == target \
			and bool(old.get("fights", false)) == fights and not _plan_path.is_empty():
		return true
	# Weit weg ins Unbekannte planen verriete, was dort liegt.
	if int(_costs[target]) > _hero.mp and _fog_get(_fog_player, target) == FOG_HIDDEN:
		_plan_clear()
		_set_status("Unerforscht - zu weit weg")
		return false
	_plans[_hero.get_instance_id()] = {"target": target, "fights": fights}
	_plan_refresh()
	_request_view_redraw()
	Sound.play("ui_tap")
	_set_status("Nochmal tippen: los")
	return false


# Weg und Tage neu ableiten. Haengt an _recompute_costs, also stimmt die
# Linie nach jedem Zug, Tagesende und Heldenwechsel von selbst.
func _plan_refresh() -> void:
	_plan_path = []
	_plan_days = []
	var t: Vector2i = _plan_target()
	if t.x < 0:
		return
	if t != _hero.position and _costs.has(t):
		var tier: int = Skills.pathfinding_tier(_hero.skills)
		_plan_path = Move.path_from_costs(_costs, _hero.position, t,
			_map["tiles"], MAP_WIDTH, tier, _solid_cells(true))
		_plan_days = Move.days_along(_plan_path, _map["tiles"], MAP_WIDTH,
			tier, _hero.mp, _hero.max_mp)
	if _plan_path.is_empty():
		_plans.erase(_hero.get_instance_id())


# Ein Tagesmarsch auf ein fernes Ziel: das letzte LEERE Feld, das heute noch
# geht. Nicht auf Truhe, Stadt oder Helden anhalten - dort anzukommen heisst
# etwas tun, und das hat der Spieler nicht angetippt.
func _walk_today() -> void:
	for i in range(_plan_path.size() - 1, 0, -1):
		var c: Vector2i = _plan_path[i]
		if int(_plan_days[i]) > 0 or _solid_cells(true).has(c):
			continue
		_walk_to(c, false, _arrive.bind(c, int(_costs[c]), -1))
		return
	_set_status("Heute keine Punkte mehr")


# Punkte in der Einheit der Kopfzeile ("Zug 6/10"). Die Kosten sind die
# Differenz dessen, was dort steht - so geht die Rechnung immer auf.
func _shown_cost(cost: int, mp: int) -> int:
	return Move.tiles_of(mp) - Move.tiles_of(mp - cost)


func _plan_label() -> String:
	if _plan_path.is_empty():
		return ""
	var day: int = int(_plan_days[_plan_days.size() - 1])
	if day == 0:
		var cost: int = int(_costs[_plan_path[_plan_path.size() - 1]])
		return "Kosten %d, Rest %d" % [_shown_cost(cost, _hero.mp),
			Move.tiles_of(_hero.mp - cost)]
	return "Morgen" if day == 1 else "In %d Tagen" % day


# Flach ueber beide Ansichten gezeichnet: eine Linie, die hinter dem Berg
# verschwindet, beantwortet die Frage nicht.
func _draw_plan() -> void:
	var pts: Array = []
	var days: Array = []
	if _walking and not _walk_is_enemy:
		# Unterwegs: nur noch das Stueck, das vor ihm liegt.
		pts.append(_walk_pos)
		days.append(0)
		for i in range(int(_walk_t) + 1, _walk_path.size()):
			pts.append(Vector2(_walk_path[i] as Vector2i))
			days.append(0)
	elif _walk_hero == null:
		for i in range(_plan_path.size()):
			pts.append(Vector2(_plan_path[i] as Vector2i))
			days.append(int(_plan_days[i]))
	if pts.size() < 2:
		return
	var green := Color(0.45, 1.0, 0.40)
	var red := Color(1.0, 0.42, 0.32)
	var dark := Color(0.04, 0.05, 0.04, 0.75)
	var w: float = clampf(_tile_size * 0.07, 4.0, 14.0)
	var half := Vector2(0.5, 0.5)
	for pass_no in range(2):
		for i in range(1, pts.size()):
			# Im Nebel keine Linie - ihre Knicke verrieten das Gelaende.
			if _fog_get(_fog_player, Vector2i((pts[i] as Vector2).round())) == FOG_HIDDEN \
					or _fog_get(_fog_player, Vector2i((pts[i - 1] as Vector2).round())) == FOG_HIDDEN:
				continue
			var a: Vector2 = _pixel_of_point(pts[i - 1] + half)
			var b: Vector2 = _pixel_of_point(pts[i] + half)
			var col: Color = green if int(days[i]) == 0 else red
			if pass_no == 0:
				_map_area.draw_line(a, b, dark, w * 2.0)
				_map_area.draw_circle(b, w * 1.7, dark)
			else:
				_map_area.draw_line(a, b, col, w)
				_map_area.draw_circle(b, w * 1.1, col)
	var last: int = pts.size() - 1
	var end: Vector2 = _pixel_of_point(pts[last] + half)
	var ecol: Color = green if int(days[last]) == 0 else red
	var r: float = _tile_size * 0.30
	_map_area.draw_arc(end, r, 0.0, TAU, 32, dark, w * 2.0)
	_map_area.draw_arc(end, r, 0.0, TAU, 32, ecol, w)
	if _walking:
		return
	var font: Font = ThemeDB.fallback_font
	var txt: String = _plan_label()
	if font == null or txt == "":
		return
	var fs: int = 32
	var sz: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	# Der Hinweis steht AM ZIEL, wo der Spieler hinsieht. In der Statuszeile
	# oben links uebersieht ihn jeder.
	var hint: String = "Nochmal tippen: los"
	if int(days[last]) > 0 and int(days[1]) > 0:
		hint = "Heute keine Punkte mehr"
	var hs: int = 24
	var hsz: Vector2 = font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs)
	var pad := Vector2(14.0, 8.0)
	var box := Vector2(maxf(sz.x, hsz.x), sz.y + hsz.y) + pad * 2.0
	var at: Vector2 = end - Vector2(box.x * 0.5, r + w * 2.0 + box.y + 6.0)
	# Am Rand hineinschieben, damit die Auskunft lesbar bleibt.
	at = at.clamp(Vector2(4, 4), (_map_area.size - box - Vector2(4, 4)).max(Vector2(4, 4)))
	_map_area.draw_rect(Rect2(at, box), Color(0.05, 0.06, 0.08, 0.90), true)
	_map_area.draw_rect(Rect2(at, box), ecol, false, 2.0)
	_map_area.draw_string(font, at + pad + Vector2(0.0, font.get_ascent(fs)), txt,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	_map_area.draw_string(font, at + pad + Vector2(0.0, sz.y + font.get_ascent(hs)),
		hint, HORIZONTAL_ALIGNMENT_LEFT, -1, hs, Color(1.0, 0.90, 0.55))


# --- Laufen (It. 87) ------------------------------------------------------

func _walk_to(target: Vector2i, fights: bool, then: Callable) -> void:
	_hide_info()
	var path: Array = Move.path_from_costs(_costs, _hero.position, target,
		_map["tiles"], MAP_WIDTH, Skills.pathfinding_tier(_hero.skills), _solid_cells(true))
	# Ein Gegner, den der Nebel verdeckte, steht mitten im Weg: davor anhalten.
	for i in range(1, path.size() - 1):
		if _ai_index_at(path[i]) >= 0:
			var stop: Vector2i = path[i - 1]
			_recompute_fog_player()
			_set_status("Ein Gegner versperrt den Weg")
			if i > 1:
				_walk_to(stop, false, _arrive.bind(stop, int(_costs[stop]), -1))
			return
	if path.size() < 2:
		then.call()
		return
	if fights:
		path.pop_back()
	if walk_step_sec <= 0.0:
		# Dasselbe Ergebnis wie mit Animation, nur ohne Zeit - auch der
		# Nebel am Wegrand gehoert dazu.
		for c in path:
			_walk_reveal(c)
		then.call()
		return
	_walk_hero = _hero
	_walk_is_enemy = false
	_walk_shown = true
	_walk_color = _hero_ring_color(_hero)
	_walk_target = target
	_walk_follow = true
	if path.size() == 1:
		_face(Vector2(target - (path[0] as Vector2i)))
	_walk_begin(path, then)


func _walk_begin(path: Array, then: Callable) -> void:
	_walk_path = path
	_walk_then = then
	_walk_t = 0.0
	_walk_seen = 0
	_walk_pos = Vector2(path[0] as Vector2i)
	if path.size() < 2:
		# Der Gegner steht direkt nebenan.
		then.call()
		return
	_walking = true
	set_process(true)
	_request_redraw()


func _process(delta: float) -> void:
	if not _walking:
		set_process(false)
		return
	# Deckel: nach einem Ruckler soll der Held nicht drei Felder springen.
	var dt: float = minf(delta, 0.05)
	_walk_t += dt / maxf(0.001, _walk_pace())
	var last: int = _walk_path.size() - 1
	# Verborgene Schritte eines Gegners ueberspringen.
	while _walk_is_enemy and _walk_t < float(last) and not _step_visible(
			_walk_path[int(_walk_t)], _walk_path[int(_walk_t) + 1]):
		_walk_t = floorf(_walk_t) + 1.0
	if _walk_t >= float(last):
		_walk_finish()
		return
	var i: int = int(_walk_t)
	var a := Vector2(_walk_path[i] as Vector2i)
	var b := Vector2(_walk_path[i + 1] as Vector2i)
	_walk_pos = a.lerp(b, _walk_t - float(i))
	_face(b - a)
	if _walk_is_enemy:
		_walk_shown = _fog_get(_fog_player, Vector2i(_walk_pos.round())) == FOG_VISIBLE
		_request_view_redraw()
		return
	while _walk_seen <= i:
		_walk_reveal(_walk_path[_walk_seen])
		_walk_seen += 1
		_map3d_dirty = true
	if _walk_follow:
		_walk_follow_view(dt)
	_request_view_redraw()


# Den Marsch eines Gegners zeigen. false = es gibt nichts zu sehen, `then`
# wurde NICHT gerufen.
#
# NUR, WAS DER SPIELER OHNEHIN SIEHT: Schritte im Nebel werden uebersprungen,
# sonst verriete die Animation, wo die Gegner stecken. Und nur, wenn es im
# Bild passiert - die Kamera jedem Gegner nachzuziehen, risse den Spieler
# jede Runde aus seinem Ausschnitt. Ausnahme: er wird angegriffen.
func _enemy_walk(h: Hero, owner_id: int, then: Callable) -> bool:
	if walk_step_sec <= 0.0 or h == null or _enemy_trail.size() < 2:
		return false
	var first: int = -1
	var last: int = -1
	var on_screen: bool = false
	var screen := Rect2(Vector2.ZERO, _map_area.size)
	for i in range(_enemy_trail.size() - 1):
		if not _step_visible(_enemy_trail[i], _enemy_trail[i + 1]):
			continue
		if first < 0:
			first = i
		last = i
		if screen.has_point(_pixel_of_tile(_enemy_trail[i])) \
				or screen.has_point(_pixel_of_tile(_enemy_trail[i + 1])):
			on_screen = true
	if first < 0 or not (on_screen or _enemy_attacks):
		return false
	var path: Array = _enemy_trail.slice(first, last + 2)
	if not on_screen:
		_center_view_on(path[path.size() - 1])
	_walk_hero = h
	_walk_is_enemy = true
	_walk_shown = true
	_walk_color = _ai_ring_color(owner_id)
	_walk_target = path[path.size() - 1]
	_walk_follow = false
	_walk_begin(path, then)
	return true


func _step_visible(a: Vector2i, b: Vector2i) -> bool:
	return _fog_get(_fog_player, a) == FOG_VISIBLE \
		or _fog_get(_fog_player, b) == FOG_VISIBLE


# Tipp oder Knopf waehrend der Gegner ziehen: den Rest der Phase sofort
# abschliessen (bis zum Ende oder bis ein Kampf aufgeht).
func _enemy_skip() -> bool:
	if not (_walking and _walk_is_enemy):
		return false
	while _walking and _walk_is_enemy:
		_walk_finish()
	return true


# Sekunden je Feld. Gegner ziehen zuegiger, und kein Marsch dauert laenger
# als anderthalb Sekunden - es sind bis zu drei je Runde.
func _walk_pace() -> float:
	if not _walk_is_enemy:
		return walk_step_sec
	return minf(walk_step_sec * 0.75, 1.5 / maxf(1.0, float(_walk_path.size() - 1)))


# Wo die Karte diesen Helden zeigt.
func _shown_pos(h: Hero) -> Vector2:
	return _walk_pos if h == _walk_hero else Vector2(h.position)


func _enemy_shown(h: Hero) -> bool:
	if h == _walk_hero:
		return _walk_shown
	return _fog_get(_fog_player, h.position) == FOG_VISIBLE


# Ans Wegende springen und ausfuehren, was dort wartet.
func _walk_finish() -> void:
	if not _walking:
		return
	_walking = false
	set_process(false)
	while not _walk_is_enemy and _walk_seen < _walk_path.size():
		_walk_reveal(_walk_path[_walk_seen])
		_walk_seen += 1
	var end: Vector2i = _walk_path[_walk_path.size() - 1]
	if _walk_path.size() >= 2:
		_face(Vector2(end - (_walk_path[_walk_path.size() - 2] as Vector2i)))
	_walk_pos = Vector2(end)
	if end == _walk_target:
		_walk_hero = null
		_walk_is_enemy = false
	else:
		_face(Vector2(_walk_target - end))
	var then: Callable = _walk_then
	_walk_then = Callable()
	if then.is_valid():
		then.call()
	_request_redraw()


# Nach einem Kampf: gewonnen -> der Held tritt auf das Feld. In jedem
# anderen Fall steht er dort, wo ihn die Regeln hingestellt haben (Flucht
# und Niederlage enden in der eigenen Stadt).
func _walk_settle() -> void:
	if _walk_hero == null or _walking:
		return
	var h: Hero = _walk_hero
	var from := Vector2i(_walk_pos)
	if h.position == _walk_target and from != _walk_target and _heroes.has(h):
		_walk_begin([from, _walk_target], Callable())
	else:
		_walk_reset()
	_request_redraw()


func _walk_reset() -> void:
	_walking = false
	_walk_is_enemy = false
	_walk_hero = null
	_walk_then = Callable()
	_walk_path = []
	set_process(false)


# Was der Held unterwegs sieht, bleibt aufgedeckt. Vorher deckte nur das
# Ziel auf - folgerichtig, solange er dorthin gesprungen ist.
func _walk_reveal(cell: Vector2i) -> void:
	_fog_mark(_fog_player, cell, _hero_sight_of(_hero))


# Den Laeufer im Bild halten: sanft nachziehen, sobald er in die aeusseren
# 30 Prozent kommt.
func _walk_follow_view(dt: float) -> void:
	var at: Vector2 = _pixel_of_point(_walk_pos + Vector2(0.5, 0.5))
	var area: Vector2 = _map_area.size
	var inner := Rect2(area * 0.3, area * 0.4)
	var want: Vector2 = at.clamp(inner.position, inner.end)
	var d: Vector2 = (at - want) * (1.0 - exp(-8.0 * dt))
	if d.length() < 0.5:
		return
	_view_offset -= Vector2(d.x, d.y / _view_vscale())
	_clamp_view_offset()


func _face(dir: Vector2) -> void:
	if _walk_hero == null or dir == Vector2.ZERO:
		return
	var want: float = atan2(dir.x, dir.y)
	var id: int = _walk_hero.get_instance_id()
	# Weich drehen statt springen - ausser im Stand.
	_facing[id] = want if not _walking \
		else lerp_angle(_facing_of(_walk_hero), want, 0.35)


func _facing_of(h: Hero) -> float:
	return float(_facing.get(h.get_instance_id(), PI * 0.12))


# Satteldecke, Schild und Wimpel (It. 109): wem gehoert der Reiter? Der Ring
# darunter sagt zusaetzlich, welcher eigene Held gerade gewaehlt ist.
func _hero_cloth(h: Hero) -> Color:
	for e in _enemies:
		if (e as Dictionary)["hero"] == h:
			return _ai_ring_color(int((e as Dictionary)["owner_id"])).darkened(0.15)
	# Blau: Gold ging auf Sand und weissem Pferd unter, Rot, Violett und Orange
	# gehoeren den Gegnern.
	return Color("#2456cf")


func _hero_ring_color(h: Hero) -> Color:
	return Color(1.0, 0.92, 0.45) if h == _hero else Color(0.75, 0.70, 0.45)


# Knoepfe waehrend des Laufens: erst ankommen, dann handeln. Wartet am Ziel
# ein Kampf, gewinnt der Kampf - der Knopf tut dann nichts.
func _walk_settled() -> bool:
	if _walking:
		_walk_finish()
	return _walk_hero == null or _walking


func _on_end_turn_pressed() -> void:
	# Ein ungeduldiger zweiter Druck beendet die Gegnerphase, NICHT gleich
	# den naechsten Tag.
	if _enemy_skip():
		return
	if _walk_settled():
		_on_end_turn()


func _on_hero_btn() -> void:
	if _enemy_skip():
		return
	if _walk_settled():
		_open_hero_panel()


func _city_at(p: Vector2i) -> int:
	# Liefert Index in _cities oder -1.
	for i in range(_cities.size()):
		if _cities[i]["pos"] == p:
			return i
	return -1


# --- Helden anwerben (M13b) -----------------------------------------------

# Neuer Held in der gerade offenen eigenen Stadt. Kosten, Obergrenze und
# Startarmee entscheidet diese Funktion - der Stadtbildschirm zeigt nur
# einen Knopf.
func _on_hire_hero() -> void:
	if _selected_city < 0 or _selected_city >= _cities.size():
		return
	var city: Dictionary = _cities[_selected_city]
	if int(city.get("owner", OWNER_NEUTRAL)) != OWNER_HERO:
		_set_status("Anwerben nur in einer eigenen Stadt")
		return
	if _heroes.size() >= MAX_HEROES:
		_set_status("Maximal %d Helden" % MAX_HEROES)
		return
	if not _purse.can_afford(HERO_HIRE_COST):
		_set_status("Es fehlt: %s" % _purse.missing_text(HERO_HIRE_COST))
		return
	_purse.pay(HERO_HIRE_COST)
	# In die Stadt - steht dort schon ein Held, vor das Tor (It. 95). Vorher
	# standen beide auf demselben Feld, und der neue war weder zu sehen noch
	# anzutippen.
	var at: Vector2i = Vector2i(city["pos"])
	if _hero_index_at(at) >= 0:
		at = _gate_spot(at)
	var h := Hero.new(at, BASE_MAX_MP)
	# Startarmee in der Fraktion DER STADT - nicht in der des Spielers:
	# eine erobere Ork-Stadt wirbt Orks an, und die Moral-Regel aus M6
	# (Fraktions-Mix kostet) wird damit zu einer echten Entscheidung.
	var fid: int = int(city.get("faction", _player_faction))
	h.add_units(UnitType.starter_id_for_faction(fid), HERO_HIRE_UNITS)
	h.mana = Spells.max_mana(int(h.knowledge))
	_heroes.append(h)
	_active_hero = _heroes.size() - 1
	_plan_clear()
	_recalc_max_mp()
	h.mp = h.max_mp
	# PFLICHT bei jedem "Held dazu"-Pfad: Nebel und Reichweite neu rechnen.
	# Ohne das deckt der neue Held nichts auf und ein Save-Roundtrip
	# liefert ein anderes Nebelbild als der Zustand davor (Lehrgeld aus
	# M13a, festgehalten in test_multi_hero._add_hero).
	_recompute_fog_player()
	_recompute_costs()
	_update_labels()
	_request_redraw()
	Sound.play("recruit")
	_set_combat("Held %d ist da und steht %s" % [_heroes.size(),
		"in der Stadt" if at == Vector2i(city["pos"]) else "vor dem Tor"])
	_center_view_on(at)
	if _city_screen != null and _city_screen.visible:
		_city_screen.call("refresh", _city_ctx(_selected_city))


# Der Knopf im Stadtschirm: anwerben und gleich zum Truppenverteilen (It.
# 95). Ein neuer Held hat zwei Einheiten - als Naechstes will man ihm immer
# etwas mitgeben.
func _on_city_hire() -> void:
	var before: int = _heroes.size()
	_on_hire_hero()
	if _heroes.size() == before or _city_screen == null:
		return
	var other: int = _hero_index_at(Vector2i(_cities[_selected_city]["pos"]))
	if other == _active_hero:
		_city_screen.open_garrison("Held %d ist da! Gib ihm Truppen mit."
			% _heroes.size())
		return
	_city_screen.visible = false
	_on_city_closed()
	if other >= 0 and _neighbours(_hero.position, (_heroes[other] as Hero).position):
		_open_army_exchange(other)


# Der Held, der in dieser Stadt steht: der ausgewaehlte, sonst irgendeiner
# (It. 95). Vorher zaehlte nur der ausgewaehlte - stand ein anderer in der
# Stadt, hiess es "Held ist nicht in der Stadt".
func _hero_in_city(city: Dictionary) -> Hero:
	var p: Vector2i = Vector2i(city["pos"])
	if _hero != null and _hero.position == p:
		return _hero
	var i: int = _hero_index_at(p)
	return _heroes[i] as Hero if i >= 0 else null


# Liegen die zwei Felder nebeneinander? ORTHOGONAL, weil die Bewegung auf
# der Weltkarte orthogonal ist: `_dijkstra` expandiert vier Richtungen.
# Diagonal zu tauschen waere ein Weg, den ein Held nicht gehen kann.
#
# (Der Kampf hat mit `_adj` dieselbe Regel, aber ein eigenes Gitter - die
# beiden gehoeren nicht zusammengelegt.)
func _neighbours(a: Vector2i, b: Vector2i) -> bool:
	return absi(a.x - b.x) + absi(a.y - b.y) == 1


# --- Helden-Wechsel (M13a) ------------------------------------------------

# Index des eigenen Helden auf diesem Feld, oder -1.
func _hero_index_at(p: Vector2i) -> int:
	for i in range(_heroes.size()):
		var h: Hero = _heroes[i] as Hero
		if h != null and h.position == p:
			return i
	return -1


# Aktiven Helden wechseln. Die Reichweite MUSS neu gerechnet werden: sie
# haengt an Position, Bewegungspunkten und Wegfindung des Helden.
func _switch_hero(idx: int) -> void:
	if idx < 0 or idx >= _heroes.size() or idx == _active_hero:
		return
	_active_hero = idx
	_hide_info()
	_recompute_costs()
	_update_labels()
	_request_redraw()
	Sound.play("ui_tap")
	_set_status("Held %d von %d gewählt" % [idx + 1, _heroes.size()])


# --- Wandernde Monster (It. 35) -------------------------------------------

# Welche Kreatur steht auf diesem Monster-Feld, und wie viele?
#
# Die Kreatur steht im Monster-Dictionary ("unit"), sobald das Monster
# platziert wurde. ALTE SPIELSTAENDE haben das Feld nicht - dann wird es
# deterministisch aus Position und Staerke abgeleitet, damit kein
# SAVE_VERSION-Bump noetig ist und dasselbe Monster nach dem Laden dieselbe
# Kreatur zeigt.
# --- Artefakte (It. 51) ---------------------------------------------------
#
# Jede vierte Schatztruhe enthaelt ein Artefakt statt Gold. Was drin ist,
# wird aus Position und Seed ABGELEITET und nicht gespeichert - genau wie
# die Kreatur eines Monsters aus einem alten Spielstand (It. 35). Zwei
# Vorteile: kein SAVE_VERSION-Bump, und eine Truhe wechselt ihren Inhalt
# nicht, wenn man die Karte neu zeichnet.
#
# Eine von vier ist die Zahl, bei der ein Fund besonders bleibt. Bei acht
# Artefakten und drei Plaetzen ist die Sammlung damit nicht nach dem
# halben Spiel voll.
const ARTIFACT_CHEST_EVERY := 4

func _chest_artifact(obj: Dictionary) -> String:
	if int(obj.get("kind", -1)) != OBJECT_TREASURE:
		return ""
	var p: Vector2i = obj.get("pos", Vector2i.ZERO)
	var h: int = _mix_hash(p.x * 40503 + p.y * 65537 + _seed * 31)
	if absi(h) % ARTIFACT_CHEST_EVERY != 0:
		return ""
	return Artifacts.pick(_mix_hash(h))


# EINE Truhe oeffnen - der einzige Ort, an dem entschieden wird, was sie
# gibt (It. 52). Vorher stand die Verzweigung Artefakt-oder-Gold zweimal
# (Tap-Pfad und Wachkampf-Pfad), schon mit Abweichungen in Reihenfolge und
# Ton. Rueckgabe ist die Meldung fuer den Spieler.
#
# Vier Faelle:
#   kein Artefakt in der Truhe          -> Gold, Truhe weg
#   Artefakt, aber schon getragen       -> Gold, Truhe weg (die Review fand
#                                          hier "Truhe weg, nichts bekommen")
#   Artefakt, Platz frei                -> anlegen, Truhe weg
#   Artefakt, Ausruestung voll          -> Tausch-Panel; die Truhe BLEIBT
#                                          LIEGEN, bis entschieden ist
func _open_chest(obj: Dictionary, obj_idx: int, h: Hero) -> String:
	var reward: int = int(obj.get("gold", 0))
	var art: String = _chest_artifact(obj)
	if art == "" or h == null or h.artifacts.has(art):
		_purse.add("gold", reward)
		_objects.remove_at(obj_idx)
		Sound.play("coin")
		if art != "":
			return "Schatz gefunden: %d Gold (%s trägst du schon)" % [
				reward, Artifacts.name_of(art)]
		return "Schatz gefunden: %d Gold" % reward
	if h.equip(art):
		_objects.remove_at(obj_idx)
		Sound.play("recruit")
		return "Artefakt gefunden: %s (%s)" % [Artifacts.name_of(art), Artifacts.summary(art)]
	# Voll: entscheiden lassen. Die Truhe bleibt auf der Karte (ihre Wache
	# ist an dieser Stelle schon 0), damit "Nichts tauschen" wirklich heisst,
	# dass der Fund liegen bleibt - und nicht, dass er verfaellt.
	_show_artifact_swap(art, h, Vector2i(obj.get("pos", Vector2i(-1, -1))))
	return "Artefakt gefunden: %s - Ausrüstung ist voll" % Artifacts.name_of(art)


# Artefakt direkt anlegen (ohne Truhe). Rueckgabe ist die Meldung. Bei
# voller Ausruestung oeffnet der Tausch OHNE Truhe dahinter - dann verfaellt
# ein abgelehnter Fund, und die Meldung sagt das auch.
func _take_artifact(h: Hero, aid: String) -> String:
	if h == null or aid == "" or not Artifacts.exists(aid):
		return ""
	if h.artifacts.has(aid):
		return "%s - hast du schon" % Artifacts.name_of(aid)
	if h.equip(aid):
		return "Artefakt gefunden: %s (%s)" % [Artifacts.name_of(aid), Artifacts.summary(aid)]
	_show_artifact_swap(aid, h, Vector2i(-1, -1))
	return "Artefakt gefunden: %s - Ausrüstung ist voll" % Artifacts.name_of(aid)


func _monster_unit(m: Dictionary) -> String:
	var stored: String = String(m.get("unit", ""))
	if stored != "" and UnitType.hp_of(stored) > 0:
		return stored
	var mp: Vector2i = m.get("pos", Vector2i.ZERO)
	return _pick_monster_unit(int(m.get("strength", 1)),
		_mix_hash(mp.x * 73856093 + mp.y * 19349663 + _seed))


# Deterministische Wahl aus MONSTER_POOL: nur Kreaturen, die einzeln ins
# HP-Budget passen. Der Hash wird gemischt (gleiche Begruendung wie bei
# _tile_variant), sonst koppelt die Auswahl an die Feld-Paritaet.
func _pick_monster_unit(strength: int, h: int) -> String:
	var budget: float = float(max(1, strength) * MONSTER_GOLD_PER_STRENGTH)
	var fits: Array = []
	for uid in MONSTER_POOL:
		var price: int = UnitType.cost_of(String(uid))
		# Ein Regenerierer muss MONSTER_MIN_COUNT Mal ins Budget passen,
		# alle anderen wie bisher einmal.
		var need: int = MONSTER_MIN_COUNT if Abil.regenerates(String(uid)) else 1
		if price > 0 and float(price * need) <= budget * MONSTER_GOLD_TOLERANCE:
			fits.append(String(uid))
	if fits.is_empty():
		return "ork_goblin"
	return String(fits[abs(h) % fits.size()])


# Stackgroesse aus dem Gold-Budget. Mindestens 1, gedeckelt.
func _monster_count(m: Dictionary) -> int:
	var uid: String = _monster_unit(m)
	var price: int = max(1, UnitType.cost_of(uid))
	var budget: int = max(1, int(m.get("strength", 1))) * MONSTER_GOLD_PER_STRENGTH
	# ABRUNDEN, nicht runden: mit round() ergaben 60 Gold Budget bei einem
	# 40-Gold-Goblin zwei Goblins (80 Gold) - ein Drittel ueber Budget.
	# Aufgerundet wird nur die Untergrenze von einer Kreatur.
	# Untergrenze 1 wie bisher - ausser bei Regenerierern, die durch die
	# Auswahl oben ohnehin nur mit genug Budget vorkommen.
	var floor_n: int = MONSTER_MIN_COUNT if Abil.regenerates(uid) else 1
	return clampi(int(floor(float(budget) / float(price))),
		floor_n, MONSTER_MAX_COUNT)


# Gold-Wert einer Armee - das Kraftmass des Spiels (die Preise sind
# balanciert, siehe data/balance_notes.md). Basis fuer die Prognose-Farbe.
# Fuehrt Flucht oder Kapitulation aus. EIN Ort fuer alle Kampf-Ausgaenge,
# aufgerufen aus dem battle_finished-Trichter in _open_battle.
func _apply_retreat(h: Hero, result: Dictionary) -> void:
	var surrendered: bool = String(result.get("outcome", "")) == "surrender"
	var survivors: Dictionary = SaveCodec.int_dict(result.get("player_remaining", {}))
	if surrendered:
		var cost: Dictionary = {"gold": int(result.get("surrender_cost", 0))}
		if _purse.can_afford(cost):
			_purse.pay(cost)
		else:
			# Der Knopf war gesperrt, das darf nicht vorkommen. Wenn doch,
			# wird daraus eine Flucht - besser als eine Gratis-Rettung.
			surrendered = false
	if not _retreat_hero(h, surrendered, survivors):
		# Kein Rueckzugsziel. Der Knopf war dann unsichtbar, also
		# unerreichbar; die Armee ist trotzdem verloren.
		if h != null:
			h.army = {}
		_set_combat("Rückzug ohne Ziel - Armee verloren")
		_update_labels()
		_request_redraw()
		return
	if surrendered:
		_set_combat("KAPITULIERT: -%d G, Armee gerettet, Rückzug in die Stadt"
			% int(result.get("surrender_cost", 0)))
		_set_status("Kapituliert - Rückzug in die Stadt")
	else:
		_set_combat("GEFLOHEN: Armee verloren, Held in Sicherheit")
		_set_status("Geflohen - die Armee ist verloren")
	Sound.play("ui_tap")


# Preis einer Kapitulation: der Wert der Armee, die dabei gerettet wird.
# Mindestpreis, damit ein Held mit zwei Goblins nicht fuer 80 Gold aus
# jedem Kampf spazieren kann.
func _surrender_cost_of(h: Hero) -> int:
	if h == null:
		return SURRENDER_COST_MIN
	return maxi(SURRENDER_COST_MIN,
		int(round(float(_army_gold(h.army)) * SURRENDER_COST_FACTOR)))


# Index der eigenen Stadt, die dem Punkt am naechsten liegt, oder -1.
# Chebyshev-Abstand und nicht der echte Weg: die Flucht ist kein Marsch,
# der Held taucht dort wieder auf.
func _nearest_own_city(from: Vector2i) -> int:
	var best: int = -1
	var best_d: int = 1 << 30
	for i in range(_cities.size()):
		if int(_cities[i]["owner"]) != OWNER_HERO:
			continue
		var cp: Vector2i = Vector2i(_cities[i]["pos"])
		var d: int = maxi(absi(cp.x - from.x), absi(cp.y - from.y))
		if d < best_d:
			best_d = d
			best = i
	return best


# Kann dieser Held ueberhaupt fliehen? Ohne eigene Stadt gibt es kein Ziel.
func _can_retreat(h: Hero) -> bool:
	return h != null and _nearest_own_city(h.position) >= 0


# EIN Ort fuer Flucht und Kapitulation. Der Held taucht in der naechsten
# eigenen Stadt auf, sein Tag ist zu Ende (mp = 0). `keep_army` trennt die
# beiden Faelle: Flucht verliert die Truppen, Kapitulation bezahlt sie.
#
# Reihenfolge ist wichtig: erst die Stadt suchen (sie haengt an der ALTEN
# Position), dann versetzen.
func _retreat_hero(h: Hero, keep_army: bool, survivors: Dictionary) -> bool:
	if h == null:
		return false
	var ci: int = _nearest_own_city(h.position)
	if ci < 0:
		return false
	h.army = survivors.duplicate() if keep_army else {}
	var at: Vector2i = Vector2i(_cities[ci]["pos"])
	var there: int = _hero_index_at(at)
	h.position = at if there < 0 or _heroes[there] == h else _gate_spot(at)
	h.mp = 0
	# PFLICHT nach jeder Positionsaenderung eines eigenen Helden: Nebel und
	# Reichweite. Der Held steht jetzt woanders, und ohne das zeigt die
	# Karte die Reichweite von seinem alten Feld aus.
	_recompute_fog_player()
	_recompute_costs()
	_update_labels()
	_request_redraw()
	return true


# --- Bausteine der Meldungen (It. 50) ------------------------------------
#
# Vorher stand "-%d A  +%d G  +%d XP" in sechs Meldungen, jedes Mal leicht
# anders gesetzt (mal Komma, mal zwei Leerzeichen), und kein Spieler
# konnte wissen, dass "A" die eigenen Verluste sind. Der Satzbau steht
# jetzt an einer Stelle.
#
# Die Zeile, die das traegt, ist das CombatLabel: 1032 px breit bei
# Schriftgroesse 34, also rund 60 Zeichen. Das ist die Schranke, an der
# sich diese Texte messen lassen muessen - test_messages haelt sie fest.
func _losses_text(n: int) -> String:
	if n <= 0:
		return "ohne Verluste"
	if n == 1:
		return "1 Einheit gefallen"
	return "%d Einheiten gefallen" % n


func _gain_text(gold: int, xp: int) -> String:
	var parts: Array = []
	if gold > 0:
		parts.append("%d Gold" % gold)
	if xp > 0:
		parts.append("%d Erfahrung" % xp)
	return " und ".join(parts) if not parts.is_empty() else ""


func _army_gold(army: Dictionary) -> int:
	var total: int = 0
	for uid in army.keys():
		total += UnitType.cost_of(String(uid)) * int(army[uid])
	return total


# Kampfkraft des Spielers in Gold: Armee plus Kampfkraft-Bonus, wobei ein
# Bonuspunkt wie eine Tier-1-Einheit zaehlt.
func _player_gold_power() -> int:
	if _hero == null:
		return 0
	return _hero_power(_hero, OWNER_HERO)


# Verteidigungswert eines Feldes in Gold. Monster und Objekt-Wachen
# rechnen ueber ihre Kreatur, Staedte ueber ihre echte Garnison.
# Bedrohung einer fremden Armee in Gold - das ist NICHT einfach ihr
# Kaufpreis. Ein regenerierender Stack ist deutlich mehr wert, als er
# kostet, weil er pro Runde einen Teil seiner Trefferpunkte zurueckholt:
# eine Armee, die weniger Schaden pro Runde macht als die Heilung, kann ihn
# GAR NICHT toeten, egal wie lange sie draufschlaegt.
#
# GEMESSEN, nicht geschaetzt (It. 42): ein EINZELNES Gespenst (170 Gold,
# regeneration_if_half_hp) hat 4 von 4 Kaempfen gegen 320 Gold Startarmee
# gewonnen und 0 von 4 gegen 480 Gold. Der Umschlagpunkt liegt bei etwa
# 2,4 - deshalb der Zuschlag 1 + 1,5 = 2,5 bei Stackgroesse 1. Ohne ihn hat
# die Karte genau diesen Kampf GRUEN gefaerbt, der Durchspiel-Test hat ihn
# genommen und das ganze Heer verloren: dieselbe Fehlerart wie It. 38, nur
# eine Ebene tiefer.
#
# WARUM DER ZUSCHLAG MIT DER STACKGROESSE FAELLT: Abilities.regen_hp heilt
# einen Anteil der max-HP der OBERSTEN EINHEIT, nicht des ganzen Stacks.
# Ein einzelnes Gespenst holt damit 7 von 25 HP pro Runde zurueck (28 %),
# zehn Gespenster dieselben 7 von 250 (3 %). Die Regeneration verduennt
# sich also - und der Zuschlag muss das mitmachen, sonst ueberschaetzt die
# Karte einen grossen Stack genauso stark wie den einzelnen.
const THREAT_REGEN_BONUS := 1.5

func _threat_gold(army: Dictionary) -> int:
	var total: int = 0
	for uid in army.keys():
		var u: String = String(uid)
		var cnt: int = int(army[uid])
		var price: int = UnitType.cost_of(u) * cnt
		if cnt > 0 and Abil.regenerates(u):
			price = int(round(float(price)
				* (1.0 + THREAT_REGEN_BONUS / float(cnt))))
		total += price
	return total


# Kampfkraft eines Helden: Armee in Gold, gehoben durch seine Werte. Gilt fuer
# Spieler und Gegner gleich (It. 98).
func _hero_power(h: Hero, owner_id: int) -> int:
	if h == null:
		return 0
	var b: int = _combat_bonus_of(h, owner_id)
	return AiPlan.power(_threat_gold(h.army), b + int(h.att), b + int(h.def))


func _threat_gold_of_monster(m: Dictionary) -> int:
	return _threat_gold(_monster_army(m))


func _monster_army(m: Dictionary) -> Dictionary:
	return {_monster_unit(m): _monster_count(m)}


# Wachen an Karten-Objekten (It. 35): dieselbe Herleitung wie beim
# wandernden Monster. Vorher waren ALLE Wachen menschliche Speertraeger -
# eine Truhe im Ork-Gebiet wurde von drei Menschen gehuetet.
func _object_guard_army(obj: Dictionary) -> Dictionary:
	var g: int = int(obj.get("guard", 0))
	if g <= 0:
		return {}
	# Kreaturenbanken (It. 79) haben eine feste Armee.
	if obj.has("guard_army"):
		return SaveCodec.int_dict(obj["guard_army"])
	var fake: Dictionary = {
		"pos": obj.get("pos", Vector2i.ZERO),
		"strength": g,
		"unit": String(obj.get("guard_unit", "")),
	}
	return _monster_army(fake)


func _monster_at(p: Vector2i) -> int:
	for i in range(_monsters.size()):
		if (_monsters[i]["pos"] as Vector2i) == p:
			return i
	return -1


# Generisches Taktik-Kampf-Overlay. Host ruft _open_battle mit Gegner-
# Infos und einem Callback auf; der Callback bekommt das Ergebnis-
# Dictionary (outcome: "victory"/"defeat"/"flee", casualties: int) und
# ist fuer Belohnung und Bewegung verantwortlich. Der Level/Wachturm-
# Bonus fliesst in Att UND Def des Spieler-Stacks ein.
# Kampf-Kontext fuer den Helden dieser KI: ihre ECHTE Armee und sie selbst.
# Vorher suchte _build_enemy_stacks die Armee ueber die KOPFZAHL - bei zwei
# gleich grossen Gegnern kaempfte die falsche (It. 98).
func _foe_ctx(ai_idx: int) -> Dictionary:
	var eh: Hero = _enemies[ai_idx]["hero"] as Hero
	return {"enemy_army": eh.army.duplicate(), "enemy_hero": ai_idx}


# Werte, Fertigkeiten und Zauber des gegnerischen Helden - dieselben Felder
# wie beim Spieler. Ohne Held (Monster, Wachen): leer.
func _foe_hero_ctx(ctx: Dictionary) -> Dictionary:
	var ai_idx: int = int(ctx.get("enemy_hero", -1))
	if ai_idx < 0 or ai_idx >= _enemies.size():
		return {}
	var h: Hero = _enemies[ai_idx]["hero"] as Hero
	if h == null:
		return {}
	var oid: int = int(_enemies[ai_idx]["owner_id"])
	var b: int = _combat_bonus_of(h, oid)
	return {
		"enemy_att": b + int(h.att),
		"enemy_def": b + int(h.def),
		"enemy_morale_bonus": Skills.morale_bonus(h.skills),
		"enemy_luck": mini(LUCK_MAX, LUCK_PER_KAPELLE * _buildings_of(oid, "kapelle")),
		"enemy_archery_pct": Skills.archery_pct(h.skills),
		"enemy_offense_pct": Skills.offense_pct(h.skills),
		"enemy_armorer_pct": Skills.armorer_pct(h.skills),
		"enemy_mana": int(h.mana),
		"enemy_spell_power": int(h.spell_power),
		"enemy_spells": _known_spells_of(h, int(_enemies[ai_idx]["primary_faction"])),
	}


# Der Gegner-Held behaelt, was im Kampf uebrig blieb. Vorher kam er aus jedem
# Kampf gegen den Spieler mit VOLLER Armee heraus - wer verlor oder floh,
# hatte ihm nichts getan (It. 98).
func _foe_keeps(ai_idx: int, result: Dictionary) -> void:
	if ai_idx < 0 or ai_idx >= _enemies.size() or not result.has("enemy_remaining"):
		return
	var h: Hero = _enemies[ai_idx]["hero"] as Hero
	var left: Dictionary = SaveCodec.int_dict(result["enemy_remaining"])
	if h == null:
		return
	if result.has("enemy_mana_left"):
		h.mana = int(result["enemy_mana_left"])
	if Garrison.is_empty(left):
		return
	# Kaempfte seine Stadtwache mit, bekommt sie zurueck, was nicht seins war.
	var ci: int = _city_at(h.position)
	if ci >= 0 and int(_cities[ci]["owner"]) == int(_enemies[ai_idx]["owner_id"]):
		var own: Dictionary = {}
		for k in h.army.keys():
			var n: int = mini(int(h.army[k]), int(left.get(k, 0)))
			if n > 0:
				own[String(k)] = n
				Garrison.remove(left, String(k), n)
		if Garrison.is_empty(own):
			own = left
			left = {}
		_cities[ci]["garrison_army"] = left
		left = own
	h.army = left


func _open_battle(opp_name: String, opp_army: int, allow_flee: bool, terrain_id: int,
		on_result: Callable, siege_ctx: Dictionary = {}) -> void:
	var bonus: int = _combat_bonus()
	var scene: PackedScene = load("res://scenes/TacticalBattle.tscn") as PackedScene
	if scene == null:
		push_error("TacticalBattle.tscn fehlt")
		return
	var overlay = scene.instantiate()
	add_child(overlay)
	_battles_open += 1
	overlay.tree_exited.connect(func() -> void:
		_battles_open -= 1
		_map3d_rest())
	_map3d_rest()
	# ZUERST verbinden, DANN set_battle (It. 38). Ein Kampf kann schon in
	# set_battle entschieden sein: der Screen ruft dort _step(), die
	# schnellere Gegnerseite zieht sofort, und faellt dabei der einzige
	# Verteidiger-Stack, feuert battle_finished noch INNERHALB von
	# set_battle. War der Empfaenger da noch nicht verbunden, ging das
	# Signal ins Leere: das Overlay blieb fuer immer im Baum stehen und der
	# Callback lief nie. Bei einem Verteidigungskampf setzt genau dieser
	# Callback die KI-Phase fort - die KI war ab da eingefroren, ohne
	# Absturz und ohne Meldung. Der Durchspiel-Test hat es gefunden: ab
	# Zug 3 fand er 14 Mal dasselbe tote Overlay.
	#
	# Kaempfte die Armee des HELDEN mit? Bei einem Verteidigungskampf um die
	# eigene Stadt steuert der Spieler die Garnison; Skelette gehoeren dann
	# nur dem Helden, wenn er selbst in der Stadt stand.
	var hero_fought: bool = (not siege_ctx.has("player_army")) \
		or bool(siege_ctx.get("hero_present", false))
	# DER Held, der jetzt kaempft - nicht `_hero` im Callback. Mit mehreren
	# Helden kann der aktive zwischen Kampfbeginn und Callback wechseln
	# (M13a-Falle, hier zum ersten Mal wirklich noetig: der Rueckzug
	# versetzt einen bestimmten Helden).
	var fighting_hero: Hero = _hero
	overlay.connect("battle_finished", func(result: Dictionary) -> void:
		GLog.line("<< Kampfende: %s nach %d Runden | ich noch: %s | Gegner noch: %s" % [
			result.get("outcome", "?"), int(result.get("rounds", 0)),
			Garrison.summary(SaveCodec.int_dict(result.get("player_remaining", {}))),
			Garrison.summary(SaveCodec.int_dict(result.get("enemy_remaining", {})))])
		# Verbrauchtes Mana zuerst uebernehmen - EIN Ort fuer alle
		# Kampf-Ausgaenge (Sieg, Niederlage, Flucht), statt in jedem der
		# fuenf Callbacks daran zu denken.
		if result.has("mana_left"):
			_hero.mana = clampi(int(result["mana_left"]), 0, _hero_max_mana())
		_foe_keeps(int(siege_ctx.get("enemy_hero", -1)), result)
		# Gluecksbrunnen und Tempel (It. 78) gelten bis zum naechsten
		# Kampf - dieser war es, wenn der Held mitgekaempft hat.
		if hero_fought and fighting_hero != null:
			fighting_hero.luck_bonus = 0
			fighting_hero.morale_bonus = 0
		# Flucht und Kapitulation an EINEM Ort (It. 42): Held versetzen,
		# Armee bzw. Gold verrechnen. Der Callback laeuft danach TROTZDEM -
		# er muss die KI-Phase fortsetzen, sonst friert sie ein (die Falle
		# aus It. 38).
		var oc: String = String(result.get("outcome", ""))
		if oc == "flee" or oc == "surrender":
			_apply_retreat(fighting_hero, result)
		on_result.call(result)
		# Totenerweckung NACH dem Callback: der Verteidigungskampf verteilt
		# dort die Ueberlebenden neu und SETZT _hero.army komplett neu -
		# vorher eingehaengte Skelette waeren wieder verschwunden.
		if hero_fought and String(result.get("outcome", "")) == "victory":
			_apply_necromancy(int(result.get("enemy_killed_hp", 0)))
		_walk_settle()
		overlay.queue_free()
	)
	if overlay.has_method("set_battle"):
		# Spieler-Seite: normalerweise die Heldenarmee. Bei einem
		# Verteidigungskampf um die eigene Stadt steuert der Spieler
		# stattdessen die Garnison (plus Held, falls er dort steht).
		var p_stacks: Array = _army_to_stacks(_hero.army)
		if siege_ctx.has("player_army"):
			p_stacks = Garrison.to_stacks(siege_ctx["player_army"] as Dictionary)
		# Gegner-Seite: echte Garnison-Einheiten, wenn vorhanden
		# (Stadt-Angriff), sonst die Groessen-Synthese fuer Monster und
		# Objektwachen. Fraktion aus dem Kontext, damit eine
		# Totenreich-Stadt sich mit Untoten verteidigt (M9).
		var e_stacks: Array
		if siege_ctx.has("enemy_army"):
			e_stacks = Garrison.to_stacks(siege_ctx["enemy_army"] as Dictionary)
		else:
			e_stacks = _build_enemy_stacks(opp_name, opp_army,
				int(siege_ctx.get("faction", -1)))
		GLog.line(">> Kampf gegen %s%s, Boden %d | ich: %s | Gegner: %s" % [opp_name,
			" mit Mauer" if bool(siege_ctx.get("siege", false)) else "", terrain_id,
			_log_stacks(p_stacks), _log_stacks(e_stacks)])
		# Steht auf einer Seite niemand, ist der Kampf vorbei, bevor er
		# beginnt (It. 94). Der Kampf-Screen suchte sonst endlos nach dem
		# naechsten Zug - ein Held, der alles in der Garnison gelassen hat,
		# genuegte dafuer.
		if p_stacks.is_empty() or e_stacks.is_empty():
			var left: Dictionary = {}
			for st in e_stacks:
				Garrison.add(left, String(st["type"]), int(st["count"]))
			overlay.emit_signal("battle_finished", {
				"outcome": "defeat" if p_stacks.is_empty() else "victory",
				"casualties": {}, "enemy_killed_hp": 0,
				"player_remaining": siege_ctx.get("player_army", {}),
				"enemy_remaining": left})
			return
		overlay.call("set_battle", {
			"player_name": "Held",
			"player_stacks": p_stacks,
			# player_bonus bleibt fuer Alt-Aufrufer und Tests. NEU sind die
			# getrennten Werte: vorher hob derselbe Pauschalwert Angriff UND
			# Verteidigung, ein Angriffsbonus machte den Helden also auch
			# zaeher. Die Skill-Prozente rechnet der Weltkarten-Screen aus,
			# der Kampf-Screen sieht nie einen Skill.
			"player_bonus": bonus,
			"player_att": bonus + int(_hero.att),
			"player_def": bonus + int(_hero.def),
			# Tempel (It. 78) gilt bis zu DIESEM Kampf, siehe unten.
			"player_morale_bonus": Skills.morale_bonus(_hero.skills) + int(_hero.morale_bonus),
			"player_archery_pct": Skills.archery_pct(_hero.skills),
			"player_offense_pct": Skills.offense_pct(_hero.skills),
			"player_armorer_pct": Skills.armorer_pct(_hero.skills),
			# Taktik (M7 Teil 2): Spalten fuer die Aufstellungsphase. 0 =
			# keine Phase, der Kampf startet wie bisher sofort.
			"player_tactics": Skills.tactics_cols(_hero.skills),
			"player_mana": int(_hero.mana),
			"player_spell_power": int(_hero.spell_power),
			# Dazu die Zauber aus dem Schrein der Magie (It. 78).
			"player_spells": _known_spells_of(_hero),
			"enemy_name": opp_name,
			"enemy_stacks": e_stacks,
			# Flucht/Kapitulation nur mit einer eigenen Stadt als Ziel
			# (It. 42). Beim Verteidigungskampf um die eigene Stadt gibt
			# der Aufrufer allow_flee=false - man kann nicht aus der
			# eigenen Mauer fliehen (HoMM3-Regel).
			"allow_flee": allow_flee and _can_retreat(_hero),
			"allow_surrender": allow_flee and _can_retreat(_hero) \
				and _purse.get_amount("gold") >= _surrender_cost_of(_hero),
			"surrender_cost": _surrender_cost_of(_hero),
			"seed": _seed,
			"terrain_id": terrain_id,
			"player_luck": mini(LUCK_MAX, _player_luck() + int(_hero.luck_bonus)),
			"siege": bool(siege_ctx.get("siege", false)),
			"tower_dmg": int(siege_ctx.get("tower_dmg", 0)),
		}.merged(_foe_hero_ctx(siege_ctx)))


# Zerlegt eine Gegner-Armee-Groesse in gemischte Stacks, abhaengig von
# der Quelle des Kampfes. Wachen bleiben reine Schwerter (einfache
# Verteidiger), Monster werden ab mittlerer Groesse gemischt (Bogen,
# Reiter), der Feind-Held erbt seine tatsaechliche Rekrutierungs-
# zusammensetzung. Keine RNG noetig - rein deterministisch aus der
# Gesamtzahl, damit zwei Spieler mit gleichem Seed das gleiche Matchup
# sehen.
func _build_enemy_stacks(opp_name: String, total: int, faction: int = -1) -> Array:
	# Fraktion gesetzt (Stadt-Wache, Belagerung): aus den ersten drei
	# Tiers DIESER Fraktion mischen statt pauschal Menschen zu nehmen.
	if faction >= 0:
		return _faction_guard_stacks(faction, total)
	if total <= 0:
		return [{"type": "men_spearman", "count": 1}]
	# Der Feind-Held erbt seine tatsaechliche Rekrutierung direkt aus der
	# KI-Stadt. Alle anderen Gegner (Monster, Stadt-/Objektwachen) werden
	# nach Groesse gemischt - klein reine Schwert-Truppe, ab mittlerer
	# Groesse Bogen dazu, ab grosser Groesse auch Reiter.
	if total <= 2:
		return [{"type": "men_spearman", "count": total}]
	if total <= 5:
		var bows: int = max(1, int(round(float(total) * 0.4)))
		var swords: int = total - bows
		return [{"type": "men_spearman", "count": swords}, {"type": "men_archer", "count": bows}]
	var riders: int = max(1, int(round(float(total) * 0.2)))
	var bows2: int = max(1, int(round(float(total) * 0.3)))
	var swords2: int = max(1, total - bows2 - riders)
	return [
		{"type": "men_spearman", "count": swords2},
		{"type": "men_archer", "count": bows2},
		{"type": "men_griffin", "count": riders},
	]


# Belagerungs-Kontext einer Zielstadt (M9): Fraktion immer, Mauer nur
# wenn gebaut. Der Pfeilturm wird von Wachtuermen der Stadt verstaerkt -
# so zahlt sich Ausbauen bei der Verteidigung aus.
func _siege_ctx_for(city: Dictionary) -> Dictionary:
	var built: Array = city.get("buildings", []) as Array
	var walled: bool = built.has("mauer")
	var tower: int = 0
	if walled:
		tower = SIEGE_TOWER_DMG
		if built.has("wachturm"):
			tower += SIEGE_TOWER_WACHTURM_BONUS
	return {
		"faction": int(city.get("faction", -1)),
		"siege": walled,
		"tower_dmg": tower,
	}


# Stadt-Wache einer Fraktion: gleiche Groessen-Staffelung wie die
# generische Synthese, aber mit den Einheiten der Stadt selbst (Tier 1-3).
func _faction_guard_stacks(fid: int, total: int) -> Array:
	var ids: Array = UnitType.recruitable_ids_for_faction(fid)
	if ids.is_empty():
		return [{"type": "men_spearman", "count": max(1, total)}]
	var t1: String = String(ids[0])
	var t2: String = String(ids[1]) if ids.size() > 1 else t1
	var t3: String = String(ids[2]) if ids.size() > 2 else t2
	if total <= 2:
		return [{"type": t1, "count": max(1, total)}]
	if total <= 5:
		var mid: int = max(1, int(round(float(total) * 0.4)))
		return [{"type": t1, "count": total - mid}, {"type": t2, "count": mid}]
	var high: int = max(1, int(round(float(total) * 0.2)))
	var mid2: int = max(1, int(round(float(total) * 0.3)))
	return [
		{"type": t1, "count": max(1, total - mid2 - high)},
		{"type": t2, "count": mid2},
		{"type": t3, "count": high},
	]


func _army_to_stacks(army: Dictionary) -> Array:
	var out: Array = []
	for uid in UnitType.all_ids():
		var cnt: int = int(army.get(uid, 0))
		if cnt > 0:
			out.append({"type": uid, "count": cnt})
	if out.is_empty():
		out.append({"type": "men_spearman", "count": 1})
	return out


func _apply_casualties(result: Dictionary) -> void:
	var cas = result.get("casualties", {})
	if cas is Dictionary:
		_hero.apply_casualties(cas)
	elif cas is int:
		_hero.apply_proportional_losses(int(cas))


func _count_casualties(result: Dictionary) -> int:
	var cas = result.get("casualties", {})
	if cas is Dictionary:
		var t := 0
		for v in (cas as Dictionary).values():
			t += int(v)
		return t
	return int(cas)


func _finish_move_to(target: Vector2i, cost: int) -> void:
	_hero.mp -= cost
	_hero.position = target
	_apply_teleport()
	_recompute_fog_player()
	_recompute_costs()
	_ensure_hero_in_view()
	_request_redraw()
	_update_labels()


func _ensure_hero_in_view() -> void:
	# Wenn der Held nach der Bewegung nicht mehr im Viewport ist (z.B.
	# weil der Spieler vorher frei gepannt hat), sanft nachfuehren. Ist
	# er noch sichtbar, wird der Pan-Zustand des Spielers respektiert.
	if _hero == null or _map_area == null:
		return
	var area: Vector2 = _map_area.size
	var on_screen: Vector2 = _pixel_of_tile(_hero.position)
	var margin: float = _tile_size
	var off: bool = (on_screen.x < margin or on_screen.x > area.x - margin
		or on_screen.y < margin or on_screen.y > area.y - margin)
	if off:
		_center_view_on(_hero.position)


# Ein Held ist gefallen (M13b). `fallen_idx` = -1 heisst "der aktive" - das
# ist der Normalfall, denn wer kaempft, ist der aktive Held. Der
# Verteidigungskampf um eine Stadt uebergibt den Index des Helden, der dort
# stand; das muss NICHT der aktive sein.
#
# Vorher endete hier IMMER das Spiel. Mit mehreren Helden waere das die
# Regel "verliere einen Helden, verliere alles" gewesen - dann waere ein
# zweiter Held nur ein Risiko und kein Gewinn.
# Den letzten Helden in die naechste eigene Stadt zurueckholen. Stufe,
# Faehigkeiten und Artefakte bleiben, die Armee ist weg bis auf eine
# Starttruppe aus der Fraktion der Stadt. false = keine eigene Stadt.
func _rescue_last_hero(idx: int) -> bool:
	if idx < 0 or idx >= _heroes.size():
		return false
	var h: Hero = _heroes[idx] as Hero
	if h == null:
		return false
	var best: int = -1
	var best_d: int = 1 << 30
	for i in range(_cities.size()):
		if int(_cities[i]["owner"]) != OWNER_HERO:
			continue
		var cp: Vector2i = _cities[i]["pos"]
		var d: int = absi(cp.x - h.position.x) + absi(cp.y - h.position.y)
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return false
	var city: Dictionary = _cities[best]
	h.position = Vector2i(city["pos"])
	h.army = {}
	h.add_units(UnitType.starter_id_for_faction(int(city.get("faction", _player_faction))),
		HERO_HIRE_UNITS)
	h.mp = 0
	h.luck_bonus = 0
	h.morale_bonus = 0
	_active_hero = idx
	Sound.play("defeat")
	_set_combat("Held geschlagen - Rückzug nach %s mit kleiner Truppe" % FACTION_NAMES[int(city.get("faction", 1))])
	_recompute_fog_player()
	_recompute_costs()
	_update_labels()
	_request_redraw()
	return true


func _on_battle_defeat(fallen_idx: int = -1) -> void:
	var idx: int = fallen_idx if fallen_idx >= 0 else _active_hero
	var fallen_name: String = "Held"
	# WICHTIG: der LETZTE Held bleibt in der Liste stehen.
	#
	# Vor M13b gab es immer genau einen Helden, und `_on_battle_defeat`
	# liess ihn stehen - der ganze Code darf sich also darauf verlassen,
	# dass `_hero` nie null ist. Wer ihn beim Spielende entfernt, bricht
	# diese Invariante an Dutzenden Stellen gleichzeitig: die
	# Niederlage-Anzeige, die Kopfzeile, die Reichweite und drei Suiten
	# liefen sofort in Nil-Zugriffe. Das Spiel ist dann ohnehin vorbei -
	# es gibt keinen Grund, dafuer einen Weltzustand zu erfinden, den es
	# nie gab.
	# Wie in Heroes (It. 81): solange eine eigene Stadt steht, ist der
	# letzte Held nicht das Spielende - er zieht sich mit einer kleinen
	# Truppe in die naechste Stadt zurueck. Verloren ist erst ohne Stadt.
	if _heroes.size() <= 1 and _rescue_last_hero(idx):
		return
	if _heroes.size() <= 1:
		_game_lost = true
		SaveLib.delete_autosave()
		_set_status("NIEDERLAGE")
		_set_combat("NIEDERLAGE: letzter Held gefallen")
		_show_defeat_panel()
		return
	if idx >= 0 and idx < _heroes.size():
		fallen_name = "Held %d" % (idx + 1)
		_heroes.remove_at(idx)
	if not _heroes.is_empty():
		# Weiterspielen mit den uebrigen Helden.
		_active_hero = clampi(_active_hero if _active_hero < idx else _active_hero - 1,
			0, _heroes.size() - 1)
		_set_combat("%s gefallen - %d Held(en) bleiben" % [fallen_name, _heroes.size()])
		Sound.play("defeat")
		_recompute_fog_player()
		_recompute_costs()
		_update_labels()
		_request_redraw()
		# Ohne Stadt laeuft ab jetzt die Schonfrist (It. 38) - der Verlust
		# eines Helden kann also mittelbar doch das Spiel beenden.
		_check_defeat()


func _on_monster_result(result: Dictionary, mon_pos: Vector2i, target: Vector2i, cost: int) -> void:
	var outcome: String = String(result.get("outcome", "flee"))
	if outcome == "flee" or outcome == "surrender":
		# Rueckzug ist im Trichter (_apply_retreat) schon erledigt: der Held
		# steht in seiner Stadt. Hier bleibt nichts zu tun - kein Zug, kein
		# Gold, kein XP, und das Monster bleibt stehen.
		return
	if outcome == "defeat":
		_apply_casualties(result)
		_update_labels()
		_on_battle_defeat()
		return
	var mon_idx: int = _monster_at(mon_pos)
	if mon_idx < 0:
		return
	var mstr: int = int(_monsters[mon_idx]["strength"])
	var cas: int = _count_casualties(result)
	_apply_casualties(result)
	_purse.add("gold", MONSTER_VICTORY_GOLD)
	var xp_gain: int = mstr * XP_PER_STRENGTH
	_hero.xp += xp_gain
	var leveled: bool = _check_level_up()
	_monsters.remove_at(mon_idx)
	_finish_move_to(target, cost)
	var msg_win: String
	if leveled:
		msg_win = "Sieg! %s, %s - Stufe %d erreicht!" % [
			_losses_text(cas), _gain_text(MONSTER_VICTORY_GOLD, xp_gain), _hero.level]
	else:
		msg_win = "Sieg! %s, %s" % [
			_losses_text(cas), _gain_text(MONSTER_VICTORY_GOLD, xp_gain)]
	_set_status(msg_win)
	_set_combat(msg_win)


func _on_enemy_hero_result(result: Dictionary, target: Vector2i, cost: int, target_city_idx: int, ai_idx: int = 0) -> void:
	var outcome: String = String(result.get("outcome", "flee"))
	if outcome == "flee" or outcome == "surrender":
		# Seit It. 42 ausschlagbar: der Rueckzug ist im Trichter erledigt,
		# der Gegner-Held bleibt stehen und behaelt seine Armee.
		return
	if outcome == "defeat":
		_apply_casualties(result)
		_update_labels()
		_on_battle_defeat()
		return
	var cas: int = _count_casualties(result)
	_apply_casualties(result)
	_purse.add("gold", ENEMY_DEFEAT_GOLD)
	_hero.xp += ENEMY_DEFEAT_XP
	var leveled: bool = _check_level_up()
	if ai_idx >= 0 and ai_idx < _enemies.size():
		_ai_hero_falls(ai_idx)
	_finish_move_to(target, cost)
	# Stadt auf dem Zielfeld direkt einnehmen (Gegner-Held war der Verteidiger).
	var claimed: bool = false
	if target_city_idx >= 0 and int(_cities[target_city_idx]["owner"]) != OWNER_HERO:
		_cities[target_city_idx]["owner"] = OWNER_HERO
		_cities[target_city_idx]["garrison_army"] = {}
		claimed = true
	var msg_h_win: String
	if leveled:
		msg_h_win = "Gegner-Held besiegt! %s, %s - Stufe %d erreicht!" % [
			_losses_text(cas), _gain_text(ENEMY_DEFEAT_GOLD, ENEMY_DEFEAT_XP), _hero.level]
	else:
		msg_h_win = "Gegner-Held besiegt! %s, %s" % [
			_losses_text(cas), _gain_text(ENEMY_DEFEAT_GOLD, ENEMY_DEFEAT_XP)]
	_set_status(msg_h_win)
	_set_combat(msg_h_win)
	if claimed:
		_check_victory()


func _on_object_result(result: Dictionary, obj_pos: Vector2i, target: Vector2i,
		cost: int, fh: Hero = null) -> void:
	if fh == null:
		fh = _hero
	var outcome: String = String(result.get("outcome", "flee"))
	if outcome == "flee" or outcome == "surrender":
		# Rueckzug im Trichter erledigt; die Wache bleibt stehen und das
		# Objekt bleibt unangetastet.
		return
	if outcome == "defeat":
		_apply_casualties(result)
		_update_labels()
		_on_battle_defeat()
		return
	var obj_idx: int = _object_at(obj_pos)
	if obj_idx < 0:
		return
	var obj: Dictionary = _objects[obj_idx]
	var okind: int = int(obj["kind"])
	var ogd: int = int(obj.get("guard", 0))
	var cas: int = _count_casualties(result)
	_apply_casualties(result)
	var xp_o: int = ogd * XP_PER_STRENGTH
	fh.xp += xp_o
	var lvl_o: bool = _check_level_up()
	obj["guard"] = 0
	var msg_og: String
	if lvl_o:
		msg_og = "Wache besiegt! %s, %s - Stufe %d erreicht!" % [
			_losses_text(cas), _gain_text(0, xp_o), _hero.level]
	else:
		msg_og = "Wache besiegt! %s, %s" % [_losses_text(cas), _gain_text(0, xp_o)]
	_set_combat(msg_og)
	if okind == OBJECT_MINE:
		obj["owner"] = OWNER_HERO
	elif okind == OBJECT_TREASURE:
		# Der Held, der GEKAEMPFT hat, bekommt die Truhe - nicht `_hero`
		# (M13a-Regel fuer Kampf-Callbacks).
		_set_combat("%s, %s" % [_open_chest(obj, obj_idx, fh), _losses_text(cas)])
	elif okind == OBJECT_PILE:
		var pres: String = String(obj.get("resource", "gold"))
		var pamt: int = int(obj["gold"])
		_purse.add(pres, pamt)
		_objects.remove_at(obj_idx)
		_set_combat("Gefunden: %d %s, %s"
			% [pamt, Wallet.display_name(pres), _losses_text(cas)])
	elif okind >= OBJECT_SHRINE_ATT:
		# Bewachte Abenteuer-Objekte (It. 78: Artefakt am Boden). Wieder
		# der Held, der gekaempft hat.
		var vmsg: String = _visit_bonus_object(obj, fh)
		if vmsg != "":
			_set_combat("%s, %s" % [vmsg, _losses_text(cas)])
	_finish_move_to(target, cost)


func _on_city_result(result: Dictionary, city_idx: int, target: Vector2i, cost: int) -> void:
	var outcome: String = String(result.get("outcome", "flee"))
	if outcome == "flee" or outcome == "surrender":
		# Abgebrochene Belagerung. Der Rueckzug ist im Trichter erledigt;
		# die Garnison bleibt ungeschwaecht stehen, denn ihre Verluste
		# gehoeren zum Kampf, den der Spieler nicht durchgezogen hat.
		return
	if outcome == "defeat":
		_apply_casualties(result)
		# Gescheiterte Belagerung: die Verteidiger haben Verluste und
		# bleiben in dieser Staerke stehen - der naechste Versuch ist
		# leichter. Vorher blieb die Garnison unversehrt.
		if city_idx >= 0 and city_idx < _cities.size():
			var lost_city: Dictionary = _cities[city_idx]
			lost_city["garrison_army"] = SaveCodec.int_dict(
				result.get("enemy_remaining", lost_city.get("garrison_army", {})))
		_update_labels()
		_on_battle_defeat()
		return
	if city_idx < 0 or city_idx >= _cities.size():
		return
	var tc: Dictionary = _cities[city_idx]
	var garrison: int = Garrison.total(tc.get("garrison_army", {}))
	var cas: int = _count_casualties(result)
	_apply_casualties(result)
	var xp_c: int = garrison * XP_PER_STRENGTH
	_hero.xp += xp_c
	var leveled_c: bool = _check_level_up()
	tc["garrison_army"] = {}
	tc["owner"] = OWNER_HERO
	_finish_move_to(target, cost)
	var fid: int = int(tc["faction"])
	var msg_c: String
	if leveled_c:
		msg_c = "Stadtwache besiegt (%s)! %s, %s - Stufe %d erreicht!" % [
			FACTION_NAMES[fid], _losses_text(cas), _gain_text(0, xp_c), _hero.level]
	else:
		msg_c = "Stadtwache besiegt (%s)! %s, %s" % [
			FACTION_NAMES[fid], _losses_text(cas), _gain_text(0, xp_c)]
	_set_status(msg_c)
	_set_combat(msg_c)
	_check_victory()


func _object_at(p: Vector2i) -> int:
	for i in range(_objects.size()):
		if (_objects[i]["pos"] as Vector2i) == p:
			return i
	return -1


func _check_victory() -> void:
	# Free-for-All-Sieg: alle anderen Fraktionen sind eliminiert - d.h.
	# keine KI besitzt mehr eine Stadt, und keine KI hat noch einen
	# lebenden Helden. Neutrale Staedte/Minen zaehlen nicht als Gegner;
	# der Spieler muss sie nicht einnehmen, um zu gewinnen.
	if _cities.size() == 0:
		return
	for c in _cities:
		var ow: int = int(c["owner"])
		if _is_ai_owner(ow):
			return
	for e in _enemies:
		var eh: Hero = e["hero"] as Hero
		if eh != null:
			return
	_game_won = true
	SaveLib.delete_autosave()
	_show_victory_panel()


func _show_victory_panel() -> void:
	GLog.line("#### SIEG an Tag %d" % _day_num())
	Sound.play("victory")
	if _victory_panel == null:
		return
	if _victory_title != null:
		_victory_title.text = "GEWONNEN!"
		_victory_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	var vb := _victory_panel.get_node_or_null("VB") as VBoxContainer
	if vb != null:
		(vb.get_node("Sub") as Label).text = "Alle Gegner besiegt - %s" % AiPlan.level(_difficulty)["name"]
		var stats := vb.get_node_or_null("Stats") as Label
		if stats != null:
			var best: int = _active_hero
			for hi in range(_heroes.size()):
				if best < 0 or (_heroes[hi] as Hero).level > (_heroes[best] as Hero).level:
					best = hi
			_active_hero = best
			stats.text = "%s\n%s" % [_calendar_long(), _hero_stats_text()]
	_victory_panel.visible = true


func _combat_bonus() -> int:
	return _combat_bonus_of(_hero, OWNER_HERO)


# Kampfkraft-Bonus: Level-Bonus plus Wachturm-Bonus pro eigener Stadt.
func _combat_bonus_of(h: Hero, owner_id: int) -> int:
	return LEVEL_COMBAT_BONUS * maxi(0, h.level - 1) \
		+ WACHTURM_COMBAT_BONUS * _buildings_of(owner_id, "wachturm")


# Wie viele eigene Staedte haben dieses Gebaeude? (Einkommen, Boni.)
func _count_own_buildings(bid: String) -> int:
	return _buildings_of(OWNER_HERO, bid)


func _buildings_of(owner_id: int, bid: String) -> int:
	var n: int = 0
	for c in _cities:
		if int(c["owner"]) == owner_id and (c["buildings"] as Array).has(bid):
			n += 1
	return n


# Glueck im Kampf (M6): +1 je Kapelle in eigenen Staedten, max +3.
# Damit hat die Kapelle neben den XP endlich eine Kampfwirkung.
func _player_luck() -> int:
	return min(LUCK_MAX, LUCK_PER_KAPELLE * _count_own_buildings("kapelle"))


func _check_level_up() -> bool:
	# Schleife, falls sehr viele XP auf einmal (z.B. spaeter aus Quests).
	# Jeder Aufstieg gibt Armee, hebt max_mp um LEVEL_BONUS_MP (wirksam beim
	# naechsten Ende-Zug) und - seit M7 - EINEN Primaerwert plus EINE
	# Skill-Wahl. Die Wahl kann nicht sofort erledigt werden (mehrere
	# Aufstiege auf einmal, und der Kampf-Overlay liegt evtl. noch oben),
	# deshalb landet sie in einer Warteschlange, die _drain_skill_queue
	# nacheinander abarbeitet.
	var leveled := false
	while _hero.level < LEVEL_THRESHOLDS.size() and _hero.xp >= int(LEVEL_THRESHOLDS[_hero.level]):
		_hero.level += 1
		_hero.add_units(UnitType.starter_id_for_faction(_player_faction), LEVEL_BONUS_ARMY)
		# Primaerwert fraktionsgewichtet. Eigener RNG aus Seed UND Stufe,
		# damit derselbe Spielstand denselben Aufstieg liefert und _rng
		# (Kartenlogik) unberuehrt bleibt.
		var lrng := RandomNumberGenerator.new()
		lrng.seed = _seed * 7919 + _hero.level * 104729
		var stat: String = Skills.roll_primary(lrng, _player_faction)
		_hero.add_primary(stat, 1)
		_last_level_stat = stat
		var offer: Array = Skills.offer(lrng, _hero.skills)
		if not offer.is_empty():
			_skill_queue.append(offer)
		leveled = true
	# Deferred: _check_level_up laeuft mitten in Kampf-Callbacks und im
	# Tageswechsel. Erst wenn der aktuelle Frame fertig ist (Kampf-Overlay
	# abgeraeumt, Statuszeilen gesetzt), darf die Wahl aufgehen.
	if leveled:
		Sound.play("level_up")
	if leveled and not _skill_queue.is_empty():
		call_deferred("_drain_skill_queue")
	return leveled


# Dasselbe fuer einen Gegner-Helden (It. 98): gleiche Schwellen, gleiche
# Zugaben, gleiche Auswahl aus zwei Fertigkeiten - nur waehlt er selbst.
func _ai_gain_xp(idx: int, amount: int) -> void:
	var e: Dictionary = _enemies[idx]
	var h: Hero = e["hero"] as Hero
	if h == null:
		return
	var fid: int = int(e["primary_faction"])
	h.xp += maxi(0, amount)
	while h.level < LEVEL_THRESHOLDS.size() and h.xp >= int(LEVEL_THRESHOLDS[h.level]):
		h.level += 1
		h.add_units(UnitType.starter_id_for_faction(fid), LEVEL_BONUS_ARMY)
		var lrng := RandomNumberGenerator.new()
		lrng.seed = _seed * 7919 + h.level * 104729 + int(e["owner_id"]) * 1299709
		h.add_primary(Skills.roll_primary(lrng, fid), 1)
		var pick: String = AiPlan.pick_skill(Skills.offer(lrng, h.skills))
		if pick != "":
			h.raise_skill(pick, Skills.MAX_TIER)


# Warteschlange der offenen Skill-Wahlen. Jeder Eintrag ist ein Array mit
# bis zu zwei Skill-IDs.
var _skill_queue: Array = []
var _last_level_stat: String = ""
var _skill_panel: Panel = null



# --- Heldenblatt (It. 29) -------------------------------------------------
# Die Kopfzeile hat in It. 19 die Armee-Liste abgegeben ("steht schon im
# Helden-Panel, wo Platz dafuer ist") - nur gab es dieses Panel nicht. Die
# eigene Armee war auf der Weltkarte damit NIRGENDS zu sehen, nur im
# Garnisons-Panel der Stadt und im Kampf. Das hier ist das fehlende Blatt:
# Werte, Skills und die Armee mit den Kreatur-Bildern.
const HERO_PANEL_ICON_PX := 112

var _hero_panel: Panel = null
var _hero_panel_stats: Label = null
var _hero_panel_switch: HBoxContainer = null
var _hero_panel_title: Label = null
var _hero_panel_army: VBoxContainer = null
var _hero_panel_spells: HBoxContainer = null
var _hero_panel_arts: VBoxContainer = null


func _open_hero_panel() -> void:
	if _hero_panel == null:
		_build_hero_panel()
	_fill_hero_panel()
	_hero_panel.visible = true
	Sound.play("ui_tap")


func _build_hero_panel() -> void:
	var made: Array = _make_centered_panel(Vector2(470, 620), 30, 16)
	var panel: Panel = made[0]
	var vb: VBoxContainer = made[1]
	_hero_panel = panel

	var title := Label.new()
	title.text = "Heldenblatt"
	title.theme_type_variation = "TitleLabel"
	_hero_panel_title = title
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.40))
	vb.add_child(title)

	# Wechsel-Zeile (M13b): ein Knopf je Held. Kein neuer Platz in der
	# Kopfzeile noetig - das Blatt gibt es schon, und wer den Helden
	# wechseln will, schaut ohnehin auf seine Werte.
	_hero_panel_switch = HBoxContainer.new()
	_hero_panel_switch.add_theme_constant_override("separation", 12)
	vb.add_child(_hero_panel_switch)

	# Abenteuer-Zauber (It. 43). Eigene Zeile unter den Werten, ein Knopf je
	# Zauber - dieselbe Bauart wie die Wechsel-Zeile. Kein neuer Platz in
	# der Kopfzeile: wer zaubern will, schaut auf sein Mana, und das steht
	# hier.
	_hero_panel_spells = HBoxContainer.new()
	_hero_panel_spells.add_theme_constant_override("separation", 12)
	vb.add_child(_hero_panel_spells)

	# Ausruestung (It. 51): ein Knopf je getragenes Artefakt, Antippen legt
	# es ab. Dieselbe Bauart wie die Wechsel- und die Zauber-Zeile.
	_hero_panel_arts = VBoxContainer.new()
	_hero_panel_arts.add_theme_constant_override("separation", 8)
	vb.add_child(_hero_panel_arts)

	_hero_panel_stats = Label.new()
	_hero_panel_stats.add_theme_font_size_override("font_size", 26)
	_hero_panel_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_hero_panel_stats)

	var army_title := Label.new()
	army_title.text = "Armee"
	army_title.add_theme_font_size_override("font_size", 32)
	vb.add_child(army_title)

	# Scrollbar, weil sechs Stacks mit 96-px-Bildern das Panel auf einem
	# schmalen Geraet sonst sprengen.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_hero_panel_army = VBoxContainer.new()
	_hero_panel_army.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hero_panel_army.add_theme_constant_override("separation", 10)
	scroll.add_child(_hero_panel_army)

	var close_btn := Button.new()
	close_btn.text = "Schließen"
	close_btn.custom_minimum_size = Vector2(0, 96)
	close_btn.add_theme_font_size_override("font_size", 30)
	close_btn.pressed.connect(func() -> void:
		_hero_panel.visible = false
		Sound.play("ui_back"))
	vb.add_child(close_btn)


func _fill_hero_panel() -> void:
	if _hero_panel_stats == null or _hero_panel_army == null:
		return
	# Wechsel-Knoepfe neu aufbauen: die Zahl der Helden aendert sich
	# (anwerben, fallen).
	if _hero_panel_switch != null:
		for c in _hero_panel_switch.get_children():
			c.queue_free()
		if _heroes.size() > 1:
			for i in range(_heroes.size()):
				var b := Button.new()
				var hh: Hero = _heroes[i] as Hero
				b.text = "Held %d (%d)" % [i + 1, hh.total_count() if hh != null else 0]
				b.add_theme_font_size_override("font_size", 26)
				b.custom_minimum_size = Vector2(0, 78)
				b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b.disabled = (i == _active_hero)
				var idx: int = i
				b.pressed.connect(func() -> void:
					_switch_hero(idx)
					_fill_hero_panel())
				_hero_panel_switch.add_child(b)
	_fill_adventure_spells()
	_fill_artifacts()
	if _hero_panel_title != null:
		_hero_panel_title.text = "Heldenblatt" if _heroes.size() <= 1 \
			else "Heldenblatt - Held %d von %d" % [_active_hero + 1, _heroes.size()]
	_hero_panel_stats.text = _hero_stats_text()
	for c in _hero_panel_army.get_children():
		c.queue_free()
	if _hero == null or _hero.army.is_empty():
		var empty := Label.new()
		empty.text = "Keine Einheiten - in der Stadt rekrutieren."
		empty.add_theme_font_size_override("font_size", 26)
		_hero_panel_army.add_child(empty)
		return
	# Reihenfolge stabil nach Tier, damit die Liste nicht bei jedem Oeffnen
	# springt (Dictionary-Reihenfolge folgt der Einfuegereihenfolge).
	var ids: Array = []
	for k in _hero.army.keys():
		ids.append(String(k))
	ids.sort_custom(func(a, b): return UnitType.tier_of(a) < UnitType.tier_of(b))
	for uid in ids:
		var u: String = String(uid)
		var cnt: int = int(_hero.army[u])
		if cnt <= 0:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		_hero_panel_army.add_child(row)
		var icon: TextureRect = UnitArt.icon(u, HERO_PANEL_ICON_PX)
		if icon != null:
			row.add_child(icon)
		var lbl := Label.new()
		lbl.text = "%d x %s (T%d)\n%s" % [cnt, UnitType.name_of(u),
			UnitType.tier_of(u), UnitArt.stat_line(u)]
		lbl.add_theme_font_size_override("font_size", 24)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)


# Abenteuer-Zauber des aktiven Helden (It. 43). HoMM3 hat diese Kategorie
# von Anfang an; bei uns war sie leer - der Spieler konnte Weisheit III
# lernen, und Stadttor stand trotzdem nirgends.
func _fill_adventure_spells() -> void:
	if _hero_panel_spells == null:
		return
	for c in _hero_panel_spells.get_children():
		c.queue_free()
	if _hero == null:
		return
	for sid in _adventure_spells_of(_hero):
		var spell: String = String(sid)
		var cost: int = Spells.cost_of(spell)
		var b := Button.new()
		b.text = "%s (%d Mana)" % [Spells.display_name(spell), cost]
		b.add_theme_font_size_override("font_size", 26)
		b.custom_minimum_size = Vector2(0, 78)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.disabled = not _can_cast_adventure(spell)
		b.pressed.connect(func() -> void: _cast_adventure(spell))
		_hero_panel_spells.add_child(b)


# Darf der aktive Held diesen Abenteuer-Zauber JETZT wirken? Mana, und was
# der Zauber selbst braucht.
func _can_cast_adventure(spell: String) -> bool:
	if _hero == null or _game_lost or _game_won:
		return false
	if int(_hero.mana) < Spells.cost_of(spell):
		return false
	if spell == "town_gate":
		# Ziel muss es geben, und auf der eigenen Stadt zu stehen waere
		# sinnlos. Beides hier pruefen, damit der Knopf die Wahrheit sagt
		# statt erst beim Druecken zu meckern.
		var ci: int = _nearest_own_city(_hero.position)
		return ci >= 0 and Vector2i(_cities[ci]["pos"]) != _hero.position
	return true


func _cast_adventure(spell: String) -> void:
	if not _can_cast_adventure(spell):
		return
	var cost: int = Spells.cost_of(spell)
	if spell == "town_gate":
		# Stadttor: der Held UND seine Armee gehen zur naechsten eigenen
		# Stadt. Genau der Weg, den _retreat_hero schon geht (It. 42) -
		# mit keep_army und seiner eigenen Armee als "Ueberlebende".
		#
		# Der Tag ist danach zu Ende (mp = 0, setzt _retreat_hero). HoMM3
		# macht es genauso: das Tor kostet die Restbewegung, sonst waere
		# jeder Zug ein Sprung hin und zurueck.
		if not _retreat_hero(_hero, true, _hero.army.duplicate()):
			return
		_hero.mana = maxi(0, int(_hero.mana) - cost)
		_set_combat("STADTTOR: Rückkehr in die Stadt (-%d Mana)" % cost)
		_set_status("Stadttor - der Tag ist zu Ende")
		Sound.play("spell_hit")
		_fill_hero_panel()
		return


# --- Armee-Austausch zwischen zwei eigenen Helden (It. 44) ---------------
#
# Die Luecke, die M13b hinterlassen hat: ein angeworbener Held startet mit
# zwei Einheiten, und die einzige Umschlagstelle war die Stadt-Garnison -
# man musste also beide Helden in dieselbe Stadt laufen lassen, um dem
# Neuen etwas mitzugeben. HoMM3 tauscht im Feld, sobald zwei eigene Helden
# sich beruehren.
#
# Bedienung fuer den Daumen: je Stack zwei Knoepfe, ">" schiebt EINE
# Einheit, ">>" den ganzen Stack. Kein Schieberegler - der braucht auf
# einem Handy zu viel Feinmotorik.
const EXCHANGE_ICON_PX := 96

var _xchg_panel: Panel = null
var _xchg_rows: VBoxContainer = null
var _xchg_title: Label = null
var _xchg_other: int = -1
var _help_panel: Panel = null


func _open_army_exchange(other_idx: int) -> void:
	if _hero == null or other_idx < 0 or other_idx >= _heroes.size():
		return
	if other_idx == _active_hero:
		return
	_xchg_other = other_idx
	if _xchg_panel == null:
		_build_exchange_panel()
	_fill_exchange_panel()
	_xchg_panel.visible = true
	Sound.play("ui_tap")


func _build_exchange_panel() -> void:
	var made: Array = _make_centered_panel(Vector2(500, 600), 26, 14)
	var panel: Panel = made[0]
	var vb: VBoxContainer = made[1]
	_xchg_panel = panel

	_xchg_title = Label.new()
	_xchg_title.add_theme_font_size_override("font_size", 36)
	_xchg_title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.40))
	_xchg_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(_xchg_title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	_xchg_rows = VBoxContainer.new()
	_xchg_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_xchg_rows.add_theme_constant_override("separation", 8)
	scroll.add_child(_xchg_rows)

	var close_btn := Button.new()
	close_btn.text = "Fertig"
	close_btn.custom_minimum_size = Vector2(0, 96)
	close_btn.add_theme_font_size_override("font_size", 30)
	close_btn.pressed.connect(func() -> void:
		_xchg_panel.visible = false
		_xchg_other = -1
		_update_labels()
		_request_redraw()
		Sound.play("ui_back"))
	vb.add_child(close_btn)


func _fill_exchange_panel() -> void:
	if _xchg_rows == null or _hero == null:
		return
	if _xchg_other < 0 or _xchg_other >= _heroes.size():
		return
	var other: Hero = _heroes[_xchg_other] as Hero
	if other == null:
		return
	for c in _xchg_rows.get_children():
		c.queue_free()
	if _xchg_title != null:
		_xchg_title.text = "Truppen tauschen"
	_exchange_side(_hero, other, _active_hero, _xchg_other)
	var sep := Panel.new()
	sep.custom_minimum_size = Vector2(0, 3)
	_xchg_rows.add_child(sep)
	_exchange_side(other, _hero, _xchg_other, _active_hero)


# Eine Seite des Austauschs. Der Knopf im Kopf gibt alles auf einmal ab; bis
# It. 95 standen hier Kuerzel ("56 Go / 23 Wr") und Pfeile ohne Erklaerung.
func _exchange_side(from: Hero, to: Hero, from_i: int, to_i: int) -> void:
	var top := HBoxContainer.new()
	_xchg_rows.add_child(top)
	var head := Label.new()
	head.text = "Held %d: %s" % [from_i + 1, "keine Truppen" if from.army.is_empty()
		else "%d Einheiten" % from.total_count()]
	head.add_theme_font_size_override("font_size", 30)
	head.add_theme_color_override("font_color", Color(1.0, 0.86, 0.30))
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head)
	if from.army.is_empty():
		return
	var give := Button.new()
	give.text = "Alle zu Held %d" % (to_i + 1)
	give.custom_minimum_size = Vector2(300, 78)
	give.add_theme_font_size_override("font_size", 28)
	give.pressed.connect(func() -> void:
		for k in from.army.keys():
			_do_exchange(from, to, String(k), int(from.army[k])))
	top.add_child(give)
	var ids: Array = []
	for k in from.army.keys():
		ids.append(String(k))
	ids.sort_custom(func(a, b): return UnitType.tier_of(a) < UnitType.tier_of(b))
	for uid in ids:
		var u: String = String(uid)
		var cnt: int = int(from.army[u])
		if cnt <= 0:
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		_xchg_rows.add_child(row)
		var icon: TextureRect = UnitArt.icon(u, EXCHANGE_ICON_PX)
		if icon != null:
			row.add_child(icon)
		var lbl := Label.new()
		lbl.text = "%d x %s" % [cnt, UnitType.name_of(u)]
		lbl.add_theme_font_size_override("font_size", 26)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		# Blockiert das Slot-Limit der Gegenseite? Dann sagen die Knoepfe
		# das, statt beim Druecken nichts zu tun.
		var blocked: bool = not to.army.has(u) \
			and to.army.size() >= Hero.MAX_ARMY_SLOTS
		for pair in [[1, "1"], [cnt, "alle"]]:
			var n: int = int(pair[0])
			var b := Button.new()
			b.text = String(pair[1])
			b.add_theme_font_size_override("font_size", 30)
			b.custom_minimum_size = Vector2(110, 78)
			b.disabled = blocked
			b.tooltip_text = "%d Einheit(en)" % n
			b.pressed.connect(func() -> void: _do_exchange(from, to, u, n))
			row.add_child(b)
		if blocked:
			var full := Label.new()
			full.text = "voll"
			full.add_theme_font_size_override("font_size", 22)
			row.add_child(full)


func _do_exchange(from: Hero, to: Hero, uid: String, n: int) -> void:
	var moved: int = Garrison.transfer(from.army, to.army, uid, n,
		Hero.MAX_ARMY_SLOTS)
	if moved <= 0:
		return
	# Kein Held darf durch den Tausch LEER dastehen und dabei die
	# Kampfkraft-Anzeige verfaelschen - die Reichweite haengt an der Armee
	# nicht, aber die Bedrohungsfarben tun es.
	_recompute_costs()
	_fill_exchange_panel()
	_update_labels()
	_request_redraw()
	Sound.play("ui_tap")


# Getragene Artefakte im Heldenblatt (It. 51).
func _fill_artifacts() -> void:
	if _hero_panel_arts == null:
		return
	for c in _hero_panel_arts.get_children():
		c.queue_free()
	if _hero == null:
		return
	var head := Label.new()
	head.text = "Ausrüstung (%d von %d)" % [
		_hero.artifacts.size(), Artifacts.MAX_SLOTS]
	head.add_theme_font_size_override("font_size", 26)
	head.add_theme_color_override("font_color", Color(0.70, 0.85, 1.0))
	_hero_panel_arts.add_child(head)
	if _hero.artifacts.is_empty():
		var empty := Label.new()
		empty.text = "Nichts getragen - Artefakte liegen in Schatztruhen."
		empty.add_theme_font_size_override("font_size", 22)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_hero_panel_arts.add_child(empty)
		return
	for aid in _hero.artifacts:
		var id: String = String(aid)
		var b := Button.new()
		b.text = "%s  (%s)  -  ablegen" % [
			Artifacts.name_of(id), Artifacts.summary(id)]
		b.add_theme_font_size_override("font_size", 22)
		b.custom_minimum_size = Vector2(0, 62)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _drop_artifact(id))
		_hero_panel_arts.add_child(b)


func _drop_artifact(aid: String) -> void:
	if _hero == null or not _hero.unequip(aid):
		return
	_set_combat("%s abgelegt" % Artifacts.name_of(aid))
	_after_artifact_change(_hero)
	_fill_hero_panel()
	Sound.play("ui_back")


# --- Tausch bei voller Ausruestung (It. 51) -------------------------------
#
# Ein Fund, der wortlos verfaellt, waere das Aergerlichste an der ganzen
# Mechanik. Also die Wahl: welches Stueck lege ich ab - oder lasse ich den
# Fund liegen? Genau das macht drei Plaetze zu einer Entscheidung.
var _art_panel: Panel = null
var _art_rows: VBoxContainer = null
var _art_found: String = ""
# An WEN und an WELCHE Truhe der Fund gebunden ist (It. 52). Vorher las der
# Tausch `_hero` zur Klick-Zeit - wechselte der Spieler zwischendurch den
# Helden, landete der Tausch beim falschen (Review, per Probe bestaetigt:
# vier Artefakte an einem Helden, Wissen doppelt gezaehlt).
var _art_hero: Hero = null
var _art_chest_pos: Vector2i = Vector2i(-1, -1)


func _show_artifact_swap(found: String, h: Hero, chest_pos: Vector2i) -> void:
	if h == null or found == "":
		return
	# Es kann nur EINE Entscheidung offen sein. Vorher ueberschrieb eine
	# zweite Truhe den ersten Fund wortlos.
	if _art_found != "" and _art_found != found:
		_set_status("Erst den offenen Fund entscheiden")
		return
	_art_found = found
	_art_hero = h
	_art_chest_pos = chest_pos
	if _art_panel == null:
		_build_artifact_panel()
	# Das Heldenblatt zu: dort liesse sich waehrend der Entscheidung ablegen
	# oder der Held wechseln.
	if _hero_panel != null:
		_hero_panel.visible = false
	_fill_artifact_panel()
	_art_panel.visible = true
	Sound.play("ui_tap")


func _build_artifact_panel() -> void:
	var made: Array = _make_centered_panel(Vector2(480, 380), 26, 12)
	var panel: Panel = made[0]
	var vb: VBoxContainer = made[1]
	_art_panel = panel

	_art_rows = VBoxContainer.new()
	_art_rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_rows.add_theme_constant_override("separation", 10)
	vb.add_child(_art_rows)

	var keep := Button.new()
	keep.text = "Nichts tauschen"
	keep.custom_minimum_size = Vector2(0, 88)
	keep.add_theme_font_size_override("font_size", 28)
	keep.pressed.connect(_decline_artifact)
	vb.add_child(keep)


# Ablehnen. Steht eine Truhe dahinter, bleibt sie liegen - der Spieler kann
# mit einem freien Platz zurueckkommen. Ohne Truhe (direktes Anlegen) ist
# der Fund weg, und die Meldung sagt das ehrlich.
func _decline_artifact() -> void:
	var had_chest: bool = _art_chest_pos.x >= 0
	_art_found = ""
	_art_hero = null
	_art_chest_pos = Vector2i(-1, -1)
	if _art_panel != null:
		_art_panel.visible = false
	_set_combat("Fund bleibt in der Truhe" if had_chest else "Fund verfallen")
	Sound.play("ui_back")


func _fill_artifact_panel() -> void:
	if _art_rows == null or _art_hero == null:
		return
	for c in _art_rows.get_children():
		c.queue_free()
	var title := Label.new()
	title.text = "Gefunden: %s (%s)" % [
		Artifacts.name_of(_art_found), Artifacts.summary(_art_found)]
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.95, 0.85, 0.40))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_art_rows.add_child(title)

	var hint := Label.new()
	hint.text = "Alle %d Plätze sind belegt. Was soll dafür weg?" % Artifacts.MAX_SLOTS
	hint.add_theme_font_size_override("font_size", 24)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_art_rows.add_child(hint)

	for aid in _art_hero.artifacts:
		var id: String = String(aid)
		var b := Button.new()
		b.text = "%s (%s) ablegen" % [Artifacts.name_of(id), Artifacts.summary(id)]
		b.add_theme_font_size_override("font_size", 24)
		b.custom_minimum_size = Vector2(0, 76)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: _swap_artifact(id))
		_art_rows.add_child(b)


func _swap_artifact(drop_id: String) -> void:
	var h: Hero = _art_hero
	var gained: String = _art_found
	if h == null or gained == "":
		return
	# NEU PRUEFEN, nicht glauben: zwischen Oeffnen und Klick kann sich die
	# Liste geaendert haben. Ohne diese Zeilen konnte der Held ein viertes
	# Artefakt oder eine zweite Kopie bekommen (Review, per Probe).
	if not h.unequip(drop_id):
		_set_status("%s trägt er nicht mehr" % Artifacts.name_of(drop_id))
		_decline_artifact()
		return
	if not h.equip(gained):
		# Zurueck auf Anfang - der Zustand bleibt, wie er war.
		h.equip(drop_id)
		_set_status("Tausch nicht möglich")
		_decline_artifact()
		return
	# Jetzt erst die Truhe von der Karte nehmen.
	if _art_chest_pos.x >= 0:
		var ci: int = _object_at(_art_chest_pos)
		if ci >= 0 and (int(_objects[ci]["kind"]) == OBJECT_TREASURE
				or int(_objects[ci]["kind"]) == OBJECT_ARTIFACT):
			_objects.remove_at(ci)
	_art_found = ""
	_art_hero = null
	_art_chest_pos = Vector2i(-1, -1)
	if _art_panel != null:
		_art_panel.visible = false
	_set_combat("%s gegen %s getauscht" % [
		Artifacts.name_of(drop_id), Artifacts.name_of(gained)])
	_after_artifact_change(h)
	Sound.play("recruit")


# Was nach JEDER Aenderung der Ausruestung zu tun ist - ein Ort statt zwei
# (Ablegen und Tauschen hatten je ihre eigene Kopie).
func _after_artifact_change(h: Hero) -> void:
	if h != null:
		# Weniger Wissen kann Mana ueber den neuen Deckel setzen.
		var cap: int = Spells.max_mana(int(h.knowledge))
		h.mana = mini(int(h.mana), cap)
	_update_labels()
	_request_redraw()


# Das zentrierte Panel-Geruest fuer Heldenblatt, Armee-Tausch und
# Artefakt-Tausch - EINMAL (It. 52). Vorher standen dieselben dreissig
# Zeilen dreimal, nur mit anderen Halbgroessen. Rueckgabe: [Panel, VBox].
func _make_centered_panel(half: Vector2, inset: float, separation: int) -> Array:
	var panel := Panel.new()
	panel.visible = false
	panel.anchor_left = 0.5
	panel.anchor_top = 0.5
	panel.anchor_right = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -half.x
	panel.offset_top = -half.y
	panel.offset_right = half.x
	panel.offset_bottom = half.y
	add_child(panel)


	var vb := VBoxContainer.new()
	vb.anchor_right = 1.0
	vb.anchor_bottom = 1.0
	vb.offset_left = inset
	vb.offset_top = inset
	vb.offset_right = -inset
	vb.offset_bottom = -inset
	vb.add_theme_constant_override("separation", separation)
	panel.add_child(vb)
	return [panel, vb]


# --- Kontext fuer die raeumliche Ansicht (It. 53) -------------------------
#
# Die 3D-Ansicht enthaelt KEINE Logik (gleiches Muster wie CityScreen): sie
# bekommt hier alles fertig gereicht - Gelaende, Nebel, was wo steht und in
# welcher Farbe. Damit bleibt sie eine zweite ANSICHT auf dasselbe Modell
# und keine zweite Wahrheit darueber.
const MAP3D_OBJECT_MODEL := {
	OBJECT_MINE: "obj_mine",
	OBJECT_TREASURE: "obj_treasure",
	OBJECT_PILE: "obj_pile",
	OBJECT_SHRINE_ATT: "obj_shrine_att",
	OBJECT_SHRINE_DEF: "obj_shrine_def",
	OBJECT_SHRINE_POWER: "obj_shrine_power",
	OBJECT_SHRINE_KNOW: "obj_shrine_know",
	OBJECT_WELL: "obj_well",
	OBJECT_LEARNING: "obj_learning",
	OBJECT_WINDMILL: "obj_windmill",
	OBJECT_CAMPFIRE: "obj_campfire",
	OBJECT_ARTIFACT: "obj_artifact",
	OBJECT_WATERMILL: "obj_watermill",
	OBJECT_STABLES: "obj_stables",
	OBJECT_OASIS: "obj_oasis",
	OBJECT_LOOKOUT: "obj_lookout",
	OBJECT_ARENA: "obj_arena",
	OBJECT_FOUNTAIN: "obj_fountain",
	OBJECT_TEMPLE: "obj_temple",
	OBJECT_TREE: "obj_tree",
	OBJECT_WITCH_HUT: "obj_witch_hut",
	OBJECT_MAGIC_SHRINE: "obj_magic_shrine",
	OBJECT_PRISON: "obj_prison",
	OBJECT_TRADING_POST: "obj_trading_post",
	OBJECT_DWELLING: "obj_dwelling",
	OBJECT_CRYPT: "obj_crypt",
	OBJECT_DWARF_TREASURY: "obj_dwarf_treasury",
	OBJECT_DRAGON_HOARD: "obj_dragon_hoard",
	OBJECT_PORTAL: "obj_portal",
	OBJECT_SEER_HUT: "obj_seer_hut",
	OBJECT_BORDER_GATE: "obj_gate_rot",
	OBJECT_KEYMASTER: "obj_keymaster_rot",
}

# DIE WACHZAHLEN AN EINER STELLE.
#
# Sie standen dreimal fast gleich im Zeichencode - einmal fuer Staedte,
# einmal fuer Monster, einmal fuer Objekte -, und die raeumliche Ansicht
# haette eine vierte Kopie gebraucht. Drei Kopien laufen auseinander; vier
# ganz sicher. Jetzt entsteht die Liste einmal, die 2D-Karte liest sie beim
# Zeichnen und die 3D-Ansicht legt sie als flache Schrift ueber das Bild.
#
# Die REGELN bleiben, wie sie waren: eine Stadt zeigt ihre Garnison nur,
# wenn sie fremd und sichtbar ist; ein Monster bleibt im erkundeten Nebel
# sichtbar, seine Staerke aber erst unter halber Sichtweite; alles
# Weiterentfernte steht als "?" da. Die Zahl ist die Stueckzahl, die Farbe
# kommt aus dem Gold-Vergleich (It. 38).
func _guard_labels() -> Dictionary:
	var out: Dictionary = {}
	if _hero == null:
		return out
	var eff_gold: int = _player_gold_power()
	var hp: Vector2i = _hero.position
	for city in _cities:
		var cd: Dictionary = city as Dictionary
		var cp: Vector2i = cd["pos"]
		var garrison: int = Garrison.total(cd.get("garrison_army", {}))
		if int(cd.get("owner", OWNER_NEUTRAL)) == OWNER_HERO or garrison <= 0:
			continue
		if _fog_get(_fog_player, cp) != FOG_VISIBLE:
			continue
		var near: bool = absi(cp.x - hp.x) + absi(cp.y - hp.y) <= MONSTER_VIEW_RANGE
		out[cp] = {
			"text": str(garrison) if near else "?",
			"color": _threat_color(eff_gold,
				_threat_gold(cd.get("garrison_army", {}) as Dictionary))
				if near else Color(0.75, 0.75, 0.75),
			"frac": 0.45,
		}
	for m in _monsters:
		var md: Dictionary = m as Dictionary
		var mp: Vector2i = md["pos"]
		var mfog: int = _fog_get(_fog_player, mp)
		if mfog == FOG_HIDDEN:
			continue
		var mnear: bool = mfog == FOG_VISIBLE \
			and absi(mp.x - hp.x) + absi(mp.y - hp.y) <= (HERO_SIGHT / 2)
		out[mp] = {
			"text": str(_monster_count(md)) if mnear else "?",
			"color": _threat_color(eff_gold, _threat_gold_of_monster(md))
				if mnear else Color(0.75, 0.75, 0.75),
			"frac": 0.55,
		}
	for obj in _objects:
		var od: Dictionary = obj as Dictionary
		var op: Vector2i = od["pos"]
		if int(od.get("guard", 0)) <= 0:
			continue
		if _fog_get(_fog_player, op) != FOG_VISIBLE:
			continue
		var onear: bool = absi(op.x - hp.x) + absi(op.y - hp.y) <= MONSTER_VIEW_RANGE
		var g_army: Dictionary = _object_guard_army(od)
		var g_cnt: int = 0
		for gk in g_army.keys():
			g_cnt += int(g_army[gk])
		out[op] = {
			"text": str(maxi(1, g_cnt)) if onear else "?",
			"color": _threat_color(eff_gold, _threat_gold(g_army))
				if onear else Color(0.75, 0.75, 0.75),
			"frac": 0.40,
		}
	return out


# Die Wachzahlen ueber der raeumlichen Karte. Sie bleiben FLACH: Schrift im
# Raum waere entweder schraeg gestellt oder ein Schild, das seine Kachel
# verlaesst - dieselbe Entscheidung wie beim Kampfbrett (It. 55).
static var _badge: StyleBoxFlat = _make_badge()


static func _make_badge() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.06, 0.04, 0.92)
	sb.set_border_width_all(3)
	sb.shadow_color = Color(0, 0, 0, 0.45)
	sb.shadow_size = 3
	return sb


func _draw_map3d_labels() -> void:
	if _map3d == null:
		return
	var font: Font = ThemeDB.fallback_font
	if font == null:
		return
	var px: float = _map3d.cell_pixels()
	if px <= 1.0:
		return
	var labels: Dictionary = _guard_labels()
	var tags: Dictionary = _mine_tags()
	for cell in tags.keys():
		var foot: Vector2 = _map3d.project_cell(cell as Vector2i, 0.0) \
			+ Vector2(0.0, px * 0.40)
		_draw_mine_tag(font, foot, tags[cell], px)
	for cell in labels.keys():
		var e: Dictionary = labels[cell]
		var size: int = int(clampf(px * 0.30, 18.0, 44.0))
		var txt: String = String(e["text"])
		var sz: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER,
			-1, size)
		# Zu Fuessen der Figur statt mitten darauf (It. 104): die Kaesten
		# verdeckten genau das, was man erkennen wollte.
		var ctr: Vector2 = _map3d.project_cell(cell as Vector2i, 0.0) \
			+ Vector2(0.0, px * 0.36)
		# Bei Minen an die Ecke: mitten darauf verdeckte die Zahl genau das,
		# woran man die Mine erkennt (It. 99).
		if tags.has(cell):
			ctr += Vector2(px * 0.38, -px * 0.78)
		# DUNKLER TRAEGER HINTER DER ZAHL. In 2D sitzt sie auf einer grauen
		# Scheibe mit farbigem Ring aussenherum; in 3D IST die Scheibe die
		# Bedrohungsfarbe, und eine gelbe Zahl auf gelber Scheibe war
		# schlicht nicht da. Der Traeger loest das unabhaengig davon, was
		# unter der Zahl steht - Gelaende, Figur oder Markierung.
		var h: float = size * 1.18
		var w: float = maxf(h, sz.x + size * 0.6)
		_badge.border_color = (e["color"] as Color).darkened(0.12)
		_badge.set_corner_radius_all(int(h * 0.5))
		_map_area.draw_style_box(_badge, Rect2(ctr - Vector2(w, h) * 0.5, Vector2(w, h)))
		var at: Vector2 = ctr + Vector2(-sz.x * 0.5, size * 0.37)
		_map_area.draw_string(font, at, txt, HORIZONTAL_ALIGNMENT_CENTER, -1,
			size, e["color"] as Color)


# Namensschilder der Minen (It. 99): was es ist und wem es gehoert. Die
# Fahne fehlte in der raeumlichen Ansicht ganz.
func _mine_tags() -> Dictionary:
	var out: Dictionary = {}
	for o in _objects:
		var od: Dictionary = o as Dictionary
		if int(od["kind"]) != OBJECT_MINE \
				or _fog_get(_fog_player, Vector2i(od["pos"])) == FOG_HIDDEN:
			continue
		var owner: int = int(od.get("owner", OWNER_NEUTRAL))
		out[Vector2i(od["pos"])] = {
			"text": MapObj.mine_name(String(od.get("resource", "gold"))),
			"res": String(od.get("resource", "gold")),
			"color": Color(0.45, 1.0, 0.45) if owner == OWNER_HERO
				else (_ai_ring_color(owner).lightened(0.25) if _is_ai_owner(owner)
					else Color(0.95, 0.95, 0.95)),
		}
	return out


func _draw_mine_tag(font: Font, at: Vector2, tag: Dictionary, px: float) -> void:
	var size: int = int(clampf(px * 0.21, 15.0, 34.0))
	var txt: String = String(tag["text"])
	var sz: Vector2 = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_CENTER, -1, size)
	# Mit dem Symbol aus der Rohstoffleiste (It. 104).
	var ic: float = size * 1.15
	var r := Rect2(at - Vector2((sz.x + ic) * 0.5 + 9.0, 0.0),
		Vector2(sz.x + ic + 20.0, sz.y + 2.0))
	_badge.border_color = (tag["color"] as Color).darkened(0.12)
	_badge.set_corner_radius_all(8)
	_map_area.draw_style_box(_badge, r)
	_map_area.draw_texture_rect(ResStrip.icon(String(tag["res"])),
		Rect2(r.position + Vector2(5.0, (r.size.y - ic) * 0.5), Vector2(ic, ic)), false)
	_map_area.draw_string(font, r.position + Vector2(ic + 11.0, font.get_ascent(size) + 1.0),
		txt, HORIZONTAL_ALIGNMENT_CENTER, -1, size, tag["color"] as Color)


# Pfeil ueber dem aktiven Helden. Flach gezeichnet, also nie von Berg oder
# Baum verdeckt: wo man steht, darf man nicht suchen muessen.
func _draw_hero_pointer() -> void:
	if _hero == null:
		return
	var at: Vector2 = _shown_pos(_hero)
	var s: float = clampf(_tile_size * 0.17, 12.0, 30.0)
	var tip: Vector2 = _pixel_of_point(at + Vector2(0.5, 0.5)) \
		- Vector2(0.0, _tile_size * 0.80)
	var o: float = s * 0.28
	_map_area.draw_colored_polygon(PackedVector2Array([
		tip + Vector2(0, o * 1.6), tip + Vector2(-s - o * 1.3, -s * 1.2 - o),
		tip + Vector2(s + o * 1.3, -s * 1.2 - o)]), Color(0.06, 0.05, 0.02, 0.85))
	_map_area.draw_colored_polygon(PackedVector2Array([
		tip, tip + Vector2(-s, -s * 1.2), tip + Vector2(s, -s * 1.2)]),
		Color(1.0, 0.86, 0.30))


func _map3d_ctx() -> Dictionary:
	var cities_out: Array = []
	for c in _cities:
		var cd: Dictionary = c as Dictionary
		cities_out.append({
			"pos": Vector2i(cd["pos"]),
			"faction": int(cd.get("faction", 1)),
			# Besitzerfarbe wie auf der 2D-Karte: eigene Stadt hell,
			# fremde in der Farbe ihrer KI, neutrale grau.
			"color": Color.WHITE if int(cd.get("owner", OWNER_NEUTRAL)) == OWNER_HERO
				else (_ai_ring_color(int(cd["owner"])) if _is_ai_owner(int(cd["owner"]))
					else Color(0.72, 0.72, 0.72)),
		})
	var objects_out: Array = []
	for o in _objects:
		var od: Dictionary = o as Dictionary
		var oentry: Dictionary = {"pos": Vector2i(od["pos"]), "kind": int(od["kind"])}
		# Eigenes Modell je Minenart (It. 80).
		if int(od["kind"]) == OBJECT_MINE:
			oentry["model"] = MapObj.mine_model(String(od.get("resource", "gold")))
		elif int(od["kind"]) == OBJECT_BORDER_GATE:
			oentry["model"] = MapObj.gate_model(String(od.get("resource", "rot")))
		elif int(od["kind"]) == OBJECT_KEYMASTER:
			oentry["model"] = MapObj.keymaster_model(String(od.get("resource", "rot")))
		objects_out.append(oentry)
	var monsters_out: Array = []
	var eff_gold: int = _player_gold_power()
	for m in _monsters:
		var md: Dictionary = m as Dictionary
		monsters_out.append({
			"pos": Vector2i(md["pos"]),
			# Die Kreatur, die im Kampf antritt, steht auch auf der Karte.
			"unit": _monster_unit(md),
			# Dieselbe Prognosefarbe wie auf der 2D-Karte - ein Spieler
			# soll nicht zwei Systeme lernen muessen.
			"color": _threat_color(eff_gold, _threat_gold_of_monster(md)),
		})
	var heroes_out: Array = []
	for i in range(_heroes.size()):
		var hh: Hero = _heroes[i] as Hero
		# Der Laeufer steht in eigenen Knoten (`set_walker`).
		if hh == null or hh == _walk_hero:
			continue
		heroes_out.append({
			"pos": hh.position,
			"rot": _facing_of(hh),
			"front": _city_at(hh.position) >= 0,
			"color": _hero_ring_color(hh),
			"id": hh.get_instance_id(), "cloth": _hero_cloth(hh),
		})
	var enemies_out: Array = []
	for e in _enemies:
		var eh: Hero = (e as Dictionary)["hero"] as Hero
		if eh == null or eh == _walk_hero:
			continue
		var ep: Vector2i = eh.position
		# Nur zeigen, was der Spieler auch sieht.
		var fi: int = ep.y * MAP_WIDTH + ep.x
		if fi >= 0 and fi < _fog_player.size() and int(_fog_player[fi]) == FOG_VISIBLE:
			enemies_out.append({"pos": ep, "rot": _facing_of(eh),
				"front": _city_at(ep) >= 0,
				"id": eh.get_instance_id(), "cloth": _hero_cloth(eh),
				"color": _ai_ring_color(int((e as Dictionary)["owner_id"]))})
	# Reichweite: dieselbe Bedingung, nach der die 2D-Karte eine Kachel
	# hell laesst (_costs <= mp und sichtbar).
	var reach_out: Array = []
	if _hero != null:
		for k in _costs.keys():
			var kk: Vector2i = k as Vector2i
			# > 0 laesst das Feld des Helden aus - er steht darauf, ein Ring
			# darunter waere nur ein zweiter Ring um dieselbe Figur. Die
			# 2D-Karte macht es ueber `key != _hero.position` genauso.
			if int(_costs[kk]) > 0 and int(_costs[kk]) <= _hero.mp \
					and _fog_get(_fog_player, kk) == FOG_VISIBLE:
				reach_out.append(kk)
	return {
		"tiles": _map["tiles"],
		"width": MAP_WIDTH,
		"height": MAP_HEIGHT,
		"fog": _fog_player,
		"seed": _seed,
		"cities": cities_out,
		"objects": objects_out,
		"monsters": monsters_out,
		"heroes": heroes_out,
		"enemies": enemies_out,
		"faction_dirs": UnitArt.FACTION_DIRS,
		"object_model": MAP3D_OBJECT_MODEL,
		"reach": reach_out,
		"walker": _walk_hero.get_instance_id() if _walk_hero != null else 0,
	}


# EIN Ort fuer die Heldenwerte. Der String stand vorher zweimal wortgleich
# im Code; mit Primaerwerten und Skills waere er auseinandergelaufen.
func _hero_stats_text() -> String:
	# Nach dem Tod des LETZTEN Helden gibt es keinen mehr - und genau dann
	# ruft `_show_defeat_panel` diese Funktion (M13b). Vorher lief das in
	# einen Nil-Zugriff auf `_hero.level`; der Test war trotzdem gruen, der
	# Fehler stand nur im Protokoll.
	if _hero == null:
		return "Kein Held mehr.\n%d Gold" % _purse.get_amount("gold")
	var lines: Array = [
		"Stufe %d, %d Erfahrung" % [int(_hero.level), int(_hero.xp)],
		"Angriff %d   Verteidigung %d" % [int(_hero.att), int(_hero.def)],
		"Zauberkraft %d   Wissen %d   Mana %d/%d" % [
			int(_hero.spell_power), int(_hero.knowledge),
			int(_hero.mana), _hero_max_mana()],
		"%d Gold   Armee %d" % [_purse.get_amount("gold"), _hero.total_count()],
	]
	if not _hero.skills.is_empty():
		var parts: Array = []
		for sid in _hero.skills.keys():
			parts.append(Skills.summary_line(String(sid), int(_hero.skills[sid])))
		lines.append("  ".join(parts))
	var spells: Array = _all_spells_of(_hero).map(
		func(s): return Spells.display_name(String(s)))
	if not spells.is_empty():
		lines.append("Zauber: " + ", ".join(spells))
	return "\n".join(lines)


func _drain_skill_queue() -> void:
	if _skill_queue.is_empty():
		if _skill_panel != null:
			_skill_panel.visible = false
		return
	_show_skill_choice(_skill_queue[0] as Array)


func _show_skill_choice(offer: Array) -> void:
	if _skill_panel == null:
		_build_skill_panel()
	var vb := _skill_panel.get_node("VB") as VBoxContainer
	for child in vb.get_children():
		child.queue_free()
	var title := Label.new()
	title.text = "Stufe %d erreicht" % int(_hero.level)
	title.theme_type_variation = "TitleLabel"
	title.add_theme_font_size_override("font_size", 46)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)
	var sub := Label.new()
	sub.text = "%s +1 - jetzt eine Fähigkeit wählen:" % Skills.PRIMARY_NAMES.get(
		_last_level_stat, _last_level_stat)
	sub.add_theme_font_size_override("font_size", 28)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	for sid in offer:
		var skill_id: String = String(sid)
		var cur: int = _hero.skill_tier(skill_id)
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 150)
		btn.add_theme_font_size_override("font_size", 30)
		btn.text = "%s %s\n%s" % [
			Skills.display_name(skill_id),
			"(neu)" if cur == 0 else "-> Stufe %d" % (cur + 1),
			Skills.next_tier_text(skill_id, _hero.skills)]
		btn.pressed.connect(_on_skill_picked.bind(skill_id))
		vb.add_child(btn)
	_skill_panel.visible = true


func _build_skill_panel() -> void:
	var panel := Panel.new()
	panel.visible = false
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.name = "VB"
	vb.anchor_right = 1.0
	vb.anchor_bottom = 1.0
	vb.offset_left = 50
	vb.offset_right = -50
	vb.offset_top = 240
	vb.offset_bottom = -240
	vb.add_theme_constant_override("separation", 28)
	panel.add_child(vb)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_skill_panel = panel


func _on_skill_picked(skill_id: String) -> void:
	_hero.raise_skill(skill_id, Skills.MAX_TIER)
	if not _skill_queue.is_empty():
		_skill_queue.remove_at(0)
	_set_combat("%s gelernt: %s" % [
		Skills.display_name(skill_id),
		Skills.summary_line(skill_id, _hero.skill_tier(skill_id))])
	_recalc_max_mp()
	_update_labels()
	_request_redraw()
	# Naechste offene Wahl (mehrere Aufstiege auf einmal).
	_drain_skill_queue()


# EINE Stelle fuer max_mp: Basis + Spaeher-Gebaeude + Stufen-Bonus, darauf
# der Prozentaufschlag aus Logistik. Vorher stand die Formel nur im
# Tageswechsel; mit dem Skill muss sie auch nach einer Wahl neu laufen,
# sonst wirkt Logistik erst am naechsten Tag.
func _recalc_max_mp() -> void:
	# Alle Helden (M13a): Spaeher-Gebaeude gelten fuer den ganzen Spieler,
	# Stufe und Logistik sind pro Held verschieden.
	for h in _heroes:
		_recalc_max_mp_of(h as Hero)


func _recalc_max_mp_of(h: Hero, owner_id: int = OWNER_HERO) -> void:
	if h == null:
		return
	var base_mp: int = (BASE_MAX_MP if owner_id == OWNER_HERO else ENEMY_BASE_MP) \
		+ MP_BONUS_SPAEHER * _buildings_of(owner_id, "spaeher") \
		+ LEVEL_BONUS_MP * max(0, h.level - 1)
	var pct: int = Skills.move_pct(h.skills)
	h.max_mp = base_mp + int(round(float(base_mp) * float(pct) / 100.0))
	# Stallungen (It. 78): bis zum Ende der Woche, in der sie besucht wurden.
	if h.stable_week >= 0 and h.stable_week == GameCalendar.week_total(_turn_number):
		h.max_mp += MapObj.STABLES_MP



# --- Totenerweckung (M7 Teil 2) ------------------------------------------
# Nach einem gewonnenen Kampf steigt ein Teil der gefallenen Gegner als
# Skelette in die Heldenarmee. Gerechnet wird ueber die gefallenen
# TREFFERPUNKTE (HeroSkills.raised_skeletons), nicht ueber Koepfe.
#
# Skelette gibt es fuer JEDE Fraktion, nicht nur fuer das Totenreich - so
# ist es in HoMM3, und es hat einen Preis: Lebende und Untote in einer
# Armee kosten Moral (Morale.gd). Der Skill schliesst ausserdem Fuehrung
# aus (conflicts_with in skills.json), also entscheidet der Spieler
# zwischen Moral und Nachschub.
const NECRO_UNIT := "nec_skeleton"

func _apply_necromancy(killed_hp: int) -> String:
	if _hero == null:
		return ""
	var pct: int = Skills.necromancy_pct(_hero.skills)
	if pct <= 0 or killed_hp <= 0:
		return ""
	var raised: int = Skills.raised_skeletons(_hero.skills, killed_hp,
		UnitType.hp_of(NECRO_UNIT))
	if raised <= 0:
		return ""
	if not _hero.can_add_unit(NECRO_UNIT):
		# Armee voll und kein Skelett-Stack da: der Skill greift nicht
		# still ins Leere, der Spieler soll den Grund sehen.
		var full: String = "Totenerweckung: kein Platz für %d Skelette" % raised
		_set_combat(full)
		return full
	_hero.add_units(NECRO_UNIT, raised)
	var msg: String = "Totenerweckung: %d Skelette erhoben" % raised
	_set_combat(msg)
	_update_labels()
	_request_redraw()
	return msg


# --- Bonus-Objekte (M5) --------------------------------------------------
# Wirkung beim Betreten. Rueckgabe ist die Statusmeldung ("" = nichts
# passiert). Der Zustand steckt im Objekt selbst, damit er ohne
# Save-Migration mitgespeichert wird:
#   "used"      -> einmalige Objekte (Stat-Schreine, Lehrmeister)
#   "used_turn" -> Brunnen, einmal pro Tag
#   "used_week" -> Windmuehle, einmal pro Woche
# Verbraucht = jetzt nichts zu holen. Einmalige sind endgueltig durch,
# Brunnen und Windmuehle nur fuer heute bzw. diese Woche.
func _bonus_spent(obj: Dictionary) -> bool:
	var kind: int = int(obj["kind"])
	if kind == OBJECT_WELL or kind == OBJECT_OASIS:
		return int(obj.get("used_turn", -1)) == _turn_number
	if kind == OBJECT_WINDMILL or kind == OBJECT_WATERMILL:
		return int(obj.get("used_week", -1)) == GameCalendar.week_total(_turn_number)
	# Je Held statt je Objekt: Staelle, Brunnen des Gluecks, Tempel und
	# der Handelsposten sind nie "leer" - es zaehlt, ob DER AKTIVE Held
	# gerade etwas davon hat.
	if kind == OBJECT_STABLES:
		return _hero != null and _hero.stable_week == GameCalendar.week_total(_turn_number)
	if kind == OBJECT_FOUNTAIN:
		return _hero != null and _hero.luck_bonus > 0
	if kind == OBJECT_TEMPLE:
		return _hero != null and _hero.morale_bonus > 0
	if kind == OBJECT_TRADING_POST:
		return false
	# Ein Tor ist nie "verbraucht" (es bleibt Durchgang), der
	# Schluesselmeister, sobald der Spieler den Schluessel hat.
	if kind == OBJECT_BORDER_GATE:
		return false
	if kind == OBJECT_KEYMASTER:
		return _keys.has(String(obj.get("resource", "")))
	if kind == OBJECT_DWELLING:
		return int(obj.get("guard", 0)) <= 0 and _dwelling_pool_now(obj) <= 0
	return bool(obj.get("used", false))


# [Ressource, Menge] dieser Woche. Deterministisch aus Seed, Feld und Woche:
# derselbe Spielstand gibt denselben Ertrag, aber jede Woche etwas anderes.
func _windmill_yield(obj: Dictionary) -> Array:
	var wrng := RandomNumberGenerator.new()
	var wp: Vector2i = obj["pos"]
	wrng.seed = _seed * 31 + wp.x * 7919 + wp.y * 104729 \
		+ GameCalendar.week_total(_turn_number) * 1299709
	var res: String = String(RARE_RESOURCES[wrng.randi_range(0, RARE_RESOURCES.size() - 1)])
	return [res, wrng.randi_range(WINDMILL_MIN, WINDMILL_MAX)]


func _visit_bonus_object(obj: Dictionary, who: Hero = null) -> String:
	var kind: int = int(obj["kind"])
	if MapObj.is_new_kind(kind):
		return _visit_adventure_object(obj, who if who != null else _hero)

	if SHRINE_STATS.has(kind):
		var spec: Array = SHRINE_STATS[kind] as Array
		var stat_id: String = String(spec[0])
		var label: String = String(spec[1])
		if bool(obj.get("used", false)):
			return "%s: schon besucht." % label
		obj["used"] = true
		_hero.add_primary(stat_id, 1)
		# Wissen hebt den Mana-Deckel - das Mana soll sofort mitwachsen,
		# sonst wirkt der Garten erst am naechsten Tag.
		if stat_id == "knowledge":
			_hero.mana = min(_hero_max_mana(), int(_hero.mana) + Spells.MANA_PER_KNOWLEDGE)
		_recalc_max_mp()
		_update_labels()
		return "%s: %s +1" % [label, Skills.PRIMARY_NAMES.get(stat_id, stat_id)]

	if kind == OBJECT_WELL:
		if int(obj.get("used_turn", -1)) == _turn_number:
			return "Brunnen: heute schon genutzt."
		var cap: int = _hero_max_mana()
		if int(_hero.mana) >= cap:
			return "Brunnen: Mana ist voll."
		obj["used_turn"] = _turn_number
		var gained: int = cap - int(_hero.mana)
		_hero.mana = cap
		_update_labels()
		return "Brunnen: +%d Mana (%d/%d)" % [gained, cap, cap]

	if kind == OBJECT_LEARNING:
		if bool(obj.get("used", false)):
			return "Lehrmeister: schon gelernt."
		obj["used"] = true
		_hero.xp += LEARNING_XP
		var leveled: bool = _check_level_up()
		_update_labels()
		if leveled:
			return "Lehrmeister: %d Erfahrung - Stufe %d erreicht!" % [
				LEARNING_XP, int(_hero.level)]
		return "Lehrmeister: %d Erfahrung" % LEARNING_XP

	if kind == OBJECT_WINDMILL:
		var week: int = GameCalendar.week_total(_turn_number)
		if int(obj.get("used_week", -1)) == week:
			return "Windmühle: diese Woche schon geleert."
		obj["used_week"] = week
		var got: Array = _windmill_yield(obj)
		var res: String = String(got[0])
		var amt: int = int(got[1])
		_purse.add(res, amt)
		_update_labels()
		return "Windmühle: +%d %s" % [amt, Wallet.display_name(res)]

	return ""


# --- Abenteuer-Objekte, zweite Welle (It. 78) ------------------------------
# Katalog und reine Regeln stehen in core/MapObjects.gd; hier wird auf Held,
# Kasse und Nebel angewendet. Rueckgabe wie bei _visit_bonus_object: die
# Meldung fuer den Spieler, "" gibt es nicht (jede Art meldet sich).
#
# `h` ist der Held, der das Objekt betritt - im Wachkampf-Callback der
# Kaempfer, nicht `_hero` (M13a-Regel).
func _visit_adventure_object(obj: Dictionary, h: Hero) -> String:
	var kind: int = int(obj["kind"])
	var label: String = MapObj.name_of(kind)
	var p: Vector2i = obj.get("pos", Vector2i.ZERO)
	var oh: int = _mix_hash(p.x * 7919 + p.y * 104729 + _seed * 31 + kind * 13)
	if h == null:
		return "%s: kein Held." % label
	var week: int = GameCalendar.week_total(_turn_number)

	if kind == OBJECT_CAMPFIRE:
		var gold: int = int(obj.get("gold", 0))
		var res: String = String(obj.get("resource", "wood"))
		var amt: int = int(obj.get("amount", 0))
		_purse.add("gold", gold)
		if amt > 0:
			_purse.add(res, amt)
		_remove_object(obj)
		Sound.play("coin")
		_update_labels()
		return "Lagerfeuer: +%d Gold, +%d %s" % [gold, amt, Wallet.display_name(res)]

	if kind == OBJECT_ARTIFACT:
		var art: String = String(obj.get("resource", ""))
		if not Artifacts.exists(art):
			art = Artifacts.pick(oh)
		if h.artifacts.has(art):
			# Doppelt traegt man nicht - dann gibt es den Gegenwert in Gold,
			# dieselbe Regel wie bei der Truhe.
			_purse.add("gold", TREASURE_GOLD_MIN)
			_remove_object(obj)
			Sound.play("coin")
			_update_labels()
			return "%s trägst du schon - %d Gold" % [Artifacts.name_of(art), TREASURE_GOLD_MIN]
		if h.equip(art):
			_remove_object(obj)
			_after_artifact_change(h)
			Sound.play("recruit")
			return "Artefakt: %s (%s)" % [Artifacts.name_of(art), Artifacts.summary(art)]
		# Voll: Tausch-Panel, das Artefakt bleibt liegen (Wache ist weg).
		obj["guard"] = 0
		_show_artifact_swap(art, h, p)
		return "Artefakt: %s - Ausrüstung ist voll" % Artifacts.name_of(art)

	if kind == OBJECT_WATERMILL:
		if int(obj.get("used_week", -1)) == week:
			return "Wassermühle: diese Woche schon geleert."
		obj["used_week"] = week
		_purse.add("gold", MapObj.WATERMILL_GOLD)
		_update_labels()
		return "Wassermühle: +%d Gold" % MapObj.WATERMILL_GOLD

	if kind == OBJECT_STABLES:
		if h.stable_week == week:
			return "Stallungen: schon besucht - Bonus gilt bis Wochenende."
		h.stable_week = week
		h.mp += MapObj.STABLES_MP
		_recalc_max_mp_of(h)
		_update_labels()
		return "Stallungen: +%d Bewegung bis Wochenende" % Move.tiles_of(MapObj.STABLES_MP)

	if kind == OBJECT_OASIS:
		if int(obj.get("used_turn", -1)) == _turn_number:
			return "Oase: heute schon getrunken."
		obj["used_turn"] = _turn_number
		h.mp += MapObj.OASIS_MP
		_update_labels()
		return "Oase: +%d Felder Bewegung" % Move.tiles_of(MapObj.OASIS_MP)

	if kind == OBJECT_LOOKOUT:
		if int(obj.get("owner", OWNER_NEUTRAL)) == OWNER_HERO:
			return "Aussichtsturm: schon besetzt."
		# Besetzt wie eine Mine: der Turm sieht ab jetzt dauerhaft weit
		# (_object_sight), auch wenn kein Held mehr dort steht.
		obj["owner"] = OWNER_HERO
		obj["used"] = true
		_recompute_fog_player()
		return "Aussichtsturm: Umgebung aufgedeckt"

	if kind == OBJECT_ARENA:
		if bool(obj.get("used", false)):
			return "Arena: schon trainiert."
		_show_object_choice("Arena", "Trainiere im Kampf - wähle einen Wert:", [
			["Angriff +%d" % MapObj.ARENA_BONUS, func() -> void: _arena_pick(obj, h, "attack")],
			["Verteidigung +%d" % MapObj.ARENA_BONUS, func() -> void: _arena_pick(obj, h, "defense")],
		])
		return "Arena: wähle Angriff oder Verteidigung"

	if kind == OBJECT_FOUNTAIN:
		if h.luck_bonus > 0:
			return "Glücksbrunnen: das Glück ist schon mit dir."
		h.luck_bonus = MapObj.FOUNTAIN_LUCK
		return "Glücksbrunnen: Glück +%d bis zum nächsten Kampf" % MapObj.FOUNTAIN_LUCK

	if kind == OBJECT_TEMPLE:
		if h.morale_bonus > 0:
			return "Tempel: die Truppen sind schon gesegnet."
		h.morale_bonus = MapObj.TEMPLE_MORALE
		return "Tempel: Moral +%d bis zum nächsten Kampf" % MapObj.TEMPLE_MORALE

	if kind == OBJECT_TREE:
		if bool(obj.get("used", false)):
			return "Baum des Wissens: schon besucht."
		if h.level >= LEVEL_THRESHOLDS.size():
			return "Baum des Wissens: höchste Stufe erreicht."
		obj["used"] = true
		var need: int = int(LEVEL_THRESHOLDS[h.level]) - int(h.xp)
		h.xp += maxi(0, need)
		var leveled: bool = _check_level_up() if h == _hero else false
		_update_labels()
		return "Baum des Wissens: Stufe %d erreicht!" % int(h.level) if leveled \
			else "Baum des Wissens: +%d Erfahrung" % maxi(0, need)

	if kind == OBJECT_WITCH_HUT:
		if bool(obj.get("used", false)):
			return "Hexenhütte: schon besucht."
		var sid: String = MapObj.witch_skill(Skills, h.skills, oh)
		if sid == "":
			return "Hexenhütte: du weißt schon alles, was sie lehrt."
		obj["used"] = true
		var tier: int = h.raise_skill(sid, Skills.MAX_TIER)
		_recalc_max_mp_of(h)
		_update_labels()
		return "Hexenhütte: %s gelernt (Stufe %d)" % [Skills.display_name(sid), tier]

	if kind == OBJECT_MAGIC_SHRINE:
		if bool(obj.get("used", false)):
			return "Schrein der Magie: schon besucht."
		var spell: String = MapObj.shrine_spell(Spells, _known_spells_of(h), oh)
		if spell == "":
			return "Schrein der Magie: du kennst jeden Zauber, den er lehrt."
		obj["used"] = true
		h.extra_spells.append(spell)
		return "Schrein der Magie: Zauber %s gelernt" % Spells.display_name(spell)

	if kind == OBJECT_PRISON:
		if _heroes.size() >= MAX_HEROES:
			return "Gefängnis: kein Platz - höchstens %d Helden." % MAX_HEROES
		var spot: Vector2i = _free_spot_near(p)
		var freed := Hero.new(spot, BASE_MAX_MP)
		freed.add_units(UnitType.starter_id_for_faction(_player_faction), MapObj.PRISON_UNITS)
		freed.att = MapObj.PRISON_STATS
		freed.def = MapObj.PRISON_STATS
		freed.mana = Spells.max_mana(int(freed.knowledge))
		_heroes.append(freed)
		_recalc_max_mp()
		freed.mp = 0
		_remove_object(obj)
		_recompute_fog_player()
		_recompute_costs()
		_update_labels()
		Sound.play("recruit")
		return "Gefängnis: Held befreit (%d von %d)" % [_heroes.size(), MAX_HEROES]

	if kind == OBJECT_TRADING_POST:
		_show_trading_post()
		return "Handelsposten: bessere Kurse als auf dem Markt"

	if kind == OBJECT_DWELLING:
		if int(obj.get("owner", OWNER_NEUTRAL)) != OWNER_HERO:
			# Besetzt wie eine Mine - sie sieht ab jetzt ihre Umgebung.
			obj["owner"] = OWNER_HERO
			_recompute_fog_player()
		var uid: String = String(obj.get("resource", ""))
		var avail: int = _dwelling_pool_now(obj)
		if avail <= 0:
			return "Behausung (%s): diese Woche niemand mehr da." % UnitType.name_of(uid)
		_show_dwelling(obj, h)
		return "Behausung: %d %s bereit" % [avail, UnitType.name_of(uid)]

	if kind == OBJECT_KEYMASTER:
		var kcol: String = String(obj.get("resource", ""))
		if _keys.has(kcol):
			return "Schlüsselmeister: den %sen Schlüssel hast du schon." % kcol
		_keys.append(kcol)
		Sound.play("recruit")
		_recompute_costs()
		_request_redraw()
		return "%ser Schlüssel: das %se Tor ist offen für alle deine Helden" % [kcol.capitalize(), kcol]

	if kind == OBJECT_BORDER_GATE:
		var gcol: String = String(obj.get("resource", ""))
		if _keys.has(gcol):
			return "Grenztor: der %se Schlüssel öffnet es." % gcol
		return "Grenztor: verschlossen - den Schlüssel hat der %se Schlüsselmeister." % gcol

	if kind == OBJECT_PORTAL:
		var partner: Vector2i = _portal_partner(obj)
		if partner.x < 0:
			return "Portal: das Gegenstück schweigt."
		# Erst NACH dem Schritt aufs Portal versetzen (_apply_teleport).
		_pending_teleport = partner
		return "Portal: Reise nach (%d,%d)" % [partner.x, partner.y]

	if kind == OBJECT_SEER_HUT:
		if bool(obj.get("used", false)):
			return "Seherhütte: der Seher hat dir schon gedankt."
		var q: Dictionary = MapObj.seer_quest(int(obj.get("quest", 0)))
		var want: Dictionary = q["want"] as Dictionary
		if not _purse.can_afford(want):
			var wl: Array = []
			for wk in want.keys():
				wl.append("%d %s" % [int(want[wk]), Wallet.display_name(String(wk))])
			return "Seherhütte: \"Bring mir %s.\"" % " und ".join(wl)
		_purse.pay(want)
		obj["used"] = true
		var rew: Array = []
		if int(q["gold"]) > 0:
			_purse.add("gold", int(q["gold"]))
			rew.append("%d Gold" % int(q["gold"]))
		if bool(q["artifact"]):
			var art_q: String = Artifacts.pick(oh)
			if art_q != "" and not h.artifacts.has(art_q) and h.equip(art_q):
				_after_artifact_change(h)
				rew.append(Artifacts.name_of(art_q))
			else:
				_purse.add("gold", TREASURE_GOLD_MAX)
				rew.append("%d Gold" % TREASURE_GOLD_MAX)
		Sound.play("recruit")
		_update_labels()
		return "Seherhütte: Auftrag erfüllt - %s" % ", ".join(rew)

	if MapObj.is_bank(kind):
		if bool(obj.get("used", false)):
			return "%s: schon geplündert." % label
		var spec: Dictionary = MapObj.BANKS[kind] as Dictionary
		obj["used"] = true
		obj["guard"] = 0
		var gold_b: int = int(spec["gold"])
		_purse.add("gold", gold_b)
		var parts: Array = ["%d Gold" % gold_b]
		var res_b: Dictionary = spec["res"] as Dictionary
		for rid in res_b.keys():
			_purse.add(String(rid), int(res_b[rid]))
			parts.append("%d %s" % [int(res_b[rid]), Wallet.display_name(String(rid))])
		if bool(spec["artifact"]):
			var art_b: String = Artifacts.pick(oh)
			if art_b != "" and not h.artifacts.has(art_b) and h.equip(art_b):
				_after_artifact_change(h)
				parts.append(Artifacts.name_of(art_b))
			else:
				# Kein Platz oder schon getragen: der Gegenwert in Gold.
				_purse.add("gold", TREASURE_GOLD_MAX)
				parts.append("%d Gold statt Artefakt" % TREASURE_GOLD_MAX)
		Sound.play("coin")
		_update_labels()
		return "%s geplündert: %s" % [label, ", ".join(parts)]

	return "%s" % label


# Portal-Gegenstueck: dasselbe Paar, anderes Feld. (-1,-1) = keins.
func _portal_partner(obj: Dictionary) -> Vector2i:
	var pair: int = int(obj.get("pair", -1))
	var here: Vector2i = obj.get("pos", Vector2i(-1, -1))
	for o in _objects:
		var od: Dictionary = o as Dictionary
		if int(od["kind"]) == OBJECT_PORTAL and int(od.get("pair", -2)) == pair \
				and Vector2i(od["pos"]) != here:
			return Vector2i(od["pos"])
	return Vector2i(-1, -1)


# Ein Portal versetzt den Helden erst, NACHDEM er draufgetreten ist - sonst
# setzte der Zug ihn gleich wieder aufs Portal. Neben das Gegenstueck,
# damit er nicht sofort zurueckreist, wenn er weiterlaeuft.
var _pending_teleport := Vector2i(-1, -1)


func _apply_teleport() -> void:
	if _pending_teleport.x < 0 or _hero == null:
		return
	var dest: Vector2i = _free_spot_near(_pending_teleport)
	_pending_teleport = Vector2i(-1, -1)
	_hero.position = dest


# Vorrat einer Behausung JETZT (mit dem Zuwachs seit dem letzten Besuch).
func _dwelling_pool_now(obj: Dictionary) -> int:
	var uid: String = String(obj.get("resource", ""))
	return MapObj.dwelling_pool(obj, UnitType.growth_of(uid),
		GameCalendar.week_total(_turn_number))


# Anwerben in einer Behausung: eins oder alle, die man bezahlen kann.
func _show_dwelling(obj: Dictionary, h: Hero) -> void:
	var uid: String = String(obj.get("resource", ""))
	var cost: Dictionary = UnitType.cost_dict_of(uid)
	var avail: int = _dwelling_pool_now(obj)
	_show_object_choice("Behausung: %s" % UnitType.name_of(uid),
		"%d bereit, je %s" % [avail, Wallet.cost_text(cost)], [
			["1 anwerben", func() -> void: _dwelling_recruit(obj, h, 1)],
			["alle anwerben", func() -> void: _dwelling_recruit(obj, h, 999)],
		], true)


# Rueckgabe: wie viele angeworben wurden.
func _dwelling_recruit(obj: Dictionary, h: Hero, want: int) -> int:
	if h == null:
		return 0
	var uid: String = String(obj.get("resource", ""))
	var week: int = GameCalendar.week_total(_turn_number)
	var avail: int = _dwelling_pool_now(obj)
	var price: int = maxi(1, UnitType.cost_of(uid))
	var cost: Dictionary = UnitType.cost_dict_of(uid)
	var n: int = mini(want, avail)
	n = mini(n, _purse.get_amount("gold") / price)
	for rid in cost.keys():
		if String(rid) != "gold" and int(cost[rid]) > 0:
			n = mini(n, _purse.get_amount(String(rid)) / int(cost[rid]))
	if not h.can_add_unit(uid):
		_set_status("Kein freier Platz in der Armee für %s" % UnitType.name_of(uid))
		return 0
	if n <= 0:
		_set_status("Zu teuer oder niemand mehr da")
		return 0
	var total: Dictionary = {}
	for rid in cost.keys():
		total[rid] = int(cost[rid]) * n
	_purse.pay(total)
	h.add_units(uid, n)
	# Den Zuwachs bis heute festschreiben, dann abziehen.
	obj["pool"] = avail - n
	obj["pool_week"] = week
	_update_labels()
	Sound.play("recruit")
	_set_combat("Angeworben: %d %s" % [n, UnitType.name_of(uid)])
	if _choice_panel != null and _choice_panel.visible:
		var sub := _choice_panel.get_node_or_null("VB/Sub") as Label
		if sub != null:
			sub.text = "%d bereit, je %s" % [_dwelling_pool_now(obj), Wallet.cost_text(cost)]
	return n


# Objekt von der Karte nehmen - ueber die Position, weil der Index sich
# zwischen Kampf und Callback verschieben kann.
func _remove_object(obj: Dictionary) -> void:
	var i: int = _object_at(Vector2i(obj.get("pos", Vector2i(-1, -1))))
	if i >= 0:
		_objects.remove_at(i)


# Freies, begehbares Nachbarfeld fuer einen befreiten Helden - nicht das
# Gefaengnis selbst, dort steht gleich der Befreier.
# Wo ein neuer Held vor dem Tor wartet: auf offenem Gelaende neben der Stadt,
# denn unter Baeumen sieht man ihn nicht. Sonst irgendein freies Feld.
func _gate_spot(p: Vector2i) -> Vector2i:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var q: Vector2i = p + (d as Vector2i)
		if q.x < 0 or q.y < 0 or q.x >= MAP_WIDTH or q.y >= MAP_HEIGHT:
			continue
		var t: int = int(_map["tiles"][q.y * MAP_WIDTH + q.x])
		if t == MapGen.TILE_FOREST or not Move.is_passable(t) or _solid_cells().has(q) \
				or _object_at(q) >= 0:
			continue
		return q
	return _free_spot_near(p)


func _free_spot_near(p: Vector2i) -> Vector2i:
	var tiles: Array = _map["tiles"]
	for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, -1),
			Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var q: Vector2i = p + (d as Vector2i)
		if q.x < 0 or q.y < 0 or q.x >= MAP_WIDTH or q.y >= MAP_HEIGHT:
			continue
		if not Move.is_passable(int(tiles[q.y * MAP_WIDTH + q.x])):
			continue
		if _solid_cells().has(q) or _object_at(q) >= 0:
			continue
		return q
	return p


# Alle Kampfzauber eines Helden: Fraktions-Schulen bis zur Weisheits-
# Stufe, dazu, was er an Schreinen gelernt hat.
func _known_spells_of(h: Hero, fid: int = -1) -> Array:
	var out: Array = Spells.known(
		Spells.schools_for_faction(fid if fid >= 0 else _player_faction),
		Skills.wisdom_tier(h.skills if h != null else {}))
	if h != null:
		for sp in h.extra_spells:
			# Abenteuer-Zauber gehoeren nicht ins Zauberbuch des Kampfs.
			if not out.has(String(sp)) and not Spells.ADVENTURE.has(String(sp)):
				out.append(String(sp))
	return out


# Wie weit ein besetztes Objekt sieht: Aussichtstuerme weit, alles andere
# wie bisher.
func _object_sight(obj: Dictionary) -> int:
	if int(obj.get("kind", -1)) == OBJECT_LOOKOUT:
		return MapObj.LOOKOUT_SIGHT
	return OBJECT_SIGHT


func _arena_pick(obj: Dictionary, h: Hero, stat: String) -> void:
	_hide_object_choice()
	if h == null or bool(obj.get("used", false)):
		return
	obj["used"] = true
	h.add_primary(stat, MapObj.ARENA_BONUS)
	_update_labels()
	_request_redraw()
	Sound.play("recruit")
	_set_combat("Arena: %s +%d" % [Skills.PRIMARY_NAMES.get(stat, stat), MapObj.ARENA_BONUS])


# Handelsposten: dieselben Waren wie der Markt, bessere Kurse.
func _show_trading_post() -> void:
	var rows: Array = []
	for rid in MARKET_BUY.keys():
		var r: String = String(rid)
		rows.append(["Kauf 1 %s  -%d Gold" % [Wallet.display_name(r),
			MapObj.trade_buy_price(int(MARKET_BUY[r]))],
			func() -> void: _trading_post_trade(r, true)])
		rows.append(["Verkauf 1 %s  +%d Gold" % [Wallet.display_name(r),
			MapObj.trade_sell_price(int(MARKET_SELL[r]))],
			func() -> void: _trading_post_trade(r, false)])
	_show_object_choice("Handelsposten", _purse_line(), rows, true)


func _purse_line() -> String:
	var parts: Array = []
	for rid in ["gold", "wood", "ore", "mercury", "sulfur", "crystal", "gems"]:
		parts.append("%s %d" % [Wallet.display_name(String(rid)), _purse.get_amount(String(rid))])
	return "  ".join(parts)


func _trading_post_trade(res: String, buy: bool) -> bool:
	var ok: bool = false
	if buy:
		var price: int = MapObj.trade_buy_price(int(MARKET_BUY.get(res, 0)))
		if _purse.pay({"gold": price}):
			_purse.add(res, 1)
			ok = true
			_set_status("Gekauft: 1 %s für %d G" % [Wallet.display_name(res), price])
		else:
			_set_status("Zu wenig Gold (%d G nötig)" % price)
	else:
		var gain: int = MapObj.trade_sell_price(int(MARKET_SELL.get(res, 0)))
		if _purse.get_amount(res) >= 1:
			_purse.add(res, -1)
			_purse.add("gold", gain)
			ok = true
			_set_status("Verkauft: 1 %s für %d G" % [Wallet.display_name(res), gain])
		else:
			_set_status("Kein %s zum Verkaufen" % Wallet.display_name(res))
	_update_labels()
	if _choice_panel != null and _choice_panel.visible:
		var sub := _choice_panel.get_node_or_null("VB/Sub") as Label
		if sub != null:
			sub.text = _purse_line()
	return ok


# --- Auswahl-Panel fuer Objekte (Arena, Handelsposten) ---------------------
# Eine Liste von Knoepfen [Text, Callable]. `keep_open` laesst es nach
# einem Klick stehen (Handel: mehrmals tauschen), sonst schliesst die
# Aktion es selbst.
var _choice_panel: Panel = null


func _show_object_choice(title: String, sub: String, options: Array,
		keep_open: bool = false) -> void:
	if _choice_panel == null:
		_build_choice_panel()
	var vb := _choice_panel.get_node("VB") as VBoxContainer
	for child in vb.get_children():
		vb.remove_child(child)
		child.queue_free()
	var t := Label.new()
	t.text = title
	t.add_theme_font_size_override("font_size", 44)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(t)
	var s := Label.new()
	s.name = "Sub"
	s.text = sub
	s.add_theme_font_size_override("font_size", 24)
	s.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(s)
	var grid := GridContainer.new()
	grid.columns = 2 if options.size() > 4 else 1
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_child(grid)
	for opt in options:
		var o: Array = opt as Array
		var b := Button.new()
		b.text = String(o[0])
		b.add_theme_font_size_override("font_size", 26)
		b.custom_minimum_size = Vector2(0, 96 if options.size() > 4 else 140)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cb: Callable = o[1]
		b.pressed.connect(func() -> void: cb.call())
		grid.add_child(b)
	if keep_open or options.size() > 2:
		var close := Button.new()
		close.text = "Fertig"
		close.add_theme_font_size_override("font_size", 28)
		close.custom_minimum_size = Vector2(0, 96)
		close.pressed.connect(_hide_object_choice)
		vb.add_child(close)
	_choice_panel.visible = true


func _hide_object_choice() -> void:
	if _choice_panel != null:
		_choice_panel.visible = false


func _build_choice_panel() -> void:
	var panel := Panel.new()
	panel.visible = false
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.name = "VB"
	vb.anchor_right = 1.0
	vb.anchor_bottom = 1.0
	vb.offset_left = 40
	vb.offset_right = -40
	vb.offset_top = 200
	vb.offset_bottom = -200
	vb.add_theme_constant_override("separation", 24)
	panel.add_child(vb)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_choice_panel = panel


# Mana-Maximum aus Wissen (M8). Nicht gespeichert, immer abgeleitet -
# steigt das Wissen, steigt der Deckel sofort mit.
func _hero_max_mana() -> int:
	return Spells.max_mana(int(_hero.knowledge))


# Mana pro Tag: Grundregeneration plus Mystizismus.
const MANA_REGEN_PER_DAY := 1


func _regen_mana() -> void:
	# Jeder Held regeneriert sein eigenes Mana (M13a): Deckel und Zuwachs
	# haengen an Wissen und Mystizismus, also am einzelnen Helden.
	for h in _heroes:
		var hero: Hero = h as Hero
		if hero == null:
			continue
		var cap: int = Spells.max_mana(int(hero.knowledge))
		var gain: int = MANA_REGEN_PER_DAY + Skills.mana_regen(hero.skills)
		hero.mana = cap if _rests_in_guild(hero, OWNER_HERO) \
			else clampi(int(hero.mana) + gain, 0, cap)


# Wer in einer eigenen Stadt mit Gilde uebernachtet, hat morgens volles Mana
# (It. 100, Regel des Vorbilds). Ohne sie waechst es um 1 am Tag - neue Zauber
# waeren sonst kaum zu bezahlen.
func _rests_in_guild(h: Hero, owner_id: int) -> bool:
	var ci: int = _city_at(h.position)
	return ci >= 0 and int(_cities[ci]["owner"]) == owner_id \
		and Guild.level_of(_cities[ci]) > 0


# Sichtweite des AKTIVEN Helden: Grundwert plus Aufklaeren.
func _hero_sight() -> int:
	if _hero == null:
		return HERO_SIGHT
	return _hero_sight_of(_hero)


# Sichtweite eines bestimmten Helden (M13a): Aufklaeren ist ein Skill, also
# pro Held verschieden.
func _hero_sight_of(h: Hero) -> int:
	if h == null:
		return HERO_SIGHT
	return HERO_SIGHT + Skills.sight_bonus(h.skills)


func _build_victory_panel() -> void:
	# Vollbild-Overlay. Wird sichtbar, sobald alle Staedte dem Helden
	# gehoeren. "Neue Karte" startet per _on_reroll einen neuen Seed.
	var panel := Panel.new()
	panel.visible = false
	panel.anchor_right = 1.0
	panel.anchor_bottom = 1.0
	add_child(panel)
	_victory_panel = panel


	var vb := VBoxContainer.new()
	vb.name = "VB"
	vb.anchor_right = 1.0
	vb.anchor_bottom = 1.0
	vb.offset_left = 60
	vb.offset_top = 400
	vb.offset_right = -60
	vb.offset_bottom = -400
	vb.add_theme_constant_override("separation", 40)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vb)

	var title := Label.new()
	title.text = "GEWONNEN!"
	title.theme_type_variation = "TitleLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 96)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	vb.add_child(title)
	_victory_title = title

	var sub := Label.new()
	sub.name = "Sub"
	sub.text = "Alle Gegner besiegt"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 40)
	vb.add_child(sub)

	var stats := Label.new()
	stats.name = "Stats"
	stats.text = ""
	stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Ohne Umbruch macht die Zeile mit den Fertigkeiten die ganze Tafel
	# breiter als den Schirm, samt Knoepfen (It. 96).
	stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats.add_theme_font_size_override("font_size", 36)
	vb.add_child(stats)

	var new_btn := Button.new()
	new_btn.text = "Neue Karte"
	new_btn.custom_minimum_size = Vector2(0, 140)
	new_btn.add_theme_font_size_override("font_size", 40)
	new_btn.pressed.connect(_on_victory_new_map)
	vb.add_child(new_btn)

	var back_btn := Button.new()
	back_btn.text = "Zurück zum Menü"
	back_btn.custom_minimum_size = Vector2(0, 140)
	back_btn.add_theme_font_size_override("font_size", 40)
	back_btn.pressed.connect(_on_back)
	vb.add_child(back_btn)
	vb.add_child(ManualPanel.copy_button())


func _on_victory_new_map() -> void:
	_victory_panel.visible = false
	_game_won = false
	_start(_seed + 1, _player_faction)
	_log_new_game()


func _build_city_screen() -> void:
	var cs := CityScreen.new()
	cs.anchor_right = 1.0
	cs.anchor_bottom = 1.0
	add_child(cs)
	cs.build_requested.connect(_on_city_build)
	cs.recruit_requested.connect(_on_city_recruit)
	cs.plaza_tapped.connect(_set_status)
	cs.market_trade_requested.connect(_on_market_trade)
	cs.garrison_move_requested.connect(_on_garrison_move)
	cs.hire_hero_requested.connect(_on_city_hire)
	cs.closed.connect(_on_city_closed)
	_city_screen = cs
	cs.visibility_changed.connect(_map3d_rest)


# Baut das Kontext-Buendel, das die View zum Rendern braucht. Die View
# enthaelt keine Logik - alle Werte kommen von hier und werden bei jedem
# open()/refresh() neu gereicht.
func _city_ctx(city_idx: int) -> Dictionary:
	var city: Dictionary = _cities[city_idx]
	var in_city: Hero = _hero_in_city(city)
	return {
		"city": city,
		# "hero" bleibt fuer die ARMEE (Garnisons-Panel). Der Geldbeutel
		# kommt seit M13a getrennt: er gehoert dem Spieler, nicht dem
		# Helden, und der CityScreen darf ihn nicht mehr aus dem Helden
		# lesen.
		"hero": in_city if in_city != null else _hero,
		"hero_name": "Held %d" % (_heroes.find(in_city) + 1) if _heroes.size() > 1
			else "Held",
		"wallet": _purse,
		# Anwerben (M13b): der Screen zeigt nur an, gerechnet wird hier.
		"hire_cost": HERO_HIRE_COST,
		"hire_slots_left": max(0, MAX_HEROES - _heroes.size()),
		"own_city": int(city.get("owner", OWNER_NEUTRAL)) == OWNER_HERO,
		"buildings": BldNames.apply(BUILDINGS, int(city.get("faction", 1))),
		"faction_names": FACTION_NAMES,
		"faction_colors": FACTION_COLORS,
		"market_buy": MARKET_BUY,
		"market_sell": MARKET_SELL,
		"calendar": _calendar_long(),
		# Wochenereignis (M12) gehoert in die Stadt: hier wird rekrutiert,
		# und "Woche des Greifs" aendert genau das.
		"week_event": String(_week_event().get("title", "")),
		"week_quiet": WeekFx.is_quiet(_week_event()),
		"hero_here": in_city != null,
		"guild": _guild_ctx(city, in_city),
	}


# Alles, was das Gilden-Fenster zeigt (It. 100). "known" und "wisdom" gelten
# fuer den Helden in der Stadt, sonst fuer den aktiven.
func _guild_ctx(city: Dictionary, in_city: Hero) -> Dictionary:
	var h: Hero = in_city if in_city != null else _hero
	var lv: int = Guild.level_of(city)
	return {
		"level": lv,
		"max": Guild.MAX_LEVEL,
		"offers": _guild_offers(city),
		"next_cost": Guild.upgrade_cost(lv),
		"known": _all_spells_of(h),
		"wisdom": Skills.wisdom_tier(h.skills) if h != null else 0,
		"power": int(h.spell_power) if h != null else 1,
	}


func _guild_offers(city: Dictionary) -> Array:
	return Guild.offers(_seed, Vector2i(city["pos"]), int(city.get("faction", 1)))


# Kampf- und Abenteuer-Zauber eines Helden zusammen.
func _all_spells_of(h: Hero, fid: int = -1) -> Array:
	var out: Array = _known_spells_of(h, fid)
	for sp in _adventure_spells_of(h, fid):
		if not out.has(sp):
			out.append(sp)
	return out


func _adventure_spells_of(h: Hero, fid: int = -1) -> Array:
	if h == null:
		return []
	var out: Array = Spells.known_adventure(
		Spells.schools_for_faction(fid if fid >= 0 else _player_faction),
		Skills.wisdom_tier(h.skills))
	for sp in h.extra_spells:
		if Spells.ADVENTURE.has(String(sp)) and not out.has(String(sp)):
			out.append(String(sp))
	return out


# Ein Held lernt in dieser Stadt, was die Gilde ihm beibringen kann. Gilt fuer
# Spieler und KI. Gibt die neuen Zauber zurueck.
func _guild_teach(h: Hero, city: Dictionary, fid: int = -1) -> Array:
	var lv: int = Guild.level_of(city)
	if h == null or lv <= 0:
		return []
	var fresh: Array = Guild.lessons(_guild_offers(city), lv, _all_spells_of(h, fid),
		Skills.wisdom_tier(h.skills))
	for sp in fresh:
		h.extra_spells.append(sp)
	return fresh


# Alle eigenen Helden, die in eigenen Staedten stehen, gehen in die Schule.
# Gibt die Meldung zurueck, leer wenn niemand etwas Neues gelernt hat.
func _guild_lessons_player() -> String:
	var notes: Array = []
	for c in _cities:
		if int(c["owner"]) != OWNER_HERO:
			continue
		for i in range(_heroes.size()):
			var h: Hero = _heroes[i] as Hero
			if h == null or h.position != Vector2i(c["pos"]):
				continue
			var fresh: Array = _guild_teach(h, c)
			if fresh.is_empty():
				continue
			notes.append("%s lernt: %s" % [
				"Dein Held" if _heroes.size() <= 1 else "Held %d" % (i + 1),
				", ".join(fresh.map(func(s): return Spells.display_name(String(s))))])
	return "  ".join(notes)


# Einstieg fuer "Stadt oeffnen": gibt der CityScreen-Overlay den
# aktuellen Kontext. Wird auch von _buy_building/_recruit_unit am Ende
# aufgerufen und dient damit zugleich als Refresh nach Aktionen.
func _show_city(city_idx: int) -> void:
	_selected_city = city_idx
	_hide_info()
	var lesson: String = _guild_lessons_player()
	if _city_screen != null:
		_city_screen.open(_city_ctx(city_idx))
		if lesson != "":
			_city_screen.show_lesson(lesson)
	if lesson != "":
		_set_combat(lesson)


func _on_city_build(building_id: String) -> void:
	if _selected_city < 0:
		return
	for i in range(BUILDINGS.size()):
		if String(BUILDINGS[i]["id"]) == building_id:
			_buy_building(_selected_city, i)
			return


func _on_city_recruit(unit_id: String) -> void:
	if _selected_city < 0:
		return
	_recruit_unit(_selected_city, unit_id)


func _on_garrison_move(unit_id: String, to_city: bool, all: bool) -> void:
	if _selected_city < 0:
		return
	_move_garrison(_selected_city, unit_id, to_city, all)


func _on_market_trade(res: String, buy: bool) -> void:
	# Markt-Tausch des Spielers (die KI verkauft in _ai_trade). Kurse siehe
	# MARKET_BUY/MARKET_SELL. Der CityScreen zeigt nur an - Mathe hier.
	if _selected_city < 0:
		return
	if buy:
		var price: int = int(MARKET_BUY.get(res, 0))
		if price <= 0 or not _purse.pay({"gold": price}):
			_set_status("Zu wenig Gold (%d G nötig)" % price)
			return
		_purse.add(res, 1)
		_set_status("Gekauft: +1 %s für %d G" % [Wallet.display_name(res), price])
	else:
		var gain: int = int(MARKET_SELL.get(res, 0))
		if gain <= 0 or _purse.get_amount(res) < 1:
			_set_status("Kein %s zum Verkaufen" % Wallet.display_name(res))
			return
		_purse.add(res, -1)
		_purse.add("gold", gain)
		_set_status("Verkauft: 1 %s für %d G" % [Wallet.display_name(res), gain])
	_update_labels()
	_show_city(_selected_city)


func _on_city_closed() -> void:
	_hide_city()


func _hide_city() -> void:
	if _city_screen != null:
		_city_screen.visible = false
	_selected_city = -1


func _buy_building(city_idx: int, bld_idx: int) -> void:
	var b: Dictionary = BUILDINGS[bld_idx]
	var bid: String = b["id"]
	if bid == Guild.BUILDING and Guild.level_of(_cities[city_idx]) > 0:
		_upgrade_guild(city_idx)
		return
	var cost: Dictionary = b["cost"]
	if not _purse.can_afford(cost):
		_set_status("Es fehlt: %s" % _purse.missing_text(cost))
		return
	var city: Dictionary = _cities[city_idx]
	var built: Array = city["buildings"]
	if built.has(bid):
		return
	# Voraussetzungen pruefen (z.B. Zitadelle braucht Reiterei UND Mauer).
	for req in _requires_list(b):
		if not built.has(req):
			return
	built.append(bid)
	_prime_pool_for_building(city, bid)
	Sound.play("build")
	_purse.pay(cost)
	_update_labels()
	_set_status("Gebaut: " + BldNames.of(bid, int(city.get("faction", 1)), String(b["name"])))
	_show_city(city_idx)


func _upgrade_guild(city_idx: int) -> void:
	var city: Dictionary = _cities[city_idx]
	var lv: int = Guild.level_of(city)
	var cost: Dictionary = Guild.upgrade_cost(lv)
	if cost.is_empty() or int(city["owner"]) != OWNER_HERO:
		return
	if not _purse.can_afford(cost):
		_set_status("Es fehlt: %s" % _purse.missing_text(cost))
		return
	_purse.pay(cost)
	city["guild_level"] = lv + 1
	Sound.play("build")
	_update_labels()
	_set_status("%s ausgebaut auf Stufe %d" % [
		BldNames.of(Guild.BUILDING, int(city.get("faction", 1))), lv + 1])
	_show_city(city_idx)


# "requires" eines Gebaeude-Eintrags tolerant lesen: String ODER Array
# von Gebaeude-ids (z.B. Zitadelle braucht Reiterei UND Mauer).
func _requires_list(def: Dictionary) -> Array:
	var raw: Variant = def.get("requires", null)
	if raw == null:
		return []
	if raw is Array:
		var out: Array = []
		for r in raw:
			out.append(String(r))
		return out
	return [String(raw)]


func _recruit_unit(city_idx: int, unit_id: String) -> void:
	# Voller Ressourcen-Preis aus units.json (M4 Teil 2): T6/T7 kosten
	# neben Gold auch Edel-Ressourcen (z.B. Engel 3500G + 1 Edelstein).
	var cost: Dictionary = UnitType.cost_dict_of(unit_id)
	if not _purse.can_afford(cost):
		_set_status("Es fehlt: %s" % _purse.missing_text(cost))
		return
	var city: Dictionary = _cities[city_idx]
	# Sicherheit: nur Einheiten der Stadt-Fraktion erlaubt. Falls ein
	# alter Button-Bind auf eine fremde Einheit verweist, abbrechen.
	if int(UnitType.faction_of(unit_id)) != int(city["faction"]):
		return
	var built: Array = city["buildings"]
	var req: String = UnitType.building_for(unit_id)
	if not built.has(req):
		return
	# Pool: leer = abwarten bis die Tagesration den naechsten Stack liefert.
	var pools: Dictionary = city.get("pools", {}) as Dictionary
	if int(pools.get(unit_id, 0)) <= 0:
		_set_status("Kein Nachschub")
		return
	# Steht der Held in der Stadt, bekommt er die Einheit. Sonst wandert
	# sie in die Garnison und verteidigt die Stadt - Fernverwaltung gibt
	# es ja schon (eigene Stadt aus der Ferne antippen).
	var hero: Hero = _hero_in_city(city)
	if hero != null:
		# Stack-Limit: neuen Typ nur rein, wenn noch Slot frei ist.
		# Bestehende Stacks koennen immer aufstocken.
		if not hero.can_add_unit(unit_id):
			_set_status("Armee voll - höchstens %d Truppenarten" % Hero.MAX_ARMY_SLOTS)
			return
		_purse.pay(cost)
		hero.add_units(unit_id, 1)
		_set_status("Rekrutiert: +1 %s" % UnitType.name_of(unit_id))
	else:
		_purse.pay(cost)
		var gar: Dictionary = city.get("garrison_army", {}) as Dictionary
		Garrison.add(gar, unit_id, 1)
		city["garrison_army"] = gar
		_set_status("In die Garnison: +1 %s" % UnitType.name_of(unit_id))
	Sound.play("recruit")
	pools[unit_id] = int(pools[unit_id]) - 1
	city["pools"] = pools
	_update_labels()
	_show_city(city_idx)


# Einheiten zwischen Held und Stadt-Garnison verschieben (CityScreen-
# Panel). to_city = true: vom Helden in die Stadt.
func _move_garrison(city_idx: int, unit_id: String, to_city: bool, all: bool) -> void:
	if city_idx < 0 or city_idx >= _cities.size():
		return
	var city: Dictionary = _cities[city_idx]
	var hero: Hero = _hero_in_city(city)
	if hero == null:
		_set_status("Held muss in der Stadt stehen")
		return
	var gar: Dictionary = city.get("garrison_army", {}) as Dictionary
	# Beide Richtungen ueber DEN Umschlag-Trichter (Garrison.transfer, It.
	# 44): er zaehlt richtig ab und respektiert das Slot-Limit der
	# Zielseite. Die Garnison hat keins (max_slots 0), der Held hat sechs.
	#
	# Vorher stand die Buchung hier zweimal von Hand, und der Armee-Tausch
	# zwischen zwei Helden waere eine DRITTE Kopie geworden.
	if to_city:
		var n: int = Garrison.transfer(hero.army, gar, unit_id,
			hero.count_of(unit_id) if all else 1, 0)
		if n <= 0:
			return
		_set_status("%d %s in die Stadt" % [n, UnitType.name_of(unit_id)])
	else:
		var n2: int = Garrison.transfer(gar, hero.army, unit_id,
			int(gar.get(unit_id, 0)) if all else 1, Hero.MAX_ARMY_SLOTS)
		if n2 <= 0:
			# Kein Platz mehr: das ist der haeufige Grund, also sagen.
			if not hero.can_add_unit(unit_id):
				_set_status("Armee voll - höchstens %d Truppenarten" % Hero.MAX_ARMY_SLOTS)
			return
		_set_status("%d %s zum Helden" % [n2, UnitType.name_of(unit_id)])
	city["garrison_army"] = gar
	_update_labels()
	_show_city(city_idx)


func _building_by_id(bid: String) -> Dictionary:
	for b in BUILDINGS:
		if String(b["id"]) == bid:
			return b
	return {}


func _enemy_economy_for(idx: int) -> void:
	# Gegner spielt nach den gleichen Regeln wie der Spieler: Einkommen pro
	# eigener Stadt (+Markt), max_mp mit Spaeher. Danach Ausgaben nach
	# Prioritaet: Militaergebaeude -> Markt/Spaeher -> Mauer -> Zitadelle.
	# Sobald keine Prioritaets-Gebaeude mehr affordable sind, wird Ueberschuss
	# in Rekruten gesteckt - aus dem Pool der Stadt, auf der die KI steht.
	# Wachturm/Kapelle bringen dem Gegner (noch) nichts, daher ignoriert.
	if idx < 0 or idx >= _enemies.size():
		return
	var e: Dictionary = _enemies[idx]
	var eh: Hero = e["hero"] as Hero
	# Ohne Held laeuft die Wirtschaft weiter, in die Schatzkammer (It. 94).
	var purse: Wallet = eh.wallet if eh != null else _ai_treasury(e)
	var oid: int = int(e["owner_id"])
	var owned: int = 0
	var markt: int = 0
	for c in _cities:
		if int(c["owner"]) != oid:
			continue
		owned += 1
		if (c["buildings"] as Array).has("markt"):
			markt += 1
	var e_mine_income: int = 0
	for obj in _objects:
		if int(obj["kind"]) == OBJECT_MINE and int(obj.get("owner", OWNER_NEUTRAL)) == oid:
			var eres: String = String(obj.get("resource", "gold"))
			if eres == "gold":
				e_mine_income += int(obj["gold"])
			else:
				purse.add(eres, int(obj["gold"]))
	purse.add("gold", owned * CITY_INCOME + markt * INCOME_MARKT + e_mine_income)
	_ai_homeless(idx, owned)
	eh = e["hero"] as Hero
	if eh == null:
		if owned == 0:
			return
		_ai_trade(oid, purse, AI_KEEP_RAW)
		_ai_hold_home(oid, purse)
		eh = _ai_hire_hero(e)
		if eh == null:
			return
	# Fertigkeiten und Kapelle zaehlen wie beim Spieler (It. 98).
	purse.add("gold", Skills.estates_gold(eh.skills))
	_ai_gain_xp(idx, KAPELLE_XP_PER_TURN * _buildings_of(oid, "kapelle"))
	eh.mana = clampi(int(eh.mana) + MANA_REGEN_PER_DAY + Skills.mana_regen(eh.skills),
		0, Spells.max_mana(int(eh.knowledge)))
	if _rests_in_guild(eh, oid):
		eh.mana = Spells.max_mana(int(eh.knowledge))
	_recalc_max_mp_of(eh, oid)
	_ai_spend(idx)


# Ohne Stadt laeuft fuer einen Gegner dieselbe Frist wie fuer den Spieler
# (It. 114). Danach geben seine Leute auf - vorher musste man den letzten
# Helden irgendwo auf der Karte suchen.
func _ai_homeless(idx: int, owned: int) -> void:
	var e: Dictionary = _enemies[idx]
	if owned > 0 or e["hero"] == null:
		e["no_city_since"] = -1
		return
	if int(e.get("no_city_since", -1)) < 0:
		e["no_city_since"] = _turn_number
	elif _turn_number - int(e["no_city_since"]) >= LOSS_GRACE_DAYS:
		_ai_hero_falls(idx)
		_turn_rumor = "%s gibt auf: %d Tage ohne Stadt." % [
			FACTION_NAMES[int(e["primary_faction"])], LOSS_GRACE_DAYS]


# Die Stadt, die am meisten Truppen hat oder hergibt.
func _ai_best_city(oid: int) -> Dictionary:
	var best: Dictionary = {}
	var most: int = -1
	for c in _cities:
		if int(c["owner"]) != oid:
			continue
		var worth: int = _threat_gold(c.get("garrison_army", {}) as Dictionary)
		var pools: Dictionary = c.get("pools", {}) as Dictionary
		for uid in pools.keys():
			if (c["buildings"] as Array).has(UnitType.building_for(String(uid))):
				worth += UnitType.cost_of(String(uid)) * int(pools[uid])
		if worth > most:
			most = worth
			best = c
	return best


# Kein Held da: die beste Stadt bewaffnen (It. 114). Diese Truppen uebernimmt
# der naechste Held - und bis dahin steht dort etwas, das sich wehrt.
func _ai_hold_home(oid: int, purse: Wallet) -> void:
	var home: Dictionary = _ai_best_city(oid)
	if home.is_empty():
		return
	for bid in ["kaserne", "markt", "schmiede"]:
		var bdef: Dictionary = _building_by_id(bid)
		var bl: Array = home["buildings"]
		if bl.has(bid) or not purse.can_afford(bdef["cost"]) \
				or (bid == "schmiede" and _ai_unsold(oid) > 0):
			continue
		if _requires_list(bdef).all(func(r) -> bool: return bl.has(r)):
			bl.append(bid)
			_prime_pool_for_building(home, bid)
			purse.pay(bdef["cost"])
	_ai_arm_city(home, purse, AI_HOME_FORCE)


# Truppen aus dem Vorrat dieser Stadt in ihre Garnison, teure zuerst, bis sie
# `want` Goldwert hat.
func _ai_arm_city(c: Dictionary, purse: Wallet, want: int) -> void:
	var gar: Dictionary = c.get("garrison_army", {}) as Dictionary
	while _threat_gold(gar) < want and _ai_arm_one(c, purse):
		pass


func _ai_arm_one(c: Dictionary, purse: Wallet) -> bool:
	var gar: Dictionary = c.get("garrison_army", {}) as Dictionary
	var pools: Dictionary = c.get("pools", {}) as Dictionary
	var ids: Array = UnitType.recruitable_ids_for_faction(int(c["faction"]))
	ids.reverse()
	for uid in ids:
		var u: String = String(uid)
		var cost: Dictionary = UnitType.cost_dict_of(u)
		if int(pools.get(u, 0)) <= 0 or not purse.can_afford(cost) \
				or not (c["buildings"] as Array).has(UnitType.building_for(u)):
			continue
		purse.pay(cost)
		Garrison.add(gar, u, 1)
		pools[u] = int(pools[u]) - 1
		c["garrison_army"] = gar
		c["pools"] = pools
		return true
	return false


# Ein neuer Held uebernimmt die Truppen der Stadt - bis auf eine Wache aus
# den billigsten Leuten.
func _ai_take_garrison(eh: Hero, city: Dictionary) -> void:
	var gar: Dictionary = city.get("garrison_army", {}) as Dictionary
	var ids: Array = gar.keys()
	ids.sort_custom(func(a, b) -> bool: return UnitType.cost_of(String(a)) > UnitType.cost_of(String(b)))
	var keep: int = _threat_gold(gar) * _ai_level("guard") / 100
	for uid in ids:
		var u: String = String(uid)
		var spare: int = (_threat_gold(gar) - keep) / maxi(1, UnitType.cost_of(u))
		if spare > 0:
			Garrison.transfer(gar, eh.army, u, mini(spare, int(gar[u])), Hero.MAX_ARMY_SLOTS)
	city["garrison_army"] = gar


# Sammelt dieser Held noch?
func _ai_mustering(idx: int) -> bool:
	var e: Dictionary = _enemies[idx]
	var eh: Hero = e["hero"] as Hero
	var until: int = int(e.get("muster_until", -1))
	if until < 0 or eh == null:
		return false
	var ci: int = _city_at(eh.position)
	var strongest: int = int(e.get("player_last_seen_army", 0))
	# Auch die Rivalen (It. 115): in der zweiten Partie mit Protokoll lief ein
	# neuer Held dreimal einem doppelt so starken Nachbarn vor die Fuesse.
	for rid in (e.get("rivals_seen", {}) as Dictionary).keys():
		var ri: int = _ai_index_for_owner(int(rid))
		if ri >= 0 and _enemies[ri]["hero"] != null:
			strongest = maxi(strongest, _hero_power(_enemies[ri]["hero"] as Hero, int(rid)))
	var need: int = maxi(AI_MUSTER_MIN, strongest * AI_MUSTER_PCT / 100)
	if _turn_number >= until or ci < 0 or int(_cities[ci]["owner"]) != int(e["owner_id"]) \
			or _hero_power(eh, int(e["owner_id"])) >= need:
		e["muster_until"] = -1
		return false
	return true


# Felder, auf denen ihn bis morgen jemand Staerkeres erreicht: Feld -> dessen
# Kampfkraft. Nur wen er SIEHT.
func _ai_danger(idx: int, mine: int) -> Dictionary:
	var out: Dictionary = {}
	var e: Dictionary = _enemies[idx]
	var foes: Array = []
	for h in _heroes:
		foes.append([h, _hero_power(h as Hero, OWNER_HERO), _keys])
	if _turn_number >= _ai_level("truce"):
		for oi in range(_enemies.size()):
			if oi != idx and _enemies[oi]["hero"] != null:
				foes.append([_enemies[oi]["hero"], _hero_power(_enemies[oi]["hero"] as Hero,
					int(_enemies[oi]["owner_id"])), _enemies[oi].get("keys", [])])
	var solid: Dictionary = _solid_cells()
	for f in foes:
		var fh: Hero = f[0]
		if int(f[1]) * 100 < mine * (100 + AI_FEAR_PCT) \
				or _fog_get(e["fog"], fh.position) != FOG_VISIBLE:
			continue
		var reach: Dictionary = _dijkstra(fh.position, false, Skills.pathfinding_tier(fh.skills), {}, solid,
			f[2] as Array)
		for cell in reach.keys():
			if int(reach[cell]) <= int(fh.max_mp):
				out[cell] = maxi(int(out.get(cell, 0)), int(f[1]))
	return out


# Ausgaben einer KI. Gebaut wird aus der Ferne, wie beim Spieler (It. 96) -
# Truppen bekommt der HELD aber nur, wenn er in einer eigenen Stadt steht;
# ist er unterwegs, gehen sie in die Stadtwachen.
func _ai_level(key: String) -> int:
	return int(_level[key])


# Sechs Truppenarten sind das Hoechste. Ist das Heer voll und bietet die Stadt
# Besseres, geht die schwaechste in die Stadtwache (It. 116).
func _ai_make_room(eh: Hero, city: Dictionary) -> bool:
	var weak: String = _ai_weakest(eh)
	if eh.army.size() < Hero.MAX_ARMY_SLOTS or weak == "" \
			or _ai_best_offer(city, eh) * 2 <= UnitType.cost_of(weak) * eh.count_of(weak) * 3:
		return false
	var gar: Dictionary = city.get("garrison_army", {}) as Dictionary
	Garrison.transfer(eh.army, gar, weak, eh.count_of(weak), 0)
	city["garrison_army"] = gar
	return true


# Was die Stadtwache ueber ihr Soll hinaus hat, nimmt der Held mit - sonst
# staut sich das Gold statt im Beutel in den Mauern. Nur Arten, die er schon
# fuehrt.
func _ai_collect(eh: Hero, city: Dictionary) -> void:
	var gar: Dictionary = city.get("garrison_army", {}) as Dictionary
	var spare: int = _threat_gold(gar) - _threat_gold(eh.army) * _ai_level("guard") / 100
	for uid in gar.keys():
		var u: String = String(uid)
		var n: int = mini(int(gar[uid]), spare / maxi(1, UnitType.cost_of(u)))
		if n > 0 and eh.army.has(u):
			spare -= UnitType.cost_of(u) * Garrison.transfer(gar, eh.army, u, n, 0)
	city["garrison_army"] = gar


func _ai_weakest(eh: Hero) -> String:
	var out: String = ""
	var least: int = 1 << 30
	for uid in eh.army.keys():
		var worth: int = UnitType.cost_of(String(uid)) * int(eh.army[uid])
		if worth < least:
			least = worth
			out = String(uid)
	return out


# Goldwert der besten Truppe hier, die er noch nicht hat und bezahlen kann.
func _ai_best_offer(city: Dictionary, eh: Hero) -> int:
	var best: int = 0
	var pools: Dictionary = city.get("pools", {}) as Dictionary
	for uid in pools.keys():
		var u: String = String(uid)
		if eh.army.has(u) or not (city["buildings"] as Array).has(UnitType.building_for(u)) \
				or not eh.wallet.can_afford(UnitType.cost_dict_of(u)):
			continue
		best = maxi(best, mini(UnitType.cost_of(u) * int(pools[uid]), int(eh.gold)))
	return best


func _ai_spend(idx: int) -> void:
	var e: Dictionary = _enemies[idx]
	var eh: Hero = e["hero"] as Hero
	if eh == null:
		return
	var oid: int = int(e["owner_id"])
	_ai_trade(oid, eh.wallet, AI_KEEP_RAW)
	var current_city: Dictionary = {}
	for c in _cities:
		if int(c["owner"]) == oid and Vector2i(c["pos"]) == eh.position:
			current_city = c
			break
	if not current_city.is_empty() and int(e.get("muster_until", -1)) >= 0:
		_ai_take_garrison(eh, current_city)
	var smart: bool = bool(_level["spends"])
	if smart and not current_city.is_empty():
		_ai_collect(eh, current_city)
	var priority: Array = ["kaserne", "markt", "schmiede", "reiterei", "spaeher", "gilde", "mauer", "zitadelle"]
	var guard: int = 0
	var spent: bool = true
	while spent and guard < (600 if smart else 24):
		guard += 1
		spent = false
		for bid in priority:
			var bdef: Dictionary = _building_by_id(bid)
			if bdef.is_empty():
				continue
			var bcost: Dictionary = bdef["cost"]
			if not eh.wallet.can_afford(bcost):
				continue
			if AI_LUXURY.has(bid) and int(eh.gold) - int(bcost.get("gold", 0)) < AI_LUXURY_RESERVE:
				continue
			if AI_MORE_TROOPS.has(bid) and _ai_unsold(oid) > AI_TROOP_STOCK:
				continue
			var reqs: Array = _requires_list(bdef)
			for c in _cities:
				if int(c["owner"]) != oid:
					continue
				var bl: Array = c["buildings"]
				if bl.has(bid):
					continue
				var reqs_ok: bool = true
				for req in reqs:
					if not bl.has(req):
						reqs_ok = false
						break
				if not reqs_ok:
					continue
				bl.append(bid)
				_prime_pool_for_building(c, bid)
				eh.wallet.pay(bcost)
				spent = true
				break
			if spent:
				break
		if spent:
			continue
		if current_city.is_empty():
			_ai_buy_guards(oid, eh)
			return
		_ai_study(e, eh, current_city)
		# Keine Prioritaets-Gebaeude mehr affordable: Ueberschuss in Rekruten
		# stecken. Ab recruit_idx wird vorwaerts der ERSTE kaufbare Slot
		# gesucht (Gebaeude gebaut, Pool > 0, Ressourcen im Wallet, Slot in
		# der Armee frei) - Index wandert hinter den Kauf. Frueher blieb die
		# Rotation auf einem blockierten Slot stehen; seit T6/T7 Edel-
		# Ressourcen kosten (die die KI mangels Markt-Tausch evtl. nie
		# bekommt), waere das ein dauerhafter Rekrutierungs-Stopp.
		# Truppen der STADT, wie beim Spieler (It. 94). Vorher kaufte die KI
		# nur in Staedten der eigenen Fraktion - in jeder eroberten blieb
		# sie mit voller Kasse sitzen.
		var f_order: Array = UnitType.recruitable_ids_for_faction(
			int(current_city["faction"]))
		if f_order.is_empty():
			continue
		var ri: int = int(e["recruit_idx"])
		var bl_here: Array = current_city["buildings"]
		var cpools: Dictionary = current_city.get("pools", {}) as Dictionary
		for off in range(f_order.size()):
			var slot: int = (ri + off) % f_order.size()
			var next_uid: String = String(f_order[slot])
			if not bl_here.has(UnitType.building_for(next_uid)):
				continue
			if int(cpools.get(next_uid, 0)) <= 0:
				continue
			var next_cost: Dictionary = UnitType.cost_dict_of(next_uid)
			if not eh.wallet.can_afford(next_cost):
				continue
			if not eh.can_add_unit(next_uid):
				continue
			eh.wallet.pay(next_cost)
			eh.add_units(next_uid, 1)
			cpools[next_uid] = int(cpools[next_uid]) - 1
			current_city["pools"] = cpools
			e["recruit_idx"] = (slot + 1) % f_order.size()
			spent = true
			break
		if not spent and smart:
			spent = _ai_make_room(eh, current_city)


# Die KI lernt in ihrer Gilde nach denselben Regeln wie der Spieler und baut
# sie aus, wenn danach noch Geld fuer Truppen bleibt (It. 100).
func _ai_study(e: Dictionary, eh: Hero, city: Dictionary) -> void:
	var lv: int = Guild.level_of(city)
	if lv <= 0:
		return
	var cost: Dictionary = Guild.upgrade_cost(lv)
	if not cost.is_empty() and eh.wallet.can_afford(cost) \
			and int(eh.gold) - int(cost.get("gold", 0)) >= AI_LUXURY_RESERVE:
		eh.wallet.pay(cost)
		city["guild_level"] = lv + 1
	_guild_teach(eh, city, int(e["primary_faction"]))


# Was sie nicht braucht, verkauft die KI am Markt - zu den Kursen des
# Spielers und nur, wenn sie einen Markt hat (It. 99). Vorher sass sie ohne
# Held auf 49 Holz und 47 Erz und konnte sich keinen neuen leisten.
func _ai_trade(oid: int, purse: Wallet, keep: Dictionary) -> void:
	if _buildings_of(oid, "markt") <= 0:
		return
	for res in MARKET_SELL.keys():
		var over: int = purse.get_amount(String(res)) - int(keep.get(res, keep["rare"]))
		if over > 0 and purse.pay({String(res): over}):
			purse.add("gold", over * int(MARKET_SELL[res]))


# Goldwert der Truppen, die in ihren Staedten zum Kauf bereitstehen. Liegt
# dort mehr, als sie bezahlen kann, sind weitere Kasernen verschenktes Gold.
func _ai_unsold(oid: int) -> int:
	var worth: int = 0
	for c in _cities:
		if int(c["owner"]) != oid:
			continue
		var pools: Dictionary = c.get("pools", {}) as Dictionary
		for uid in pools.keys():
			if (c["buildings"] as Array).has(UnitType.building_for(String(uid))):
				worth += UnitType.cost_of(String(uid)) * int(pools[uid])
	return worth


# Wachen fuer die Staedte dieser KI, solange ihr Held unterwegs ist (It. 96).
# Vorher stand JEDE Gegnerstadt leer: ihr Held nahm alles mit, und der Spieler
# lief ohne Kampf hinein. Gekauft wird aus dem Vorrat der Stadt, zum vollen
# Preis, reihum ueber die Staedte - teure Truppen zuerst, sie halten laenger.
func _ai_buy_guards(oid: int, eh: Hero) -> void:
	var want: int = _threat_gold(eh.army) * _ai_level("guard") / 100
	# Mehr Gold, als der Held ausgeben kann: dann in die Waelle.
	if bool(_level["spends"]) and int(eh.gold) > AI_RICH:
		want *= 2
	var bought: bool = true
	while bought:
		bought = false
		for c in _cities:
			if int(c["owner"]) != oid:
				continue
			if _threat_gold(c.get("garrison_army", {}) as Dictionary) < want \
					and _ai_arm_one(c, eh.wallet):
				bought = true


# Schatzkammer einer KI ohne Held. Fehlt sie (alter Spielstand), ist sie leer.
func _ai_treasury(e: Dictionary) -> Wallet:
	if not (e.get("treasury") is Wallet):
		e["treasury"] = Wallet.new()
	return e["treasury"] as Wallet


# Ein KI-Held faellt. Sein Geld bleibt der KI, wie beim Spieler, dessen
# Beutel auch keinem Helden gehoert.
func _ai_hero_falls(idx: int) -> void:
	if idx < 0 or idx >= _enemies.size():
		return
	var e: Dictionary = _enemies[idx]
	var eh: Hero = e["hero"] as Hero
	if eh != null:
		e["treasury"] = eh.wallet
		GLog.line("KI %s: Held fällt bei %d,%d" % [_log_party(int(e["owner_id"])),
			eh.position.x, eh.position.y])
	e["hero"] = null


# Neuer Held nach einem Verlust, zu den Preisen des Spielers (It. 94). Vorher
# war eine KI mit dem ersten verlorenen Kampf fuer den Rest der Partie tot -
# oft schon in Woche 1. Ohne Stadt oder Geld: null.
func _ai_hire_hero(e: Dictionary) -> Hero:
	var purse: Wallet = _ai_treasury(e)
	if not purse.can_afford(HERO_HIRE_COST):
		_ai_trade(int(e["owner_id"]), purse, AI_KEEP_BROKE)
	if not purse.can_afford(HERO_HIRE_COST):
		return null
	var home: Dictionary = _ai_best_city(int(e["owner_id"]))
	for c in ([home] if not home.is_empty() else []) + _cities:
		var p: Vector2i = Vector2i(c["pos"])
		if int(c["owner"]) != int(e["owner_id"]) or _hero_index_at(p) >= 0:
			continue
		var taken: bool = false
		for oe in _enemies:
			var oh: Hero = oe["hero"] as Hero
			if oh != null and oh.position == p:
				taken = true
		if taken:
			continue
		purse.pay(HERO_HIRE_COST)
		var h := Hero.new(p, ENEMY_BASE_MP)
		h.wallet = purse
		h.add_units(UnitType.starter_id_for_faction(int(c["faction"])), HERO_HIRE_UNITS)
		h.mana = Spells.max_mana(int(h.knowledge))
		e["hero"] = h
		e["treasury"] = null
		e["muster_until"] = _turn_number + AI_MUSTER_DAYS
		GLog.line("KI %s: neuer Held bei %d,%d" % [_log_party(int(e["owner_id"])), p.x, p.y])
		return h
	return null


# Goldwert der Truppen, die dieser Held hier und jetzt kaufen koennte.
func _ai_supply(city: Dictionary, eh: Hero) -> int:
	var worth: int = 0
	var pools: Dictionary = city.get("pools", {}) as Dictionary
	for uid in pools.keys():
		var u: String = String(uid)
		if int(pools[uid]) > 0 and eh.can_add_unit(u) \
				and eh.wallet.can_afford(UnitType.cost_dict_of(u)):
			worth += UnitType.cost_of(u) * int(pools[uid])
	if bool(_level["spends"]) and eh.army.size() >= Hero.MAX_ARMY_SLOTS:
		worth = maxi(worth, _ai_best_offer(city, eh))
	return mini(worth, int(eh.gold))


# Darf dieser Gegner den Spieler noch nicht angreifen?
func _at_grace(e: Dictionary) -> bool:
	return _turn_number < AI_GRACE_DAYS and not bool(e.get("provoked", false))


# Der Spieler greift Held oder Stadt dieses Gegners an.
func _provoke(owner_id: int) -> void:
	var i: int = _ai_index_for_owner(owner_id)
	if i >= 0:
		_enemies[i]["provoked"] = true


# Felder, an denen dieser KI-Held nicht vorbeikommt: zu starke Monster (seit
# It. 113 alle, vorher nur Passwaechter) und Helden, gegen die er verloere (It. 94). Vorher kannte nur der einzelne
# Schritt diese Grenzen, die Zielwahl nicht: die KI peilte etwas HINTER dem
# Waechter an und stand dann bis zum Ende der Partie davor, oder lief in
# einen staerkeren Rivalen hinein.
func _ai_walls(idx: int) -> Dictionary:
	var out: Dictionary = {}
	# Ueberall zaehlt die Kampfkraft in Gold (It. 98), nicht mehr die
	# Kopfzahl: mit Koepfen schreckten 56 Goblins mehr ab als zehn Oger.
	var mine: int = _hero_power(_enemies[idx]["hero"] as Hero,
		int(_enemies[idx]["owner_id"]))
	for m in _monsters:
		if not AiPlan.beats(mine, _threat_gold_of_monster(m)):
			out[Vector2i(m["pos"])] = true
	for oi in range(_enemies.size()):
		var oh: Hero = _enemies[oi]["hero"] as Hero
		if oi != idx and oh != null and (_turn_number < _ai_level("truce") \
				or not AiPlan.beats(mine, _hero_power(oh, int(_enemies[oi]["owner_id"])),
					AI_HUNT_SAFETY_PCT)):
			out[oh.position] = true
	for sc in _spared_cities(idx):
		out[sc] = true
	# In der ersten Woche bleibt die LETZTE Stadt des Spielers tabu, auch fuer
	# einen Gegner, den er gereizt hat: sonst war an Tag 4 Schluss (It. 98).
	if _turn_number < AI_GRACE_DAYS:
		var own: Array = _cities.filter(func(c: Dictionary) -> bool:
			return int(c["owner"]) == OWNER_HERO)
		if own.size() == 1:
			out[Vector2i(own[0]["pos"])] = true
	for ph in _heroes:
		var h: Hero = ph as Hero
		if h != null and (_at_grace(_enemies[idx])
				or not AiPlan.beats(mine, _hero_power(h, OWNER_HERO), _ai_level("hunt"))):
			out[h.position] = true
	return out


# Letzte Staedte der Rivalen, die dieser Gegner noch verschont.
func _spared_cities(idx: int) -> Array:
	var out: Array = []
	if _turn_number >= AI_RIVAL_SPARE_DAYS:
		return out
	for oi in range(_enemies.size()):
		if oi == idx:
			continue
		var oid: int = int(_enemies[oi]["owner_id"])
		var theirs: Array = _cities.filter(func(c: Dictionary) -> bool:
			return int(c["owner"]) == oid)
		if theirs.size() == 1:
			out.append(Vector2i(theirs[0]["pos"]))
	return out


# Kampf eines Gegner-Helden ohne den Spieler: gegen Wachen, Monster und
# neutrale Staedte. false = zu stark, er laesst es. Verluste, Gold und
# Erfahrung wie bei einem Kampf des Spielers (It. 98) - bis dahin zog er
# einfach so viele Koepfe ab, wie die Wache hatte, und lernte nie dazu.
func _ai_fight(idx: int, foe: int) -> bool:
	if foe <= 0:
		return true
	var eh: Hero = _enemies[idx]["hero"] as Hero
	var mine: int = _hero_power(eh, int(_enemies[idx]["owner_id"]))
	if not AiPlan.beats(mine, foe, 0):
		return false
	eh.apply_proportional_losses(int(round(
		float(eh.total_count()) * AiPlan.loss_share(mine, foe))))
	_ai_gain_xp(idx, foe * XP_PER_STRENGTH / MONSTER_GOLD_PER_STRENGTH)
	return true


# Bonus-Gebaeude, die ein Gegner-Held nutzen kann (It. 98). Es gelten die
# Regeln des Spielers: einmalig ist einmalig, Muehlen zahlen je Woche.
const AI_BONUS_KINDS := [OBJECT_SHRINE_ATT, OBJECT_SHRINE_DEF, OBJECT_SHRINE_POWER,
	OBJECT_SHRINE_KNOW, OBJECT_LEARNING, OBJECT_WINDMILL, OBJECT_WATERMILL,
	OBJECT_ARENA, OBJECT_TREE]


func _ai_visit(idx: int, obj: Dictionary) -> void:
	var eh: Hero = _enemies[idx]["hero"] as Hero
	var kind: int = int(obj["kind"])
	if kind == OBJECT_KEYMASTER:
		var e: Dictionary = _enemies[idx]
		var mine: Array = (e.get("keys", []) as Array).duplicate()
		var col: String = String(obj.get("resource", ""))
		if not mine.has(col):
			mine.append(col)
			e["keys"] = mine
			GLog.line("KI %s holt den %sen Schlüssel" % [_log_party(int(e["owner_id"])), col])
		return
	if _bonus_spent(obj):
		return
	if MapObj.is_bank(kind):
		if not _ai_fight(idx, _threat_gold(_object_guard_army(obj))):
			return
		var spec: Dictionary = MapObj.BANKS[kind] as Dictionary
		obj["used"] = true
		obj["guard"] = 0
		eh.wallet.add("gold", int(spec["gold"]))
		eh.wallet.add_all(spec["res"] as Dictionary)
		if bool(spec["artifact"]):
			var p: Vector2i = obj["pos"]
			var art: String = Artifacts.pick(_mix_hash(
				p.x * 7919 + p.y * 104729 + _seed * 31 + kind * 13))
			if art == "" or eh.artifacts.has(art) or not eh.equip(art):
				eh.wallet.add("gold", TREASURE_GOLD_MAX)
		return
	match kind:
		OBJECT_WINDMILL:
			var y: Array = _windmill_yield(obj)
			obj["used_week"] = GameCalendar.week_total(_turn_number)
			eh.wallet.add(String(y[0]), int(y[1]))
		OBJECT_WATERMILL:
			obj["used_week"] = GameCalendar.week_total(_turn_number)
			eh.wallet.add("gold", MapObj.WATERMILL_GOLD)
		OBJECT_LEARNING:
			obj["used"] = true
			_ai_gain_xp(idx, LEARNING_XP)
		OBJECT_TREE:
			if eh.level < LEVEL_THRESHOLDS.size():
				obj["used"] = true
				_ai_gain_xp(idx, int(LEVEL_THRESHOLDS[eh.level]) - int(eh.xp))
		OBJECT_ARENA:
			obj["used"] = true
			eh.add_primary("attack" if eh.att_base <= eh.def_base else "defense",
				MapObj.ARENA_BONUS)
		_:
			obj["used"] = true
			eh.add_primary(String((SHRINE_STATS[kind] as Array)[0]), 1)


func _enemy_march(idx: int, new_day: bool = true) -> Callable:
	# Gegner-KI: waehlt das lohnendste Ziel (Weg minus Wert, It. 98) und
	# laeuft mit Gradienten-Abstieg so weit wie MP reichen. Monster sperren
	# den Weg nicht (monsters_block=false), damit sie nicht eingekesselt
	# wird; was sie unterwegs schlagen kann, schlaegt sie.
	# NUR DER MARSCH (It. 88). Der Weg steht danach in `_enemy_trail`;
	# zurueck kommt, was am Ziel passieren soll - ein leerer Callable, wenn
	# nichts wartet. So kann die Karte den Gegner erst laufen lassen und
	# DANN kaempfen oder einnehmen. Der Callable liefert false, wenn ein
	# Kampf-Overlay offen ist und die KI-Phase auf dessen Callback wartet.
	_enemy_trail = []
	_enemy_attacks = false
	if idx < 0 or idx >= _enemies.size():
		return Callable()
	var e: Dictionary = _enemies[idx]
	var eh: Hero = e["hero"] as Hero
	if eh == null:
		return Callable()
	var oid: int = int(e["owner_id"])
	var fog_e: Array = e["fog"]
	var pls_pos: Vector2i = e["player_last_seen_pos"]
	var pls_turn: int = int(e["player_last_seen_turn"])
	if new_day:
		eh.end_turn()
	# Vor der Zielauswahl Fog aktualisieren, damit die KI ihre eigene Sicht
	# kennt (sonst wuerde sie mit stale Fog aus der letzten Runde arbeiten).
	_recompute_fog_ai(idx)
	fog_e = e["fog"]
	pls_pos = e["player_last_seen_pos"]
	pls_turn = int(e["player_last_seen_turn"])
	_enemy_trail = [eh.position]
	var walls: Dictionary = _ai_walls(idx)
	var path_tier: int = Skills.pathfinding_tier(eh.skills)
	# Besetzte Felder wie beim Spieler. Monster und Helden, die sie schlagen
	# kann, kaempft sie dagegen frei.
	var solid: Dictionary = _solid_cells()
	for m in _monsters:
		if not walls.has(Vector2i(m["pos"])):
			solid.erase(Vector2i(m["pos"]))
	for oh_i in _enemies + _heroes:
		var ohx: Hero = (oh_i if oh_i is Hero else oh_i["hero"]) as Hero
		if ohx != null and not walls.has(ohx.position) and _city_at(ohx.position) < 0 \
				and _object_at(ohx.position) < 0:
			solid.erase(ohx.position)
	if _ai_mustering(idx):
		return Callable()
	var ecosts: Dictionary = _dijkstra(eh.position, false, path_tier, walls, solid,
		e.get("keys", []) as Array)
	# ZIELWAHL NACH WERT (It. 98): Weg minus Wert, das Kleinste gewinnt. Bis
	# dahin nahm die KI schlicht das naechste Ziel. Angepeilt wird nur, was
	# sie schon gesehen hat (Fog-Symmetrie) und auch schlagen kann - gerechnet
	# in Kampfkraft, mit denselben Zahlen, die der Spieler als Farbe sieht.
	var target_kind: String = ""
	var target_idx: int = -1
	var target_cost: int = -1
	var target_pos: Vector2i = eh.position
	var best_score: int = 1 << 30
	var mine: int = _hero_power(eh, oid)
	var grace: bool = _at_grace(e)
	var truce: bool = _turn_number < _ai_level("truce")
	var on_attack: bool = false
	var cands: Array = []
	for i in range(_cities.size()):
		var cowner: int = int(_cities[i]["owner"])
		if cowner == oid:
			continue
		var vs_player: bool = cowner == OWNER_HERO
		if (vs_player and grace) or (truce and _is_ai_owner(cowner)):
			continue
		var cp: Vector2i = _cities[i]["pos"]
		var held: int = _threat_gold(_cities[i].get("garrison_army", {}) as Dictionary)
		var in_city: int = _hero_index_at(cp) if vs_player else -1
		if in_city >= 0:
			held += _hero_power(_heroes[in_city] as Hero, OWNER_HERO)
		if not AiPlan.beats(mine, held,
				_ai_level("raid") if vs_player else AiPlan.FIGHT_MARGIN_PCT):
			continue
		cands.append(["city", i, cp,
			AiPlan.pull("city" if cowner == OWNER_NEUTRAL else "city_foe")
				+ (_ai_level("eager") if vs_player else 0)])
	for i in range(_objects.size()):
		var obj: Dictionary = _objects[i]
		var okind: int = int(obj["kind"])
		var oowner: int = int(obj.get("owner", OWNER_NEUTRAL))
		var tk: String = "treasure"
		var pull: int = AiPlan.pull("treasure")
		if okind == OBJECT_MINE:
			if oowner == oid or (truce and _is_ai_owner(oowner)):
				continue
			tk = "mine"
			pull = AiPlan.pull("mine")
		elif okind == OBJECT_KEYMASTER:
			# Jede Partei holt sich ihren Schluessel selbst, wie in Heroes.
			if (e.get("keys", []) as Array).has(String(obj.get("resource", ""))):
				continue
			tk = "bonus"
			pull = AiPlan.pull("key")
		elif AI_BONUS_KINDS.has(okind) or MapObj.is_bank(okind):
			if _bonus_spent(obj) or Vector2i(obj["pos"]) == eh.position:
				continue
			tk = "bonus"
			pull = AiPlan.pull("bank" if MapObj.is_bank(okind) else "bonus")
		elif okind != OBJECT_TREASURE and okind != OBJECT_PILE and not MapObj.is_pickup(okind):
			continue
		if not AiPlan.beats(mine, _threat_gold(_object_guard_army(obj))):
			continue
		cands.append([tk, i, Vector2i(obj["pos"]), pull])
	for i in range(_monsters.size()):
		if AiPlan.beats(mine, _threat_gold_of_monster(_monsters[i])):
			cands.append(["monster", i, Vector2i(_monsters[i]["pos"]), AiPlan.pull("monster")])
	# Helden-Jagd auf Spieler und Rivalen, solange die Sichtung frisch ist und
	# der Vorsprung reicht (sonst joggt die KI in jeden staerkeren hinein).
	if _hero != null and not grace and pls_pos.x >= 0 \
			and (_turn_number - pls_turn) < FOG_ROT_TURNS \
			and AiPlan.beats(mine, int(e.get("player_last_seen_army", _player_gold_power())),
				_ai_level("hunt")):
		cands.append(["hero", -1, pls_pos, AiPlan.pull("hero") + _ai_level("eager")])
	var rs_hunt: Dictionary = e.get("rivals_seen", {})
	for rid_key in rs_hunt.keys():
		var entry: Dictionary = rs_hunt[rid_key]
		if truce or (_turn_number - int(entry["turn"])) >= FOG_ROT_TURNS:
			continue
		# Rival muss noch leben, um ueberhaupt angreifbar zu sein.
		var ri: int = _ai_index_for_owner(int(rid_key))
		var rh_live: Hero = _enemies[ri]["hero"] as Hero if ri >= 0 else null
		if rh_live != null and AiPlan.beats(mine, _hero_power(rh_live, int(rid_key)),
				AI_HUNT_SAFETY_PCT):
			cands.append(["hero", -1, Vector2i(entry["pos"]), AiPlan.pull("hero")])
	# Nachschub: eine eigene Stadt, in der sich der Einkauf lohnt. Verdoppelt
	# er die Armee, geht er vor jede Beute.
	for i in range(_cities.size()):
		if int(_cities[i]["owner"]) != oid or Vector2i(_cities[i]["pos"]) == eh.position:
			continue
		var supply: int = _ai_supply(_cities[i], eh)
		if supply >= maxi(AI_RESUPPLY_GOLD, _threat_gold(eh.army) / 3):
			cands.append(["home", i, Vector2i(_cities[i]["pos"]),
				AiPlan.pull("home") * (3 if supply >= _threat_gold(eh.army) else 1)])
	var danger: Dictionary = _ai_danger(idx, mine)
	for cand in cands:
		var cpos: Vector2i = cand[2]
		if not ecosts.has(cpos) or _fog_get(fog_e, cpos) == FOG_HIDDEN:
			continue
		# Nicht dorthin, wo ihn ein Staerkerer morgen einholt.
		if danger.has(cpos) and String(cand[0]) != "home":
			continue
		var score: int = int(ecosts[cpos]) - int(cand[3])
		if score < best_score:
			best_score = score
			target_kind = String(cand[0])
			target_idx = int(cand[1])
			target_pos = cpos
			target_cost = int(ecosts[cpos])
	# Steht der gejagte Held in seiner Stadt, ist das eine Belagerung.
	if target_kind == "hero":
		var hc_i: int = _city_at(target_pos)
		if hc_i >= 0 and int(_cities[hc_i]["owner"]) == OWNER_HERO:
			on_attack = true
			target_kind = "city"
			target_idx = hc_i
	# Defensives Override: jede eigene Stadt in Manhattan-Reichweite
	# AI_THREAT_RADIUS eines aktuell sichtbaren feindlichen Helden
	# (Spieler oder rivalisierende KI) zaehlt als bedroht. Reagiert die
	# KI, laeuft ihr Held zur naechstgelegenen bedrohten Stadt, statt
	# weiter zu looten. Hat Vorrang vor Raid, Hunt und Home - defensive
	# Entscheidungen sind im Free-for-All die teuersten Fehler (Stadt
	# verloren = oft Spielentscheidung).
	var defend_i: int = -1
	var defend_cost: int = -1
	var defend_pos: Vector2i = eh.position
	for i in range(_cities.size()):
		if int(_cities[i]["owner"]) != oid:
			continue
		var cp_d: Vector2i = _cities[i]["pos"]
		if not ecosts.has(cp_d):
			continue
		var is_threatened: bool = false
		if _hero != null and _fog_get(fog_e, _hero.position) == FOG_VISIBLE:
			var dph: int = abs(_hero.position.x - cp_d.x) + abs(_hero.position.y - cp_d.y)
			if dph <= AI_THREAT_RADIUS:
				is_threatened = true
		if not is_threatened and not truce:
			for oi in range(_enemies.size()):
				if oi == idx:
					continue
				var ohd: Hero = _enemies[oi]["hero"] as Hero
				if ohd == null:
					continue
				if _fog_get(fog_e, ohd.position) != FOG_VISIBLE:
					continue
				var dpo: int = abs(ohd.position.x - cp_d.x) + abs(ohd.position.y - cp_d.y)
				if dpo <= AI_THREAT_RADIUS:
					is_threatened = true
					break
		if not is_threatened:
			continue
		var cd: int = int(ecosts[cp_d])
		if defend_cost < 0 or cd < defend_cost:
			defend_i = i
			defend_cost = cd
			defend_pos = cp_d
	# Wer den Bedroher schlagen kann, greift an, statt in der Stadt zu warten
	# (It. 96): `hero` und `on_attack` sind nur gesetzt, wenn er stark genug ist.
	if defend_i >= 0 and target_kind != "hero" and not on_attack:
		target_kind = "defend"
		target_idx = defend_i
		target_cost = defend_cost
		target_pos = defend_pos
	# Ein Staerkerer ist in Reichweite: heim, hinter die Stadtwache. Von den
	# Staedten, die er heute noch erreicht, die am besten bewachte.
	if danger.has(eh.position) and target_kind != "hero" and not on_attack:
		var safest: int = -1
		for i in range(_cities.size()):
			var sp: Vector2i = Vector2i(_cities[i]["pos"])
			if int(_cities[i]["owner"]) != oid or not ecosts.has(sp) or int(ecosts[sp]) > eh.mp:
				continue
			var held_by: int = _threat_gold(_cities[i].get("garrison_army", {}) as Dictionary)
			if (_cities[i]["buildings"] as Array).has("mauer"):
				held_by += mine / 3
			if held_by > safest:
				safest = held_by
				target_kind = "defend"
				target_idx = i
				target_cost = int(ecosts[sp])
				target_pos = sp
	# Fallback-Exploration: nichts bekannt -> naechstgelegenes Hidden-Feld
	# ansteuern, damit die KI aktiv erkundet und nicht passiv in der
	# Startzone bleibt.
	if target_cost < 0:
		var best_ex: int = -1
		var best_ep: Vector2i = eh.position
		for p in ecosts.keys():
			var pv: Vector2i = p
			if _fog_get(fog_e, pv) != FOG_HIDDEN or solid.has(pv) or danger.has(pv):
				continue
			var pc: int = int(ecosts[pv])
			if best_ex < 0 or pc < best_ex:
				best_ex = pc
				best_ep = pv
		if best_ex < 0:
			return Callable()
		target_kind = "explore"
		target_idx = -1
		target_cost = best_ex
		target_pos = best_ep
	if target_cost < 0:
		return Callable()
	# Derselbe Weg, den die Kosten meinen - und wie beim Spieler nie durch ein
	# besetztes Feld (It. 113).
	var tiles: Array = _map["tiles"]
	var way: Array = Move.path_from_costs(ecosts, eh.position, target_pos, tiles,
		MAP_WIDTH, path_tier, solid)
	# Reicht der Tag nicht bis ans Ziel, haelt er auf dem letzten Feld, das kein
	# Staerkerer bis morgen erreicht.
	var last: int = 0
	var spent: int = 0
	for k in range(1, way.size()):
		spent += Move.step_cost(int(tiles[way[k].y * MAP_WIDTH + way[k].x]), path_tier)
		if spent > eh.mp:
			break
		if k == way.size() - 1 or not danger.has(way[k]):
			last = k
	for k in range(1, last + 1):
		var best_next: Vector2i = way[k]
		var best_step: int = Move.step_cost(
			int(tiles[best_next.y * MAP_WIDTH + best_next.x]), path_tier)
		# Monster am Weg: ist sie stark genug, kaempft sie es frei, mit
		# Verlusten, Gold und Erfahrung (It. 98). An einem zu starken kommt sie
		# nicht vorbei.
		var mg: int = _monster_at(best_next)
		if mg >= 0:
			var mthreat: int = _threat_gold_of_monster(_monsters[mg])
			if AiPlan.beats(_hero_power(eh, oid), mthreat) and _ai_fight(idx, mthreat):
				_monsters.remove_at(mg)
				eh.gold += MONSTER_VICTORY_GOLD
			else:
				break
		# Spieler-Held auf dem naechsten Schritt: Pflicht-Kampf via
		# Taktik-Overlay. Der Aufruf oeffnet ein modales Overlay, das der
		# Spieler selbst ausspielt. Wir suspendieren die KI-Phase bis
		# zum Callback (return false -> _advance_ai_phase legt eine
		# Pause ein und wird von _on_ai_attack_result fortgesetzt).
		# JEDER Held des Spielers, nicht nur der ausgewaehlte (It. 94) - durch
		# die anderen lief die KI bisher hindurch. Steht er in der Stadt, die
		# das Ziel ist, wird es eine Belagerung (_enemy_arrive).
		var met: int = _hero_index_at(best_next)
		if met >= 0 and not (target_kind == "city" and best_next == target_pos):
			var battle_terrain: int = int(tiles[best_next.y * MAP_WIDTH + best_next.x])
			var ai_total: int = eh.total_count()
			var next_idx: int = idx + 1
			# allow_flee=true seit It. 42 - DER Kampf, der vorher Pflicht war.
			_enemy_attacks = true
			return func() -> bool:
				_active_hero = met
				_open_battle("Gegner-Held", ai_total, true, battle_terrain, func(r: Dictionary) -> void:
					_on_ai_attack_result(r, idx, next_idx)
				, _foe_ctx(idx))
				return false
		# Gegner-Held einer anderen KI auf dem naechsten Schritt: Auto-
		# Resolve-Kampf (kein Overlay, Spieler ist nicht beteiligt).
		# Sieger = hoehere Kampfkraft (It. 98, vorher Kopfzahl); er nimmt
		# Verluste nach Vorsprung hin, Verlierer ist weg.
		# Gleichstand: Angreifer (diese KI) verliert (deterministischer
		# Tiebreaker, damit der Verteidiger einen Vorteil hat).
		var other_idx: int = -1
		for oi in range(_enemies.size()):
			if oi == idx:
				continue
			var oh: Hero = _enemies[oi]["hero"] as Hero
			if oh != null and oh.position == best_next:
				other_idx = oi
				break
		if other_idx >= 0:
			var other_hero: Hero = _enemies[other_idx]["hero"] as Hero
			var att_total: int = _hero_power(eh, oid)
			var def_total: int = _hero_power(other_hero, int(_enemies[other_idx]["owner_id"]))
			if att_total > def_total:
				_ai_fight(idx, def_total)
				eh.gold += ENEMY_DEFEAT_GOLD
				_ai_hero_falls(other_idx)
				eh.position = best_next
				_enemy_trail.append(best_next)
				eh.mp -= best_step
			else:
				_ai_fight(other_idx, att_total)
				other_hero.gold += ENEMY_DEFEAT_GOLD
				_ai_hero_falls(idx)
				return Callable()
			continue
		eh.position = best_next
		_enemy_trail.append(best_next)
		eh.mp -= best_step
	if eh.position != target_pos:
		return Callable()
	if target_kind == "city":
		var tcity: Dictionary = _cities[target_idx]
		_enemy_attacks = int(tcity.get("owner", OWNER_NEUTRAL)) == OWNER_HERO \
			and (not Garrison.is_empty(tcity.get("garrison_army", {}) as Dictionary)
				or _hero_index_at(target_pos) >= 0)
	return _enemy_arrive.bind(idx, target_kind, target_idx, target_pos)


# Was der Gegner am Ziel tut. true = Zug fertig, false = Kampf-Overlay offen.
func _enemy_arrive(idx: int, target_kind: String, target_idx: int,
		target_pos: Vector2i) -> bool:
	var e: Dictionary = _enemies[idx]
	var eh: Hero = e["hero"] as Hero
	if eh == null:
		return true
	var oid: int = int(e["owner_id"])
	var tiles: Array = _map["tiles"]
	# Ziel erreicht? Einnehmen/Einsammeln je nach Ziel-Art. KI hat keinen
	# Kampfkraft-Bonus, nur ihre Armee zaehlt. Wenn die Wache zu stark ist,
	# bleibt die KI einfach stehen und versucht es spaeter nochmal.
	if eh.position == target_pos:
		if target_kind == "city":
			var tc: Dictionary = _cities[target_idx]
			var gar: Dictionary = tc.get("garrison_army", {}) as Dictionary
			# Eigene Stadt MIT Verteidigern: der SPIELER spielt den
			# Verteidigungskampf selbst aus - hinter seiner Mauer, mit
			# Pfeilturm und Verteidiger-Bonus. Gleiches Muster wie der
			# Pflicht-Kampf gegen den Spieler-Helden: Overlay auf,
			# return false suspendiert die KI-Phase, der Callback setzt
			# sie fort.
			if int(tc.get("owner", OWNER_NEUTRAL)) == OWNER_HERO \
					and (not Garrison.is_empty(gar) or _hero_index_at(target_pos) >= 0):
				var terr_def: int = int(tiles[target_pos.y * MAP_WIDTH + target_pos.x])
				var sctx_def: Dictionary = _siege_ctx_for(tc)
				# Verteidiger = Garnison, plus Held wenn er in der Stadt steht.
				var def_army: Dictionary = gar.duplicate()
				# JEDER eigene Held in der Stadt verteidigt mit (M13b) -
				# vorher wurde nur der AKTIVE geprueft, ein zweiter Held in
				# derselben Stadt haette tatenlos zugesehen und waere bei
				# Verlust der Stadt trotzdem verschont geblieben.
				var def_hero_idx: int = _hero_index_at(target_pos)
				var hero_in_city: bool = def_hero_idx >= 0
				if hero_in_city:
					var dh: Hero = _heroes[def_hero_idx] as Hero
					for hk in dh.army.keys():
						Garrison.add(def_army, String(hk), int(dh.army[hk]))
				sctx_def["player_army"] = def_army
				# Fuer die Totenerweckung: nur wenn der Held selbst
				# mitkaempft, bekommt er die Skelette.
				sctx_def["hero_present"] = hero_in_city
				# Der Belagerer kaempft mit seinen ECHTEN Einheiten, nicht
				# mit einer aus der Kopfzahl synthetisierten Truppe.
				sctx_def.merge(_foe_ctx(idx))
				var c_idx: int = target_idx
				var ai_idx: int = idx
				var nxt: int = idx + 1
				_open_battle("Belagerer", eh.total_count(), false, terr_def,
					func(r: Dictionary) -> void:
						_on_city_defense_result(r, c_idx, ai_idx, nxt, def_hero_idx)
				, sctx_def)
				return false
			# Fremde/neutrale Stadt oder leere eigene Stadt: wie bisher ohne
			# Overlay (der Spieler ist nicht beteiligt).
			if not _ai_fight(idx, _threat_gold(gar)):
				return true
			# Der Spieler soll mitbekommen, dass sie sich bekriegen (It. 99).
			if _is_ai_owner(int(tc.get("owner", OWNER_NEUTRAL))):
				_turn_rumor = "Gegner unter sich: Stadt %s hat den Besitzer gewechselt." \
					% FACTION_NAMES[int(tc["faction"])]
			if int(tc.get("owner", OWNER_NEUTRAL)) == OWNER_HERO:
				_turn_alarm = "Stadt %s verloren - sie stand ohne Wache da!" \
					% FACTION_NAMES[int(tc["faction"])]
			GLog.line("KI %s nimmt Stadt %d,%d (vorher %s, Wache %s)" % [_log_party(oid),
				target_pos.x, target_pos.y, _log_party(int(tc.get("owner", OWNER_NEUTRAL))),
				Garrison.summary(gar)])
			tc["owner"] = oid
			tc["garrison_army"] = {}
		elif target_kind == "mine":
			var obj: Dictionary = _objects[target_idx]
			if not _ai_fight(idx, _threat_gold(_object_guard_army(obj))):
				return true
			obj["guard"] = 0
			obj["owner"] = oid
		elif target_kind == "bonus":
			_ai_visit(idx, _objects[target_idx])
		elif target_kind == "treasure":
			# Deckt Schatzkisten UND Ressourcen-Haufen ab (target_kind ist
			# fuer alles ausser Minen "treasure").
			var obj2: Dictionary = _objects[target_idx]
			if not _ai_fight(idx, _threat_gold(_object_guard_army(obj2))):
				return true
			var tres: String = String(obj2.get("resource", "gold"))
			var ai_art: String = _chest_artifact(obj2)
			if int(obj2["kind"]) == OBJECT_ARTIFACT:
				ai_art = tres
			elif int(obj2["kind"]) == OBJECT_CAMPFIRE:
				eh.wallet.add(tres, int(obj2.get("amount", 0)))
			if ai_art != "" and not eh.artifacts.has(ai_art):
				# Dieselbe Truhe gibt der KI dasselbe wie dem Spieler (It.
				# 52): das Artefakt, nicht dessen Gold. Vorher nahm die KI
				# aus jeder Truhe Gold - ein Viertel der Truhen gab ihr
				# damit mehr als dem Spieler. Seit It. 98 fliessen die Werte
				# des KI-Helden in den Kampf ein, das Artefakt wirkt also.
				eh.equip(ai_art)
			elif int(obj2["kind"]) == OBJECT_PILE and tres != "gold":
				eh.wallet.add(tres, int(obj2["gold"]))
			else:
				eh.gold += int(obj2["gold"])
			_objects.remove_at(target_idx)
	return true


func _check_defeat() -> void:
	# Niederlage bei Stadtverlust - aber MIT SCHONFRIST (It. 38).
	#
	# Vorher war der Verlust der letzten Stadt sofortiges Spielende, auch
	# mit lebendem Helden und voller Armee. Der Durchspiel-Test hat genau
	# das produziert: die KI lief in die leere Startstadt (der Spieler hatte
	# alle Truppen beim Helden), und das Spiel war in Zug 13 vorbei, obwohl
	# der Held unversehrt daneben stand und eine Stadt zurueckerobern
	# konnte.
	#
	# HoMM3 macht es anders und das ist die Vorlage: ohne Stadt laeuft eine
	# Frist von sieben Tagen. Erobert man in der Zeit eine Stadt, geht es
	# weiter. Ist der Held gefallen, gilt weiterhin sofortige Niederlage -
	# das entscheidet _on_battle_defeat.
	if _cities.size() == 0:
		return
	var player_cities: int = 0
	var ai_cities: int = 0
	for c in _cities:
		var ow: int = int(c["owner"])
		if ow == OWNER_HERO:
			player_cities += 1
		elif ow >= OWNER_AI_MIN:
			ai_cities += 1
	if player_cities > 0 or ai_cities <= 0:
		# Stadt (wieder) da: Frist zurueck auf Anfang.
		_no_city_since = -1
		return
	# Kein Held mehr UND keine Stadt: das ist endgueltig. Ein Held ohne
	# Truppen zaehlt weiter - er kann eine leere Stadt einnehmen, und genau
	# dafuer ist die Schonfrist da (M13b; vorher galt `total_count() <= 0`
	# als "kein Held", was einen Helden ohne Armee sofort verloren gab).
	if _heroes.is_empty():
		_lose_now()
		return
	if _no_city_since < 0:
		_no_city_since = _turn_number
		_set_combat("Letzte Stadt verloren! %d Tage, um eine zu erobern."
			% LOSS_GRACE_DAYS)
		return
	if _turn_number - _no_city_since >= LOSS_GRACE_DAYS:
		_lose_now()


func _lose_now() -> void:
	if _game_lost:
		return
	_game_lost = true
	SaveLib.delete_autosave()
	_show_defeat_panel()


# Restliche Schonfrist in Tagen, oder -1 wenn keine laeuft. Fuer die
# Kopfzeile - eine laufende Frist MUSS sichtbar sein.
func _grace_left() -> int:
	if _no_city_since < 0:
		return -1
	return maxi(0, LOSS_GRACE_DAYS - (_turn_number - _no_city_since))


func _show_defeat_panel() -> void:
	GLog.line("#### NIEDERLAGE an Tag %d" % _day_num())
	_log_day()
	Sound.play("defeat")
	if _victory_panel == null:
		return
	if _victory_title != null:
		_victory_title.text = "NIEDERLAGE"
		_victory_title.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
	var vb := _victory_panel.get_node_or_null("VB") as VBoxContainer
	if vb != null:
		(vb.get_node("Sub") as Label).text = "Du hast alles verloren"
		var stats := vb.get_node_or_null("Stats") as Label
		if stats != null:
			stats.text = _hero_stats_text()
	_victory_panel.visible = true


func _on_end_turn() -> void:
	GLog.line("-- Tag %d beendet" % _day_num())
	_hide_info()
	# Gebaeude-Effekte pro eigener Stadt:
	#   Spaeher  -> max_mp hoch
	#   Markt    -> Gold-Einkommen hoch
	#   Kaserne/Schmiede/Reiterei -> taeglich Pool auffuellen (Bresenham)
	#   Wachturm -> +1 Kampfkraft (via _combat_bonus() dauerhaft)
	#   Kapelle  -> +10 XP pro Tag, kann Level-Up ausloesen
	# Level-Up-Bonus: pro Level (ueber 1) zusaetzlich +1 max_mp.
	var owned := 0
	var markt_count := 0
	var kapelle_count := 0
	for city in _cities:
		if int(city["owner"]) == OWNER_HERO:
			owned += 1
			var bl: Array = city["buildings"]
			if bl.has("markt"):
				markt_count += 1
			if bl.has("kapelle"):
				kapelle_count += 1
	_recalc_max_mp()
	_regen_mana()
	# Bewegungspunkte aller Helden zuruecksetzen (M13a).
	for h in _heroes:
		(h as Hero).end_turn()
	# Goldminen im Besitz: +MINE_GOLD_PER_TURN pro Mine (bereits als
	# obj["gold"] hinterlegt, damit spaeter Minen unterschiedlichen
	# Ertrag haben koennen, ohne dass sich die Rechnung aendert).
	var mine_income: int = 0
	for obj in _objects:
		if int(obj["kind"]) == OBJECT_MINE and int(obj.get("owner", OWNER_NEUTRAL)) == OWNER_HERO:
			var mres: String = String(obj.get("resource", "gold"))
			if mres == "gold":
				mine_income += int(obj["gold"])
			else:
				# Nicht-Gold-Minen zahlen ihre Ressource direkt ins Wallet.
				_purse.add(mres, int(obj["gold"]))
	var income: int = owned * CITY_INCOME + markt_count * INCOME_MARKT + mine_income \
		+ Skills.estates_gold(_hero.skills)
	_purse.add("gold", income)
	var xp_gain: int = kapelle_count * KAPELLE_XP_PER_TURN
	if xp_gain > 0:
		_hero.xp += xp_gain
		if _check_level_up():
			_set_combat("Dein Held erreicht Stufe %d." % _hero.level)
	# Oekonomie-Snapshot fuer die Status-Zeile, falls die KI-Phase durch
	# einen Pflicht-Kampf suspendiert und erst im Callback finalisiert wird.
	_turn_income = income
	_turn_xp_gain = xp_gain
	_turn_owned = owned
	# Gegner-Zuege: pro KI erst Oekonomie (Einkommen, Gebaeude, Rekruten),
	# dann Bewegung. Reihenfolge entspricht dem Spieler-Flow. Die KIs
	# spielen in Reihenfolge ihrer Indizes, damit die Runden-Logik
	# deterministisch ist. Greift eine KI den Spieler an, suspendiert
	# _advance_ai_phase und wird vom Overlay-Callback fortgesetzt.
	_advance_ai_phase(0)


# Ein KI-Held macht am Tag so viel, wie seine Schritte hergeben (It. 96). Vorher
# war nach dem ersten Ziel Schluss: eine Truhe drei Felder weiter kostete ihn
# den ganzen Tag, waehrend der Spieler weiterlief. `leg` = wievieltes Ziel.
func _advance_ai_phase(start_idx: int, leg: int = 0) -> void:
	var ai_idx: int = start_idx
	while ai_idx < _enemies.size():
		if leg == 0:
			_enemy_economy_for(ai_idx)
		var walker: Hero = _enemies[ai_idx]["hero"] as Hero
		var arrive: Callable = _enemy_march(ai_idx, leg == 0)
		# Sieht der Spieler den Marsch, laeuft er erst ab; die Phase geht
		# danach in _enemy_landed weiter.
		if _enemy_walk(walker, int(_enemies[ai_idx]["owner_id"]),
				_enemy_landed.bind(arrive, ai_idx, leg)):
			return
		if arrive.is_valid() and not bool(arrive.call()):
			return
		if _game_lost:
			break
		if _ai_goes_on(ai_idx, arrive, leg):
			leg += 1
		else:
			ai_idx += 1
			leg = 0
	_finalize_turn()


# Am Ziel angekommen und noch Schritte uebrig? Dann erst einkaufen, falls er
# in einer eigenen Stadt steht, und weiter zum naechsten Ziel. Wer sich nicht
# bewegt hat, bleibt stehen (verteidigt oder kommt an seinem Ziel nicht vorbei).
func _ai_goes_on(ai_idx: int, arrive: Callable, leg: int) -> bool:
	var eh: Hero = _enemies[ai_idx]["hero"] as Hero
	if eh == null or not arrive.is_valid() or _enemy_trail.size() < 2:
		return false
	_ai_spend(ai_idx)
	return eh.mp >= Move.UNIT and leg + 1 < AI_LEGS_PER_DAY


# Steht ein SICHTBARER Gegner nahe an einer eigenen Stadt, die ihm nicht
# standhielte? Dann soll der Spieler es wissen, bevor sie faellt.
func _city_warning() -> String:
	for c in _cities:
		if int(c["owner"]) != OWNER_HERO:
			continue
		var p: Vector2i = Vector2i(c["pos"])
		var own: int = _threat_gold(c.get("garrison_army", {}) as Dictionary)
		var hi: int = _hero_index_at(p)
		if hi >= 0:
			own += _hero_power(_heroes[hi] as Hero, OWNER_HERO)
		for e in _enemies:
			var eh: Hero = e["hero"] as Hero
			if eh == null or _fog_get(_fog_player, eh.position) != FOG_VISIBLE:
				continue
			var d: Vector2i = (eh.position - p).abs()
			if d.x + d.y <= CITY_ALARM_RADIUS and own < _hero_power(eh, int(e["owner_id"])):
				return "Gegner vor deiner Stadt %s - die Wache ist zu schwach!" \
					% FACTION_NAMES[int(c["faction"])]
	return ""


# Niemand soll am Ende die Karte absuchen (It. 114): die letzte Stadt der
# Gegner zeigen Kundschafter, und ein Held ohne Stadt gibt nach Ablauf der
# Frist auf (_ai_homeless).
func _last_foe_hint() -> String:
	var foes: Array = _cities.filter(func(c: Dictionary) -> bool:
		return _is_ai_owner(int(c["owner"])))
	if foes.size() == 1:
		var p: Vector2i = Vector2i(foes[0]["pos"])
		if _fog_get(_fog_player, p) != FOG_HIDDEN:
			return ""
		_fog_player[p.y * MAP_WIDTH + p.x] = FOG_EXPLORED
		return "Kundschafter haben die letzte gegnerische Stadt entdeckt: %s." \
			% FACTION_NAMES[int(foes[0]["faction"])]
	if foes.is_empty():
		for e in _enemies:
			if e["hero"] != null and int(e.get("no_city_since", -1)) >= 0:
				return "%s hat keine Stadt mehr und gibt in %d Tagen auf." % [
					FACTION_NAMES[int(e["primary_faction"])],
					maxi(1, LOSS_GRACE_DAYS - (_turn_number - int(e["no_city_since"])))]
	return ""


func _enemy_landed(arrive: Callable, ai_idx: int, leg: int) -> void:
	if arrive.is_valid() and not bool(arrive.call()):
		return
	if _game_lost:
		_finalize_turn()
	elif _ai_goes_on(ai_idx, arrive, leg):
		_advance_ai_phase(ai_idx, leg + 1)
	else:
		_advance_ai_phase(ai_idx + 1)


func _finalize_turn() -> void:
	var week_before: int = GameCalendar.week_total(_turn_number)
	_turn_number += 1
	# Wochenwechsel (M12): das Ereignis der NEUEN Woche gilt schon fuer den
	# Tagestick unten - _pool_cap_for zieht es aus _week_event(). Einmalige
	# Wirkungen (Ernte) muessen hier vorher laufen.
	var new_week: bool = GameCalendar.week_total(_turn_number) != week_before
	if new_week:
		_apply_week_event_start()
	# Tagestick: Pools aller Staedte bekommen ihre Tagesration (Bresenham
	# ueber 7 Tage). Pools stapeln sich, nichts verfaellt. _day_of_week()
	# bezieht sich auf den gerade begonnenen neuen Tag.
	_daily_pool_tick(_day_of_week())
	_recompute_fog_player()
	for i in range(_enemies.size()):
		_recompute_fog_ai(i)
	_recompute_costs()
	_request_redraw()
	_update_labels()
	# _turn_number wurde gerade erhoeht, entspricht also der Nummer des
	# gerade beendeten Tages (Tag 1 = erster Zug). _day_num() zeigt auf
	# den neuen, aktuellen Tag.
	if new_week:
		# Der Wochenwechsel ist die wichtigere Nachricht als die
		# Tagesbilanz - er bestimmt, was diese Woche wachsen wird.
		Sound.play("week_event")
		var ev: Dictionary = _week_event()
		_set_status("Neue Woche: %s" % String(ev.get("title", "")))
		_set_combat(String(ev.get("detail", "")))
	else:
		Sound.play("day_end")
		# Kurz halten: die Statuszeile ist auf dem Geraet nur rund 220 px
		# breit (die Info-Tafel daneben nimmt sich, was sie braucht). Tag
		# und Staedtezahl stehen ohnehin schon in der Tafel bzw. auf der
		# Karte - hier zaehlt die EINNAHME.
		_set_status("Tageseinnahme: %s" % _gain_text(_turn_income, _turn_xp_gain)
			if _turn_income > 0 or _turn_xp_gain > 0 else "Keine Tageseinnahme")
	# Verlust oder Gefahr geht vor jede andere Nachricht (It. 94).
	if _turn_alarm == "":
		_turn_alarm = _city_warning()
	if _turn_rumor == "":
		_turn_rumor = _last_foe_hint()
	if _turn_alarm == "":
		_turn_alarm = _turn_rumor
	_turn_rumor = ""
	if _turn_alarm != "":
		_set_combat(_turn_alarm)
	_turn_alarm = ""
	_check_defeat()
	# Nach der kompletten KI-Phase pruefen, ob die KIs sich gegenseitig
	# ausradiert haben und der Spieler dadurch schon gewonnen hat. Ohne
	# diesen Aufruf wird der Sieg nur getriggert, wenn der Spieler selbst
	# eine Stadt einnimmt oder einen KI-Held besiegt.
	_check_victory()
	# Autosave am Tagesende - der wichtigste Persistenz-Punkt. Nach Sieg/
	# Niederlage nicht mehr speichern (das Autosave wurde dort geloescht).
	if not _game_won and not _game_lost:
		SaveLib.write_save(_capture_state())
	_log_day()


# --- Spielprotokoll (It. 103) ----------------------------------------------
# Was der Spieler sieht, laeuft ueber _set_status/_set_combat mit. Hier steht,
# was er NICHT sieht: die Lage aller Parteien, einmal je Tag.

func _log_new_game() -> void:
	GLog.begin("Karte %d, Volk %s, %s" % [_seed, FACTION_NAMES[clampi(_player_faction, 0, 3)],
		AiPlan.level(_difficulty)["name"]])
	_log_day()


func _log_party(oid: int) -> String:
	if oid == OWNER_HERO:
		return "Spieler"
	for e in _enemies:
		if int(e["owner_id"]) == oid:
			return "%s(%d)" % [FACTION_NAMES[int(e.get("primary_faction", 1))], oid]
	return "niemand"


func _log_stacks(stacks: Array) -> String:
	var army: Dictionary = {}
	for st in stacks:
		Garrison.add(army, String(st["type"]), int(st["count"]))
	return "%s (Wert %d)" % [Garrison.summary(army), _threat_gold(army)]


func _log_day() -> void:
	if not GLog.is_on():
		return
	_map3d_rest()
	GLog.line("==== Tag %d: %s ====" % [_day_num(), _calendar_text()])
	var mine: Array = []
	for h in _heroes:
		mine.append(_log_hero(h as Hero, OWNER_HERO))
	_log_side(OWNER_HERO, _purse, mine)
	for e in _enemies:
		var eh: Hero = e["hero"] as Hero
		_log_side(int(e["owner_id"]), eh.wallet if eh != null else _ai_treasury(e),
			[_log_hero(eh, int(e["owner_id"]))] if eh != null else [])


func _log_hero(h: Hero, oid: int) -> String:
	return "Held St%d %d,%d A%d V%d Kraft %d [%s]" % [h.level, h.position.x, h.position.y,
		h.att, h.def, _hero_power(h, oid), Garrison.summary(h.army)]


func _log_side(oid: int, purse: Wallet, heroes: Array) -> void:
	var towns: Array = []
	for c in _cities:
		if int(c["owner"]) == oid:
			towns.append("%s %d,%d {%s} Wache %s" % [FACTION_NAMES[int(c["faction"])],
				c["pos"].x, c["pos"].y, ",".join(c["buildings"] as Array),
				Garrison.summary(c.get("garrison_army", {}) as Dictionary)])
	var mines: Dictionary = {}
	for o in _objects:
		if int(o["kind"]) == OBJECT_MINE and int(o.get("owner", OWNER_NEUTRAL)) == oid:
			var r: String = String(o.get("resource", "gold"))
			mines[r] = int(mines.get(r, 0)) + 1
	GLog.line("%s | %s | %s | %d Städte: %s | Minen %s" % [_log_party(oid),
		Wallet.cost_text(purse.to_dict()), "; ".join(heroes) if not heroes.is_empty() else "KEIN HELD",
		towns.size(), "; ".join(towns), str(mines) if not mines.is_empty() else "keine"])


func _on_ai_attack_result(result: Dictionary, ai_idx: int, next_idx: int) -> void:
	# Callback nach Pflicht-Kampf KI-greift-Spieler-an.
	# outcome == "defeat": Spieler gefallen, Spiel verloren.
	# outcome == "victory": Spieler gewinnt, die angreifende KI ist weg.
	# outcome == "flee"/"surrender": seit It. 42 moeglich - genau dieser
	# Kampf war vorher nicht ausschlagbar und hat in 3 von 6 Seeds des
	# Durchspiel-Tests das Spiel in Woche 1 beendet.
	var outcome: String = String(result.get("outcome", "flee"))
	if outcome == "flee" or outcome == "surrender":
		# Rueckzug schon erledigt. Die angreifende KI lebt weiter und
		# behaelt ihre Armee - aber die KI-PHASE MUSS WEITERLAUFEN, sonst
		# friert sie ein (It. 38).
		_advance_ai_phase(next_idx)
		return
	if outcome == "defeat":
		_apply_casualties(result)
		_update_labels()
		_on_battle_defeat()
		_resume_ai_after_defeat(next_idx)
		return
	# Sieg: Spieler nimmt Verluste hin, angreifende KI ist vernichtet.
	_apply_casualties(result)
	if ai_idx >= 0 and ai_idx < _enemies.size():
		_ai_hero_falls(ai_idx)
	_set_combat("Gegner-Held hat dich angegriffen und verloren")
	_update_labels()
	# Restliche KIs noch abarbeiten, dann normale Rundenfinalisierung.
	_advance_ai_phase(next_idx)


# Ein gefallener Held ist seit M13b/It. 81 nicht mehr das Spielende - dann
# MUSS die Runde weiterlaufen (It. 89). Vorher brach sie hier ab: die
# uebrigen Gegner setzten aus, der Tag wurde nicht gezaehlt und nicht
# gesichert, Einnahmen und Punkte hatte der Spieler aber schon.
func _resume_ai_after_defeat(next_idx: int) -> void:
	if not _game_lost:
		_advance_ai_phase(next_idx)


# Callback nach dem Verteidigungskampf um eine eigene Stadt.
# Der Spieler hat Garnison (+ Held, falls anwesend) gesteuert; die
# Ueberlebenden kommen aus result.player_remaining zurueck.
# hero_joined = der Held stand in der Stadt und hat mitgekaempft.
# `def_hero_idx` ist der Index des verteidigenden Helden in `_heroes`, oder
# -1 wenn nur die Garnison gekaempft hat (M13b). Vorher war das ein Bool und
# der Code griff auf `_hero` zu - mit mehreren Helden waere das der falsche.
func _on_city_defense_result(result: Dictionary, city_idx: int, ai_idx: int,
		next_idx: int, def_hero_idx: int) -> void:
	# Aus der eigenen Mauer flieht man nicht (HoMM3-Regel, allow_flee=false
	# an der Aufrufstelle). Der Riegel steht hier trotzdem: ein
	# durchgereichtes "flee" wuerde unten in den else-Zweig laufen und die
	# Stadt verlieren lassen.
	var oc_def: String = String(result.get("outcome", "defeat"))
	if oc_def == "flee" or oc_def == "surrender":
		_set_combat("Aus der eigenen Stadt gibt es keinen Rückzug")
		_advance_ai_phase(next_idx)
		return
	var hero_joined: bool = def_hero_idx >= 0 and def_hero_idx < _heroes.size()
	var def_hero: Hero = _heroes[def_hero_idx] as Hero if hero_joined else null
	var outcome: String = String(result.get("outcome", "defeat"))
	var remaining: Dictionary = SaveCodec.int_dict(result.get("player_remaining", {}))
	if city_idx < 0 or city_idx >= _cities.size():
		_advance_ai_phase(next_idx)
		return
	var city: Dictionary = _cities[city_idx]
	if outcome == "victory":
		# Stadt gehalten. Reste zurueckverteilen: der Held bekommt
		# zuerst, was er beigesteuert hatte, der Rest bleibt Garnison.
		var left: Dictionary = remaining.duplicate()
		if def_hero != null:
			var new_hero_army: Dictionary = {}
			for k in def_hero.army.keys():
				var uid: String = String(k)
				var take: int = min(int(def_hero.army[uid]), int(left.get(uid, 0)))
				if take > 0:
					new_hero_army[uid] = take
					Garrison.remove(left, uid, take)
			def_hero.army = new_hero_army
		city["garrison_army"] = left
		if ai_idx >= 0 and ai_idx < _enemies.size():
			# Der Belagerer verliert genau, was im Kampf gefallen ist -
			# ueberlebt etwas, zieht er geschwaecht ab.
			var att_left: Dictionary = SaveCodec.int_dict(result.get("enemy_remaining", {}))
			var ah: Hero = _enemies[ai_idx]["hero"] as Hero
			if ah == null or Garrison.is_empty(att_left):
				_ai_hero_falls(ai_idx)
			else:
				ah.army = att_left
		_set_combat("Stadt verteidigt! Garnison: %s" % Garrison.summary(left))
	else:
		# Stadt gefallen: Angreifer uebernimmt, Verteidiger sind weg.
		# Stand der Held mit in der Stadt, ist er ebenfalls gefallen -
		# dann ist das Spiel verloren (gleiche Regel wie im Feldkampf).
		city["garrison_army"] = {}
		if ai_idx >= 0 and ai_idx < _enemies.size():
			var att: Hero = _enemies[ai_idx]["hero"] as Hero
			if att != null:
				city["owner"] = int(_enemies[ai_idx]["owner_id"])
				# Der Angreifer behaelt genau seine Ueberlebenden.
				var left_att: Dictionary = SaveCodec.int_dict(
					result.get("enemy_remaining", {}))
				if Garrison.is_empty(left_att):
					_ai_hero_falls(ai_idx)
				else:
					att.army = left_att
		if hero_joined:
			_update_labels()
			# GENAU der Held, der in der Stadt stand, ist gefallen - nicht
			# zwangslaeufig der aktive (M13b).
			_on_battle_defeat(def_hero_idx)
			_resume_ai_after_defeat(next_idx)
			return
		_set_combat("Stadt verloren - Garnison gefallen")
	_update_labels()
	_request_redraw()
	_advance_ai_phase(next_idx)


# An dieser Stelle sass bis It. 46 "Neue Karte": ein Knopf, der das
# laufende Spiel OHNE Rueckfrage und ohne zu speichern durch `_start(seed
# + 1)` ersetzt hat. Ein Fehlgriff auf dem Handy kostete damit dreissig
# Zuege. Neue Spiele gehoeren ins Hauptmenue (dort mit Fraktions- und
# Seed-Wahl), und nach Sieg/Niederlage bieten die Panels es ohnehin an.
# Der Platz traegt jetzt die Anleitung - mitten im Spiel ist sie
# nuetzlicher als ein Neustart.
func _on_help() -> void:
	if _help_panel == null:
		_help_panel = ManualPanel.build(self, Manual.numbers(
			MAX_HEROES,
			int(HERO_HIRE_COST.get("gold", 0)),
			LOSS_GRACE_DAYS,
			Hero.MAX_ARMY_SLOTS,
			TBS.GRID_COLS, TBS.GRID_ROWS,
			Spells.CASTS_PER_ROUND), _before_log_copy)
	_help_panel.visible = true
	Sound.play("ui_tap")


func _on_back() -> void:
	_enemy_skip()
	# Einen laufenden Marsch zu Ende bringen, sonst ginge er verloren.
	if _walking and _walk_path[_walk_path.size() - 1] == _walk_target:
		_walk_finish()
	# ERST SICHERN. Vorher ging der Weg ins Hauptmenue ohne Speichern, und
	# alles seit dem letzten Tagesende war weg - auf einem Handy ist
	# "kurz rausgehen" der Normalfall, nicht die Ausnahme.
	_save_now()
	get_tree().change_scene_to_file.call_deferred("res://scenes/Main.tscn")


# Frischer Stand ins Protokoll, nicht der vom letzten Tagesende.
func _before_log_copy() -> void:
	_enemy_skip()
	_save_now()


# EIN Ort fuers Sichern. Nach Sieg oder Niederlage NICHT mehr speichern -
# dort ist der Spielstand absichtlich geloescht.
func _save_now() -> void:
	if _hero != null and not _game_won and not _game_lost:
		SaveLib.write_save(_capture_state())


# ====================== Save/Load (M1) ======================
# Snapshot-Pattern: die Karte selbst wird NICHT gespeichert - sie ist
# deterministische Funktion von _seed (MapGen). Save = Seed + Deltas.
# _restore_state nutzt _start(seed) als "Konstruktor" (baut Karte, UI,
# Fog-Arrays) und ueberschreibt danach die Zustands-Variablen.

func _capture_state() -> Dictionary:
	var cities_out: Array = []
	for c in _cities:
		var cd: Dictionary = c.duplicate(true)
		cd["pos"] = SaveCodec.v2i(c["pos"])
		cities_out.append(cd)
	var objects_out: Array = []
	for o in _objects:
		var od: Dictionary = o.duplicate(true)
		od["pos"] = SaveCodec.v2i(o["pos"])
		objects_out.append(od)
	var monsters_out: Array = []
	for m in _monsters:
		var md: Dictionary = m.duplicate(true)
		md["pos"] = SaveCodec.v2i(m["pos"])
		monsters_out.append(md)
	var enemies_out: Array = []
	for e in _enemies:
		var eh: Hero = e["hero"] as Hero
		var rivals_out: Dictionary = {}
		for rid in (e.get("rivals_seen", {}) as Dictionary).keys():
			var rv: Dictionary = e["rivals_seen"][rid]
			rivals_out[str(rid)] = {
				"pos": SaveCodec.v2i(rv["pos"]),
				"turn": int(rv["turn"]),
			}
		enemies_out.append({
			"hero": eh.to_dict() if eh != null else null,
			"owner_id": int(e["owner_id"]),
			"primary_faction": int(e.get("primary_faction", 1)),
			"provoked": bool(e.get("provoked", false)),
			"muster_until": int(e.get("muster_until", -1)),
			"no_city_since": int(e.get("no_city_since", -1)),
			"keys": (e.get("keys", []) as Array).duplicate(),
			"recruit_idx": int(e.get("recruit_idx", 0)),
			"fog": (e["fog"] as Array).duplicate(),
			"player_last_seen_pos": SaveCodec.v2i(e["player_last_seen_pos"]),
			"player_last_seen_turn": int(e["player_last_seen_turn"]),
			"player_last_seen_army": int(e.get("player_last_seen_army", 0)),
			"treasury": _ai_treasury(e).to_dict() if eh == null else {},
			"rivals_seen": rivals_out,
		})
	var seen_out: Array = []
	for s in _ai_seen_by_player:
		seen_out.append({"pos": SaveCodec.v2i(s["pos"]), "turn": int(s["turn"])})
	# Helden als LISTE plus aktiver Index und Spieler-Beutel (v5, M13a).
	# Der alte Schluessel "hero" wird nicht mehr geschrieben; alte
	# Spielstaende setzt SaveManager._migrate_4_to_5 um.
	var heroes_out: Array = []
	for h in _heroes:
		heroes_out.append((h as Hero).to_dict())
	return {
		"seed": _seed,
		"turn_number": _turn_number,
		"no_city_since": _no_city_since,
		"player_faction": _player_faction,
		"heroes": heroes_out,
		"active_hero": _active_hero,
		"purse": _purse.to_dict(),
		"cities": cities_out,
		"objects": objects_out,
		"monsters": monsters_out,
		"enemies": enemies_out,
		"ai_seen_by_player": seen_out,
		"fog_player": _fog_player.duplicate(),
		"rng_state": _rng.get_state_string(),
		# Paesse (It. 82). Fehlt "ridges", ist es ein Spielstand von vor
		# den Riegeln - der wird OHNE Riegel neu gebaut, sonst stuenden
		# Staedte und Helden ploetzlich im Gebirge.
		"ridges": _ridges_enabled,
		"difficulty": _difficulty,
		"ways": (_map.get("ways", {}) as Dictionary).keys(),
		"keys": _keys.duplicate(),
	}


func _restore_state(d: Dictionary) -> bool:
	# "heroes" ist die Form ab v5 (M13a); SaveManager.migrate hat einen
	# aelteren Spielstand vorher umgesetzt, hier kommt also immer die neue
	# Form an.
	if d.is_empty() or not d.has("seed") or not d.has("heroes"):
		return false
	# 1) Welt deterministisch neu bauen - danach stimmen Karte/UI/Arrays.
	_start(int(d["seed"]), -1, bool(d.get("ridges", false)))
	_keys = []
	for kc in (d.get("keys", []) as Array):
		_keys.append(String(kc))
	# 2) Zustand ueberschreiben.
	_turn_number = int(d.get("turn_number", 0))
	_no_city_since = int(d.get("no_city_since", -1))
	_player_faction = int(d.get("player_faction", 1))
	_heroes.clear()
	for hd in (d["heroes"] as Array):
		_heroes.append(Hero.from_dict(hd as Dictionary))
	if _heroes.is_empty():
		return false
	_active_hero = clampi(int(d.get("active_hero", 0)), 0, _heroes.size() - 1)
	_purse = Wallet.from_dict(d.get("purse", {}))
	_cities.clear()
	for cd in d.get("cities", []):
		var c: Dictionary = (cd as Dictionary).duplicate(true)
		c["pos"] = SaveCodec.to_v2i(c["pos"])
		# JSON-Floats -> ints fuer bekannte Zahlfelder.
		c["faction"] = int(c.get("faction", 0))
		c["owner"] = int(c.get("owner", -1))
		c["garrison_army"] = SaveCodec.int_dict(c.get("garrison_army", {}))
		c.erase("garrison")   # v2-Rest, migrate() hat ihn schon umgesetzt
		c["pools"] = SaveCodec.int_dict(c.get("pools", {}))
		if c.has("guild_level"):
			c["guild_level"] = int(c["guild_level"])
		_cities.append(c)
	_objects.clear()
	for od in d.get("objects", []):
		var o: Dictionary = (od as Dictionary).duplicate(true)
		o["pos"] = SaveCodec.to_v2i(o["pos"])
		o["kind"] = int(o.get("kind", 0))
		o["owner"] = int(o.get("owner", -1))
		o["guard"] = int(o.get("guard", 0))
		o["gold"] = int(o.get("gold", 0))
		# JSON kennt nur Kommazahlen - ganzzahlige Felder zurueck auf int,
		# sonst ist der Zustand nach dem Laden nicht mehr derselbe.
		for ik in ["amount", "used_turn", "used_week", "pool", "pool_week", "pair", "quest"]:
			if o.has(ik):
				o[ik] = int(o[ik])
		if o.has("guard_army"):
			o["guard_army"] = SaveCodec.int_dict(o["guard_army"])
		_objects.append(o)
	_monsters.clear()
	for md in d.get("monsters", []):
		var m: Dictionary = (md as Dictionary).duplicate(true)
		m["pos"] = SaveCodec.to_v2i(m["pos"])
		m["strength"] = int(m.get("strength", 1))
		_monsters.append(m)
	_enemies.clear()
	for ed in d.get("enemies", []):
		var e: Dictionary = ed as Dictionary
		var rivals_in: Dictionary = {}
		for rk in (e.get("rivals_seen", {}) as Dictionary).keys():
			var rv: Dictionary = e["rivals_seen"][rk]
			rivals_in[int(rk)] = {
				"pos": SaveCodec.to_v2i(rv["pos"]),
				"turn": int(rv["turn"]),
			}
		_enemies.append({
			"hero": Hero.from_dict(e["hero"]) if e.get("hero") != null else null,
			"owner_id": int(e["owner_id"]),
			"primary_faction": int(e.get("primary_faction", 1)),
			"provoked": bool(e.get("provoked", false)),
			"muster_until": int(e.get("muster_until", -1)),
			"no_city_since": int(e.get("no_city_since", -1)),
			"keys": (e.get("keys", []) as Array).duplicate(),
			"recruit_idx": int(e.get("recruit_idx", 0)),
			"fog": SaveCodec.int_array(e.get("fog", [])),
			"player_last_seen_pos": SaveCodec.to_v2i(e.get("player_last_seen_pos")),
			"player_last_seen_turn": int(e.get("player_last_seen_turn", -1)),
			"player_last_seen_army": int(e.get("player_last_seen_army", 0)),
			"treasury": Wallet.from_dict(e.get("treasury", {})),
			"rivals_seen": rivals_in,
		})
	_ai_seen_by_player.clear()
	for sd in d.get("ai_seen_by_player", []):
		_ai_seen_by_player.append({
			"pos": SaveCodec.to_v2i((sd as Dictionary).get("pos")),
			"turn": int((sd as Dictionary).get("turn", -1)),
		})
	_fog_player = SaveCodec.int_array(d.get("fog_player", []))
	_rng.set_state_string(String(d.get("rng_state", "")))
	_game_won = false
	_game_lost = false
	# 3) Abgeleitetes neu berechnen + zeichnen.
	_difficulty = int(d.get("difficulty", 0))
	_restore_ways(d.get("ways"))
	_recompute_fog_player()
	for i in range(_enemies.size()):
		_recompute_fog_ai(i)
	_recompute_costs()
	_update_labels()
	# _start hat auf den Startplatz gezielt, der Held steht woanders.
	if _hero != null:
		_center_view_on(_hero.position)
	_request_redraw()
	_set_status("Spielstand geladen - Tag %d" % _day_num())
	return true


# Android/iOS: App wird pausiert oder geschlossen -> sofort sichern.
# NOTIFICATION_APPLICATION_PAUSED kommt beim Backgrounding (Home-Button),
# WM_CLOSE_REQUEST beim regulaeren Beenden.
func _notification(what: int) -> void:
	# Wechselt die App mitten in einer Geste, kommt das Loslassen nie an.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touch_reset()
	# Nicht mitten in der Gegnerphase sichern: die Einnahmen sind schon
	# gebucht, der Tag aber noch nicht gezaehlt.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_enemy_skip()
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_now()
