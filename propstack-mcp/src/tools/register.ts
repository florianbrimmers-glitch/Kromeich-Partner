import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { writeAuditEntry } from "../audit";
import type { Props } from "../auth/session";
import { PropstackClient, PropstackError } from "../propstack-client";
import { paginationShape } from "../propstack/filters";
import {
	aggregate,
	aggregateInput,
	getContact,
	getContactInput,
	getObject,
	getObjectInput,
	getProject,
	getProjectInput,
	listFields,
	listFieldsInput,
	listReference,
	listReferenceInput,
	listTags,
	listTagsInput,
	pipelineStatus,
	pipelineStatusInput,
	searchContacts,
	searchContactsInput,
	searchDeals,
	searchDealsInput,
	searchObjects,
	searchObjectsInput,
	type ToolOutput,
} from "./read-tools";
import {
	createContact,
	createContactInput,
	createObject,
	createObjectInput,
	TEST_TAG,
	updateContact,
	updateContactInput,
	updateObject,
	updateObjectInput,
} from "./write-tools";
import { imageUploadUrl, imageUploadUrlInput } from "../image-upload";
import { documentUploadUrl, documentUploadUrlInput } from "../document-upload";
import { applyPlan, MAX_PLAN_ITEMS, planBulk, planBulkInput, planIdInput, undoPlan } from "./bulk-tools";
import {
	addImages,
	addImagesInput,
	createProject,
	createProjectInput,
	setProjectOwner,
	setProjectOwnerInput,
	updateProject,
	updateProjectInput,
} from "./project-tools";
import { createTask, createTaskInput } from "./task-tools";
import { setDealStage, setDealStageInput } from "./deal-tools";
import { createSearchProfile, createSearchProfileInput } from "./search-profile-tools";
import { createDeal, createDealInput } from "./deal-create";
import { createCompany, createCompanyInput, createContactLinked, linkContactCompany, linkContactCompanyInput } from "./company-tools";
import { dashboardDaten, dashboardDatenInput } from "../dashboard/aufbau";
import { D1DashboardStore, type DashboardStore } from "../dashboard/store";
import { type ZodRawShape, z } from "zod";
import { id } from "./params";
import { assertServiceAllowed } from "./service-rules";

export interface ToolContext {
	env: Env;
	props: () => Props;
	/** Für Tests austauschbar. */
	createClient?: () => PropstackClient;
	now?: () => number;
	/** Für Tests austauschbar: Zwischenspeicher des Dashboards (sonst D1). */
	dashboardStore?: () => DashboardStore;
	/** Läuft in dieser Sitzung gerade ein Schreib-Werkzeug? (siehe oneWriteAtATime) */
	writeGate?: { running: boolean };
}

export const CONCURRENT_WRITE_MESSAGE =
	"Ein anderer Schreibvorgang dieser Sitzung läuft noch. Schreib-Werkzeuge bitte nacheinander aufrufen, nicht gleichzeitig: Gleichzeitige Aufrufe teilen sich bei Cloudflare die Grenze für Unteraufrufe, dann bleiben Schritte unerledigt. Hier wurde nichts geschrieben – nach dem Ende des anderen Aufrufs erneut aufrufen.";

/**
 * Je Sitzung nur ein Schreibvorgang auf einmal. Live 26.11.2026 (Projekt 623542): Unit 1 lief allein vollständig
 * durch; die vier gleichzeitig angelegten Units 2–5 scheiterten an „Too many subrequests“ – gleichzeitige Aufrufe
 * teilen sich im Sitzungsobjekt die Grenze (Workers Free: 50). Ein zweiter, gleichzeitiger Schreibvorgang wird
 * deshalb sofort abgewiesen, bevor er etwas tut. Prüfen und Setzen geschehen ohne await dazwischen – das ist atomar.
 */
async function oneWriteAtATime<T>(ctx: ToolContext, run: () => Promise<T>): Promise<T> {
	ctx.writeGate ??= { running: false };
	const gate = ctx.writeGate;
	if (gate.running) throw new PropstackError(CONCURRENT_WRITE_MESSAGE, 409);
	gate.running = true;
	try {
		return await run();
	} finally {
		gate.running = false;
	}
}

type ToolResult = { content: { type: "text"; text: string }[]; isError?: boolean };

/** Fehler für Claude lesbar machen, ohne Interna preiszugeben. */
export function errorMessage(error: unknown): string {
	if (error instanceof PropstackError) return error.message;
	return "Interner Fehler im Propstack-Connector.";
}

/**
 * Führt ein Tool aus: frischer Client (Request-Budget je Aufruf), Audit-Eintrag,
 * kompakte JSON-Antwort bzw. isError mit verständlicher Meldung.
 */
export async function runTool(
	ctx: ToolContext,
	tool: string,
	params: unknown,
	fn: (client: PropstackClient) => Promise<ToolOutput>,
): Promise<ToolResult> {
	const now = ctx.now ?? Date.now;
	const started = now();
	const props = ctx.props();
	let output: ToolOutput | undefined;
	let failure: unknown;
	try {
		// Service-Zugang: nur freigegebene Werkzeuge, keine menschlichen Bestätigungen (src/tools/service-rules.ts)
		assertServiceAllowed(props, tool, params);
		const client = ctx.createClient ? ctx.createClient() : new PropstackClient({ apiKey: ctx.env.PROPSTACK_API_KEY, apiKeyV2: ctx.env.PROPSTACK_API_KEY_V2 });
		output = await fn(client);
	} catch (error) {
		failure = error;
		if (!(error instanceof PropstackError)) console.error(`Tool ${tool} fehlgeschlagen`, error);
	}

	await writeAuditEntry(ctx.env.AUDIT_DB, {
		brokerId: props.brokerId,
		durationMs: now() - started,
		error: failure === undefined ? null : errorMessage(failure),
		ok: failure === undefined,
		params,
		resultCount: output?.count ?? null,
		tool,
		service: props.service ?? null,
		serviceRef: props.auftrag ?? null,
		ts: new Date(started).toISOString(),
		userEmail: props.email,
	});

	if (failure !== undefined || !output) {
		return { content: [{ text: errorMessage(failure), type: "text" }], isError: true };
	}
	return { content: [{ text: JSON.stringify(output.result), type: "text" }] };
}

const READ_ONLY = { readOnlyHint: true, openWorldHint: false } as const;

export function registerReadTools(server: McpServer, ctx: ToolContext): void {
	const register = <S extends ZodRawShape>(
		name: string,
		description: string,
		shape: S,
		fn: (client: PropstackClient, input: z.infer<z.ZodObject<S>>) => Promise<ToolOutput>,
	) => {
		server.registerTool(name, { annotations: READ_ONLY, description, inputSchema: z.strictObject(shape) }, (async (input: z.infer<z.ZodObject<S>>) =>
			runTool(ctx, name, input, (client) => fn(client, input))) as never);
	};

	register(
		"search_contacts",
		"Kontakte in Propstack suchen (Personen und Firmen). Liefert eine gekürzte Trefferliste mit Gesamtzahl und Betreuername. Mehrere Merkmale: tag_match=any (mindestens eines, Standard) oder all (alle gleichzeitig). Merkmal-, Quellen- und Nutzer-IDs vorher über list_tags bzw. list_reference holen. Hinweis: last_contact_at kann in der Zukunft liegen, wenn Termine geplant sind.",
		{ ...searchContactsInput, ...paginationShape },
		searchContacts,
	);
	register(
		"get_contact",
		"Einen Kontakt mit Details abrufen: Kontaktdaten, Adressen, Betreuer, Merkmale, Notiz und befüllte Custom-Felder (Texte vollständig), DSGVO-Status. Sensible Daten wie Ausweis- und Steuernummer oder Geburtsdaten werden nicht ausgegeben.",
		getContactInput,
		getContact,
	);
	register(
		"search_objects",
		"Objekte (Einheiten) in Propstack suchen. Für Orte immer city bzw. zip_prefix nutzen, query ist eine unscharfe Volltextsuche. Weitere Filter: Status, Vermarktungsart, Objektart, Merkmale (tag_match any/all), Preis- und Flächenbereiche. Liefert eine gekürzte Trefferliste mit Gesamtzahl. Bei Statusfilter wird gemeldet, wie viele passende Objekte keinen Status haben. Ganzer Bestand eines Eigentümers: owner_contact_id (Kontakt-ID der Firma) – findet die Einheiten, an denen er als Eigentümer verknüpft ist, und alle Einheiten seiner Projekte; sortiert nach Projekt, mit Projektübersicht unter owner. Für den Abgleich mit Eigentümer-Updates per_page 50 nutzen und alle Seiten lesen. Regel Florian (11.11.2026): Was der Eigentümer in seinem Update (Newsletter) nicht mehr nennt, ist nicht mehr verfügbar (rented: true, status_id 163676). Maßgeblich ist das Update, nicht die Website – sie ist bei fast allen Eigentümern deutlich älter. Führt die Website einen nicht genannten Standort noch als verfügbar, trotzdem schließen und den Widerspruch in der internen Notiz festhalten. Einen Doppelgänger eines genannten Standorts nicht als vermietet markieren, sondern dem Nutzer melden (gehört archiviert).",
		{ ...searchObjectsInput, ...paginationShape },
		searchObjects,
	);
	register(
		"get_object",
		"Ein Objekt mit Details abrufen: Adresse, Eckdaten, Status, Betreuer, Projekt, Merkmale, Beschreibungstexte, interne Notiz, verknüpfte Kontakte (Eigentümer, Ansprechpartner), befüllte Custom-Felder (inkl. Bemerkung = Änderungsprotokoll) und Bilder mit Titel (zum Prüfen, ob sie benannt sind). Alle Texte kommen vollständig – interne Notiz und Bemerkung werden nur angehängt, das Neueste steht am Ende. Nur über 10.000 Zeichen je Feld wird gekürzt, dann mit Anfang, Ende und dem Hinweis „NICHT vollständig“: einen so markierten Text nie als Vorlage zum Überschreiben nehmen.",
		getObjectInput,
		getObject,
	);
	register(
		"get_project",
		"Ein Projekt mit Details abrufen: Name, Überschrift, Unterzeile, Adresse, Koordinaten, Provision, Exposé-Texte und interne Notiz (vollständig; nur über 10.000 Zeichen je Feld gekürzt und dann als „NICHT vollständig“ markiert), verknüpfte Kontakte (Eigentümer, Ansprechpartner), Bilder mit Titel, Links und die Einheiten des Projekts (ID, Einheitennummer, Status). Zum Prüfen vor und nach Änderungen.",
		getProjectInput,
		getProject,
	);
	register(
		"search_deals",
		"Deals (Interessent ↔ Objekt in einer Pipeline-Phase) suchen, z. B. alle Deals eines Kontakts, eines Objekts, einer Phase oder eines Betreuers. Liefert Phase, Kontakt, Objekt, Preis und Notiz.",
		{ ...searchDealsInput, ...paginationShape },
		searchDeals,
	);
	register(
		"pipeline_status",
		"Ohne pipeline_id: alle Deal-Pipelines mit ihren Phasen. Mit pipeline_id: Stand der Pipeline je Phase – Anzahl Deals, Summe Preis und gewichteter Wert (Preis × in Propstack hinterlegte Phasen-Wahrscheinlichkeit), optional gefiltert. Deals ohne Phase werden separat gezählt; ohne gepflegte Deal-Preise gibt es keine Summen.",
		pipelineStatusInput,
		pipelineStatus,
	);
	register(
		"list_tags",
		"Merkmale (Tags) für Kontakte, Objekte oder Aktivitäten auflisten, gruppiert nach Obermerkmal – mit IDs für Filter in den Such-Tools.",
		listTagsInput,
		listTags,
	);
	register(
		"list_fields",
		"Custom-Felder für Kontakte, Objekte, Deals oder Projekte auflisten (Schlüssel, Bezeichnung, Typ, Auswahlwerte).",
		listFieldsInput,
		listFields,
	);
	register(
		"list_reference",
		"Stammdaten mit IDs: Objekt-Status, Kontakt-Quellen, Nutzer (Makler) oder Projekte. Für Filter in Such- und Auswertungs-Tools.",
		listReferenceInput,
		listReference,
	);
	register(
		"aggregate",
		"Auswertungen: zählt Kontakte, Objekte oder Deals gruppiert nach einer Dimension, mit den Filtern der Such-Tools (Merkmale nur mit ODER, ohne city/zip_prefix). Deals nach Phase liefern zusätzlich Summe Preis und gewichteten Wert.",
		aggregateInput,
		aggregate,
	);
	register(
		"dashboard_daten",
		"Daten für das Propstack-Dashboard „Objektanlage & Prüfaufgaben“ (nur lesen). Liefert die Dokumente im Format des Dashboards: meta/stand (Zeitpunkt, Fenster, Zähler, Liste der Wochen und Prüfungs-Teile), meta/projekte (Projekte der neuen Einheiten mit Titel und Anlagedatum = früheste Einheit), wochen/<JJJJ-KWnn> (neu angelegte Einheiten je ISO-Woche in Berliner Zeit) und pruefung/teil-<nn> (Prüfaufgaben: der offene Bestand plus alles, was im Fenster angelegt oder erledigt wurde, je 400 Aufgaben). Je Aufruf entweder ein einzelnes Dokument oder mit dokument = „alles“ alle Dokumente eines Stands in einer Antwort: {\"stand\": <aktualisiert>, \"dokumente\": {\"meta/stand\": …, \"meta/projekte\": …, \"wochen/<Woche>\": …, \"pruefung/<Teil>\": …}} – mit denselben Inhalten wie die Einzelabrufe. Diese Antwort ist groß (mehrere hundert KB) und für die Weiterverarbeitung als Datei gedacht. Ein Stand braucht mehr Propstack-Abfragen, als ein Aufruf darf, und wird deshalb über mehrere Aufrufe aufgebaut: Solange die Antwort fortsetzen: true enthält, denselben Aufruf wiederholen – nacheinander, nicht parallel. Meldet ein Aufruf dabei einen Fehler von Propstack, ist der Fortschritt gespeichert; ein erneuter Aufruf macht dort weiter. Ein fertiger Stand bleibt 30 Minuten im Zwischenspeicher. Einzelabrufe: zuerst meta/stand abrufen, bis das Dokument kommt; danach meta/projekte sowie jede in meta/stand genannte Woche (wochen/<Woche>) und jeden Teil (pruefung/<Teil>) holen – jeweils mit stand = Wert „aktualisiert“ aus meta/stand, damit alles aus demselben Stand stammt.",
		dashboardDatenInput,
		(client, input) =>
			dashboardDaten(
				{
					client,
					now: ctx.now,
					store: ctx.dashboardStore ? ctx.dashboardStore() : ctx.env.AUDIT_DB ? new D1DashboardStore(ctx.env.AUDIT_DB) : undefined,
					user: ctx.props(),
				},
				input,
			),
	);
}

export function registerWriteTools(server: McpServer, ctx: ToolContext): void {
	const register = <S extends ZodRawShape>(
		name: string,
		description: string,
		shape: S,
		destructive: boolean,
		fn: (
			deps: { client: PropstackClient; db: D1Database | undefined; user: Props; kv: KVNamespace | undefined },
			input: z.infer<z.ZodObject<S>>,
		) => Promise<ToolOutput>,
	) => {
		server.registerTool(
			name,
			{
				annotations: { destructiveHint: destructive, idempotentHint: false, openWorldHint: false, readOnlyHint: false },
				description,
				// strict: unbekannte Parameter (z. B. aus einer veralteten Tool-Liste) abweisen statt still verwerfen
				inputSchema: z.strictObject(shape),
			},
			(async (input: z.infer<z.ZodObject<S>>) =>
				runTool(ctx, name, input, (client) =>
					oneWriteAtATime(ctx, () => fn({ client, db: ctx.env.AUDIT_DB, kv: ctx.env.OAUTH_KV, user: ctx.props() }, input)),
				)) as never,
		);
	};

	const objectRules =
		"Regeln (Team-How-to und Feld-Mapping): Einheiten im Projekt übernehmen Adresse, Überschrift, Beschreibung, Lage, Ausstattung, Provision und Koordinaten vom Projekt – dort nur unit_id, Objektart, Flächen, Ausstattungsfelder und Abweichungen angeben. Die im How-to genannten Felder haben eigene Parameter (teilbar ab, Mezzanine, Stellplätze, Rampentore, ebenerdige Tore, WGK, Beleuchtung, Sprinkler, Heizung, Zertifizierung). Mietpreise intern in internal_rent_*; ÖFFENTLICHE Preise (price, base_rent, mietpreis_*, Preise in Texten) nur, wenn der Nutzer es ausdrücklich ansagt oder auf Nachfrage bestätigt – dann public_price_confirmed: true; sonst „Preis auf Anfrage“. Streng nach Team-How-to – Verstöße werden abgewiesen: Überschrift im Format „Logistikhalle in (XX) Ort“; Exposé-Texte ohne Eigentümernamen, Adresse und Preise; Lage als Liste mit Entfernungen in km (nichts schätzen – sonst weglassen und melden); Ausstattung als Liste. Interna in die interne Notiz (source_link, mandate, internal_commission, developer_project_name, internal_note → Feld „Notiz“). Das Feld „Bemerkung“ ist nur Änderungsprotokoll (bemerkung_append: was geändert wurde und warum) – das Team liest es kaum, also nichts hineinschreiben, was jemand lesen muss. provisionspflichtig nie setzen. Die Gesamtfläche rechnet der Connector immer selbst (Hallenfläche + Mezzaninefläche, ohne Büro) – total_floor_space weglassen; ein abweichender Wert wird abgewiesen. Kritische Felder (rs_category, Flächen, Hallenhöhe, Bodentragkraft, Status, rented, Betreuer) werden einzeln geschrieben und zurückgelesen. Aus dem Ergebnis dem Nutzer melden: not_applied, not_verifiable, write_errors, text_warnings und howto_not_provided (was laut How-to wichtig ist, aber fehlt – nachfragen oder im Exposé nachsehen).";
	const rules = `Betreuer wird immer der angemeldete Nutzer. Testdaten immer mit test=true anlegen (Merkmal ${TEST_TAG}). Es gibt keine Lösch-Funktion.`;
	const commissionRules =
		"Provision: commission=provisionsfrei oder staffel setzt die Standardtexte. Am Objekt gehört die Provision vollständig auf jede Einheit (Feld-Mapping, Korrektur 29): „Provision extern“ setzt der Connector aus der Provisionsaussage selbst, „Provision interne Notiz“ aus internal_commission (Herkunft der Aussage und Sonderregeln, kurz). Feste Regeln (Wissensdatenbank, Stand 09/2026): Mileway immer provisionsfrei; Scheren Logistik provisionspflichtig, auch wenn deren Exposé „provisionsfrei“ nennt.";
	register(
		"create_contact",
		`Kontakt (Person) in Propstack anlegen. Vorher automatische Dublettenprüfung: gleiche E-Mail blockiert immer, ohne persönliche E-Mail blockieren gleiche Mobilnummer oder gleicher Name + Firma; allgemeine Adressen (info@ …) und gleiche Festnetznummern erzeugen nur Warnungen. Bei Dublette nichts anlegen, sondern den Nutzer fragen und ggf. update_contact nutzen. Ist eine Firma angegeben, wird die Person automatisch mit dem Firmen-Datensatz verknüpft; gibt es keinen, wird er angelegt – außer es gibt schon einen ähnlich benannten oder mehrere passende (dann steht im Ergebnis, was zu entscheiden ist). Ergebnis dazu unter company_link. ${rules}`,
		createContactInput,
		false,
		createContactLinked,
	);
	register(
		"update_contact",
		"Vorhandenen Kontakt ändern: Kontaktdaten, Adresse, Merkmale hinzufügen/entfernen (taggen), Notiz ergänzen (wird angehängt, nie ersetzt), Custom-Felder. Nur geänderte Werte werden geschrieben, der vorherige Stand wird gesichert.",
		updateContactInput,
		true,
		updateContact,
	);
	register(
		"create_company",
		`Firma als eigenen Datensatz in Propstack anlegen (Firmen-Datensatz, an dem die Mitarbeiter als verknüpfte Kontakte hängen). Vorher Dublettenprüfung über den Firmennamen: Gleicher Name blockiert, Schreibweise und Rechtsform (GmbH, AG …) zählen dabei nicht; ähnliche Namen werden als Hinweis gemeldet. Bei Dublette nichts anlegen, sondern den vorhandenen Datensatz verwenden. Der Firmen-Datensatz bekommt keine E-Mail-Adresse (Propstack führt Kontakte über die E-Mail zusammen). Danach die Personen mit link_contact_company verknüpfen. ${rules}`,
		createCompanyInput,
		false,
		createCompany,
	);
	register(
		"link_contact_company",
		"Person mit ihrer Firma verknüpfen: contact_id = Person, company_id = Firmen-Datensatz. Danach steht unter „Verknüpfte Kontakte“ am Kontakt die Firma (Bezeichnung „Firma“) und am Firmen-Datensatz die Person (Bezeichnung „Mitarbeiter“). Vorher wird geprüft, dass company_id wirklich ein Firmen-Datensatz ist, contact_id eine Person und beide nicht schon verknüpft sind (dann wird nichts geschrieben). Vorhandene Verknüpfungen bleiben bestehen; lösen oder ändern kann der Connector sie nicht. Ergebnis linked: true/false/„nicht prüfbar“, label = Bezeichnung am Kontakt. Bei create_contact mit Firma geschieht das automatisch; dieses Tool ist für vorhandene Kontakte und Zweifelsfälle. Die verknüpften Kontakte eines Kontakts zeigt get_contact (linked_contacts).",
		linkContactCompanyInput,
		false,
		linkContactCompany,
	);
	const review = "Danach entsteht automatisch eine Prüfaufgabe an Lena (bei test=true an dich), fällig am nächsten Werktag 9:00 – mit Link, allen Lücken und den Schritten, die nur in Propstack selbst gehen.";
	register(
		"create_object",
		`Objekt (Einzelobjekt oder Einheit eines Projekts) in Propstack anlegen. Einzelobjekt: eine einzelne vermietbare Fläche – im Zweifel Einzelobjekt statt Projekt. Vorher Dublettenprüfung über Adresse bzw. Geokoordinaten + Vermarktungsart + Einheit (blockiert); gleiche Adresse mit anderer Vermarktungsart oder Einheit ist nur ein Hinweis. Eigentümer (owner_contact_id) und Ansprechpartner (contact_person_id) werden verknüpft. ${objectRules} ${commissionRules} ${review} Bei Einheiten im Projekt entsteht eine eigene Aufgabe nur bei Problemen. ${rules}`,
		createObjectInput,
		false,
		createObject,
	);
	register(
		"update_object",
		`Vorhandenes Objekt ändern: Eckdaten, Status, Vermietet, Aktiv, Flächen, Ausstattungsfelder, Provision, Texte, interne Notiz (angehängt), Änderungsvermerk, Custom-Felder, Koordinaten (lat+lng). Nur geänderte Werte werden geschrieben, der vorherige Stand wird gesichert. Bei Adress-/Einheiten-/Vermarktungsänderung erneute Dublettenprüfung. Eigentümer/Ansprechpartner: set_project_owner. „Gebäudefläche gesamt“ an die Gesamtfläche angleichen: align_building_area. ${objectRules} ${commissionRules}`,
		updateObjectInput,
		true,
		updateObject,
	);
	register(
		"create_project",
		`Projekt (Standort mit Einheiten) in Propstack anlegen – nur wenn es tatsächlich mindestens zwei getrennt vermietbare Einheiten gibt; eine einzelne Fläche ist ein Einzelobjekt (create_object ohne project_id). Vorher Dublettenprüfung über die Adresse. Nach Team-How-to: Name „Logistikhalle in (XX) Ort“ (Überschrift gleich), Unterzeile, interne Notiz (source_link, mandate, internal_rents, internal_commission, developer_project_name), Eigentümer und Ansprechpartner verknüpfen, Provision, Projektbeschreibung, Lage, Ausstattung. Streng nach How-to – Verstöße werden abgewiesen: Name und Überschrift mit „(XX)“; Exposé-Texte ohne Eigentümernamen, Adresse und Preise; Lage als Liste mit Entfernungen in km; Ausstattung als Liste. ${commissionRules} Danach die Einheiten mit create_object + project_id. ${review} Aus dem Ergebnis dem Nutzer melden: not_applied, text_warnings, howto_not_provided, ui_steps. ${rules}`,
		createProjectInput,
		false,
		createProject,
	);
	register(
		"update_project",
		`Vorhandenes Projekt ändern: Name, Überschrift, Unterzeile, Adresse, Provision (commission bzw. courtage/courtage_note), Exposé-Texte, Adresse ausblenden, die Schalter „Mietprojekt“ (for_rent) und „Einheitenliste im Exposé anzeigen“ (show_units_on_landing_page), Koordinaten (lat+lng, Stufen-Trick). Nur geänderte Werte werden geschrieben, der vorherige Stand wird gesichert, verworfene Felder einzeln nachgesetzt. Bei Adressänderung Dublettenprüfung. Geänderte Texte und Provision kommen NICHT von selbst an den Einheiten an – danach laut units_hint übertragen. Eigentümer/Ansprechpartner: set_project_owner. ${commissionRules} Es gibt keine Lösch-Funktion.`,
		updateProjectInput,
		true,
		updateProject,
	);
	register(
		"set_project_owner",
		"Kontakt (aus dem eigenen Shop) mit einem Projekt (project_id) oder einer Einheit (object_id) verknüpfen – als Eigentümer (Standard) oder mit role=contact_person als Ansprechpartner. Vorhandene Verknüpfungen bleiben bestehen. Ergebnis linked: true/false/„nicht prüfbar“.",
		setProjectOwnerInput,
		false,
		setProjectOwner,
	);
	register(
		"create_deal",
		"Deal anlegen: Interessent (Kontakt) ↔ Objekt oder Projekt in einer Pipeline-Phase, ein Deal je Aufruf. Beim Versand eines Exposés aus Propstack entsteht der Deal von selbst – dann nicht noch einmal anlegen. Pipelines: Miete „300 …“, Kauf „200 …“; Objekte mit eigener Pipeline (z. B. „300 Leverkusen“) nur dort. Passt die Phase nicht, nennt die Meldung die passenden mit IDs. Gibt es den Deal schon, auch abgesagt, wird nichts angelegt. Abschluss- und Absage-Phasen setzt ein Mensch in Propstack. Betreuer wird der angemeldete Nutzer. Dem Nutzer melden: Kontakt, Objekt, Pipeline, Phase, warning, hints und not_applied. Phase ändern: set_deal_stage; löschen oder absagen geht nur in Propstack.",
		createDealInput,
		false,
		createDeal,
	);
	register(
		"set_deal_stage",
		"Phase eines Deals ändern, z. B. auf „Besichtigung stattgefunden“. deal_id aus search_deals; stage_id muss zur Pipeline des Deals gehören – die Phasen mit IDs nennt pipeline_status, bei einer falschen ID auch die Fehlermeldung. Abschluss- und Absage-Phasen setzt ein Mensch in Propstack: das Tool lehnt sie ab, ebenso Deals, die schon abgeschlossen oder abgesagt sind. Geändert wird nur die Phase; die vorherige steht im Ergebnis (stage_before), undo nennt den Aufruf zum Zurücksetzen. Es gibt keine Lösch-Funktion.",
		setDealStageInput,
		true,
		setDealStage,
	);
	register(
		"create_search_profile",
		"Suchprofil (Gesuch) zu einem Kontakt anlegen – damit gleicht Propstack Objekte mit dem Bedarf des Kunden ab. Nur Hallen/Logistik. Pflicht: Miete oder Kauf, Fläche ab, Ort mit Umkreis. Fehlt etwas davon in der Anfrage: den Nutzer fragen, nicht schätzen. Hat der Kontakt schon ein gleiches aktives Profil, wird nichts angelegt; andere vorhandene Profile stehen im Ergebnis (existing_profiles). Das Profil ist sofort aktiv; Propstack verschickt dadurch nichts. Übernimmt Propstack ein Pflichtkriterium nicht, wird das Profil inaktiv gestellt. Aus dem Ergebnis dem Nutzer melden: place_found (ist es der richtige Ort?), warning, not_applied und hints. Ändern und Löschen gehen nur in Propstack.",
		createSearchProfileInput,
		false,
		createSearchProfile,
	);
	register(
		"add_images",
		"Bilder per öffentlicher https-URL an ein Objekt oder Projekt hängen (Propstack lädt sie selbst). Jede URL wird vorher geprüft (erreichbar, wirklich ein Bild). Je Bild ein Titel ist Pflicht (titles, z. B. „Außenansicht“) – Bilder müssen in Propstack benannt sein; Dateinamen werden abgewiesen. Das erste Bild eines Objekts wird Titelbild – bestes Außenfoto zuerst. Allgemeine Bilder (Außenansicht des Standorts) gehören ans Projekt. Bilder aus dem Chat-Upload gehen NICHT, nur URLs – dafür image_upload_url. Keine Firmenschriftzüge, Bildrechte beachten.",
		addImagesInput,
		false,
		addImages,
	);
	register(
		"image_upload_url",
		"Bilder als DATEI hochladen (Claude Code / Cowork): liefert eine Einmal-Upload-Adresse für ein Objekt oder Projekt (15 min gültig, an dich und dieses Ziel gebunden). Danach die Dateien selbst per curl hochladen, je Bild mit Titel: curl -sS -F \"image[photo]=@bild1.jpg\" -F \"title=Außenansicht\" -F \"image[photo]=@bild2.jpg\" -F \"title=Halle innen\" \"<upload_url>\" – Reihenfolge = Reihenfolge in Propstack, das erste Bild wird Titelbild. Der Titel je Bild ist Pflicht – ohne Titel oder mit einem Dateinamen als Titel wird nichts hochgeladen (kein Firmen- oder Eigentümername im Titel). Keine Firmenschriftzüge; allgemeine Bilder ans Projekt, Grundrisse danach in Propstack kennzeichnen. Die curl-Antwort enthält die Bild-IDs; dem Nutzer melden. JPEG/PNG/WebP, max. 15 MB je Bild. Für Bilder, die nur als URL vorliegen: add_images.",
		imageUploadUrlInput,
		false,
		imageUploadUrl,
	);
	register(
		"document_upload_url",
		"Dokument (PDF) als DATEI intern an ein Objekt, Projekt oder einen Kontakt hängen (Claude Code / Cowork), z. B. ein Mietangebot: liefert eine Einmal-Upload-Adresse (15 min gültig, genau ein Dokument, an dich, dieses Ziel und den Titel gebunden). Danach die Datei selbst hochladen: curl -sS -F \"document[doc]=@datei.pdf\" \"<upload_url>\". Das Dokument wird immer intern angelegt – privat, nicht im Exposé, nicht auf der Landing Page, kein Grundriss; der Connector liest das nach dem Hochladen gegen. Öffentlich machen geht nur in Propstack. title ist der Name in Propstack, kein Dateiname. Nur PDF, max. 10 MB. An Deals lassen sich in Propstack keine Dokumente hängen – dann an Objekt oder Kontakt. Die curl-Antwort nennt die Dokument-ID und read_back; dem Nutzer melden.",
		documentUploadUrlInput,
		false,
		documentUploadUrl,
	);
	register(
		"create_task",
		"Aufgabe in Propstack anlegen und einem Nutzer zuweisen – z. B. eine Entscheidungsvorlage oder eine Prüfbitte zu vorhandenen Datensätzen. Titel sagt, was zu tun oder zu entscheiden ist; Text ohne HTML, Absätze durch Leerzeile, Aufzählungen mit „- “. Die betroffenen Objekte, Projekte und Kontakte verknüpfen (object_ids, project_ids, contact_ids) – sie erscheinen an der Aufgabe und müssen existieren. Ohne assignee_id geht die Aufgabe an dich selbst, ohne due_date ist sie am nächsten Werktag 9:00 fällig. Vor dem Anlegen werden Empfänger, Fälligkeit und Verknüpfungen geprüft, danach wird gegengelesen: not_applied und not_verifiable dem Nutzer melden. Der Connector kann Aufgaben weder ändern noch löschen – den Text deshalb vorher mit dem Nutzer abstimmen, wenn er die Aufgabe nicht ausdrücklich so beauftragt hat. Testaufgaben mit test=true. Die automatischen Prüfaufgaben nach create_object/create_project entstehen weiterhin von selbst.",
		createTaskInput,
		false,
		createTask,
	);
	register(
		"plan",
		`Massenänderung PLANEN (ändert noch nichts): Kontakte oder Objekte per ID-Liste oder Filter (wie search_contacts/search_objects) auswählen, Änderung festlegen – Kontakte: Merkmale hinzufügen/entfernen, Betreuer, Quelle, Kontaktstatus, Custom-Felder; Objekte: Status, vermietet, Provision und Exposé-Texte (z. B. vom Projekt auf alle Einheiten übertragen: object_filter {project_id}), Custom-Felder (keine Merkmale), „Gebäudefläche gesamt“ an die Gesamtfläche angleichen (align_building_area – jedes Objekt bekommt seinen eigenen Wert). Liefert plan_id, Anzahl und Vorschau; max. ${MAX_PLAN_ITEMS} Datensätze. Danach dem Nutzer die Vorschau zeigen und ausdrücklich bestätigen lassen – erst dann apply_plan. Die plan_id verfällt nach 10 Minuten.`,
		planBulkInput,
		false,
		planBulk,
	);
	register(
		"apply_plan",
		"Bestätigten Plan AUSFÜHREN. Nur nach ausdrücklicher Bestätigung durch den Nutzer und nur durch den, der geplant hat. Je Datensatz dieselben Regeln, Prüfungen und Write-Log wie update_contact/update_object. Läuft in Etappen: solange remaining > 0, erneut mit derselben plan_id aufrufen (ohne erneute Rückfrage). Rückgängig 7 Tage lang mit undo_plan.",
		planIdInput,
		true,
		applyPlan,
	);
	register(
		"undo_plan",
		"Ausgeführten Plan RÜCKGÄNGIG machen (bis 7 Tage danach). Stellt je Datensatz den Stand vorher her – aber nur Felder, die seitdem niemand anders geändert hat; diese werden übersprungen und unter problems gemeldet. Die Bemerkung (Änderungsprotokoll) wird nie zurückgesetzt: Hat die Sammeländerung dort einen Vermerk hinterlassen (z. B. beim Angleichen der Gebäudefläche), hängt undo_plan einen Vermerk über das Rückgängigmachen an. Läuft in Etappen wie apply_plan.",
		planIdInput,
		true,
		undoPlan,
	);
}
