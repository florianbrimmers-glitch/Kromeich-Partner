import { describe, expect, it } from "vitest";
import { type Page, PropstackClient, PropstackError } from "../src/propstack-client";
import { CREATE_DEAL_TEST_ONLY, createDeal, pipelineMarketing, pipelinePlace, placeInCity } from "../src/tools/deal-create";
import { SERVICE_TOOLS } from "../src/tools/service-rules";

// Deal anlegen (Florian, 23.12.2026). Formen nur gelesen am 23.12.2026:
// - Liste GET /v1/client_properties: Zeilen mit client_id, property_id, project_id, deal_pipeline_id, deal_stage_id; abgesagte
//   nur mit category=lost. Einzel-GET ohne Hülle (der Client packt {data} aus). Antwort des Anlegens nicht beschrieben.
// - Einheit (new=1): marketing_type "RENT"/"BUY", city "Lingen (Ems)", property_status {id, name} oder null, relationships.
// - Projekt: for_rent true/false/null, city. Pipelines mit Ortsnamen gehören zu genau einem Mandat (516623 = Leverkusen).

const NOW = "2026-12-23T14:21:20.000Z";
/** So liefert Propstack dasselbe Datum zurück */
const NOW_STORED = "2026-12-23T15:21:20.000+01:00";
const USER = { brokerId: 347158, email: "test@example.org", name: "Test" };
const page = (rows: Record<string, unknown>[]): Page => ({ rows, total: rows.length });
const stages = (...list: [number, string, number][]) => list.map(([id, name, chance]) => ({ chance, id, name, position: 0 }));
const PIPELINES = [
	{ deal_stages: stages([279501, "Neuer Eigentümer-Lead", 0.1]), id: 156093, name: "100 Eigentümer" },
	{ deal_stages: stages([279509, "Teaser zugesendet", 0.1], [279516, "Abgeschlossen Verkauf", 1]), id: 156094, name: "200 Investment" },
	{ deal_stages: stages([526086, "Absage", 0.05], [526087, "Teaser zugesendet", 0.1]), id: 268723, name: "200 Lingen" },
	{ deal_stages: stages([500602, "Absage", 0.05], [483408, "Kunde kontaktiert ", 0.1], [483410, "Exposé versendet", 0.3]), id: 251265, name: "300 Leverkusen" },
	{ deal_stages: stages([495503, "Vorauswahl", 0.05], [279518, "Exposé versendet Vermietung", 0.2], [279524, "Abgeschlossen Vermietung", 1]), id: 156095, name: "300 Mieter" },
	{ deal_stages: stages([521628, "Absage", 0.05], [521629, "Kunde kontaktiert", 0.1]), id: 266668, name: "300 Sontra" },
];
/** Deals der Mandats-Pipelines, wie sie im Bestand liegen */
const MANDATES: Record<number, Record<string, unknown>[]> = {
	251265: [{ client_id: 5, deal_pipeline_id: 251265, deal_stage_id: 483410, id: 71, project_id: 516623, property_id: 5210001 }, { client_id: 6, deal_stage_id: 483410, id: 72, project_id: 516623, property_id: null }],
	266668: [{ client_id: 7, deal_stage_id: 521629, id: 73, project_id: 524575, property_id: null }],
	268723: [{ client_id: 8, deal_stage_id: 526087, id: 74, project_id: null, property_id: 6233232 }],
};
const TEST_CONTACT = { gdpr_status: 0, groups: [{ id: 722243, name: "MCP-TEST" }], id: 38363861, name: "Dr. Max MCP-Testkontakt Abnahme" };
const TEST_OBJECT = {
	archived: false,
	city: "Hillscheid",
	id: 6375202,
	marketing_type: "RENT",
	name: "MCP-TEST Hillscheid T5",
	project_id: 603710,
	property_groups: [{ id: 722244, name: "MCP-TEST" }],
	property_status: null,
	relationships: [{ client_id: 37615753, internal_name: "owner" }],
};
const MARKETED = { property_status: { id: 163674, name: "Vermarktung" } };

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
	contact?: Record<string, unknown> | Error;
	object?: Record<string, unknown>;
	project?: Record<string, unknown>;
	open?: Record<string, unknown>[];
	lost?: Record<string, unknown>[];
	/** Antwort des Anlegens (Standard: {ok, id}) */
	response?: unknown;
	dropOnCreate?: string[];
	dropAlways?: string[];
	createError?: Error;
	readError?: Error;
	testOnly?: boolean;
	withoutDb?: boolean;
}

function run(input: Partial<Parameters<typeof createDeal>[1]> = {}, options: WorldOptions = {}) {
	const calls: { method: string; args: unknown[] }[] = [];
	const stored: Record<string, unknown> = { id: 109000001, note: null, project_id: 603710, reservation_reason_id: null };
	let created = false;
	const put = (fields: Record<string, unknown>, dropped: string[]) => {
		const { date, start_date = date, ...kept } = Object.fromEntries(Object.entries(fields).filter(([key]) => !dropped.includes(key)));
		Object.assign(stored, kept, start_date ? { start_date: NOW_STORED } : {});
	};
	const always = options.dropAlways ?? [];
	const impl: Record<string, (...args: never[]) => unknown> = {
		createDeal: (fields: Record<string, unknown>) => {
			if (options.createError) throw options.createError;
			created = true;
			put(fields, [...always, ...(options.dropOnCreate ?? [])]);
			return "response" in options ? options.response : { id: 109000001, ok: true };
		},
		getContact: () => {
			if (options.contact instanceof Error) throw options.contact;
			return options.contact ?? TEST_CONTACT;
		},
		getDeal: () => {
			if (options.readError) throw options.readError;
			return { ...stored };
		},
		getProject: () => options.project ?? {},
		getUnit: () => ({ ...TEST_OBJECT, ...options.object }),
		listDealPipelines: () => page(PIPELINES),
		listGroups: (entity: string) => page(entity === "for_clients" ? [{ id: 722243, name: "MCP-TEST" }] : [{ id: 722244, name: "MCP-TEST" }]),
		searchDeals: (query: Record<string, unknown>) => {
			if (query.deal_pipeline_id) return page(MANDATES[query.deal_pipeline_id as number] ?? []);
			if (query.category === "lost") return page(options.lost ?? []);
			return page([...(options.open ?? []), ...(created ? [{ ...stored }] : [])]);
		},
		updateDeal: (_id: number, fields: Record<string, unknown>) => {
			put(fields, always);
			return {};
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
	const log = fakeDb();
	const result = createDeal(
		{ client, db: options.withoutDb ? undefined : log.db, now: () => new Date(NOW), user: USER, ...(options.testOnly === undefined ? {} : { testOnly: options.testOnly }) },
		{ contact_id: 38363861, object_id: 6375202, stage_id: 495503, ...input },
	);
	const of = (method: string) => calls.filter((call) => call.method === method).map((call) => call.args);
	return { ...log, calls, of, result };
}

/** Erwartet eine Ablehnung und dass nichts geschrieben wurde. */
async function refused(t: ReturnType<typeof run>, expected: RegExp | string) {
	const error = (await t.result.then(() => undefined, (caught: unknown) => caught)) as Error | undefined;
	expect(error).toBeInstanceOf(PropstackError);
	expect(error?.message).toMatch(expected);
	expect(t.of("createDeal")).toEqual([]);
	expect(t.rows).toEqual([]);
	return error!.message;
}

describe("create_deal – Deal anlegen (23.12.2026)", () => {
	it("legt den Deal beim angemeldeten Nutzer an, liest gegen und protokolliert – ohne Herkunftsvermerk in der Notiz", async () => {
		const t = run({ note: "Sucht ab Q3/2027." });
		const out = await t.result;
		expect(t.of("createDeal")).toEqual([[{ broker_id: 347158, client_id: 38363861, deal_stage_id: 495503, note: "Sucht ab Q3/2027.", property_id: 6375202, start_date: NOW }]]);
		expect(out).toEqual({
			count: 1,
			result: {
				contact: { id: 38363861, name: "Dr. Max MCP-Testkontakt Abnahme" },
				created: true,
				deal_id: 109000001,
				hints: ["Das Objekt ist nicht in Vermarktung (Status: keiner)."],
				object: { id: 6375202, name: "MCP-TEST Hillscheid T5" },
				pipeline: "300 Mieter",
				read_back: "bestätigt",
				stage: { id: 495503, name: "Vorauswahl" },
			},
		});
		expect(t.of("updateDeal")).toEqual([]);
		expect(t.of("searchDeals")).toEqual([[{ client_id: 38363861, per: 100 }], [{ category: "lost", client_id: 38363861, per: 100 }]]);
		expect(t.rows).toHaveLength(1);
		expect(t.rows[0].slice(1, 7)).toEqual(["test@example.org", 347158, "create_deal", "deal", null, "create"]);
		expect(t.updates.map((update) => [update[0], update[1]])).toEqual([["done", 109000001]]);
		expect((await run({}, { object: MARKETED }).result).result).not.toHaveProperty("hints");
	});

	it("Probebetrieb ist eingeschaltet: Kontakt und Objekt brauchen MCP-TEST, ein Projekt den Namen", async () => {
		expect(CREATE_DEAL_TEST_ONLY).toBe(true);
		const realContact = { ...TEST_CONTACT, groups: [{ id: 409478, name: "Mietinteressent" }] };
		await refused(run({}, { contact: realContact }), /^Probebetrieb: .*Kontakt 38363861 ohne Merkmal MCP-TEST\. Diesen Deal/);
		await refused(run({}, { object: { property_groups: [] } }), /Objekt 6375202 ohne Merkmal MCP-TEST/);
		const project = { city: "Rheine", for_rent: true, id: 603018, name: "Logistikhalle in (48) Rheine" };
		await refused(run({ object_id: undefined, project_id: 603018 }, { project }), /Projekt 603018 ohne MCP-TEST im Namen/);
		const released = run({}, { contact: realContact, object: { property_groups: [] }, testOnly: false });
		expect((await released.result).result).toMatchObject({ created: true });
		expect(released.of("listGroups")).toEqual([]);
	});

	it("Deal nur am Projekt: project_id statt property_id; for_rent „nein“ sagt nichts, „ja“ heißt Miete", async () => {
		const project = { city: "Hillscheid", for_rent: null, id: 603710, name: "MCP-TEST Logistikhalle in (56) Hillscheid", relationships: [] };
		const t = run({ object_id: undefined, project_id: 603710 }, { project });
		expect((await t.result).result).toMatchObject({ created: true, project: { id: 603710 }, stage: { name: "Vorauswahl" } });
		expect(t.of("createDeal")[0][0]).toEqual({ broker_id: 347158, client_id: 38363861, deal_stage_id: 495503, project_id: 603710, start_date: NOW });
		expect((await run({ object_id: undefined, project_id: 603710, stage_id: 279509 }, { project: { ...project, for_rent: false } }).result).result).toMatchObject({ pipeline: "200 Investment" });
		await refused(run({ object_id: undefined, project_id: 603710, stage_id: 279509 }, { project: { ...project, for_rent: true } }), /Pipeline für Verkauf, das Projekt steht zur Miete/);
		for (const both of [{ project_id: 603710 }, { object_id: undefined }]) await refused(run(both, { project }), "Genau eins von object_id oder project_id angeben.");
	});

	it("falsche Phase: abgewiesen, die Meldung nennt die passenden Pipelines mit Phasen", async () => {
		const choices = " Nichts gespeichert. Passende Pipelines: „300 Mieter“ – Setzbar: „Vorauswahl“ (495503), „Exposé versendet Vermietung“ (279518). Nur in Propstack: „Abgeschlossen Vermietung“ (279524).";
		expect(await refused(run({ stage_id: 1 }), /./)).toBe(`Phase 1 gibt es nicht.${choices}`);
		expect(await refused(run({ stage_id: 279501 }), /./)).toBe(`„100 Eigentümer“ ist keine Pipeline für Interessenten.${choices}`);
		expect(await refused(run({ stage_id: 279509 }), /./)).toBe(`„200 Investment“ ist eine Pipeline für Verkauf, das Objekt steht zur Miete.${choices}`);
		expect(await refused(run({ stage_id: 521629 }), /./)).toBe(`„300 Sontra“ gehört zu einem anderen Standort – das Objekt liegt in Hillscheid.${choices}`);
		expect(await refused(run({ stage_id: 279524 }), /./)).toBe(`„Abgeschlossen Vermietung“ (279524) ist eine Abschluss-Phase – die setzt ein Mensch in Propstack.${choices}`);
		await refused(run({ stage_id: 495503 }, { object: { marketing_type: "BUY" } }), /Pipeline für Vermietung, das Objekt steht zum Kauf\. .* „200 Investment“/);
	});

	it("eigene Pipeline: das Mandat gehört dort hinein, eine andere Halle am selben Ort nicht", async () => {
		const mandate = { city: "Leverkusen", id: 6000001, project_id: 516623 };
		const own = run({ object_id: 6000001, stage_id: 483410 }, { object: mandate });
		expect((await own.result).result).toMatchObject({ created: true, pipeline: "300 Leverkusen" });
		expect(own.of("searchDeals")[0]).toEqual([{ deal_pipeline_id: 251265, per: 100 }]);
		expect(await refused(run({ object_id: 6000001 }, { object: mandate }), /./)).toMatch(/^Für das Objekt gibt es eine eigene Pipeline: „300 Leverkusen“\. Nichts gespeichert\. Setzbar: „Kunde kontaktiert“ \(483408\)/);
		const neighbour = { city: "Leverkusen-Opladen", id: 6000002, project_id: 999 };
		await refused(run({ object_id: 6000002, stage_id: 483410 }, { object: neighbour }), /^„300 Leverkusen“ gehört zu einem anderen Objekt am selben Ort – bitte die allgemeine Pipeline nehmen\./);
		expect((await run({ object_id: 6000002 }, { object: neighbour }).result).result).toMatchObject({ pipeline: "300 Mieter" });
		// Einzelobjekt ohne Projekt (Lingen 6233232) gehört über die Objekt-ID dazu
		expect((await run({ object_id: 6233232, stage_id: 526087 }, { object: { city: "Lingen (Ems)", id: 6233232, marketing_type: "BUY", project_id: null } }).result).result).toMatchObject({ pipeline: "200 Lingen" });
	});

	it("Dublette: gleicher Kontakt und gleiches Objekt – offen oder abgesagt – wird nicht noch einmal angelegt", async () => {
		const row = { client_id: 38363861, created_at: "2026-12-02T17:48:19.670+01:00", deal_stage_id: 279518, id: 107762250, project_id: 603710, property_id: 6375202 };
		const open = run({}, { open: [row] });
		expect((await open.result).result).toEqual({
			blocked: "Dublette",
			created: false,
			duplicates: [{ created: "2026-12-02", id: 107762250, object_id: 6375202, pipeline: "300 Mieter", project_id: 603710, stage: "Exposé versendet Vermietung" }],
			hint: "Den Deal gibt es schon – nichts angelegt. Phase ändern: set_deal_stage.",
		});
		expect(open.of("createDeal")).toEqual([]);
		const lost = (await run({}, { lost: [row] }).result).result as { duplicates: unknown[]; hint: string };
		expect(lost.duplicates).toEqual([expect.objectContaining({ abgesagt: true, id: 107762250 })]);
		expect(lost.hint).toMatch(/^Dieser Deal wurde schon abgesagt/);
		// anderer Kontakt zählt nicht; anderes Objekt im selben Projekt ist nur ein Hinweis
		const foreign = (await run({}, { object: MARKETED, open: [{ ...row, client_id: 1 }] }).result).result;
		expect(foreign).toMatchObject({ created: true });
		expect(foreign).not.toHaveProperty("related_deals");
		expect((await run({}, { object: MARKETED, open: [{ ...row, property_id: null }] }).result).result).toMatchObject({
			created: true,
			hints: ["Zum selben Projekt gibt es mit diesem Kontakt schon andere Deals (related_deals)."],
			related_deals: [{ id: 107762250 }],
		});
	});

	it("Eigentümer, archivierte und unbekannte Datensätze: abgewiesen; widerrufene Einwilligung: Hinweis", async () => {
		await refused(run({ contact_id: 37615753 }), /^Kontakt 37615753 ist Eigentümer von Objekt 6375202, kein Interessent\./);
		await refused(run({}, { contact: { ...TEST_CONTACT, archived: true } }), /^Kontakt 38363861 ist archiviert/);
		await refused(run({}, { object: { archived: true } }), /^Objekt 6375202 ist archiviert/);
		await refused(run({}, { contact: new PropstackError("Nicht gefunden (404)", 404) }), /^Kontakt 38363861 nicht gefunden \(404\) – kein Deal angelegt\.$/);
		expect((await run({}, { contact: { ...TEST_CONTACT, gdpr_status: 3 }, object: MARKETED }).result).result).toMatchObject({ hints: ["Der Kontakt hat seine Einwilligung widerrufen – vor dem Ansprechen klären."] });
	});

	it("verworfene Felder einzeln nachsetzen; bleibt Kontakt, Objekt oder Phase falsch, laut melden", async () => {
		const repaired = run({}, { dropOnCreate: ["broker_id"], object: MARKETED });
		expect((await repaired.result).result).toMatchObject({ read_back: "bestätigt" });
		expect(repaired.of("updateDeal")).toEqual([[109000001, { broker_id: 347158 }]]);
		const minor = (await run({}, { dropAlways: ["broker_id"] }).result).result;
		expect(minor).toMatchObject({ created: true, not_applied: ["broker_id"] });
		expect(minor).not.toHaveProperty("warning");
		for (const field of ["deal_stage_id", "property_id", "client_id"]) {
			const t = run({}, { dropAlways: [field] });
			const out = (await t.result).result as Record<string, unknown>;
			expect(out.warning, field).toMatch(new RegExp(`Propstack hat ${field} nicht übernommen – bitte sofort in Propstack prüfen`));
			expect(out, field).not.toHaveProperty("read_back");
			expect(t.updates.map((update) => [update[0], update[2]]), field).toEqual([["done_with_gaps", JSON.stringify([field])]]);
		}
	});

	// Den ersten Probe-Deals (109312210, 109312326) fehlte „Datum des Deals“; die Doku nennt das Feld date, die Antwort start_date
	it("Datum des Deals: wird mitgeschickt; verworfen kommt es unter dem Namen aus der Doku nach; fehlt es, nur melden", async () => {
		const repaired = run({}, { dropOnCreate: ["start_date"] });
		expect((await repaired.result).result).toMatchObject({ read_back: "bestätigt" });
		expect(repaired.of("updateDeal")).toEqual([[109000001, { date: NOW }]]);
		const without = (await run({}, { dropAlways: ["start_date", "date"] }).result).result;
		expect(without).toMatchObject({ created: true, not_applied: ["start_date"] });
		expect(without).not.toHaveProperty("warning");
		expect(without).not.toHaveProperty("read_back");
	});

	it("Antwort ohne ID: der neue Deal des Kontakts wird gesucht – auch {data: {id}} geht", async () => {
		const older = { client_id: 38363861, deal_stage_id: 495503, id: 5, project_id: 1, property_id: 2 };
		const found = run({}, { open: [older], response: { ok: true } });
		expect((await found.result).result).toMatchObject({ deal_id: 109000001, read_back: "bestätigt" });
		expect(found.of("searchDeals")).toHaveLength(3);
		const wrapped = run({}, { response: { data: { id: 109000001 } } });
		expect((await wrapped.result).result).toMatchObject({ deal_id: 109000001 });
		expect(wrapped.of("searchDeals")).toHaveLength(2);
	});

	it("Gegenlesen scheitert: nicht als geprüft melden; Anlegen scheitert: Fehler; ohne Write-Log nichts senden", async () => {
		const unread = run({}, { readError: new PropstackError("Propstack-Serverfehler (502)", 502) });
		const out = (await unread.result).result as Record<string, unknown>;
		expect(out.warning).toMatch(/ließ sich aber nicht prüfen – bitte in Propstack nachsehen, bevor es noch einmal versucht wird/);
		expect(out).not.toHaveProperty("read_back");
		expect(unread.updates.map((update) => [update[0], update[1]])).toEqual([["done_with_gaps", 109000001]]);
		const failing = run({}, { createError: new PropstackError("Propstack-Anfrage fehlgeschlagen (422)", 422) });
		await expect(failing.result).rejects.toThrow(/422/);
		expect(failing.updates.map((update) => update[0])).toEqual(["failed"]);
		const unlogged = run({}, { withoutDb: true });
		await expect(unlogged.result).rejects.toThrow(/Write-Log nicht verfügbar/);
		expect(unlogged.of("createDeal")).toEqual([]);
	});

	it("nur für Menschen: nicht im Service-Zugang", () => {
		expect(SERVICE_TOOLS.has("create_deal")).toBe(false);
	});
});

describe("Pipelines lesen", () => {
	it("Miete, Kauf und Ort aus dem Namen; „Solingen“ ist nicht „Lingen“", () => {
		expect(["300 Mieter", "200 Investment", "Kaltenkirchen", "100 Eigentümer"].map(pipelineMarketing)).toEqual(["RENT", "BUY", "BUY", undefined]);
		expect(["300 Mieter", "200 Investment", "Kaltenkirchen", "300 Leverkusen"].map(pipelinePlace)).toEqual([undefined, undefined, "kaltenkirchen", "leverkusen"]);
		expect([placeInCity("lingen", "Lingen (Ems)"), placeInCity("lingen", "Solingen"), placeInCity("leverkusen", "Leverkusen-Opladen"), placeInCity("sontra", "")]).toEqual([true, false, true, false]);
	});
});

describe("PropstackClient – Deal anlegen", () => {
	it("POST /v1/client_properties mit Wrapper client_property", async () => {
		const requests: { url: string; init?: RequestInit }[] = [];
		const fetchFn = (async (url: string, init?: RequestInit) => {
			requests.push({ init, url });
			return new Response(JSON.stringify({ id: 9, ok: true }), { status: 201 });
		}) as unknown as typeof fetch;
		expect(await new PropstackClient({ apiKey: "k", fetchFn }).createDeal({ client_id: 1, deal_stage_id: 3, property_id: 2 })).toEqual({ id: 9, ok: true });
		expect(`${requests[0].init?.method} ${requests[0].url}`).toBe("POST https://api.propstack.de/v1/client_properties");
		expect(JSON.parse(String(requests[0].init?.body))).toEqual({ client_property: { client_id: 1, deal_stage_id: 3, property_id: 2 } });
	});
});
