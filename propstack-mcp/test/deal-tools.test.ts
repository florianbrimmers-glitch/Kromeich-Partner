import { describe, expect, it } from "vitest";
import { type Page, PropstackClient, PropstackError } from "../src/propstack-client";
import { stageIndex } from "../src/propstack/mappers";
import { DEAL_STAGE_TEST_ONLY, finalStage, PROBE_DEALS, setDealStage, stageChoices } from "../src/tools/deal-tools";
import { SERVICE_TOOLS } from "../src/tools/service-rules";

// Deal-Phase ändern (Auftrag Florian, 03.12.2026: „Ich wollte einen Deal auf Besichtigung durchgeführt setzen“).
// Formen nur gelesen am 03.12.2026:
// - GET /v1/client_properties/107762250 → {data: {id, deal_stage_id, deal_pipeline_id, deal_stage_chance, client_id,
//   property_id, project_id, broker_id, note, reservation_reason_id, sold_price, …}}; unbekannte ID → 404
//   {"errors": ["ClientProperty mit der id=\"1\" konnte nicht gefunden werden."]}.
// - GET /v1/deal_pipelines → position überall 0; „Absage“ und „Vorauswahl“ haben beide chance 0.05; „300 Leverkusen“
//   schließt mit „Deal “ (mit Leerzeichen, chance 1.0).
// - Testkontakt 38363861 → groups [{id: 507349, name: "Investor"}, {id: 722243, name: "MCP-TEST"}];
//   Testobjekt 6375202 (new=1) → property_groups [{id: 722244, name: "MCP-TEST"}], group_ids [722244].

const USER = { brokerId: 347158, email: "test@example.org", name: "Test" };
const page = (rows: Record<string, unknown>[]): Page => ({ rows, total: rows.length });

const PIPELINES = [
	{
		deal_stages: [
			{ chance: 0.05, id: 495503, name: "Vorauswahl", position: 0 },
			{ chance: 0.1, id: 543733, name: "On Hold", position: 0 },
			{ chance: 0.2, id: 279518, name: "Exposé versendet Vermietung", position: 0 },
			{ chance: 0.3, id: 279519, name: "Besichtigung vereinbart Vermietung", position: 0 },
			{ chance: 0.4, id: 279520, name: "Besichtigung stattgefunden Vermietung", position: 0 },
			{ chance: 1.0, id: 279524, name: "Abgeschlossen Vermietung", position: 0 },
		],
		id: 156095,
		name: "300 Mieter",
	},
	{
		deal_stages: [
			{ chance: 0.05, id: 526086, name: "Absage", position: 0 },
			{ chance: 0.2, id: 526088, name: "Besichtigung vereinbart", position: 0 },
			{ chance: 0.3, id: 526089, name: "Besichtigung stattgefunden", position: 0 },
			{ chance: 1.0, id: 526094, name: "Abgeschlossen Verkauf", position: 0 },
		],
		id: 268723,
		name: "200 Lingen",
	},
	{ deal_stages: [{ chance: 1.0, id: 483415, name: "Deal ", position: 0 }], id: 251265, name: "300 Leverkusen" },
];

const DEAL = {
	broker_id: 347158,
	client_id: 38363861,
	deal_pipeline_id: 156095,
	deal_stage_chance: 0.3,
	deal_stage_id: 279519,
	id: 900001,
	note: null,
	project_id: null,
	property_id: 6375202,
	reservation_reason_id: null,
	sold_price: null,
};
const TEST_CONTACT = {
	groups: [
		{ id: 507349, name: "Investor" },
		{ id: 722243, name: "MCP-TEST" },
	],
	id: 38363861,
	name: "Dr. Max MCP-Testkontakt Abnahme",
};
const TEST_OBJECT = { group_ids: [722244], id: 6375202, name: "MCP-TEST Hillscheid T5", property_groups: [{ id: 722244, name: "MCP-TEST" }] };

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
	deal?: Record<string, unknown>;
	contact?: unknown;
	object?: unknown;
	dealError?: Error;
	/** Propstack antwortet 200, übernimmt die Phase aber nicht */
	ignoreWrite?: boolean;
	readBackError?: Error;
	writeError?: Error;
}

function world(options: WorldOptions = {}) {
	const state: Record<string, unknown> = { ...DEAL, ...options.deal };
	const calls: { method: string; args: unknown[] }[] = [];
	let dealReads = 0;
	const orThrow = (value: unknown, fallback: unknown) => {
		if (value instanceof Error) throw value;
		return value ?? fallback;
	};
	const impl: Record<string, (...args: never[]) => unknown> = {
		getContact: () => orThrow(options.contact, TEST_CONTACT),
		getDeal: () => {
			dealReads++;
			if (options.dealError) throw options.dealError;
			if (dealReads > 1 && options.readBackError) throw options.readBackError;
			return { ...state };
		},
		getUnit: () => orThrow(options.object, TEST_OBJECT),
		listDealPipelines: () => page(PIPELINES),
		listGroups: (entity: string) =>
			page(entity === "for_clients" ? [{ id: 507349, name: "Investor" }, { id: 722243, name: "MCP-TEST" }] : [{ id: 722244, name: "MCP-TEST" }]),
		updateDeal: (_id: number, fields: Record<string, unknown>) => {
			if (options.writeError) throw options.writeError;
			if (!options.ignoreWrite) Object.assign(state, fields);
			return { data: { id: state.id } };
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
	const wrote = () => calls.some((call) => call.method === "updateDeal");
	return { calls, client, state, wrote };
}

const TO_VIEWED = { deal_id: 900001, stage_id: 279520 };

describe("set_deal_stage – Deal-Phase ändern (Auftrag 03.12.2026)", () => {
	it("setzt die Phase, liest gegen, sichert die alte im Write-Log und nennt den Weg zurück", async () => {
		const { calls, client } = world();
		const db = fakeDb();
		const out = await setDealStage({ client, db: db.db, user: USER }, TO_VIEWED);
		expect(calls.filter((call) => call.method === "updateDeal").map((call) => call.args)).toEqual([[900001, { deal_stage_id: 279520 }]]);
		expect(out).toEqual({
			count: 1,
			result: {
				changed: true,
				contact: { id: 38363861, name: "Dr. Max MCP-Testkontakt Abnahme" },
				deal_id: 900001,
				object: { id: 6375202, name: "MCP-TEST Hillscheid T5" },
				pipeline: "300 Mieter",
				read_back: "bestätigt",
				stage_after: { id: 279520, name: "Besichtigung stattgefunden Vermietung" },
				stage_before: { id: 279519, name: "Besichtigung vereinbart Vermietung" },
				undo: "set_deal_stage mit deal_id 900001 und stage_id 279519",
			},
		});
		// Spalten: ts, user_email, broker_id, tool, entity, entity_id, action, before, request, …
		expect(db.rows).toHaveLength(1);
		expect(db.rows[0].slice(1, 7)).toEqual(["test@example.org", 347158, "set_deal_stage", "deal", 900001, "update"]);
		expect(JSON.parse(db.rows[0][7] as string)).toEqual({ deal_stage_id: 279519, stage: "Besichtigung vereinbart Vermietung" });
		expect(JSON.parse(db.rows[0][8] as string)).toEqual({ deal_stage_id: 279520 });
		expect(db.updates.map((update) => update[0])).toEqual(["done"]);
		// gegengelesen: der Deal wurde nach dem Speichern noch einmal geladen
		expect(calls.filter((call) => call.method === "getDeal")).toHaveLength(2);
	});

	it("rückwärts geht auch – so wird eine Änderung zurückgenommen", async () => {
		const { client } = world({ deal: { deal_stage_id: 279520 } });
		const out = await setDealStage({ client, db: fakeDb().db, user: USER }, { deal_id: 900001, stage_id: 279519 });
		expect(out.result).toMatchObject({ changed: true, stage_after: { id: 279519 }, undo: "set_deal_stage mit deal_id 900001 und stage_id 279520" });
	});

	it("Probebetrieb ist eingeschaltet: ohne Merkmal MCP-TEST an Kontakt oder Objekt wird nichts geschrieben", async () => {
		expect(DEAL_STAGE_TEST_ONLY).toBe(true);
		const cases: [string, WorldOptions, RegExp][] = [
			["Kontakt ohne Merkmal", { contact: { groups: [{ id: 507349, name: "Investor" }], id: 38363861, name: "Echter Kunde" } }, /Kontakt 38363861 ohne Merkmal MCP-TEST/],
			["Objekt ohne Merkmal", { object: { group_ids: [], id: 6375202, name: "Echte Halle", property_groups: [] } }, /Objekt 6375202 ohne Merkmal MCP-TEST/],
			["Kontakt nicht lesbar", { contact: new PropstackError("Propstack-Serverfehler (502)", 502) }, /Kontakt 38363861 nicht lesbar/],
			["Objekt nicht lesbar", { object: new PropstackError("Nicht gefunden (404)", 404) }, /Objekt 6375202 nicht lesbar/],
			["kein Kontakt", { deal: { client_id: null } }, /kein Kontakt am Deal/],
		];
		for (const [what, options, expected] of cases) {
			const { client, wrote } = world(options);
			const db = fakeDb();
			const error = await setDealStage({ client, db: db.db, user: USER }, TO_VIEWED).catch((caught: unknown) => caught);
			expect(error, what).toBeInstanceOf(PropstackError);
			expect((error as Error).message, what).toMatch(/^Probebetrieb: set_deal_stage arbeitet bis zur Freigabe durch Florian nur an Test-Deals/);
			expect((error as Error).message, what).toMatch(expected);
			expect(wrote(), what).toBe(false);
			expect(db.rows, what).toHaveLength(0);
		}
	});

	it("Probe am echten Deal (Freigabe Florian 04.12.2026): nur Deal 107762250 kommt ohne Merkmal durch", async () => {
		expect([...PROBE_DEALS]).toEqual([107762250]);
		const real: WorldOptions = {
			contact: { groups: [{ id: 409478, name: "Mietinteressent" }], id: 37297673, name: "Charlie Qu (COSCO SHIPPING Lines (Germany) GmbH)" },
			object: { group_ids: [], id: 2778066, name: "Unit 1 + 2", property_groups: [] },
		};
		const probe = world({ ...real, deal: { client_id: 37297673, id: 107762250, property_id: 2778066 } });
		const out = await setDealStage({ client: probe.client, db: fakeDb().db, user: USER }, { deal_id: 107762250, stage_id: 279520 });
		expect(out.result).toMatchObject({ changed: true, contact: { id: 37297673 }, deal_id: 107762250, read_back: "bestätigt" });
		expect(probe.calls.some((call) => call.method === "listGroups")).toBe(false);
		// jeder andere echte Deal bleibt gesperrt
		const other = world({ ...real, deal: { client_id: 37297673, property_id: 2778066 } });
		await expect(setDealStage({ client: other.client, db: fakeDb().db, user: USER }, TO_VIEWED)).rejects.toThrow(/^Probebetrieb: .*Deal 900001: Kontakt 37297673 ohne Merkmal MCP-TEST, Objekt 2778066 ohne Merkmal MCP-TEST/);
		expect(other.wrote()).toBe(false);
	});

	it("Deal ohne Objekt (nur Projekt): im Probebetrieb reicht der Testkontakt; das Ergebnis nennt das Projekt", async () => {
		const { calls, client } = world({ deal: { project_id: 623542, property_id: null } });
		const out = await setDealStage({ client, db: fakeDb().db, user: USER }, TO_VIEWED);
		expect(out.result).toMatchObject({ changed: true, project_id: 623542 });
		expect(out.result).not.toHaveProperty("object");
		expect(calls.some((call) => call.method === "getUnit")).toBe(false);
	});

	it("nach der Freigabe (testOnly: false) auch echte Deals – ohne Merkmal-Abfrage", async () => {
		const { calls, client } = world({ contact: { groups: [], id: 38363861, name: "Echter Kunde" }, object: { id: 6375202, name: "Echte Halle", property_groups: [] } });
		const out = await setDealStage({ client, db: fakeDb().db, testOnly: false, user: USER }, TO_VIEWED);
		expect(out.result).toMatchObject({ changed: true, contact: { name: "Echter Kunde" }, read_back: "bestätigt" });
		expect(calls.some((call) => call.method === "listGroups")).toBe(false);
	});

	it("Phase aus einer anderen Pipeline: abgewiesen, die Meldung nennt die Phasen der Pipeline des Deals", async () => {
		for (const stageId of [526089, 1]) {
			const { calls, client } = world();
			const error = await setDealStage({ client, db: fakeDb().db, user: USER }, { deal_id: 900001, stage_id: stageId }).catch((caught: unknown) => caught);
			expect((error as Error).message).toBe(
				`Phase ${stageId} gehört nicht zur Pipeline „300 Mieter“ von Deal 900001. Setzbar: „Vorauswahl“ (495503), „On Hold“ (543733), „Exposé versendet Vermietung“ (279518), „Besichtigung vereinbart Vermietung“ (279519), „Besichtigung stattgefunden Vermietung“ (279520). Nur in Propstack: „Abgeschlossen Vermietung“ (279524).`,
			);
			expect(calls.map((call) => call.method)).toEqual(["getDeal", "listDealPipelines"]);
		}
	});

	it("Abschluss und Absage setzt ein Mensch: abgewiesen, bevor irgendetwas geschrieben wird", async () => {
		const closing = world();
		await expect(setDealStage({ client: closing.client, db: fakeDb().db, user: USER }, { deal_id: 900001, stage_id: 279524 })).rejects.toThrow(
			/^„Abgeschlossen Vermietung“ \(279524\) ist eine Abschluss-Phase – die setzt ein Mensch in Propstack \(Marktentscheidung mit Folgen fürs Objekt\)\. Nichts gespeichert\./,
		);
		const rejection = world({ deal: { deal_pipeline_id: 268723, deal_stage_id: 526088 } });
		await expect(setDealStage({ client: rejection.client, db: fakeDb().db, user: USER }, { deal_id: 900001, stage_id: 526086 })).rejects.toThrow(
			/^„Absage“ \(526086\) ist eine Absage-Phase – die setzt ein Mensch in Propstack \(gehört zu einem Absagegrund\)/,
		);
		expect(closing.wrote() || rejection.wrote()).toBe(false);
	});

	it("Deal schon abgeschlossen, abgesagt oder mit Absagegrund: nicht anfassen", async () => {
		const cases: [Record<string, unknown>, RegExp][] = [
			[{ deal_stage_id: 279524 }, /^Deal 900001 steht auf „Abgeschlossen Vermietung“ \(279524\) \(Abschluss\) – ändern nur in Propstack/],
			[{ deal_pipeline_id: 268723, deal_stage_id: 526086 }, /^Deal 900001 steht auf „Absage“ \(526086\) \(Absage\)/],
			[{ reservation_reason_id: 256998 }, /^Deal 900001 ist abgesagt \(Absagegrund gesetzt\)/],
		];
		for (const [deal, expected] of cases) {
			const { client, wrote } = world({ deal });
			await expect(setDealStage({ client, db: fakeDb().db, user: USER }, TO_VIEWED)).rejects.toThrow(expected);
			expect(wrote()).toBe(false);
		}
	});

	it("Deal steht schon auf der Phase: nichts geschrieben, kein Write-Log", async () => {
		const { client, wrote } = world();
		const db = fakeDb();
		const out = await setDealStage({ client, db: db.db, user: USER }, { deal_id: 900001, stage_id: 279519 });
		expect(out.result).toMatchObject({ changed: false, note: "Deal steht schon auf „Besichtigung vereinbart Vermietung“ (279519) – nichts gespeichert." });
		expect(wrote()).toBe(false);
		expect(db.rows).toHaveLength(0);
	});

	it("Propstack antwortet 200, übernimmt die Phase aber nicht: Fehler statt Erfolg, Write-Log „failed“", async () => {
		const { client } = world({ ignoreWrite: true });
		const db = fakeDb();
		await expect(setDealStage({ client, db: db.db, user: USER }, TO_VIEWED)).rejects.toThrow(
			"Propstack hat die Phase nicht übernommen – Deal 900001 steht laut Gegenlesen auf „Besichtigung vereinbart Vermietung“ (279519) (angefragt: „Besichtigung stattgefunden Vermietung“ (279520)). Bitte in Propstack prüfen.",
		);
		expect(db.updates).toHaveLength(1);
		expect(db.updates[0][0]).toBe("failed");
		expect(db.updates[0][2]).toBe(JSON.stringify(["deal_stage_id"]));
	});

	it("Gegenlesen scheitert: gespeichert, aber „nicht prüfbar“ – Write-Log „done_with_gaps“", async () => {
		const { client } = world({ readBackError: new PropstackError("Propstack-Serverfehler (502)", 502) });
		const db = fakeDb();
		const out = await setDealStage({ client, db: db.db, user: USER }, TO_VIEWED);
		expect(out.result).toMatchObject({ changed: true, read_back: "nicht prüfbar (Propstack-Serverfehler (502)) – bitte in Propstack nachsehen" });
		expect(db.updates.map((update) => update[0])).toEqual(["done_with_gaps"]);
	});

	it("Speichern scheitert: Fehler weiterreichen, Write-Log „failed“", async () => {
		const message = "Propstack-Serverfehler (500) Status der Änderung unklar – bitte in Propstack prüfen.";
		const { client } = world({ writeError: new PropstackError(message, 500) });
		const db = fakeDb();
		await expect(setDealStage({ client, db: db.db, user: USER }, TO_VIEWED)).rejects.toThrow(message);
		expect(db.updates.map((update) => [update[0], update[3]])).toEqual([["failed", message]]);
	});

	it("ohne Write-Log wird nichts gespeichert (fail-closed)", async () => {
		const { client, wrote } = world();
		await expect(setDealStage({ client, db: undefined, user: USER }, TO_VIEWED)).rejects.toThrow(/Write-Log nicht verfügbar/);
		expect(wrote()).toBe(false);
	});

	it("unbekannter Deal: verständliche Meldung statt „Nicht gefunden (404)“", async () => {
		const { client, wrote } = world({ dealError: new PropstackError("Nicht gefunden (404)", 404) });
		await expect(setDealStage({ client, db: fakeDb().db, user: USER }, TO_VIEWED)).rejects.toThrow("Deal 900001 nicht gefunden (404) – die ID steht in search_deals.");
		expect(wrote()).toBe(false);
	});

	it("finalStage: Abschluss an der Chance 1.0, Absage am Namen – „Vorauswahl“ hat auch 0.05 und bleibt setzbar", () => {
		const index = stageIndex(PIPELINES);
		expect(finalStage(index.get(495503)!)).toBeUndefined();
		expect(finalStage(index.get(526086)!)).toBe("Absage");
		expect(finalStage(index.get(279524)!)).toBe("Abschluss");
		expect(finalStage(index.get(483415)!)).toBe("Abschluss");
		expect(stageChoices(index, 251265)).toBe("Setzbar: keine. Nur in Propstack: „Deal“ (483415).");
	});

	it("nur für Menschen: steht nicht im Service-Zugang (Objekte-Handler)", () => {
		expect(SERVICE_TOOLS.has("set_deal_stage")).toBe(false);
	});
});

describe("PropstackClient – einzelner Deal", () => {
	it("getDeal packt {data} aus, 404 bleibt ein PropstackError; updateDeal schickt nur die Phase im Wrapper client_property", async () => {
		const requests: { url: string; init?: RequestInit }[] = [];
		const responses = [
			new Response(JSON.stringify({ data: { deal_stage_id: 279519, id: 107762250 } }), { status: 200 }),
			new Response(JSON.stringify({ errors: ['ClientProperty mit der id="1" konnte nicht gefunden werden.'] }), { status: 404 }),
			new Response(JSON.stringify({ id: 107762250 }), { status: 200 }),
		];
		const fetchFn = (async (url: string, init?: RequestInit) => {
			requests.push({ init, url });
			const next = responses.shift();
			if (!next) throw new Error("keine weitere Antwort");
			return next;
		}) as unknown as typeof fetch;
		const client = new PropstackClient({ apiKey: "k", fetchFn });
		expect(await client.getDeal(107762250)).toEqual({ deal_stage_id: 279519, id: 107762250 });
		expect(requests[0].url).toBe("https://api.propstack.de/v1/client_properties/107762250");
		await expect(client.getDeal(1)).rejects.toMatchObject({ status: 404 });
		await client.updateDeal(107762250, { deal_stage_id: 279520 });
		expect(requests[2].url).toBe("https://api.propstack.de/v1/client_properties/107762250");
		expect(requests[2].init?.method).toBe("PUT");
		expect(JSON.parse(String(requests[2].init?.body))).toEqual({ client_property: { deal_stage_id: 279520 } });
	});
});
