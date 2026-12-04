import { afterEach, describe, expect, it, vi } from "vitest";
import { DOCUMENT_UPLOAD_MAX_BYTES } from "../src/config";
import { type DocumentGrant, documentUploadUrl, handleDocumentUpload, INTERNAL_FLAGS, notInternal, toBase64 } from "../src/document-upload";
import { PropstackClient, PropstackError } from "../src/propstack-client";
import { SERVICE_TOOLS } from "../src/tools/service-rules";

// Dokument intern anhängen (Auftrag Florian, 04.12.2026: Mietangebot Logicor an COSCO an Rheine hängen).
// Propstack-Doku „Dokumente“ (gelesen 04.12.2026): POST /v1/documents {document: {property_id|project_id|client_id, title,
// doc: "data:…;base64,…", is_private, on_landing_page, is_exposee, is_floorplan}}; Liste {documents: [...], meta: {total_count}};
// Einzel-GET ohne Hülle. Antwort des Anlegens nicht beschrieben – deshalb beide Wege (ID oder Suche über den Titel).

const USER = { brokerId: 347158, email: "test@example.org", name: "Test" };
const TITLE = "Mietangebot Logicor an COSCO, 04.12.2026";
const PDF = new TextEncoder().encode("%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n");
const STORED = { broker_id: null, id: 4711, is_exposee: false, is_floorplan: false, is_private: true, on_landing_page: false, tags: [], title: TITLE, url: "https://…" };
const TOKEN = "B".repeat(43);

function fakeKv() {
	const store = new Map<string, string>();
	const kv = {
		delete: async (key: string) => void store.delete(key),
		get: async (key: string, type?: string) => {
			const value = store.get(key);
			return value === undefined ? null : type === "json" ? JSON.parse(value) : value;
		},
		put: async (key: string, value: string) => void store.set(key, value),
	} as unknown as KVNamespace;
	return { kv, store };
}

function fakeDb() {
	const rows: unknown[][] = [];
	const updates: unknown[][] = [];
	const db = {
		prepare: (sql: string) => ({
			bind: (...args: unknown[]) => ({
				run: async () => {
					if (sql.startsWith("INSERT INTO write_log")) rows.push(args);
					else if (sql.startsWith("UPDATE")) updates.push(args);
					return { meta: { changes: 1, last_row_id: rows.length || 1 } };
				},
			}),
		}),
	} as unknown as D1Database;
	return { db, rows, updates };
}

function grant(overrides: Partial<DocumentGrant> = {}): DocumentGrant {
	return {
		brokerId: 347158,
		email: USER.email,
		expiresAt: Date.now() + 600_000,
		target: { id: 603018, kind: "project", name: "Logistikhalle in (48) Rheine – Neubau an der A30" },
		title: TITLE,
		...overrides,
	};
}

interface ClientOptions {
	created?: unknown;
	/** Antworten des Einzel-GET der Reihe nach (die letzte gilt danach weiter) */
	stored?: Record<string, unknown>[];
	list?: Record<string, unknown>[];
	createError?: Error;
	getError?: Error;
}

function docClient(options: ClientOptions = {}) {
	const calls: { method: string; args: unknown[] }[] = [];
	const answers = options.stored ?? [STORED];
	let reads = 0;
	const client = {
		createDocument: async (...args: unknown[]) => {
			calls.push({ args, method: "createDocument" });
			if (options.createError) throw options.createError;
			return options.created === undefined ? { id: 4711 } : options.created;
		},
		getDocument: async (...args: unknown[]) => {
			calls.push({ args, method: "getDocument" });
			if (options.getError) throw options.getError;
			return answers[Math.min(reads++, answers.length - 1)];
		},
		listDocuments: async (...args: unknown[]) => {
			calls.push({ args, method: "listDocuments" });
			return { rows: options.list ?? [], total: options.list?.length ?? 0 };
		},
		updateDocument: async (...args: unknown[]) => {
			calls.push({ args, method: "updateDocument" });
			return {};
		},
	};
	return { calls, client: client as unknown as Pick<PropstackClient, "createDocument" | "getDocument" | "listDocuments" | "updateDocument"> };
}

function upload(files: { name: string; bytes: Uint8Array }[], field = "document[doc]", token = TOKEN) {
	const form = new FormData();
	for (const file of files) form.append(field, new File([file.bytes], file.name));
	return new Request(`https://propstack-mcp.kromeichpartner.workers.dev/upload/documents/${token}`, { body: form, method: "POST" });
}

async function setup(g: DocumentGrant = grant(), options: ClientOptions = {}, withDb = true) {
	const { kv, store } = fakeKv();
	store.set(`doc-upload:${TOKEN}`, JSON.stringify(g));
	const { db, rows, updates } = fakeDb();
	const env = { AUDIT_DB: withDb ? db : undefined, OAUTH_KV: kv, PROPSTACK_API_KEY: "k" } as unknown as Env;
	const { calls, client } = docClient(options);
	const send = async (request: Request) => {
		const response = await handleDocumentUpload(request, env, { createClient: () => client });
		return { body: (await response.json()) as Record<string, unknown>, status: response.status };
	};
	const sent = () => calls.filter((call) => call.method === "createDocument").map((call) => call.args[0] as Record<string, unknown>);
	return { calls, rows, send, sent, store, updates };
}

describe("document_upload_url – Einmal-Adresse", () => {
	it("bindet Nutzer, Ziel und Titel; das Ziel muss existieren", async () => {
		const { kv, store } = fakeKv();
		const calls: string[] = [];
		const client = {
			getProject: async (id: number) => {
				calls.push(`getProject ${id}`);
				return { id, name: "Logistikhalle in (48) Rheine – Neubau an der A30" };
			},
		} as unknown as PropstackClient;
		const out = await documentUploadUrl({ client, db: undefined, kv, now: () => new Date("2026-12-04T17:40:00Z"), user: USER }, { project_id: 603018, title: TITLE });
		const result = out.result as Record<string, unknown>;
		expect(result.upload_url).toMatch(/^https:\/\/propstack-mcp\.kromeichpartner\.workers\.dev\/upload\/documents\/[A-Za-z0-9_-]{43}$/);
		expect(result).toMatchObject({
			expires_at: "2026-12-04T17:55:00.000Z",
			formats: "PDF",
			target: { id: 603018, name: "Logistikhalle in (48) Rheine – Neubau an der A30", type: "project" },
			title: TITLE,
		});
		expect(result.curl).toBe(`curl -sS -F "document[doc]=@datei.pdf" "${result.upload_url}"`);
		expect(calls).toEqual(["getProject 603018"]);
		const [key, value] = [...store.entries()][0];
		expect(key).toMatch(/^doc-upload:[A-Za-z0-9_-]{43}$/);
		expect(JSON.parse(value)).toMatchObject({ brokerId: 347158, email: "test@example.org", target: { id: 603018, kind: "project" }, title: TITLE });
	});

	it("Kontakt als Ziel; genau ein Ziel; ein Dateiname ist kein Titel", async () => {
		const { kv } = fakeKv();
		const client = { getContact: async () => ({ name: "Charlie Qu (COSCO SHIPPING Lines (Germany) GmbH)" }) } as unknown as PropstackClient;
		const deps = { client, db: undefined, kv, user: USER };
		const out = await documentUploadUrl(deps, { contact_id: 37297673, title: TITLE });
		expect((out.result as Record<string, unknown>).target).toEqual({ id: 37297673, name: "Charlie Qu (COSCO SHIPPING Lines (Germany) GmbH)", type: "contact" });
		await expect(documentUploadUrl(deps, { object_id: 2778066, project_id: 603018, title: TITLE })).rejects.toThrow("Genau eins von object_id, project_id oder contact_id angeben.");
		await expect(documentUploadUrl(deps, { title: TITLE })).rejects.toThrow(/Genau eins/);
		await expect(documentUploadUrl(deps, { contact_id: 37297673, title: "2026-12-04_LOGICOR_Rheine_Rental_offer.pdf" })).rejects.toThrow(/kein Dateiname/);
	});

	it("nur für Menschen: nicht im Service-Zugang", () => {
		expect(SERVICE_TOOLS.has("document_upload_url")).toBe(false);
	});
});

describe("Dokument-Upload-Endpunkt", () => {
	it("legt das PDF intern an, liest gegen und verbraucht die Adresse", async () => {
		const { calls, rows, send, sent, store, updates } = await setup();
		const { body, status } = await send(upload([{ bytes: PDF, name: "angebot.pdf" }]));
		expect(status).toBe(200);
		const [document] = sent();
		expect(Object.keys(document).sort()).toEqual(["doc", "is_exposee", "is_floorplan", "is_private", "on_landing_page", "project_id", "title"]);
		expect(document).toMatchObject({ ...INTERNAL_FLAGS, project_id: 603018, title: TITLE });
		const doc = String(document.doc);
		expect(doc.startsWith("data:application/pdf;base64,JVBERi0")).toBe(true);
		expect(new Uint8Array(atob(doc.split(",")[1]).split("").map((char) => char.charCodeAt(0)))).toEqual(PDF);
		expect(body).toEqual({
			document: { id: 4711, is_exposee: false, is_floorplan: false, is_private: true, on_landing_page: false, title: TITLE },
			note: "Intern angehängt. Öffentlich machen (Exposé, Landing Page, Grundriss) nur in Propstack.",
			read_back: "bestätigt",
			target: { id: 603018, name: "Logistikhalle in (48) Rheine – Neubau an der A30", type: "project" },
		});
		expect(calls.map((call) => call.method)).toEqual(["createDocument", "getDocument"]);
		expect(store.size).toBe(0);
		// Write-Log: Spalten ts, user_email, broker_id, tool, entity, entity_id, action, before, request, …
		expect(rows[0].slice(1, 7)).toEqual(["test@example.org", 347158, "document_upload", "document", null, "create"]);
		expect(JSON.parse(rows[0][8] as string)).toMatchObject({ bytes: PDF.length, file: "angebot.pdf", is_private: true, title: TITLE });
		expect(updates.map((update) => [update[0], update[1]])).toEqual([["done", 4711]]);
	});

	it("Objekt und Kontakt als Ziel: property_id bzw. client_id", async () => {
		for (const [kind, key] of [
			["property", "property_id"],
			["client", "client_id"],
		] as const) {
			const { send, sent } = await setup(grant({ target: { id: 99, kind } }));
			expect((await send(upload([{ bytes: PDF, name: "a.pdf" }]))).status).toBe(200);
			expect(sent()[0][key]).toBe(99);
		}
	});

	it("kein PDF, keine, zwei oder zu große Dateien: nichts hochgeladen, die Adresse bleibt für einen neuen Versuch", async () => {
		const tooBig = new Uint8Array(DOCUMENT_UPLOAD_MAX_BYTES + 1);
		tooBig.set(PDF);
		const cases: [Request, RegExp][] = [
			[upload([{ bytes: new TextEncoder().encode("PK\u0003\u0004word"), name: "angebot.docx" }]), /angebot\.docx: kein PDF/],
			[upload([]), /Keine Datei gefunden/],
			[upload([{ bytes: PDF, name: "a.pdf" }, { bytes: PDF, name: "b.pdf" }]), /Genau ein Dokument je Adresse – gesendet: 2/],
			[upload([{ bytes: tooBig, name: "riesig.pdf" }]), /riesig\.pdf: größer als 10 MB/],
		];
		for (const [request, expected] of cases) {
			const { send, sent, store } = await setup();
			const { body, status } = await send(request);
			expect(status).toBe(400);
			expect(String(body.error)).toMatch(expected);
			expect(sent()).toEqual([]);
			expect(store.size).toBe(1);
		}
	});

	it("Adresse unbekannt oder abgelaufen, falsche Methode, kein Formular", async () => {
		const expired = await setup(grant({ expiresAt: Date.now() - 1 }));
		expect((await expired.send(upload([{ bytes: PDF, name: "a.pdf" }]))).status).toBe(404);
		const unknown = await setup();
		expect((await unknown.send(upload([{ bytes: PDF, name: "a.pdf" }], "document[doc]", "C".repeat(43)))).status).toBe(404);
		const url = `https://propstack-mcp.kromeichpartner.workers.dev/upload/documents/${TOKEN}`;
		expect((await unknown.send(new Request(url, { method: "GET" }))).status).toBe(405);
		expect((await unknown.send(new Request(url, { body: PDF, headers: { "Content-Type": "application/pdf" }, method: "POST" }))).status).toBe(400);
		expect(unknown.sent()).toEqual([]);
	});

	it("Schlüssel ohne Recht „Dokumente“: klare Meldung, Write-Log „failed“", async () => {
		const { send, updates } = await setup(grant(), { createError: new PropstackError("Propstack hat den Zugriff verweigert (401).", 401) });
		const { body, status } = await send(upload([{ bytes: PDF, name: "a.pdf" }]));
		expect(status).toBe(502);
		expect(body.error).toBe(
			"Dem Propstack-Schlüssel des Connectors fehlt das Recht „Dokumente“ (Propstack → Verwaltung → API-Schlüssel: Dokumente lesen, anlegen, bearbeiten – ohne Löschen). Nichts hochgeladen.",
		);
		expect(updates.map((update) => update[0])).toEqual(["failed"]);
	});

	it("Propstack übernimmt einen Schalter beim Anlegen nicht: per PUT nachsetzen, dann bestätigt", async () => {
		const { calls, send, updates } = await setup(grant(), { stored: [{ ...STORED, is_private: false }, STORED] });
		const { body, status } = await send(upload([{ bytes: PDF, name: "a.pdf" }]));
		expect(status).toBe(200);
		expect(body.read_back).toBe("bestätigt – is_private hat Propstack beim Anlegen nicht übernommen, per PUT nachgesetzt");
		expect(calls.filter((call) => call.method === "updateDocument").map((call) => call.args)).toEqual([[4711, { ...INTERNAL_FLAGS }]]);
		expect(updates.map((update) => update[0])).toEqual(["done"]);
	});

	it("bleibt ein Schalter falsch: laute Meldung statt Erfolg, Write-Log „done_with_gaps“", async () => {
		const { send, updates } = await setup(grant(), { stored: [{ ...STORED, is_private: false, on_landing_page: true }] });
		const { body, status } = await send(upload([{ bytes: PDF, name: "a.pdf" }]));
		expect(status).toBe(502);
		expect(body.error).toBe(
			`Dokument 4711 „${TITLE}“ angelegt, aber NICHT als intern bestätigt (is_private=false, on_landing_page=true). Bitte sofort in Propstack prüfen: privat stellen, aus Exposé und Landing Page nehmen.`,
		);
		expect(updates.map((update) => [update[0], update[2]])).toEqual([["done_with_gaps", JSON.stringify(["is_private", "on_landing_page"])]]);
	});

	it("Propstack nennt keine ID: das neueste Dokument mit dem Titel am Ziel finden", async () => {
		const { calls, send } = await setup(grant(), { created: {}, list: [{ ...STORED, id: 4712, title: "Anderes" }, { ...STORED, id: 4713 }] });
		const { body, status } = await send(upload([{ bytes: PDF, name: "a.pdf" }]));
		expect(status).toBe(200);
		expect(body).toMatchObject({ document: { id: 4713 }, read_back: "bestätigt" });
		expect(calls.find((call) => call.method === "listDocuments")?.args).toEqual([{ order_by: "created_at,desc", per: 20, project: 603018 }]);
	});

	it("Gegenlesen scheitert: angelegt, aber „nicht prüfbar“", async () => {
		const { send, updates } = await setup(grant(), { getError: new PropstackError("Propstack-Serverfehler (502)", 502) });
		const { body, status } = await send(upload([{ bytes: PDF, name: "a.pdf" }]));
		expect(status).toBe(200);
		expect(body.read_back).toBe("nicht prüfbar (Propstack-Serverfehler (502)) – bitte in Propstack nachsehen, ob das Dokument da und privat ist");
		expect(updates.map((update) => [update[0], update[1]])).toEqual([["done_with_gaps", 4711]]);
	});

	it("ohne Write-Log wird nichts hochgeladen (fail-closed)", async () => {
		const { send, sent } = await setup(grant(), {}, false);
		expect((await send(upload([{ bytes: PDF, name: "a.pdf" }]))).status).toBe(503);
		expect(sent()).toEqual([]);
	});
});

describe("Bausteine", () => {
	afterEach(() => vi.unstubAllGlobals());

	it("toBase64: über Buffer und ohne Buffer dasselbe", () => {
		const bytes = new Uint8Array(70_000).map((_, index) => (index * 7) % 256);
		const withBuffer = toBase64(bytes);
		vi.stubGlobal("Buffer", undefined);
		expect(toBase64(bytes)).toBe(withBuffer);
		expect(toBase64(PDF.subarray(0, 8))).toBe("JVBERi0xLjQ=");
	});

	it("notInternal ist streng: fehlende oder leere Werte gelten als nicht bestätigt", () => {
		expect(notInternal(STORED)).toEqual([]);
		expect(notInternal({ ...STORED, is_floorplan: null, is_private: undefined })).toEqual(["is_floorplan", "is_private"]);
	});
});

describe("PropstackClient – Dokumente", () => {
	it("POST/PUT mit Wrapper document, Einzel-GET, Liste {documents, meta}", async () => {
		const requests: { url: string; init?: RequestInit }[] = [];
		const responses = [
			new Response(JSON.stringify({ id: 4711 }), { status: 200 }),
			new Response(JSON.stringify(STORED), { status: 200 }),
			new Response(JSON.stringify({ documents: [STORED], meta: { total_count: 1 } }), { status: 200 }),
			new Response("", { status: 200 }),
		];
		const fetchFn = (async (url: string, init?: RequestInit) => {
			requests.push({ init, url });
			return responses.shift()!;
		}) as unknown as typeof fetch;
		const client = new PropstackClient({ apiKey: "k", fetchFn });
		expect(await client.createDocument({ project_id: 603018, title: TITLE })).toEqual({ id: 4711 });
		expect(await client.getDocument(4711)).toEqual(STORED);
		expect(await client.listDocuments({ order_by: "created_at,desc", project: 603018 })).toEqual({ rows: [STORED], total: 1 });
		await client.updateDocument(4711, { is_private: true });
		expect(requests.map((request) => `${request.init?.method ?? "GET"} ${request.url}`)).toEqual([
			"POST https://api.propstack.de/v1/documents",
			"GET https://api.propstack.de/v1/documents/4711",
			"GET https://api.propstack.de/v1/documents?order_by=created_at%2Cdesc&project=603018",
			"PUT https://api.propstack.de/v1/documents/4711",
		]);
		expect(JSON.parse(String(requests[0].init?.body))).toEqual({ document: { project_id: 603018, title: TITLE } });
		expect(JSON.parse(String(requests[3].init?.body))).toEqual({ document: { is_private: true } });
	});
});
