import { z } from "zod";
import { type PropstackClient, PropstackError } from "../propstack-client";
import { compact, scalar, type StageInfo, stageIndex } from "../propstack/mappers";
import { ownerIdsOf } from "../propstack/owner-check";
import { beginWrite, finishWrite, writer } from "../write-log";
import { finalStage, loadDeal, named, type Party, positiveId, stageChoices, stageLabel, testGroupId } from "./deal-tools";
import { id, optionalText } from "./params";
import type { ToolOutput } from "./read-tools";
import { groupIdsOf, notApplied, TEST_TAG, type WriteDeps } from "./write-tools";

// Deal anlegen (Florian, 23.12.2026: „deals anlegen funktioniert wohl noch nicht“).
// Doku „Deals“ (gelesen 23.12.2026): POST /v1/client_properties, Pflicht client_id, property_id, deal_stage_id. Antwort,
// Dubletten, Deals nur am Projekt und Folgen (Aktivität, Mail) sind nicht beschrieben – daher Gegenlesen und Probebetrieb.
// Regeln aus dem Bestand (nur gelesen 23.12.2026, 2.115 Deals und 368 abgesagte):
// - Miete ↔ „300 …“, Kauf ↔ „200 …“ (und Kaltenkirchen): ohne Ausnahme.
// - Pipelines mit Ortsnamen gehören zu genau einem Mandat: 1.631 von 1.632 Deals liegen am Ort der Pipeline, der eine
//   Ausreißer ist ein Versehen. Falsch einsortierte Deals verfälschen den Eigentümer-Report.
// - Gleicher Kontakt + gleiches Objekt doppelt: 7 von 1.349. Abgesagte Deals liefert die Liste nur mit category=lost.
// - 759 Deals hängen nur am Projekt (Projekt-Mailings), deshalb geht auch project_id.
// - Die Deal-Notiz steht wörtlich im Eigentümer-Report (Beschluss 27.11.2026) – deshalb kein Herkunftsvermerk darin;
//   wer angelegt hat, zeigen Betreuer und Write-Log.

/** Probebetrieb: true = nur Testdaten (Kontakt und Objekt mit MCP-TEST bzw. Projektname mit MCP-TEST). */
export const CREATE_DEAL_TEST_ONLY = true;

type Raw = Record<string, unknown>;
type Marketing = "RENT" | "BUY";
type Target = Party & { kind: "object" | "project"; record: Raw; projectId?: number; marketing?: Marketing; city: string };

const GENERAL_PIPELINES = ["mieter", "investment"];
const ACTIVE_STATUSES = [163674, 163675];
/** Fehlt eines davon, stimmt der Deal trotzdem: melden, aber nicht warnen. */
const MINOR_FIELDS = ["broker_id", "note", "start_date"];
/** Beim Nachsetzen der Name aus der Doku: Sie nennt „Datum des Deals“ date, die Antworten nennen es start_date. */
const RETRY_AS: Record<string, string> = { start_date: "date" };

export const createDealInput = {
	contact_id: id.describe("Interessent (Kontakt-ID über search_contacts)"),
	object_id: id.optional().describe("Objekt (Einheit), für das sich der Kontakt interessiert"),
	project_id: id.optional().describe("Projekt statt Objekt – nur, wenn es um den ganzen Standort geht und keine Einheit feststeht"),
	stage_id: id.describe(
		"Phase, in der der Deal startet (IDs über pipeline_status). Nur, was wirklich passiert ist: „Exposé versendet“ erst nach dem Versand; im Zweifel die erste Phase der Pipeline",
	),
	note: optionalText(2000).describe("Notiz zum Deal. Steht wörtlich im Eigentümer-Report – nur, was der Eigentümer lesen darf, nichts Internes"),
};

/** Miete oder Kauf laut Pipeline-Name; undefined = keine Pipeline für Interessenten („100 Eigentümer“). */
export function pipelineMarketing(name: string): Marketing | undefined {
	if (/^300\b/.test(name)) return "RENT";
	return /^200\b|^kaltenkirchen$/i.test(name.trim()) ? "BUY" : undefined;
}

/** Ort im Pipeline-Namen („300 Leverkusen“ → „leverkusen“); undefined bei den allgemeinen Pipelines. */
export function pipelinePlace(name: string): string | undefined {
	const place = name.replace(/^\d+\s*/, "").trim().toLowerCase();
	return GENERAL_PIPELINES.includes(place) ? undefined : place;
}

/** Ganzes Wort: „Lingen (Ems)“ passt zu „lingen“, „Solingen“ nicht. */
export const placeInCity = (place: string, city: string) => city.toLowerCase().split(/[^a-zäöüß]+/).includes(place);

async function loadRecord(what: string, recordId: number, load: (id: number) => Promise<unknown>): Promise<Raw> {
	try {
		const record = await load(recordId);
		if (!record || typeof record !== "object" || Array.isArray(record)) throw new PropstackError(`${what} ${recordId}: unerwartete Antwort von Propstack.`, 0);
		if ((record as Raw).archived === true) throw new PropstackError(`${what} ${recordId} ist archiviert – kein Deal angelegt.`, 409);
		return record as Raw;
	} catch (error) {
		if (error instanceof PropstackError && error.status === 404) throw new PropstackError(`${what} ${recordId} nicht gefunden (404) – kein Deal angelegt.`, 404);
		throw error;
	}
}

const nameOf = (record: Raw) => {
	const name = scalar(record.name) ?? scalar(record.title);
	return name ? { name: String(name) } : {};
};

async function loadTarget(client: PropstackClient, objectId: number | undefined, projectId: number | undefined): Promise<Target> {
	if (objectId !== undefined) {
		const record = await loadRecord("Objekt", objectId, (given) => client.getUnit(given));
		const marketing = scalar(record.marketing_type);
		return {
			...nameOf(record),
			city: String(scalar(record.city) ?? ""),
			id: objectId,
			kind: "object",
			marketing: marketing === "RENT" || marketing === "BUY" ? marketing : undefined,
			projectId: positiveId(record.project_id),
			record,
		};
	}
	const record = await loadRecord("Projekt", projectId!, (given) => client.getProject(given));
	// for_rent ist nur als „ja“ verlässlich (Unna 623542 und Oberhausen 359641 stehen auf „nein“ und werden vermietet)
	return { ...nameOf(record), city: String(scalar(record.city) ?? ""), id: projectId!, kind: "project", marketing: record.for_rent === true ? "RENT" : undefined, projectId, record };
}

async function assertTestData(client: PropstackClient, contact: Raw, contactId: number, target: Target): Promise<void> {
	const missing: string[] = [];
	const tag = await testGroupId(client, "for_clients");
	if (tag === undefined || !groupIdsOf(contact).includes(tag)) missing.push(`Kontakt ${contactId} ohne Merkmal ${TEST_TAG}`);
	if (target.kind === "project") {
		if (!target.name?.startsWith(TEST_TAG)) missing.push(`Projekt ${target.id} ohne ${TEST_TAG} im Namen`);
	} else {
		const objectTag = await testGroupId(client, "for_properties");
		if (objectTag === undefined || !groupIdsOf(target.record).includes(objectTag)) missing.push(`Objekt ${target.id} ohne Merkmal ${TEST_TAG}`);
	}
	if (missing.length) {
		throw new PropstackError(
			`Probebetrieb: create_deal arbeitet bis zur Freigabe durch Florian nur an Testdaten. ${missing.join(", ")}. Diesen Deal bitte vorerst in Propstack anlegen. Nichts gespeichert.`,
			403,
		);
	}
}

const MARKETING_LABEL: Record<Marketing, string> = { BUY: "Verkauf", RENT: "Vermietung" };

/** Passt die gewünschte Phase zu Objekt oder Projekt? Wirft mit den passenden Phasen; ohne Einwand kommt die Phase zurück. */
async function checkStage(client: PropstackClient, pipelines: Raw[], stageId: number, target: Target): Promise<StageInfo> {
	const index = stageIndex(pipelines);
	const stage = index.get(stageId);
	const names = new Map([...index.values()].map((info) => [info.pipelineId, info.pipelineName]));
	const fits = (name: string) => {
		const [marketing, place] = [pipelineMarketing(name), pipelinePlace(name)];
		return marketing !== undefined && (!target.marketing || marketing === target.marketing) && (!place || placeInCity(place, target.city));
	};
	const suitable = [...names].filter(([, name]) => fits(name));
	const choices = suitable.map(([pipelineId, name]) => `„${name}“ – ${stageChoices(index, pipelineId)}`).join(" ") || "keine";
	const article = target.kind === "object" ? "das Objekt" : "das Projekt";
	const refuse = (reason: string) => new PropstackError(`${reason} Nichts gespeichert. Passende Pipelines: ${choices}`, 400);

	if (!stage) throw refuse(`Phase ${stageId} gibt es nicht.`);
	const [marketing, place] = [pipelineMarketing(stage.pipelineName), pipelinePlace(stage.pipelineName)];
	if (!marketing) throw refuse(`„${stage.pipelineName}“ ist keine Pipeline für Interessenten.`);
	if (target.marketing && marketing !== target.marketing) {
		throw refuse(`„${stage.pipelineName}“ ist eine Pipeline für ${MARKETING_LABEL[marketing]}, ${article} steht ${target.marketing === "RENT" ? "zur Miete" : "zum Kauf"}.`);
	}
	if (place && !placeInCity(place, target.city)) throw refuse(`„${stage.pipelineName}“ gehört zu einem anderen Standort – ${article} liegt in ${target.city || "einem unbekannten Ort"}.`);
	const final = finalStage(stage);
	if (final) throw refuse(`${stageLabel(stageId, stage)} ist eine ${final}-Phase – die setzt ein Mensch in Propstack.`);

	// Eigene Pipelines am selben Ort: Gehört dieses Objekt zu dem Mandat? (In Leverkusen gibt es auch andere Hallen.)
	for (const [pipelineId, name] of suitable.filter(([, given]) => pipelinePlace(given))) {
		const { rows } = await client.searchDeals({ deal_pipeline_id: pipelineId, per: 100 });
		if (!rows.length) continue;
		const member = rows.some((row) => (target.kind === "object" && positiveId(row.property_id) === target.id) || (target.projectId !== undefined && positiveId(row.project_id) === target.projectId));
		if (pipelineId === stage.pipelineId && !member) throw new PropstackError(`„${name}“ gehört zu einem anderen Objekt am selben Ort – bitte die allgemeine Pipeline nehmen. Nichts gespeichert. Passende Pipelines: ${choices}`, 400);
		if (pipelineId !== stage.pipelineId && member && marketing === pipelineMarketing(name)) throw new PropstackError(`Für ${article} gibt es eine eigene Pipeline: „${name}“. Nichts gespeichert. ${stageChoices(index, pipelineId)}`, 400);
	}
	return stage;
}

const describeDeal = (row: Raw, index: Map<number, StageInfo>, lost: boolean): Raw => {
	const stage = index.get(positiveId(row.deal_stage_id) ?? 0);
	return compact({
		id: row.id,
		pipeline: stage?.pipelineName,
		stage: stage?.name.trim(),
		abgesagt: lost || undefined,
		object_id: positiveId(row.property_id),
		project_id: positiveId(row.project_id),
		created: typeof row.created_at === "string" ? row.created_at.slice(0, 10) : undefined,
	});
};

export async function createDeal(deps: WriteDeps & { now?: () => Date; testOnly?: boolean }, input: z.infer<z.ZodObject<typeof createDealInput>>): Promise<ToolOutput> {
	const { client, user } = deps;
	if ((input.object_id === undefined) === (input.project_id === undefined)) throw new PropstackError("Genau eins von object_id oder project_id angeben.", 400);
	const contact = await loadRecord("Kontakt", input.contact_id, (given) => client.getContact(given));
	const target = await loadTarget(client, input.object_id, input.project_id);
	if (deps.testOnly ?? CREATE_DEAL_TEST_ONLY) await assertTestData(client, contact, input.contact_id, target);
	if (ownerIdsOf(target.record)?.includes(input.contact_id)) {
		throw new PropstackError(`Kontakt ${input.contact_id} ist Eigentümer von ${target.kind === "object" ? "Objekt" : "Projekt"} ${target.id}, kein Interessent. Nichts gespeichert.`, 400);
	}
	const pipelines = (await client.listDealPipelines()).rows;
	const stage = await checkStage(client, pipelines, input.stage_id, target);

	// Gibt es den Deal schon? Abgesagte liefert die Liste nur mit category=lost.
	const index = stageIndex(pipelines);
	const own = (rows: Raw[], lost: boolean) => rows.filter((row) => positiveId(row.client_id) === input.contact_id).map((row) => ({ lost, row }));
	const known = [
		...own((await client.searchDeals({ client_id: input.contact_id, per: 100 })).rows, false),
		...own((await client.searchDeals({ category: "lost", client_id: input.contact_id, per: 100 })).rows, true),
	];
	const sameTarget = (row: Raw) => (target.kind === "object" ? positiveId(row.property_id) === target.id : !positiveId(row.property_id) && positiveId(row.project_id) === target.id);
	const duplicates = known.filter(({ row }) => sameTarget(row));
	if (duplicates.length) {
		return {
			count: 0,
			result: {
				created: false,
				blocked: "Dublette",
				duplicates: duplicates.map(({ lost, row }) => describeDeal(row, index, lost)),
				hint: duplicates.some(({ lost }) => !lost)
					? "Den Deal gibt es schon – nichts angelegt. Phase ändern: set_deal_stage."
					: "Dieser Deal wurde schon abgesagt – nichts angelegt. Wieder aufnehmen nur in Propstack.",
			},
		};
	}

	const related = known.filter(({ row }) => target.projectId !== undefined && positiveId(row.project_id) === target.projectId);
	const statusId = positiveId((target.record.property_status as Raw | null | undefined)?.id);
	const hints = [
		target.kind === "object" && !ACTIVE_STATUSES.includes(statusId ?? 0) ? `Das Objekt ist nicht in Vermarktung (Status: ${scalar((target.record.property_status as Raw | null | undefined)?.name) ?? "keiner"}).` : "",
		related.length ? "Zum selben Projekt gibt es mit diesem Kontakt schon andere Deals (related_deals)." : "",
		contact.gdpr_status === 3 ? "Der Kontakt hat seine Einwilligung widerrufen – vor dem Ansprechen klären." : "",
	].filter(Boolean);
	const fields: Raw = {
		broker_id: user.brokerId,
		client_id: input.contact_id,
		deal_stage_id: input.stage_id,
		// Füllt nur die Oberfläche von selbst: Den Probe-Deals vom 23.12.2026 fehlte es
		start_date: (deps.now?.() ?? new Date()).toISOString(),
		...(target.kind === "object" ? { property_id: target.id } : { project_id: target.id }),
		...(input.note ? { note: input.note } : {}),
	};
	const logId = await beginWrite(deps.db, {
		action: "create",
		before: null,
		brokerId: user.brokerId,
		entity: "deal",
		entityId: null,
		overrideReason: null,
		request: fields,
		tool: "create_deal",
		...writer(user),
		warnings: hints,
	});
	let response: Raw | undefined;
	try {
		response = (await client.createDeal(fields)) as Raw | undefined;
	} catch (error) {
		await finishWrite(deps.db, logId, { error: (error as Error).message, status: "failed" });
		throw error;
	}

	// Gegenlesen. Die Antwort beschreibt die Doku nicht: Nennt sie keine ID, den neuen Deal des Kontakts suchen.
	const errors: string[] = [];
	// Das Datum kommt in deutscher Zeit zurück – es zählt nur, ob es da ist
	const unsaved = (deal: Raw) => notApplied(fields, { ...deal, start_date: deal.start_date ? fields.start_date : null });
	let dealId = positiveId(response?.id) ?? positiveId((response?.data as Raw | undefined)?.id);
	let missing: string[] = [];
	let stored: Raw | undefined;
	try {
		if (dealId === undefined) {
			// Einen älteren Deal zu diesem Ziel gibt es nicht – sonst hätte die Dublettenprüfung oben abgebrochen
			dealId = positiveId(own((await client.searchDeals({ client_id: input.contact_id, per: 100 })).rows, false).find(({ row }) => sameTarget(row))?.row.id);
			if (dealId === undefined) throw new PropstackError("neuer Deal nicht gefunden", 0);
		}
		stored = await loadDeal(client, dealId);
		missing = unsaved(stored);
		if (missing.length) {
			for (const key of missing) {
				try {
					await client.updateDeal(dealId, { [RETRY_AS[key] ?? key]: fields[key] });
				} catch (error) {
					errors.push(`${key}: ${(error as Error).message}`);
				}
			}
			stored = await loadDeal(client, dealId);
			missing = unsaved(stored);
		}
	} catch (error) {
		errors.push(`Gegenlesen: ${(error as Error).message}`);
	}
	await finishWrite(deps.db, logId, {
		entityId: dealId ?? null,
		error: errors.length ? errors.join(" | ") : null,
		notApplied: missing,
		status: missing.length || errors.length ? "done_with_gaps" : "done",
	});
	const wrong = missing.filter((key) => !MINOR_FIELDS.includes(key));
	const warning = wrong.length
		? `Der Deal ist angelegt, aber Propstack hat ${wrong.join(", ")} nicht übernommen – bitte sofort in Propstack prüfen und notfalls löschen.`
		: errors.some((error) => error.startsWith("Gegenlesen"))
			? "Der Deal ist wahrscheinlich angelegt, ließ sich aber nicht prüfen – bitte in Propstack nachsehen, bevor es noch einmal versucht wird."
			: undefined;
	return {
		count: 1,
		result: compact({
			created: true,
			deal_id: dealId,
			warning,
			contact: named({ id: input.contact_id, ...nameOf(contact) }),
			[target.kind]: named(target),
			pipeline: stage.pipelineName,
			stage: { id: input.stage_id, name: stage.name.trim() },
			read_back: stored && !missing.length ? "bestätigt" : undefined,
			not_applied: missing,
			write_errors: errors,
			hints,
			related_deals: related.map(({ lost, row }) => describeDeal(row, index, lost)),
		}),
	};
}
