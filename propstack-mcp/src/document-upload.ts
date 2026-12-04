import { z } from "zod";
import { writeAuditEntry } from "./audit";
import { DOCUMENT_UPLOAD_MAX_BYTES, DOCUMENT_UPLOAD_TTL_SECONDS, PUBLIC_BASE_URL } from "./config";
import { newUploadToken } from "./image-upload";
import { scalar } from "./propstack/mappers";
import { PropstackClient, PropstackError } from "./propstack-client";
import { id } from "./tools/params";
import type { ToolOutput } from "./tools/read-tools";
import type { WriteDeps } from "./tools/write-tools";
import { beginWrite, finishWrite } from "./write-log";

// Dokument (PDF) intern anhängen (Auftrag Florian, 04.12.2026: Mietangebot Logicor an COSCO an Rheine hängen).
// Ablauf wie image_upload_url: Das Tool erzeugt eine Einmal-Adresse (15 min, genau ein Dokument, an Nutzer, Ziel und Titel
// gebunden), die Sitzung lädt per curl hoch, der Worker reicht das Dokument an Propstack weiter. Kein Schlüssel verlässt
// den Server.
// Propstack-Doku „Dokumente“ (gelesen 04.12.2026): POST /v1/documents, Wrapper document, Datei als Base64 in doc
// (Beispiel mit data:-Präfix), Ziel property_id | project_id | client_id (nur eins; Deals gehen nicht), Schalter
// is_private, on_landing_page, is_exposee, is_floorplan. Antwort des Anlegens und Standardwerte: nicht beschrieben.
// Immer intern: Ein Mietangebot mit Konditionen darf nie im Exposé, auf der Landing Page oder in einem Portal landen.
// Deshalb setzt der Connector alle vier Schalter selbst, liest sie zurück und setzt Abweichungen per PUT nach. Was
// is_private in der Oberfläche genau bedeutet, sagt die Doku nicht – das klärt die erste Probe am Testobjekt.
// Öffentlich machen (Exposé, Landing Page, Grundriss) bleibt Handarbeit in Propstack.

type Raw = Record<string, unknown>;

const KV_PREFIX = "doc-upload:";
const FILE_FIELDS = ["document[doc]", "doc", "file", "document"];

/** Immer intern – nie Exposé, Landing Page oder Grundriss. */
export const INTERNAL_FLAGS = { is_exposee: false, is_floorplan: false, is_private: true, on_landing_page: false } as const;
type Flag = keyof typeof INTERNAL_FLAGS;

type TargetKind = "property" | "project" | "client";
type DocTarget = { kind: TargetKind; id: number; name?: string };
const TARGET_LABEL: Record<TargetKind, string> = { client: "contact", project: "project", property: "object" };

export interface DocumentGrant {
	target: DocTarget;
	title: string;
	email: string;
	brokerId: number;
	expiresAt: number;
}

// ---------- Tool ----------

export const documentUploadUrlInput = {
	object_id: id.optional().describe("Objekt (Einheit), an das das Dokument kommt"),
	project_id: id.optional().describe("Projekt, an das das Dokument kommt (statt object_id)"),
	contact_id: id.optional().describe("Kontakt, an den das Dokument kommt (statt object_id oder project_id)"),
	title: z
		.string()
		.trim()
		.min(3)
		.max(120)
		.describe("Name des Dokuments in Propstack, z. B. „Mietangebot Logicor an COSCO, 04.12.2026“ – kein Dateiname"),
};

export async function documentUploadUrl(
	deps: WriteDeps & { kv: KVNamespace | undefined },
	input: z.infer<z.ZodObject<typeof documentUploadUrlInput>>,
): Promise<ToolOutput> {
	const { client, user, kv } = deps;
	if (!kv) throw new PropstackError("Upload-Speicher nicht verfügbar.", 0);
	const given: DocTarget[] = [
		...(input.object_id !== undefined ? [{ id: input.object_id, kind: "property" as const }] : []),
		...(input.project_id !== undefined ? [{ id: input.project_id, kind: "project" as const }] : []),
		...(input.contact_id !== undefined ? [{ id: input.contact_id, kind: "client" as const }] : []),
	];
	if (given.length !== 1) throw new PropstackError("Genau eins von object_id, project_id oder contact_id angeben.", 400);
	if (/\.(pdf|docx?|xlsx?|pptx?)$/i.test(input.title)) {
		throw new PropstackError("title ist der Name in Propstack, kein Dateiname – z. B. „Mietangebot Logicor an COSCO, 04.12.2026“.", 400);
	}
	// Ziel muss existieren (404 statt verwaister Upload-Adresse); der Name steht zur Kontrolle im Ergebnis
	const { id: targetId, kind } = given[0];
	const record = (kind === "property" ? await client.getUnit(targetId) : kind === "project" ? await client.getProject(targetId) : await client.getContact(targetId)) as Raw | null;
	const name = scalar(record?.name) ?? scalar(record?.title);
	const target: DocTarget = { id: targetId, kind, ...(name ? { name: String(name) } : {}) };

	const now = deps.now?.() ?? new Date();
	const token = newUploadToken();
	const grant: DocumentGrant = { brokerId: user.brokerId, email: user.email, expiresAt: now.getTime() + DOCUMENT_UPLOAD_TTL_SECONDS * 1000, target, title: input.title };
	await kv.put(`${KV_PREFIX}${token}`, JSON.stringify(grant), { expirationTtl: DOCUMENT_UPLOAD_TTL_SECONDS });
	const url = `${PUBLIC_BASE_URL}/upload/documents/${token}`;
	return {
		count: 1,
		result: {
			upload_url: url,
			target: { id: target.id, name: target.name, type: TARGET_LABEL[kind] },
			title: input.title,
			expires_at: new Date(grant.expiresAt).toISOString(),
			max_mb: DOCUMENT_UPLOAD_MAX_BYTES / 1024 / 1024,
			formats: "PDF",
			curl: `curl -sS -F "document[doc]=@datei.pdf" "${url}"`,
			note: "Genau ein Dokument je Adresse, 15 Minuten gültig, nicht weitergeben. Es wird intern angelegt: privat, nicht im Exposé, nicht auf der Landing Page, kein Grundriss. Die curl-Antwort nennt die Dokument-ID und bestätigt das nach dem Gegenlesen (read_back) – beides dem Nutzer melden.",
		},
	};
}

// ---------- HTTP-Endpunkt ----------

function json(status: number, body: unknown): Response {
	return new Response(JSON.stringify(body), { headers: { "Content-Type": "application/json; charset=utf-8" }, status });
}

type BufferLike = { from(data: Uint8Array): { toString(encoding: "base64"): string } };

/** Base64 für Propstack: im Worker über Buffer (nodejs_compat, nativ), sonst stückweise über btoa. */
export function toBase64(bytes: Uint8Array): string {
	const nodeBuffer = (globalThis as { Buffer?: BufferLike }).Buffer;
	if (nodeBuffer) return nodeBuffer.from(bytes).toString("base64");
	let binary = "";
	for (let start = 0; start < bytes.length; start += 0x8000) binary += String.fromCharCode(...bytes.subarray(start, start + 0x8000));
	return btoa(binary);
}

const isPdf = (bytes: Uint8Array) => String.fromCharCode(...bytes.subarray(0, 5)) === "%PDF-";

/** Schalter, die (noch) nicht „intern“ sind – streng: auch fehlende oder leere Werte zählen. */
export function notInternal(stored: Raw): Flag[] {
	return (Object.keys(INTERNAL_FLAGS) as Flag[]).filter((flag) => stored[flag] !== INTERNAL_FLAGS[flag]);
}

const positiveId = (value: unknown): number | undefined => {
	const n = Number(scalar(value));
	return Number.isInteger(n) && n > 0 ? n : undefined;
};

type DocumentClient = Pick<PropstackClient, "createDocument" | "getDocument" | "listDocuments" | "updateDocument">;

/** Das angelegte Dokument lesen: über die ID oder – wenn Propstack keine nennt – das neueste mit diesem Titel am Ziel. */
async function readBack(client: DocumentClient, target: DocTarget, title: string, documentId: number | undefined): Promise<Raw | undefined> {
	if (documentId !== undefined) {
		const stored = await client.getDocument(documentId);
		return stored && typeof stored === "object" && !Array.isArray(stored) ? (stored as Raw) : undefined;
	}
	const page = await client.listDocuments({ [target.kind]: target.id, order_by: "created_at,desc", per: 20 });
	return page.rows.find((row) => scalar(row.title) === title);
}

export interface DocumentUploadOptions {
	createClient?: () => DocumentClient;
	now?: () => number;
}

export async function handleDocumentUpload(request: Request, env: Env, options: DocumentUploadOptions = {}): Promise<Response> {
	if (request.method !== "POST") return json(405, { error: "Nur POST (multipart/form-data) erlaubt." });
	const token = new URL(request.url).pathname.split("/").pop() ?? "";
	if (!/^[A-Za-z0-9_-]{43}$/.test(token)) return json(404, { error: "Upload-Adresse ungültig oder abgelaufen." });
	const key = `${KV_PREFIX}${token}`;
	const grant = await env.OAUTH_KV.get<DocumentGrant>(key, "json");
	const now = options.now?.() ?? Date.now();
	if (!grant || grant.expiresAt < now) return json(404, { error: "Upload-Adresse ungültig oder abgelaufen. Neue Adresse mit document_upload_url holen." });
	if (!(request.headers.get("content-type") ?? "").startsWith("multipart/form-data")) {
		return json(400, { error: 'Bitte als multipart/form-data senden: curl -F "document[doc]=@datei.pdf" <Adresse>' });
	}
	let form: FormData;
	try {
		form = await request.formData();
	} catch {
		return json(400, { error: "Formular nicht lesbar." });
	}
	const files: File[] = [];
	for (const field of FILE_FIELDS) for (const value of form.getAll(field)) if (typeof value !== "string") files.push(value as File);
	if (files.length !== 1) {
		return json(400, {
			error: files.length
				? `Genau ein Dokument je Adresse – gesendet: ${files.length}. Nichts hochgeladen.`
				: 'Keine Datei gefunden. Feldname: document[doc], z. B. -F "document[doc]=@datei.pdf". Nichts hochgeladen.',
		});
	}
	const file = files[0];
	if (file.size > DOCUMENT_UPLOAD_MAX_BYTES) return json(400, { error: `${file.name}: größer als ${DOCUMENT_UPLOAD_MAX_BYTES / 1024 / 1024} MB. Nichts hochgeladen.` });
	const bytes = new Uint8Array(await file.arrayBuffer());
	if (!isPdf(bytes)) return json(400, { error: `${file.name}: kein PDF. Nichts hochgeladen.` });

	// Einmal-Adresse sofort verbrauchen – kein zweites Dokument über dieselbe Adresse
	await env.OAUTH_KV.delete(key);

	const { target, title } = grant;
	let logId: number;
	try {
		logId = await beginWrite(env.AUDIT_DB, {
			action: "create",
			before: null,
			brokerId: grant.brokerId,
			entity: "document",
			entityId: null,
			overrideReason: null,
			request: { bytes: bytes.length, file: file.name, target, title, ...INTERNAL_FLAGS },
			tool: "document_upload",
			userEmail: grant.email,
			warnings: [],
		});
	} catch (error) {
		return json(503, { error: (error as Error).message });
	}

	const client = options.createClient?.() ?? new PropstackClient({ apiKey: env.PROPSTACK_API_KEY, timeoutMs: 30_000 });
	const finish = async (update: Parameters<typeof finishWrite>[2]) => {
		await finishWrite(env.AUDIT_DB, logId, update);
		await writeAuditEntry(env.AUDIT_DB, {
			brokerId: grant.brokerId,
			durationMs: (options.now?.() ?? Date.now()) - now,
			error: update.error ? update.error.slice(0, 500) : null,
			ok: update.status === "done",
			params: { bytes: bytes.length, target, title },
			resultCount: update.entityId ? 1 : 0,
			tool: "document_upload",
			ts: new Date(now).toISOString(),
			userEmail: grant.email,
		});
	};

	let created: Raw | undefined;
	try {
		created = (await client.createDocument({ [`${target.kind}_id`]: target.id, doc: `data:application/pdf;base64,${toBase64(bytes)}`, title, ...INTERNAL_FLAGS })) as Raw | undefined;
	} catch (error) {
		const denied = error instanceof PropstackError && (error.status === 401 || error.status === 403);
		const message = denied
			? `Dem Propstack-Schlüssel des Connectors fehlt das Recht „Dokumente“ (Propstack → Verwaltung → API-Schlüssel: Dokumente lesen, anlegen, bearbeiten – ohne Löschen). Nichts hochgeladen.`
			: (error as Error).message;
		await finish({ error: message, status: "failed" });
		return json(502, { error: message });
	}

	// Gegenlesen: Dokument finden, Schalter prüfen, Abweichungen einmal per PUT nachsetzen
	let documentId = positiveId(created?.id) ?? positiveId((created?.document as Raw | undefined)?.id);
	let stored: Raw | undefined;
	let readError: string | undefined;
	let repaired: Flag[] = [];
	try {
		stored = await readBack(client, target, title, documentId);
		documentId = documentId ?? positiveId(stored?.id);
		const wrong = stored ? notInternal(stored) : [];
		if (wrong.length && documentId !== undefined) {
			await client.updateDocument(documentId, { ...INTERNAL_FLAGS });
			stored = await readBack(client, target, title, documentId);
			repaired = wrong.filter((flag) => stored !== undefined && stored[flag] === INTERNAL_FLAGS[flag]);
		}
	} catch (error) {
		readError = error instanceof PropstackError ? error.message : "Fehler";
	}

	const document = stored
		? { id: documentId, title: scalar(stored.title) ?? title, ...Object.fromEntries((Object.keys(INTERNAL_FLAGS) as Flag[]).map((flag) => [flag, stored![flag] ?? null])) }
		: { id: documentId ?? null, title };
	const answer = { document, target: { id: target.id, name: target.name, type: TARGET_LABEL[target.kind] } };
	const stillWrong = stored ? notInternal(stored) : [];

	if (stillWrong.length) {
		const values = stillWrong.map((flag) => `${flag}=${JSON.stringify(stored![flag] ?? null)}`).join(", ");
		const message = `Dokument ${documentId ?? "?"} „${title}“ angelegt, aber NICHT als intern bestätigt (${values}). Bitte sofort in Propstack prüfen: privat stellen, aus Exposé und Landing Page nehmen.`;
		await finish({ entityId: documentId ?? null, error: message, notApplied: stillWrong, status: "done_with_gaps" });
		return json(502, { ...answer, error: message });
	}
	if (!stored) {
		const why = readError ?? "in der Liste des Ziels nicht gefunden";
		await finish({ entityId: documentId ?? null, error: `Gegenlesen nicht möglich: ${why}`, status: "done_with_gaps" });
		return json(200, { ...answer, read_back: `nicht prüfbar (${why}) – bitte in Propstack nachsehen, ob das Dokument da und privat ist` });
	}
	await finish({ entityId: documentId ?? null, status: "done" });
	return json(200, {
		...answer,
		read_back: repaired.length ? `bestätigt – ${repaired.join(", ")} hat Propstack beim Anlegen nicht übernommen, per PUT nachgesetzt` : "bestätigt",
		note: "Intern angehängt. Öffentlich machen (Exposé, Landing Page, Grundriss) nur in Propstack.",
	});
}
