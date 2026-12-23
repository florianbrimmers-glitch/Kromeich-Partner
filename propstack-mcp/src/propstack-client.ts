import { PROPSTACK_BASE_URL, PROPSTACK_BASE_URL_V2 } from "./config";

export class PropstackError extends Error {
	constructor(
		message: string,
		readonly status: number,
	) {
		super(message);
		this.name = "PropstackError";
	}
}

export type QueryValue = string | number | boolean | null | undefined | Array<string | number>;
export type Query = Record<string, QueryValue>;

export interface Page {
	rows: Record<string, unknown>[];
	/** meta.total_count, falls Propstack ihn liefert (with_meta=1). */
	total: number | null;
}

export interface PropstackClientOptions {
	apiKey: string;
	/** Schlüssel für die V2-Schnittstelle (Firmen-Datensätze, Verknüpfungen zwischen Kontakten). Ohne ihn sind nur diese Aufrufe gesperrt. */
	apiKeyV2?: string;
	baseUrl?: string;
	baseUrlV2?: string;
	fetchFn?: typeof fetch;
	sleep?: (ms: number) => Promise<void>;
	maxRetries?: number;
	timeoutMs?: number;
	/** Obergrenze an Propstack-Requests je Client-Instanz (= je Tool-Aufruf). */
	maxRequests?: number;
}

const defaultSleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

/**
 * Wartezeit vor dem nächsten Versuch nach einem 429.
 * Retry-After (Sekunden) hat Vorrang, sonst exponentiell 1 s, 2 s, 4 s … (max. 30 s).
 */
export function retryDelayMs(attempt: number, retryAfter: string | null): number {
	const seconds = retryAfter === null ? Number.NaN : Number(retryAfter);
	if (Number.isFinite(seconds) && seconds >= 0) return Math.min(seconds, 30) * 1000;
	return Math.min(1000 * 2 ** attempt, 30_000);
}

/**
 * Query-String bauen. Arrays werden Rails-typisch als `key[]=a&key[]=b` übergeben.
 * Wo die Doku kommagetrennte Werte verlangt (z. B. /units?status=1,2), übergibt der
 * Aufrufer bereits einen String. Leere Werte werden weggelassen.
 */
export function buildQuery(query: Query = {}): string {
	const params = new URLSearchParams();
	for (const [key, value] of Object.entries(query)) {
		if (value === undefined || value === null || value === "") continue;
		if (Array.isArray(value)) {
			for (const item of value) params.append(`${key}[]`, String(item));
		} else if (typeof value === "boolean") {
			params.append(key, value ? "1" : "0");
		} else {
			params.append(key, String(value));
		}
	}
	const text = params.toString();
	return text ? `?${text}` : "";
}

/** Antwort ist je nach Endpunkt eine nackte Liste oder {"data": [...], "meta": {...}}. */
export function toPage(payload: unknown): Page {
	const raw = Array.isArray(payload)
		? payload
		: payload && typeof payload === "object" && Array.isArray((payload as { data?: unknown }).data)
			? (payload as { data: unknown[] }).data
			: [];
	const meta = !Array.isArray(payload) && payload && typeof payload === "object" ? (payload as { meta?: unknown }).meta : undefined;
	const total =
		meta && typeof meta === "object" && typeof (meta as { total_count?: unknown }).total_count === "number"
			? (meta as { total_count: number }).total_count
			: null;
	return {
		rows: raw.filter((row): row is Record<string, unknown> => !!row && typeof row === "object"),
		total,
	};
}

export type GroupEntity = "for_clients" | "for_properties" | "for_activities";
export type CustomFieldEntity = "for_clients" | "for_properties" | "for_projects" | "for_deals";

/**
 * Propstack-Client – nur explizit definierte Endpunkte (Lesen, Anlegen, Ändern; kein Löschen).
 * Kein generischer Passthrough (harte Regel der Spezifikation).
 */
export class PropstackClient {
	private readonly apiKey: string;
	private readonly apiKeyV2: string | undefined;
	private readonly baseUrl: string;
	private readonly baseUrlV2: string;
	private readonly fetchFn: typeof fetch;
	private readonly sleep: (ms: number) => Promise<void>;
	private readonly maxRetries: number;
	private readonly timeoutMs: number;
	private readonly maxRequests: number;
	private requestCount = 0;

	constructor(options: PropstackClientOptions) {
		if (!options.apiKey) throw new Error("PROPSTACK_API_KEY fehlt");
		this.apiKey = options.apiKey;
		this.apiKeyV2 = options.apiKeyV2?.trim() || undefined;
		this.baseUrl = options.baseUrl ?? PROPSTACK_BASE_URL;
		this.baseUrlV2 = options.baseUrlV2 ?? PROPSTACK_BASE_URL_V2;
		this.fetchFn = options.fetchFn ?? fetch.bind(globalThis);
		this.sleep = options.sleep ?? defaultSleep;
		this.maxRetries = options.maxRetries ?? 3;
		this.timeoutMs = options.timeoutMs ?? 15_000;
		this.maxRequests = options.maxRequests ?? 45;
	}

	get requestsUsed(): number {
		return this.requestCount;
	}

	/** Ist der Schlüssel für die V2-Schnittstelle hinterlegt? (Nur ja/nein – der Wert verlässt den Client nie.) */
	get hasV2Key(): boolean {
		return this.apiKeyV2 !== undefined;
	}

	/** GET /v1/brokers – alle Nutzer des Accounts (laut Doku nicht paginiert). */
	async listBrokers(): Promise<unknown> {
		return this.get("/brokers");
	}

	/**
	 * GET /v2/brokers – dieselben Nutzer mit Zustand: active, blocked, archived und role (owner, user, consulting,
	 * technical). Braucht den zweiten Schlüssel. Rohantwort; die Anmeldeprüfung liest sie selbst und streng.
	 */
	async listBrokersV2(): Promise<unknown> {
		return this.get(`/brokers${buildQuery({ per: 100 })}`, this.timeoutMs, true);
	}

	/** GET /v1/contacts – Kontakte suchen (paginiert, with_meta liefert total_count). */
	async searchContacts(query: Query): Promise<Page> {
		return toPage(await this.get(`/contacts${buildQuery({ ...query, with_meta: 1 })}`));
	}

	/** GET /v1/contacts/:id */
	async getContact(id: number): Promise<unknown> {
		return this.get(`/contacts/${id}`);
	}

	/**
	 * GET /v1/contacts/:id?include=relationships – Kontakt mit seinen Verknüpfungen (leichte Antwort).
	 * Live 11.11.2026 (Hillwood 17366591): je Eintrag {internal_name: "owner" | "associate", project: {id, name} | null,
	 * property: {id, name} | null, related_client, client}. Grundlage der Suche nach Eigentümer.
	 */
	async getContactRelationships(id: number): Promise<unknown> {
		return this.get(`/contacts/${id}?include=relationships`);
	}

	/**
	 * GET /v1/contacts/:id?include=owned_properties,relationships – Kontakt samt Verknüpfungen.
	 * Nur für die Diagnose: owned_properties liefert jedes Objekt im vollen Format (schwer).
	 * Doku „Kontakt lesen“: owned_properties = Objekte, bei denen der Kontakt als Eigentümer eingetragen ist.
	 */
	async getContactLinks(id: number): Promise<unknown> {
		return this.get(`/contacts/${id}?include=owned_properties,relationships`);
	}

	/** GET /v1/units – Objekte suchen. */
	async searchUnits(query: Query): Promise<Page> {
		return toPage(await this.get(`/units${buildQuery({ ...query, with_meta: 1 })}`));
	}

	/** GET /v1/units/:id?new=1 – Detailansicht inkl. Custom-Feldern. */
	async getUnit(id: number): Promise<unknown> {
		return this.get(`/units/${id}?new=1`);
	}

	/** GET /v1/client_properties – Deals suchen. */
	async searchDeals(query: Query): Promise<Page> {
		return toPage(await this.get(`/client_properties${buildQuery({ ...query, with_meta: 1 })}`));
	}

	/** GET /v1/deal_pipelines – Pipelines inkl. Phasen. */
	async listDealPipelines(): Promise<Page> {
		return toPage(await this.get("/deal_pipelines"));
	}

	/**
	 * GET /v1/client_properties/:id – ein Deal. Nur gelesen 03.12.2026 (Deal 107762250): Antwort {data: {id,
	 * deal_stage_id, deal_pipeline_id, client_id, property_id, project_id, broker_id, reservation_reason_id, …}};
	 * unbekannte ID → 404. Der Filter ids= der Liste wirkt dagegen nicht (liefert alle Deals).
	 */
	async getDeal(id: number): Promise<unknown> {
		const raw = await this.get(`/client_properties/${id}`);
		return raw && typeof raw === "object" && !Array.isArray(raw) && "data" in raw ? (raw as { data: unknown }).data : raw;
	}

	/** POST /v1/client_properties (Wrapper client_property) – Pflicht laut Doku client_id, property_id, deal_stage_id. */
	async createDeal(fields: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/client_properties", { client_property: fields });
	}

	/** PUT /v1/client_properties/:id (Wrapper client_property, Doku „Deals“) – für set_deal_stage und zum Nachsetzen in create_deal. */
	async updateDeal(id: number, fields: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/client_properties/${id}`, { client_property: fields });
	}

	/** GET /v1/saved_queries – Suchprofile. Filter client=<Kontakt-ID> (Doku „Suchprofile“, live 22.12.2026). */
	async listSavedQueries(query: Query): Promise<Page> {
		return toPage(await this.get(`/saved_queries${buildQuery(query)}`));
	}

	/** GET /v1/saved_queries/:id – nicht dokumentiert, liefert live das ganze Profil (22.12.2026). */
	async getSavedQuery(id: number): Promise<unknown> {
		return this.get(`/saved_queries/${id}`);
	}

	/** POST /v1/saved_queries (Wrapper saved_query), Antwort laut Doku {ok: true, id}. */
	async createSavedQuery(fields: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/saved_queries", { saved_query: fields });
	}

	/** PUT /v1/saved_queries/:id (Wrapper saved_query) – nur zum Nachsetzen und Inaktivstellen in create_search_profile. */
	async updateSavedQuery(id: number, fields: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/saved_queries/${id}`, { saved_query: fields });
	}

	/** GET /v1/groups?entity=… – Merkmale. */
	async listGroups(entity: GroupEntity): Promise<Page> {
		return toPage(await this.get(`/groups${buildQuery({ entity })}`));
	}

	/** GET /v1/super_groups?entity=…&include=groups – Obermerkmale mit Merkmalen. */
	async listSuperGroups(entity: GroupEntity): Promise<Page> {
		return toPage(await this.get(`/super_groups${buildQuery({ entity, include: "groups" })}`));
	}

	/** GET /v1/custom_field_groups?entity=… */
	async listCustomFieldGroups(entity: CustomFieldEntity): Promise<Page> {
		return toPage(await this.get(`/custom_field_groups${buildQuery({ entity })}`));
	}

	/** GET /v1/property_statuses */
	async listPropertyStatuses(): Promise<Page> {
		return toPage(await this.get("/property_statuses"));
	}

	/** GET /v1/contact_sources */
	async listContactSources(): Promise<Page> {
		return toPage(await this.get("/contact_sources"));
	}

	/** GET /v1/projects */
	async listProjects(): Promise<Page> {
		return toPage(await this.get("/projects"));
	}

	/**
	 * GET /v1/projects?expand=1 – alle Projekte im ausführlichen Format („wie wenn man ein einzelnes Projekt
	 * aufruft“, Doku „Projekte abrufen“). Große Antwort → längere Wartezeit als sonst.
	 */
	async listProjectsExpanded(): Promise<Page> {
		return toPage(await this.get("/projects?expand=1", 40_000));
	}

	/** GET /v1/projects?q=… – Projekte suchen (Dublettenprüfung). */
	async searchProjects(query: Query): Promise<Page> {
		return toPage(await this.get(`/projects${buildQuery({ ...query, with_meta: 1 })}`));
	}

	/** GET /v1/projects/:id */
	async getProject(id: number): Promise<unknown> {
		return this.get(`/projects/${id}`);
	}

	/**
	 * GET /v1/projects/:id?new=1 – nur für die Diagnose: Bei Einheiten liefert new=1 ein ausführlicheres Format
	 * (u. a. das Feld „Notiz“). Ob das auch für Projekte gilt, steht nicht in der Doku.
	 */
	async getProjectNewFormat(id: number): Promise<unknown> {
		return this.get(`/projects/${id}?new=1`);
	}

	// ---------- Dashboard (dashboard_daten) – nur Lesen ----------

	/**
	 * GET /v1/units?expand=1 – Einheiten im ausführlichen Listenformat. Nur so liefert Propstack created_at
	 * (ohne expand ist es null), und nur so wirken created_at_from/created_at_to (tagesgenau) und sort_by=created_at.
	 * Große Antwort: rund 33 KB je Einheit, deshalb längere Wartezeit als sonst.
	 */
	async listUnitsExpanded(query: Query): Promise<Page> {
		return toPage(await this.get(`/units${buildQuery({ ...query, expand: 1 })}`, 45_000));
	}

	/** GET /v1/projects?per=…&page=… – Projektliste seitenweise im kurzen Format (Titel, Name, Adresse; kein Zeitstempel). */
	async listProjectsPage(query: Query): Promise<Page> {
		return toPage(await this.get(`/projects${buildQuery(query)}`, 30_000));
	}

	/**
	 * GET /v1/activities – Aktivitäten, hier die Aufgaben eines Nutzers (item_type=reminder&broker_id=…).
	 * sort_by=updated_at&order=desc funktioniert; updated_at_from/to ignoriert der Server (live geprüft, weekly_report/propstack.py).
	 */
	async listActivities(query: Query): Promise<Page> {
		return toPage(await this.get(`/activities${buildQuery(query)}`, 30_000));
	}

	// ---------- V2-Schnittstelle: Firmen-Datensätze und Verknüpfungen zwischen Kontakten ----------
	// Die V1-Schnittstelle kann einen Kontakt nicht als Firma kennzeichnen und kennt keine Verknüpfung Person ↔ Firma.
	// Felder gehen bei V2 ohne Hülle in den Body (V1: {client: {…}}). Eigener Schlüssel: PROPSTACK_API_KEY_V2.
	// Quelle: öffentliche V2-Dokumentation (api.propstack.de/v2/swagger_doc) und der tägliche Kontakt-Import (src/propstack_client.py).

	/** POST /v2/clients – Kontakt anlegen; mit commercial: true entsteht ein Firmen-Datensatz. */
	async createClientV2(client: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/clients", client, true);
	}

	/** PUT /v2/clients/:id – hier nur, um einen Datensatz als Firma zu kennzeichnen (commercial). */
	async updateClientV2(id: number, client: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/clients/${id}`, client, true);
	}

	/** GET /v2/relationships – Verknüpfungen eines Kontakts (client_id; nur die Zeilen seiner Seite), optional nach Art (internal_name). Ohne per kommen nur 10. */
	async listRelationshipsV2(query: Query): Promise<Page> {
		return toPage(await this.get(`/relationships${buildQuery(query)}`, this.timeoutMs, true));
	}

	/** POST /v2/relationships – Verknüpfung zwischen zwei Kontakten anlegen; Propstack ergänzt die Gegenrichtung selbst. */
	async createRelationshipV2(relationship: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/relationships", relationship, true);
	}

	/** Basisadresse und Schlüssel der gewünschten Schnittstelle. Ohne V2-Schlüssel gibt es eine klare Meldung statt eines 401. */
	private target(v2: boolean): { base: string; key: string } {
		if (!v2) return { base: this.baseUrl, key: this.apiKey };
		if (!this.apiKeyV2) {
			throw new PropstackError("Für Firmen und Verknüpfungen zwischen Kontakten fehlt dem Server der zweite Propstack-Schlüssel (PROPSTACK_API_KEY_V2).", 0);
		}
		return { base: this.baseUrlV2, key: this.apiKeyV2 };
	}

	// ---------- Schreiben (Phase 3) – nur Anlegen/Ändern, keine Löschmethoden ----------

	/** POST /v1/contacts. Achtung: Propstack aktualisiert bei bekannter E-Mail den vorhandenen Kontakt (Upsert) – Dublettenprüfung vorher ist Pflicht. */
	async createContact(client: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/contacts", { client });
	}

	/** PUT /v1/contacts/:id */
	async updateContact(id: number, client: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/contacts/${id}`, { client });
	}

	/** POST /v1/units */
	async createUnit(property: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/units", { property });
	}

	/** PUT /v1/units/:id */
	async updateUnit(id: number, property: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/units/${id}`, { property });
	}

	/** POST /v1/projects (Wrapper project). */
	async createProject(project: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/projects", { project });
	}

	/** PUT /v1/projects/:id (Wrapper project) – auch für die Eigentümer-Verknüpfung (relationships_attributes). */
	async updateProject(id: number, project: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/projects/${id}`, { project });
	}

	/** POST /v1/images mit remote_photo_url (Propstack lädt das Bild selbst). */
	async createImage(image: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/images", { image });
	}

	/**
	 * POST /v1/images als Multipart mit Datei. Feldname MUSS image[photo] sein –
	 * image[file] erzeugt ein leeres Bildobjekt, das nur in der UI löschbar ist (Skill/Notion).
	 */
	async uploadImage(imageableType: "Property" | "Project", imageableId: number, photo: Blob, filename: string, title?: string): Promise<unknown> {
		return this.sendMultipart("/images", () => {
			const form = new FormData();
			form.append("image[imageable_type]", imageableType);
			form.append("image[imageable_id]", String(imageableId));
			// API-Doku „Bilder“: title = Bildbeschreibung (wird auch als Dateiname in der URL verwendet)
			if (title) form.append("image[title]", title);
			form.append("image[photo]", photo, filename);
			return form;
		});
	}

	/**
	 * POST /v1/documents (Wrapper document, Doku „Dokumente“, gelesen 04.12.2026): Datei als Base64 in doc, Ziel
	 * property_id | project_id | client_id (nur eins). Die Antwort beschreibt die Doku nicht.
	 */
	async createDocument(document: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/documents", { document });
	}

	/** GET /v1/documents/:id – zum Gegenlesen eines gerade angelegten Dokuments. */
	async getDocument(id: number): Promise<unknown> {
		return this.get(`/documents/${id}`);
	}

	/** GET /v1/documents?property=…|project=…|client=… – laut Doku {documents: [...], meta: {total_count}}. */
	async listDocuments(query: Query): Promise<Page> {
		const raw = await this.get(`/documents${buildQuery(query)}`);
		const documents = raw && typeof raw === "object" && !Array.isArray(raw) ? (raw as { documents?: unknown }).documents : undefined;
		return toPage(Array.isArray(documents) ? { data: documents, meta: (raw as { meta?: unknown }).meta } : raw);
	}

	/** PUT /v1/documents/:id (Wrapper document) – nur, um die Schalter für „intern“ nachzusetzen. */
	async updateDocument(id: number, document: Record<string, unknown>): Promise<unknown> {
		return this.send("PUT", `/documents/${id}`, { document });
	}

	/** POST /v1/tasks (Wrapper task) – Prüfaufgaben und create_task. Antwort laut Doku: {id, activity_id}. */
	async createTask(task: Record<string, unknown>): Promise<unknown> {
		return this.send("POST", "/tasks", { task });
	}

	/** GET /v1/tasks/:id – zum Gegenlesen einer gerade angelegten Aufgabe (Doku „Aufgaben“). */
	async getTask(id: number): Promise<unknown> {
		return this.get(`/tasks/${id}`);
	}

	/** POST /v1/groups – nur intern für das Test-Merkmal MCP-TEST genutzt. */
	async createGroup(entity: GroupEntity, name: string): Promise<unknown> {
		return this.send("POST", "/groups", { entity, name });
	}

	/**
	 * Schreibende Anfrage. Retry nur bei 429 (Anfrage wurde nicht verarbeitet).
	 * Bei 5xx/Timeout KEIN Retry – der Write könnte trotzdem passiert sein.
	 */
	private async send(method: "POST" | "PUT", path: string, body: unknown, v2 = false): Promise<unknown> {
		const { base, key } = this.target(v2);
		for (let attempt = 0; ; attempt++) {
			this.countRequest();
			let response: Response;
			try {
				response = await this.fetchFn(`${base}${path}`, {
					body: JSON.stringify(body),
					headers: { Accept: "application/json", "Content-Type": "application/json", "X-API-KEY": key },
					method,
					signal: AbortSignal.timeout(this.timeoutMs),
				});
			} catch (error) {
				throw PropstackClient.networkError(error, " Status der Änderung unklar – bitte in Propstack prüfen, bevor erneut gespeichert wird.");
			}
			if (response.status === 429 && attempt < this.maxRetries) {
				await this.sleep(retryDelayMs(attempt, response.headers.get("retry-after")));
				continue;
			}
			if (!response.ok) {
				const detail = response.status === 400 || response.status === 422 ? await validationDetail(response) : "";
				const unclear = response.status >= 500 ? " Status der Änderung unklar – bitte in Propstack prüfen." : "";
				throw new PropstackError(`${describeStatus(response.status, v2)}${detail}${unclear}`, response.status);
			}
			const text = await response.text();
			try {
				return text ? JSON.parse(text) : {};
			} catch {
				return {};
			}
		}
	}

	/** Multipart-POST; das Formular wird je Versuch neu gebaut (Body ist nach dem Senden verbraucht). */
	private async sendMultipart(path: string, buildForm: () => FormData): Promise<unknown> {
		for (let attempt = 0; ; attempt++) {
			this.countRequest();
			let response: Response;
			try {
				response = await this.fetchFn(`${this.baseUrl}${path}`, {
					body: buildForm(),
					headers: { Accept: "application/json", "X-API-KEY": this.apiKey },
					method: "POST",
					signal: AbortSignal.timeout(Math.max(this.timeoutMs, 60_000)),
				});
			} catch (error) {
				throw PropstackClient.networkError(error, " Status unklar – bitte in Propstack prüfen, bevor erneut hochgeladen wird.");
			}
			if (response.status === 429 && attempt < this.maxRetries) {
				await this.sleep(retryDelayMs(attempt, response.headers.get("retry-after")));
				continue;
			}
			if (!response.ok) {
				const detail = response.status === 400 || response.status === 422 ? await validationDetail(response) : "";
				const unclear = response.status >= 500 ? " Status unklar – bitte in Propstack prüfen." : "";
				throw new PropstackError(`${describeStatus(response.status)}${detail}${unclear}`, response.status);
			}
			const text = await response.text();
			try {
				return text ? JSON.parse(text) : {};
			} catch {
				return {};
			}
		}
	}

	/**
	 * Cloudflare lässt je Aufruf nur eine begrenzte Zahl Unteraufrufe zu (Workers Free: 50, einschließlich D1 und KV).
	 * Ist die Grenze erreicht, wirft fetch(), bevor die Anfrage das Haus verlässt – es wurde also nichts gespeichert.
	 * Live 26.11.2026 (Einheiten 6581032 ff.) hieß das „Propstack nicht erreichbar … Status der Änderung unklar“ –
	 * irreführend. Andere Netzfehler bleiben unklar.
	 */
	private static networkError(error: unknown, unclear: string): PropstackError {
		const message = (error as Error)?.message ?? String(error);
		if (/too many subrequests/i.test(message)) {
			return new PropstackError(
				"Cloudflare-Grenze für Unteraufrufe je Aufruf erreicht – diese Anfrage wurde nicht abgeschickt (nichts gespeichert), die weiteren Schritte dieses Aufrufs auch nicht.",
				0,
			);
		}
		return new PropstackError(`Propstack nicht erreichbar (${message}).${unclear}`, 0);
	}

	private countRequest(): void {
		if (this.requestCount >= this.maxRequests) {
			throw new PropstackError(
				`Abfrage zu umfangreich (mehr als ${this.maxRequests} Propstack-Anfragen). Bitte Filter enger setzen.`,
				0,
			);
		}
		this.requestCount++;
	}

	private async get(path: string, timeoutMs = this.timeoutMs, v2 = false): Promise<unknown> {
		const { base, key } = this.target(v2);
		for (let attempt = 0; ; attempt++) {
			this.countRequest();
			let response: Response;
			try {
				response = await this.fetchFn(`${base}${path}`, {
					headers: { Accept: "application/json", "X-API-KEY": key },
					method: "GET",
					signal: AbortSignal.timeout(timeoutMs),
				});
			} catch (error) {
				throw PropstackClient.networkError(error, "");
			}

			if (response.status === 429 && attempt < this.maxRetries) {
				await this.sleep(retryDelayMs(attempt, response.headers.get("retry-after")));
				continue;
			}
			if (!response.ok) {
				throw new PropstackError(describeStatus(response.status, v2), response.status);
			}
			return response.json();
		}
	}
}

/** Validierungsmeldung von Propstack (400/422) kurz und ohne Steuerzeichen durchreichen. */
async function validationDetail(response: Response): Promise<string> {
	try {
		const text = (await response.text()).replace(/[\u0000-\u001f]+/g, " ").trim();
		if (!text) return "";
		let message = text;
		try {
			const parsed = JSON.parse(text) as Record<string, unknown>;
			// V1 meldet unter errors/error; V2 unter details (message ist dort nur die Art, z. B. "validation_error" – live 12.11.2026)
			const raw = parsed.errors ?? parsed.error ?? parsed.details ?? parsed.message ?? parsed;
			message = typeof raw === "string" ? raw : JSON.stringify(raw);
		} catch {
			// kein JSON – Text verwenden
		}
		return `: ${message.slice(0, 300)}`;
	} catch {
		return "";
	}
}

function describeStatus(status: number, v2 = false): string {
	if (status === 429) return "Propstack-Rate-Limit erreicht (429), auch nach mehreren Versuchen";
	if ((status === 401 || status === 403) && v2) {
		return `Propstack hat den Zugriff verweigert (${status}). Dem zweiten Schlüssel (PROPSTACK_API_KEY_V2) fehlt vermutlich das Recht für diesen Bereich – oder er ist ungültig.`;
	}
	if (status === 401 || status === 403) {
		return `Propstack hat den Zugriff verweigert (${status}). Fehlt dem API-Key das Leserecht für diesen Bereich?`;
	}
	if (status === 404) return "Nicht gefunden (404)";
	if (status >= 500) return `Propstack-Serverfehler (${status})`;
	return `Propstack-Anfrage fehlgeschlagen (${status})`;
}
