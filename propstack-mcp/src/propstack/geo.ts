// Geokoordinaten (Entscheidung Florian, 16.10.: mit dem Trick aus dem Notion-Feld-Mapping einbauen).
// Notion-Korrektur 34: lat haftet sofort; lng haftet oft erst nach gerundeten Vorwerten → lng in Stufen
// schreiben (1, 2, 3, 4 Nachkommastellen, dann exakt). Kontrolle nur über den Einzel-GET – der expand-Kanal
// liefert danach veraltete Zwischenwerte.
// Quelle der Koordinaten: angegeben > vom Projekt (gleiche Adresse) > von Propstack selbst ermittelt >
// Nominatim (OpenStreetMap), wie im Team-Ablauf.
//
// Korrektur 09.11.2026: Die Regel „ohne Hausnummer nicht setzen“ beruhte auf einem falschen Vergleich.
// OpenStreetMap liefert für „Am Scheid, 56204 Hillscheid“ 50.4109/7.6809; die in der Propstack-UI aus dem
// Adress-Dropdown gezogenen Koordinaten derselben Adresse sind 50.4109821/7.6811256 (≈ 15 m). Falsch waren
// die Koordinaten des Vergleichsobjekts. Straßengenaue Treffer werden deshalb gesetzt und als solche gemeldet.

export interface Coordinates {
	lat: number;
	lng: number;
}

export interface CoordinateResult {
	lat?: number;
	lng?: number;
	source: "angegeben" | "Projekt" | "Propstack" | "OpenStreetMap" | "keine";
	precision?: string;
	verified: boolean;
	note?: string;
}

// Der exakte Längengrad kommt bei Propstack teils verzögert an. Live 10.11., Projekt 613378: nach zwei
// Durchgängen und auch 35 s später stand im Einzel-GET noch die vierstellige Stufe 7.6886; Stunden später –
// ohne weiteren Schreibzugriff – der exakte Wert 7.688554. Gespeichert wird also exakt, nur das Gegenlesen
// hinkt. (Die Erklärung aus v0.9.5, Propstack speichere nur vier Stellen, war falsch.) Darauf zu warten
// sprengt einen Tool-Aufruf. Vier Stellen sind rund 7 m – für die Lage einer Halle richtig. Als gesetzt gilt
// deshalb alles innerhalb von 0,0001°; das Ergebnis sagt dazu, dass noch der Zwischenwert zu lesen war.
const TOLERANCE = 0.0001; // ≈ 7 m (Länge) bzw. 11 m (Breite)
const EXACT = 0.00002; // ≈ 2 m
export const ROUNDED_NOTE =
	"Beim Gegenlesen stand noch der auf vier Nachkommastellen gerundete Zwischenwert (Abweichung unter 10 m). Der exakte Wert kommt bei Propstack teils verzögert an.";

export function close(a: unknown, b: number): boolean {
	return typeof a === "number" && Number.isFinite(a) && Math.abs(a - b) <= TOLERANCE;
}

export function coordsOf(raw: Record<string, unknown> | undefined): Partial<Coordinates> {
	const num = (v: unknown) => (typeof v === "number" ? v : typeof v === "string" && v.trim() ? Number(v) : undefined);
	const lat = num(raw?.lat);
	const lng = num(raw?.lng);
	return { lat: Number.isFinite(lat) ? lat : undefined, lng: Number.isFinite(lng) ? lng : undefined };
}

/** Beide Werte vorhanden und nicht (0, 0). */
export function hasCoordinates(c: Partial<Coordinates>): c is Coordinates {
	return c.lat !== undefined && c.lng !== undefined && (c.lat !== 0 || c.lng !== 0);
}

// Neutraler Client-Name – keine Firmen- oder Personendaten an den Kartendienst.
const USER_AGENT = "propstack-mcp/1.0 (CRM-Connector; Geokodierung)";

export const STREET_LEVEL_NOTE = "Nur straßengenau – Lage in der Karte prüfen.";

export interface GeocodeHit extends Coordinates {
	precision: string;
	/** true, wenn OpenStreetMap die Hausnummer selbst gefunden hat. */
	exact: boolean;
}

/** Adresse → Koordinaten über Nominatim. Ohne (gefundene) Hausnummer: Straße – wird als Genauigkeit gemeldet. */
export async function geocode(
	address: { street: string; house_number?: string; zip_code: string; city: string },
	fetchFn: typeof fetch = fetch,
): Promise<GeocodeHit | null> {
	const params = new URLSearchParams({
		addressdetails: "1",
		city: address.city,
		countrycodes: "de",
		format: "json",
		limit: "1",
		postalcode: address.zip_code,
		street: [address.house_number, address.street].filter(Boolean).join(" "),
	});
	try {
		const response = await fetchFn(`https://nominatim.openstreetmap.org/search?${params}`, {
			headers: { Accept: "application/json", "User-Agent": USER_AGENT },
			signal: AbortSignal.timeout(8000),
		});
		if (!response.ok) return null;
		const rows = (await response.json()) as { lat?: string; lon?: string; address?: { house_number?: string } }[];
		const hit = Array.isArray(rows) ? rows[0] : undefined;
		const lat = Number(hit?.lat);
		const lng = Number(hit?.lon);
		if (!hit || !Number.isFinite(lat) || !Number.isFinite(lng)) return null;
		const round = (v: number) => Math.round(v * 1e6) / 1e6;
		// Mit Hausnummer gefragt, aber OpenStreetMap kennt sie nicht → Treffer ist nur die Straße
		const exact = Boolean(address.house_number && hit.address?.house_number);
		const precision = exact ? "Hausnummer" : address.house_number ? "Straße (Hausnummer in OpenStreetMap nicht gefunden)" : "Straße (keine Hausnummer)";
		return { exact, lat: round(lat), lng: round(lng), precision };
	} catch {
		return null;
	}
}

export interface PlaceHit extends Coordinates {
	/** z. B. „Hagen, Nordrhein-Westfalen“ – zur Kontrolle im Ergebnis */
	label: string;
}

export type PlaceResult =
	| { ok: true; hit: PlaceHit; others: string[] }
	| { ok: false; reason: "mehrdeutig" | "nicht erreichbar" | "nicht gefunden"; options: string[] };

const SETTLEMENTS = new Set(["city", "town", "municipality", "village"]);
/** So viel wichtiger muss der erste von mehreren gleichnamigen Orten sein (live 22.12.2026: Hagen NRW 0,60, nächstes Hagen 0,47). */
const PLACE_LEAD = 0.1;

/**
 * Ort → Mittelpunkt für ein Suchprofil (Umkreis), über Nominatim. „48432 Rheine“ und „Neustadt, Sachsen“ gehen.
 * Nie raten: Passt kein Name genau und gibt es mehrere Kandidaten („Frankfurt“), oder sind gleichnamige Orte ähnlich
 * wichtig, kommt „mehrdeutig“ mit den Möglichkeiten zurück. An den Kartendienst geht nur der Ortsname.
 */
export async function findPlace(place: string, fetchFn: typeof fetch = fetch): Promise<PlaceResult> {
	const [, zip, rest = ""] = /^(?:(\d{5})\s+)?(.+)$/.exec(place.trim()) ?? [];
	const [city = "", state] = rest.split(",").map((part) => part.trim());
	const params = new URLSearchParams({ addressdetails: "1", city, countrycodes: "de", format: "json", limit: "8" });
	if (zip) params.set("postalcode", zip);
	if (state) params.set("state", state);
	let rows: { address?: { state?: string }; addresstype?: string; importance?: number; lat?: string; lon?: string; name?: string }[];
	try {
		const response = await fetchFn(`https://nominatim.openstreetmap.org/search?${params}`, {
			headers: { Accept: "application/json", "User-Agent": USER_AGENT },
			signal: AbortSignal.timeout(8000),
		});
		if (!response.ok) return { ok: false, options: [], reason: "nicht erreichbar" };
		rows = await response.json();
		if (!Array.isArray(rows)) return { ok: false, options: [], reason: "nicht erreichbar" };
	} catch {
		return { ok: false, options: [], reason: "nicht erreichbar" };
	}
	const round = (v: number) => Math.round(v * 1e6) / 1e6;
	const hits: (PlaceHit & { importance: number; name: string })[] = [];
	for (const row of rows) {
		const [lat, lng, name] = [Number(row.lat), Number(row.lon), String(row.name ?? "")];
		if (!SETTLEMENTS.has(String(row.addresstype)) || !name || !Number.isFinite(lat) || !Number.isFinite(lng)) continue;
		// derselbe Ort kommt teils doppelt („Hagen im Bremischen“ und „Hagen“ mit gleicher Lage)
		if (hits.some((hit) => Math.abs(hit.lat - lat) < 0.01 && Math.abs(hit.lng - lng) < 0.01)) continue;
		const region = row.address?.state;
		hits.push({ importance: Number(row.importance ?? 0), label: region && region !== name ? `${name}, ${region}` : name, lat: round(lat), lng: round(lng), name });
	}
	if (!hits.length) return { ok: false, options: [], reason: "nicht gefunden" };
	const named = hits.filter((hit) => hit.name.toLowerCase() === city.toLowerCase());
	const candidates = named.length ? named : hits;
	const [first, second] = candidates;
	const clear = !second || (named.length > 0 && first.importance - second.importance >= PLACE_LEAD);
	if (!clear) return { ok: false, options: hits.map((hit) => hit.label), reason: "mehrdeutig" };
	return { hit: { label: first.label, lat: first.lat, lng: first.lng }, ok: true, others: candidates.slice(1).map((hit) => hit.label) };
}

export const COORDINATE_RETRY_DELAY_MS = 1000;
const defaultSleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/**
 * Schreibt lat/lng mit dem Stufen-Trick und prüft per Einzel-GET.
 * Haftet der Wert danach nicht, wird nach kurzer Pause neu gelesen und einmal wiederholt
 * (live 09.11.: am Projekt blieb lng nach dem ersten Durchgang auf einem Zwischenwert stehen,
 * der zweite Durchgang saß).
 */
export async function writeCoordinates(
	read: () => Promise<Partial<Coordinates>>,
	put: (body: Partial<Coordinates>) => Promise<unknown>,
	target: Coordinates,
	sleep: (ms: number) => Promise<void> = defaultSleep,
): Promise<{ verified: boolean; lat?: number; lng?: number; error?: string; rounded?: boolean }> {
	const reached = (c: Partial<Coordinates>) => close(c.lat, target.lat) && close(c.lng, target.lng);
	const done = (c: Partial<Coordinates>) => {
		const exact = Math.abs(Number(c.lat) - target.lat) <= EXACT && Math.abs(Number(c.lng) - target.lng) <= EXACT;
		return { lat: c.lat, lng: c.lng, verified: true, ...(exact ? {} : { rounded: true }) };
	};
	try {
		let after: Partial<Coordinates> = {};
		for (let pass = 0; pass < 2; pass++) {
			const current = await read();
			if (reached(current)) return done(current);
			if (!close(current.lat, target.lat)) await put({ lat: target.lat });
			if (!close(current.lng, target.lng)) {
				for (const digits of [1, 2, 3, 4]) {
					const factor = 10 ** digits;
					await put({ lng: Math.round(target.lng * factor) / factor });
				}
				await put({ lng: target.lng });
			}
			after = await read();
			if (reached(after)) return done(after);
			if (pass === 0) await sleep(COORDINATE_RETRY_DELAY_MS);
		}
		return { lat: after.lat, lng: after.lng, verified: false };
	} catch (error) {
		return { error: (error as Error).message, verified: false };
	}
}

/**
 * Koordinaten für einen frisch angelegten oder geänderten Datensatz sicherstellen.
 * provided: vom Nutzer angegeben oder vom Projekt übernommen (hat Vorrang). Sonst: was Propstack selbst
 * ermittelt hat; fehlt das → Nominatim. Straßengenaue Treffer werden gesetzt und gekennzeichnet.
 */
export async function ensureCoordinates(options: {
	provided?: Partial<Coordinates>;
	providedSource?: "angegeben" | "Projekt";
	current: Partial<Coordinates>;
	address?: { street: string; house_number?: string; zip_code: string; city: string };
	read: () => Promise<Partial<Coordinates>>;
	put: (body: Partial<Coordinates>) => Promise<unknown>;
	fetchFn?: typeof fetch;
	sleep?: (ms: number) => Promise<void>;
}): Promise<CoordinateResult> {
	const { provided, current } = options;
	if (provided?.lat !== undefined && provided.lng !== undefined) {
		const { rounded, ...result } = await writeCoordinates(options.read, options.put, { lat: provided.lat, lng: provided.lng }, options.sleep);
		return { ...result, source: options.providedSource ?? "angegeben", note: result.error ?? (rounded ? ROUNDED_NOTE : undefined) };
	}
	if (hasCoordinates(current)) {
		return { lat: current.lat, lng: current.lng, source: "Propstack", verified: true };
	}
	if (!options.address) return { source: "keine", verified: false, note: "Keine Koordinaten und keine Adresse." };
	const found = await geocode(options.address, options.fetchFn);
	if (!found) return { source: "keine", verified: false, note: "Adresse nicht gefunden (OpenStreetMap) – Koordinaten bitte nachtragen." };
	const { rounded, ...result } = await writeCoordinates(options.read, options.put, found, options.sleep);
	// Bei straßengenauen Treffern ist der Zwischenwert belanglos – dort zählt der Hinweis auf die Genauigkeit
	return { ...result, precision: found.precision, source: "OpenStreetMap", note: result.error ?? (found.exact ? (rounded ? ROUNDED_NOTE : undefined) : STREET_LEVEL_NOTE) };
}

/** Zeile für die Prüfaufgabe. */
export function coordinatesLine(c: CoordinateResult): string {
	if (!c.verified) return `Koordinaten: fehlen – ${c.note ?? "bitte nachtragen"}`;
	const detail = [c.source, c.precision ? `Genauigkeit ${c.precision}` : undefined].filter(Boolean).join(", ");
	return `Koordinaten: ${c.lat}, ${c.lng} (${detail})${c.precision?.startsWith("Straße") ? ` – ${STREET_LEVEL_NOTE}` : ""}`;
}
