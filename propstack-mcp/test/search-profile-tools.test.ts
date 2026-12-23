import { describe, expect, it } from "vitest";
import { type Page, PropstackClient, PropstackError } from "../src/propstack-client";
import { findPlace } from "../src/propstack/geo";
import { createSearchProfile, describeProfile, SEARCH_PROFILE_TEST_ONLY } from "../src/tools/search-profile-tools";
import { SERVICE_TOOLS } from "../src/tools/service-rules";

// Suchprofil anlegen (Auftrag Florian, 22.12.2026). Formen nur gelesen am 22.12.2026:
// - GET /v1/saved_queries?client=… → {data: […]}, GET /v1/saved_queries/:id → das Profil ohne Hülle; eigene Felder als
//   custom_fields {aktiv: {value: [182817], pretty_value: "Aktiv"}, lagerflache: {value: 5000.0, pretty_value: "5.000 m²"}}.
// - POST laut Doku {ok: true, id}. polygon = [[Länge, Breite], …].
// - Nominatim (structured query): Hagen NRW 0,60 vor Hagen Schleswig-Holstein 0,47; „Frankfurt“ liefert Main und Oder;
//   „Neustadt“ vier ähnlich wichtige Orte; Berlin ohne state.

const USER = { brokerId: 347158, email: "test@example.org", name: "Test" };
const NOW = () => new Date("2026-12-22T15:00:00Z");
const page = (rows: Record<string, unknown>[]): Page => ({ rows, total: rows.length });
const CONTACT = { gdpr_status: 0, groups: [{ id: 722243, name: "MCP-TEST" }], id: 38363861, name: "Dr. Max MCP-Testkontakt Abnahme" };

const spot = (name: string, state: string | undefined, lat: number, lon: number, importance: number, addresstype = "city") => ({
	address: state ? { state } : {},
	addresstype,
	importance,
	lat: String(lat),
	lon: String(lon),
	name,
});
const PLACES: Record<string, unknown[]> = {
	Berlin: [spot("Berlin", undefined, 52.517, 13.389, 0.85)],
	Dortmund: [spot("Dortmund", "Nordrhein-Westfalen", 51.5142273, 7.4652789, 0.69)],
	Frankfurt: [spot("Frankfurt am Main", "Hessen", 50.111, 8.682, 0.76), spot("Frankfurt (Oder)", "Brandenburg", 52.341, 14.549, 0.62)],
	Hagen: [
		spot("Hagen", "Nordrhein-Westfalen", 51.358, 7.473, 0.6),
		spot("Hagen", "Schleswig-Holstein", 53.947, 9.827, 0.47, "village"),
		spot("Hagen im Bremischen", "Niedersachsen", 53.358, 8.646, 0.45, "town"),
		spot("Hagen", "Niedersachsen", 53.3581, 8.6462, 0.45, "town"),
	],
	Neustadt: [
		spot("Neustadt an der Weinstraße", "Rheinland-Pfalz", 49.354, 8.136, 0.55, "town"),
		spot("Neustadt am Rübenberge", "Niedersachsen", 52.505, 9.462, 0.49, "town"),
	],
	Rheine: [spot("Rheine", "Nordrhein-Westfalen", 52.2797, 7.4374, 0.53, "town")],
	Zwilling: [spot("Zwilling", "Bayern", 48.1, 11.1, 0.45, "town"), spot("Zwilling", "Hessen", 50.1, 9.1, 0.42, "town")],
	Viertel: [spot("Viertel", "Sachsen", 51.076, 13.768, 0.31, "neighbourhood")],
};

function maps() {
	const urls: URL[] = [];
	const fetchFn = (async (url: string) => {
		urls.push(new URL(url));
		return new Response(JSON.stringify(PLACES[urls[urls.length - 1].searchParams.get("city") ?? ""] ?? []), { status: 200 });
	}) as unknown as typeof fetch;
	return { fetchFn, urls };
}

function fakeDb() {
	const rows: unknown[][] = [];
	const updates: unknown[][] = [];
	const db = {
		prepare: (sql: string) => ({
			bind: (...args: unknown[]) => ({
				run: async () => {
					if (sql.startsWith("INSERT")) rows.push(args);
					else updates.push(args);
					return { meta: { changes: 1, last_row_id: rows.length } };
				},
			}),
		}),
	} as unknown as D1Database;
	return { db, rows, updates };
}

interface WorldOptions {
	contact?: Record<string, unknown>;
	existing?: Record<string, unknown>[];
	/** Felder, die Propstack beim Anlegen still verwirft (per PUT gehen sie) */
	dropOnCreate?: string[];
	/** Felder, die Propstack nie übernimmt */
	dropAlways?: string[];
	createError?: Error;
	readError?: Error;
	withoutActiveField?: boolean;
}

function world(options: WorldOptions = {}) {
	const calls: { method: string; args: unknown[] }[] = [];
	const stored: Record<string, unknown> = { custom_fields: { aktiv: { pretty_value: null, value: null }, lagerflache: { pretty_value: null, value: null } }, id: 15000001 };
	const store = (fields: Record<string, unknown>, dropped: string[]) => {
		for (const [key, value] of Object.entries(fields)) {
			if (key === "partial_custom_fields" || key === "custom_fields") {
				if (dropped.includes("aktiv") || (key === "partial_custom_fields" && dropped.includes("partial_custom_fields"))) continue;
				stored.custom_fields = { ...(stored.custom_fields as object), aktiv: { pretty_value: "Aktiv", value: (value as { aktiv: number[] }).aktiv } };
			} else if (!dropped.includes(key)) stored[key] = value;
		}
	};
	const always = options.dropAlways ?? [];
	const impl: Record<string, (...args: never[]) => unknown> = {
		createSavedQuery: (fields: Record<string, unknown>) => {
			if (options.createError) throw options.createError;
			store(fields, [...always, ...(options.dropOnCreate ?? [])]);
			return { id: 15000001, ok: true };
		},
		getContact: () => options.contact ?? CONTACT,
		getSavedQuery: () => {
			if (options.readError) throw options.readError;
			return { ...stored };
		},
		listCustomFieldGroups: () =>
			page(options.withoutActiveField ? [] : [{ custom_fields: [{ custom_options: [{ id: 182817, name: "Aktiv" }, { id: 182818, name: "Inaktiv" }], field_type: "Multiselect", id: 302550, name: "aktiv", pretty_name: "Aktiv?" }] }]),
		listGroups: () => page([{ id: 507349, name: "Investor" }, { id: 722243, name: "MCP-TEST" }]),
		listSavedQueries: () => page(options.existing ?? []),
		updateSavedQuery: (_id: number, fields: Record<string, unknown>) => {
			store(fields, always);
			return { ok: true };
		},
	};
	const client = new Proxy(
		{},
		{
			get: (_target, prop: string) => async (...args: never[]) => {
				calls.push({ args, method: prop });
				const fn = impl[prop];
				if (!fn) throw new Error(`unerwarteter Aufruf ${prop}`);
				return fn(...args);
			},
		},
	) as unknown as PropstackClient;
	const of = (method: string) => calls.filter((call) => call.method === method).map((call) => call.args);
	return { calls, client, of, stored };
}

const NRW = { area_from: 8000, contact_id: 38363861, marketing_type: "RENT" as const, place: "Dortmund", radius_km: 110 };
/** Ein Profil, wie es das Team von Hand anlegt: Lagerfläche als eigenes Feld, Umkreis in Metern. */
const TEAM_PROFILE = {
	active: true,
	client_id: 38363861,
	created_at: "2026-11-24T10:00:00.000+01:00",
	custom_fields: { aktiv: { pretty_value: null, value: null }, lagerflache: { pretty_value: "8.000 m²", value: 8000.0 } },
	id: 14044456,
	lat: 51.52,
	lng: 7.47,
	marketing_type: "RENT",
	radius: 105006,
	rs_types: [],
	total_floor_space: null,
	total_floor_space_to: null,
};

function run(input: Partial<Parameters<typeof createSearchProfile>[1]> = {}, options: WorldOptions = {}, extra: { testOnly?: boolean; withoutDb?: boolean } = {}) {
	const w = world(options);
	const db = fakeDb();
	const m = maps();
	const result = createSearchProfile(
		{ client: w.client, db: extra.withoutDb ? undefined : db.db, fetchFn: m.fetchFn, now: NOW, user: USER, ...(extra.testOnly === undefined ? {} : { testOnly: extra.testOnly }) },
		{ ...NRW, ...input },
	);
	return { ...db, ...m, ...w, result };
}

describe("create_search_profile – Suchprofil anlegen (Auftrag 22.12.2026)", () => {
	it("legt das Gesuch aktiv an, liest gegen und protokolliert; an den Kartendienst geht nur der Ort", async () => {
		const t = run({ note: "WGK 3, mind. 8 Tore" });
		const out = await t.result;
		const [[payload]] = t.of("createSavedQuery") as [[Record<string, unknown>]];
		expect(payload).toEqual({
			active: true,
			broker_id: 347158,
			client_id: 38363861,
			lat: 51.514227,
			lng: 7.465279,
			marketing_type: "RENT",
			note: expect.stringMatching(/^WGK 3, mind\. 8 Tore\n\nAngelegt .*2026-12-22\.$/),
			partial_custom_fields: { aktiv: [182817] },
			radius: 110_000,
			rs_categories: expect.arrayContaining(["HALL", "INDUSTRY_HALL", "STORAGE_HALL"]),
			rs_types: ["INDUSTRY"],
			total_floor_space: 8000,
		});
		expect(out).toEqual({
			count: 1,
			result: {
				active: true,
				contact: { id: 38363861, name: "Dr. Max MCP-Testkontakt Abnahme" },
				created: true,
				id: 15000001,
				next: "Die passenden Objekte zeigt Propstack am Kontakt beim Suchprofil.",
				place_found: "Dortmund, Nordrhein-Westfalen (110 km Umkreis)",
				profile: { active: true, area: "ab 8.000 m²", id: 15000001, location: "Umkreis 110 km um 51.514/7.465", marketing: "Miete", types: ["INDUSTRY"] },
			},
		});
		expect(t.of("listSavedQueries")).toEqual([[{ client: 38363861, per: 100 }]]);
		expect(t.of("updateSavedQuery")).toEqual([]);
		expect(t.urls).toHaveLength(1);
		expect(Object.fromEntries(t.urls[0].searchParams)).toEqual({ addressdetails: "1", city: "Dortmund", countrycodes: "de", format: "json", limit: "8" });
		// Write-Log: ts, user_email, broker_id, tool, entity, entity_id, action, before, request, …
		expect(t.rows).toHaveLength(1);
		expect(t.rows[0].slice(1, 7)).toEqual(["test@example.org", 347158, "create_search_profile", "search_profile", null, "create"]);
		expect(t.updates.map((update) => [update[0], update[1]])).toEqual([["done", 15000001]]);
	});

	it("Obergrenze nur auf Wunsch – bei Miete mit Hinweis auf teilbare Hallen", async () => {
		const rent = run({ area_to: 12_000 });
		const out = (await rent.result).result as Record<string, unknown>;
		expect((rent.of("createSavedQuery")[0][0] as Record<string, unknown>).total_floor_space_to).toBe(12_000);
		expect(out.profile).toMatchObject({ area: "8.000–12.000 m²" });
		expect(out.hints).toEqual(["Mit Obergrenze fallen größere Hallen heraus, auch wenn sie teilbar sind."]);
		expect((await run({ area_to: 12_000, marketing_type: "BUY" }).result).result).not.toHaveProperty("hints");
		const wrong = run({ area_to: 5000 });
		await expect(wrong.result).rejects.toThrow("area_to ist kleiner als area_from.");
		expect(wrong.calls).toEqual([]);
	});

	it("freigegeben (23.12.2026): echte Kontakte ohne Merkmal-Abfrage; der Probebetrieb bleibt als Schalter", async () => {
		expect(SEARCH_PROFILE_TEST_ONLY).toBe(false);
		const real = { ...CONTACT, groups: [{ id: 409478, name: "Mietinteressent" }], id: 37297673, name: "Echter Kunde" };
		const locked = run({ contact_id: 37297673 }, { contact: real }, { testOnly: true });
		await expect(locked.result).rejects.toThrow(/^Probebetrieb: .*nur an Testkontakten \(Merkmal MCP-TEST\)\. Kontakt 37297673 hat es nicht\./);
		expect(locked.of("createSavedQuery")).toEqual([]);
		expect(locked.rows).toEqual([]);
		expect(locked.urls).toEqual([]);
		const released = run({ contact_id: 37297673 }, { contact: real });
		expect((await released.result).result).toMatchObject({ active: true, contact: { id: 37297673 } });
		expect(released.of("listGroups")).toEqual([]);
	});

	it("archivierter Kontakt: abgewiesen; widerrufene Einwilligung: Hinweis", async () => {
		const archived = run({}, { contact: { ...CONTACT, archived: true } });
		await expect(archived.result).rejects.toThrow(/ist archiviert/);
		expect(archived.of("createSavedQuery")).toEqual([]);
		const revoked = (await run({}, { contact: { ...CONTACT, gdpr_status: 3 } }).result).result as { hints: string[] };
		expect(revoked.hints).toEqual(["Der Kontakt hat seine Einwilligung widerrufen – vor dem Ansprechen klären."]);
	});

	it("Ort mehrdeutig, unbekannt oder Kartendienst weg: nichts gespeichert, verständliche Meldung", async () => {
		for (const [place, expected] of [
			["Frankfurt", /^„Frankfurt“ ist mehrdeutig: Frankfurt am Main, Hessen · Frankfurt \(Oder\), Brandenburg\. .* Nichts gespeichert\.$/],
			["Atlantis", /^Ort „Atlantis“ nicht gefunden\. .* Nichts gespeichert\.$/],
		] as const) {
			const t = run({ place });
			await expect(t.result).rejects.toThrow(expected);
			expect(t.of("createSavedQuery")).toEqual([]);
			expect(t.rows).toEqual([]);
		}
		const w = world();
		const broken = (async () => new Response("<html>", { status: 200 })) as unknown as typeof fetch;
		await expect(createSearchProfile({ client: w.client, db: fakeDb().db, fetchFn: broken, now: NOW, user: USER }, NRW)).rejects.toThrow(/antwortet gerade nicht/);
		expect(w.of("createSavedQuery")).toEqual([]);
	});

	it("gleiches aktives Gesuch: nichts angelegt – auch wenn das Team die Fläche als „Lagerfläche“ eingetragen hat", async () => {
		const t = run({}, { existing: [TEAM_PROFILE] });
		expect(await t.result).toEqual({
			count: 0,
			result: {
				blocked: "Dublette",
				created: false,
				duplicates: [{ active: true, area: "ab 8.000 m²", created: "2026-11-24", id: 14044456, location: "Umkreis 105 km um 51.520/7.470", marketing: "Miete" }],
				hint: expect.stringMatching(/^Der Kontakt hat dieses Gesuch schon – nichts angelegt\./),
			},
		});
		expect(t.of("createSavedQuery")).toEqual([]);
		expect(t.rows).toEqual([]);
	});

	it("anderes Gesuch desselben Kontakts: anlegen, vorhandene nennen; Profile anderer Kontakte zählen nicht", async () => {
		const others: [string, Record<string, unknown>][] = [
			["inaktiv", { active: false }],
			["andere Fläche", { custom_fields: { lagerflache: { pretty_value: "5.000 m²", value: 5000.0 } } }],
			["mit Obergrenze", { total_floor_space: 8000, total_floor_space_to: 9000 }],
			["Kauf", { marketing_type: "BUY" }],
			["anderer Ort", { lat: 53.55, lng: 9.99 }],
			["anderer Umkreis", { radius: 30_000 }],
		];
		for (const [what, change] of others) {
			const t = run({}, { existing: [{ ...TEAM_PROFILE, ...change }] });
			const out = (await t.result).result as { created: boolean; existing_profiles: { id: number }[]; hints?: string[] };
			expect(out.created, what).toBe(true);
			expect(out.existing_profiles.map((profile) => profile.id), what).toEqual([14044456]);
			expect(Boolean(out.hints), what).toBe(what !== "inaktiv");
		}
		const foreign = (await run({}, { existing: [{ ...TEAM_PROFILE, client_id: 1 }] }).result).result;
		expect(foreign).toMatchObject({ created: true });
		expect(foreign).not.toHaveProperty("existing_profiles");
	});

	it("still verworfene Felder werden einzeln nachgesetzt, „Aktiv?“ über custom_fields", async () => {
		const t = run({}, { dropOnCreate: ["total_floor_space", "lng", "partial_custom_fields"] });
		const out = (await t.result).result as Record<string, unknown>;
		expect(t.of("updateSavedQuery")).toEqual([
			[15000001, { total_floor_space: 8000 }],
			[15000001, { lng: 7.465279 }],
			[15000001, { custom_fields: { aktiv: [182817] } }],
		]);
		expect(out).toMatchObject({ active: true, created: true });
		expect(out).not.toHaveProperty("not_applied");
		expect(t.updates.map((update) => update[0])).toEqual(["done"]);
	});

	it("Pflichtangabe bleibt offen: Profil inaktiv stellen und laut melden – sonst passt jede Halle", async () => {
		for (const field of ["total_floor_space", "radius", "lat", "lng", "marketing_type", "rs_types"]) {
			const t = run({}, { dropAlways: [field] });
			const out = (await t.result).result as Record<string, unknown>;
			expect(out, field).toMatchObject({ active: false, created: true, not_applied: [field] });
			expect(out.warning, field).toMatch(new RegExp(`^Propstack hat Pflichtangaben nicht übernommen \\(${field}\\)\\. Das Profil ist deshalb inaktiv gestellt`));
			expect(t.of("updateSavedQuery").slice(-1)[0], field).toEqual([15000001, { active: false }]);
			expect(t.updates.map((update) => [update[0], update[2]]), field).toEqual([["done_with_gaps", JSON.stringify([field])]]);
		}
		const stuck = (await run({}, { dropAlways: ["radius"] }).result).result as { warning: string };
		expect(stuck.warning).not.toMatch(/AKTIV/);
	});

	it("Nebensächliches bleibt offen („Aktiv?“): Profil bleibt aktiv, steht aber in not_applied", async () => {
		const t = run({}, { dropAlways: ["aktiv"] });
		expect((await t.result).result).toMatchObject({ active: true, not_applied: ["aktiv"] });
		expect((await t.result).result).not.toHaveProperty("warning");
		expect(t.updates.map((update) => update[0])).toEqual(["done_with_gaps"]);
	});

	it("lässt sich das Profil nicht inaktiv stellen, heißt es ausdrücklich: noch AKTIV", async () => {
		const w = world({ dropAlways: ["radius"] });
		const client = new Proxy(w.client, {
			get: (target, prop: string) => (prop === "updateSavedQuery" ? async () => ({ ok: true }) : (target as unknown as Record<string, unknown>)[prop]),
		});
		const out = (await createSearchProfile({ client, db: fakeDb().db, fetchFn: maps().fetchFn, now: NOW, user: USER }, NRW)).result as { active: boolean; warning: string };
		expect(out.active).toBe(true);
		expect(out.warning).toMatch(/noch AKTIV und liefert falsche Treffer – bitte sofort in Propstack inaktiv stellen/);
	});

	it("Gegenlesen scheitert: angelegt, aber nicht als geprüft gemeldet", async () => {
		const t = run({}, { readError: new PropstackError("Propstack-Serverfehler (502)", 502) });
		expect((await t.result).result).toMatchObject({
			created: true,
			id: 15000001,
			warning: "Das Profil ist angelegt, ließ sich aber nicht vollständig prüfen – bitte in Propstack ansehen.",
			write_errors: ["Gegenlesen: Propstack-Serverfehler (502)"],
		});
		expect(t.updates.map((update) => [update[0], update[1]])).toEqual([["done_with_gaps", 15000001]]);
	});

	it("Anlegen scheitert: Fehler weiterreichen, Write-Log „failed“; ohne Write-Log wird nichts gesendet", async () => {
		const failing = run({}, { createError: new PropstackError("Propstack hat den Zugriff verweigert (401).", 401) });
		await expect(failing.result).rejects.toThrow(/verweigert \(401\)/);
		expect(failing.updates.map((update) => update[0])).toEqual(["failed"]);
		const unlogged = run({}, {}, { withoutDb: true });
		await expect(unlogged.result).rejects.toThrow(/Write-Log nicht verfügbar/);
		expect(unlogged.of("createSavedQuery")).toEqual([]);
	});

	it("Feld „Aktiv?“ gibt es nicht: ohne anlegen und sagen, was das heißt", async () => {
		const t = run({}, { withoutActiveField: true });
		expect((await t.result).result).toMatchObject({ active: true, hints: [expect.stringMatching(/nicht mehr vermarktet werden/)] });
		expect(t.of("createSavedQuery")[0][0]).not.toHaveProperty("partial_custom_fields");
	});

	it("nur für Menschen: nicht im Service-Zugang", () => {
		expect(SERVICE_TOOLS.has("create_search_profile")).toBe(false);
	});
});

describe("describeProfile – vorhandene Profile in Worten", () => {
	it("Land, Städte, gezeichnetes Gebiet, Bereich – und was fehlt", () => {
		const empty = { active: false, cities: [], id: 1, lat: null, lng: null, marketing_type: null, polygon: null, radius: null, regions: [], rs_types: [] };
		expect(describeProfile(empty)).toEqual({ active: false, area: "ohne Fläche", id: 1, location: "ohne Ort" });
		expect(describeProfile({ ...empty, marketing_type: "BUY", regions: ["Hamburg", "Niedersachsen"], total_floor_space: 10000, total_floor_space_to: 20000 })).toMatchObject({
			area: "10.000–20.000 m²",
			location: "Hamburg, Niedersachsen",
			marketing: "Kauf",
		});
		expect(describeProfile({ ...empty, cities: ["Köln"], polygon: [[6.76, 52.12]], total_floor_space_to: 5000 })).toMatchObject({ area: "bis 5.000 m²", location: "Köln, gezeichnetes Gebiet" });
	});
});

describe("findPlace – Ort für den Umkreis", () => {
	it("gleichnamige Orte: der klar wichtigste gewinnt, die anderen werden genannt; ähnlich wichtige sind mehrdeutig", async () => {
		const { fetchFn } = maps();
		expect(await findPlace("Hagen", fetchFn)).toEqual({
			hit: { label: "Hagen, Nordrhein-Westfalen", lat: 51.358, lng: 7.473 },
			ok: true,
			others: ["Hagen, Schleswig-Holstein"],
		});
		expect(await findPlace("Zwilling", fetchFn)).toEqual({ ok: false, options: ["Zwilling, Bayern", "Zwilling, Hessen"], reason: "mehrdeutig" });
		expect(await findPlace("Neustadt", fetchFn)).toMatchObject({ ok: false, reason: "mehrdeutig" });
		expect(await findPlace("Berlin", fetchFn)).toMatchObject({ hit: { label: "Berlin" }, ok: true, others: [] });
		expect(await findPlace("Viertel", fetchFn)).toEqual({ ok: false, options: [], reason: "nicht gefunden" });
	});

	it("PLZ und Bundesland gehen als eigene Angaben mit; HTTP-Fehler heißt „nicht erreichbar“", async () => {
		const { fetchFn, urls } = maps();
		expect(await findPlace("48432 Rheine", fetchFn)).toMatchObject({ hit: { label: "Rheine, Nordrhein-Westfalen" }, ok: true });
		await findPlace("Neustadt, Sachsen", fetchFn);
		expect(urls.map((url) => [url.searchParams.get("city"), url.searchParams.get("postalcode"), url.searchParams.get("state")])).toEqual([
			["Rheine", "48432", null],
			["Neustadt", null, "Sachsen"],
		]);
		const denied = (async () => new Response("[]", { status: 429 })) as unknown as typeof fetch;
		expect(await findPlace("Köln", denied)).toEqual({ ok: false, options: [], reason: "nicht erreichbar" });
	});
});

describe("PropstackClient – Suchprofile", () => {
	it("Liste mit client=, Einzel-GET, POST und PUT mit Wrapper saved_query", async () => {
		const requests: { url: string; init?: RequestInit }[] = [];
		const answers = [{ data: [TEAM_PROFILE] }, TEAM_PROFILE, { id: 5, ok: true }, {}];
		const fetchFn = (async (url: string, init?: RequestInit) => {
			requests.push({ init, url });
			return new Response(JSON.stringify(answers.shift()), { status: 200 });
		}) as unknown as typeof fetch;
		const client = new PropstackClient({ apiKey: "k", fetchFn });
		expect((await client.listSavedQueries({ client: 38363861, per: 100 })).rows).toEqual([TEAM_PROFILE]);
		expect(await client.getSavedQuery(14044456)).toEqual(TEAM_PROFILE);
		expect(await client.createSavedQuery({ client_id: 38363861 })).toEqual({ id: 5, ok: true });
		await client.updateSavedQuery(5, { active: false });
		expect(requests.map((request) => `${request.init?.method ?? "GET"} ${request.url}`)).toEqual([
			"GET https://api.propstack.de/v1/saved_queries?client=38363861&per=100",
			"GET https://api.propstack.de/v1/saved_queries/14044456",
			"POST https://api.propstack.de/v1/saved_queries",
			"PUT https://api.propstack.de/v1/saved_queries/5",
		]);
		expect(JSON.parse(String(requests[2].init?.body))).toEqual({ saved_query: { client_id: 38363861 } });
		expect(JSON.parse(String(requests[3].init?.body))).toEqual({ saved_query: { active: false } });
	});
});
