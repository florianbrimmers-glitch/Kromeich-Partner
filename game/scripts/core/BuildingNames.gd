extends RefCounted
# Gebaeudenamen je Volk (It. 99). Die Kennungen und Wirkungen bleiben ueberall
# gleich, nur der Name wechselt: ein Friedhof ruft Skelette, keine Kaserne.
#
# Kein class_name: laeuft ueber preload (Android-Regel).

# Reihenfolge wie WorldMapScreen.FACTION_NAMES:
# Waldvolk, Menschen, Totenreich, Orks.
const NAMES := {
	"kaserne":   ["Waldlager", "Kaserne", "Friedhof", "Goblinlager"],
	"schmiede":  ["Pegasushorst", "Schmiede", "Gruft", "Ogerhütte"],
	"reiterei":  ["Einhornhain", "Reiterei", "Lich-Turm", "Zyklopenhöhle"],
	"zitadelle": ["Wyrmhort", "Zitadelle", "Drachengruft", "Behemothfels"],
	"markt":     ["Waldmarkt", "Markt", "Schwarzmarkt", "Beutemarkt"],
	"spaeher":   ["Baumwacht", "Späher", "Krähennest", "Wolfspfad"],
	"wachturm":  ["Elfenturm", "Wachturm", "Knochenturm", "Kriegsturm"],
	"kapelle":   ["Mondschrein", "Kapelle", "Dunkler Altar", "Ahnentotem"],
	"gilde":     ["Druidenzirkel", "Magiergilde", "Hexenturm", "Schamanenzelt"],
	"mauer":     ["Dornenwall", "Stadtmauer", "Knochenwall", "Palisade"],
}


static func of(bid: String, faction: int, fallback: String = "") -> String:
	var row: Array = NAMES.get(bid, []) as Array
	if faction < 0 or faction >= row.size():
		return fallback if fallback != "" else bid.capitalize()
	return String(row[faction])


# Die Bauliste einer Stadt mit den Namen ihres Volkes.
static func apply(defs: Array, faction: int) -> Array:
	var out: Array = []
	for d in defs:
		var c: Dictionary = (d as Dictionary).duplicate()
		c["name"] = of(String(c["id"]), faction, String(c.get("name", "")))
		out.append(c)
	return out
