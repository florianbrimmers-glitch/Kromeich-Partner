import { z } from "zod";
import { type PropstackClient, PropstackError } from "../propstack-client";
import { compact, scalar, type StageInfo, stageIndex } from "../propstack/mappers";
import { beginWrite, finishWrite, writer } from "../write-log";
import { id } from "./params";
import type { ToolOutput } from "./read-tools";
import { groupIdsOf, TEST_TAG, type WriteDeps } from "./write-tools";

// Deal-Phase ändern (Auftrag Florian, 03.12.2026: „Ich wollte einen Deal auf Besichtigung durchgeführt setzen“).
// - Lesen: GET /v1/client_properties/:id (nur gelesen 03.12.2026). Schreiben: PUT mit Wrapper client_property (Doku
//   „Deals“). Ob Propstack deal_stage_id dort annimmt und was eine Phasenänderung auslöst (Aktivität, Automatisierung,
//   E-Mail), sagt die Doku nicht – deshalb wird gegengelesen, und das Werkzeug startet im Probebetrieb.
// - Nur Phasen derselben Pipeline. Abschluss (chance 1.0) und Absage setzt ein Mensch in Propstack: der Abschluss ist eine
//   Marktentscheidung mit Folgen fürs Objekt, die Absage gehört zu einem Absagegrund. Deals, die schon so stehen oder
//   einen Absagegrund haben, fasst das Werkzeug nicht an.
// - Phasen live (nur gelesen 03.12.2026): „position“ ist überall 0, die Liste kommt nach chance sortiert. „Absage“ hat
//   chance 0.05 – ebenso „Vorauswahl“ in „300 Mieter“; die Absage wird deshalb am Namen erkannt, nicht an der Chance.
// - Nur für Menschen: steht nicht in SERVICE_TOOLS (Objekte-Handler).

/**
 * Probebetrieb: bis Florian nach dem ersten Test freigibt, nur Test-Deals – Kontakt und (falls vorhanden) Objekt mit dem
 * Merkmal MCP-TEST. Steht bewusst nicht in der Werkzeugbeschreibung: das Umschalten ändert den Wortlaut nicht, die
 * gespeicherte Erlaubnis bleibt.
 */
export const DEAL_STAGE_TEST_ONLY = true;

/**
 * Einzelne echte Deals als Probe freigegeben (CLAUDE.md: „dann ein Datensatz als Probe, zurücklesen“). Florian,
 * 04.12.2026: „Teste das jetzt daran. Ich kann das ja überprüfen“ – Cosco ↔ Rheine (Logicor), Deal 107762250.
 */
export const PROBE_DEALS: ReadonlySet<number> = new Set([107762250]);

type Raw = Record<string, unknown>;

export const setDealStageInput = {
	deal_id: id.describe("Deal-ID (Feld id in search_deals)"),
	stage_id: id.describe("Neue Phase (deal_stage_id) aus derselben Pipeline wie der Deal"),
};

/** Abschluss (chance 1.0) oder Absage – beides setzt ein Mensch in Propstack. */
export function finalStage(stage: StageInfo): "Abschluss" | "Absage" | undefined {
	if (stage.chance !== null && stage.chance >= 1) return "Abschluss";
	if (/absage/i.test(stage.name)) return "Absage";
	return undefined;
}

const stageLabel = (stageId: number, stage: StageInfo | undefined) => (stage ? `„${stage.name.trim()}“ (${stageId})` : `Phase ${stageId}`);

/** Phasen einer Pipeline für Fehlermeldungen: erst die setzbaren, dann die, die nur in Propstack gehen. */
export function stageChoices(index: Map<number, StageInfo>, pipelineId: number): string {
	const stages = [...index].filter(([, stage]) => stage.pipelineId === pipelineId);
	const open = stages.filter(([, stage]) => !finalStage(stage)).map(([stageId, stage]) => stageLabel(stageId, stage));
	const human = stages.filter(([, stage]) => finalStage(stage)).map(([stageId, stage]) => stageLabel(stageId, stage));
	return `Setzbar: ${open.join(", ") || "keine"}.${human.length ? ` Nur in Propstack: ${human.join(", ")}.` : ""}`;
}

const positiveId = (value: unknown): number | undefined => {
	const n = Number(scalar(value));
	return Number.isInteger(n) && n > 0 ? n : undefined;
};

async function loadDeal(client: PropstackClient, dealId: number): Promise<Raw> {
	try {
		const deal = await client.getDeal(dealId);
		if (!deal || typeof deal !== "object" || Array.isArray(deal)) throw new PropstackError(`Deal ${dealId}: unerwartete Antwort von Propstack.`, 0);
		return deal as Raw;
	} catch (error) {
		if (error instanceof PropstackError && error.status === 404) throw new PropstackError(`Deal ${dealId} nicht gefunden (404) – die ID steht in search_deals.`, 404);
		throw error;
	}
}

type Party = { id: number; name?: string; record?: Raw };

/** Kontakt bzw. Objekt des Deals – für die Bestätigung im Ergebnis und den Probebetrieb. Lesefehler: ohne Datensatz. */
async function party(partyId: number | undefined, load: (id: number) => Promise<unknown>): Promise<Party | undefined> {
	if (partyId === undefined) return undefined;
	try {
		const record = await load(partyId);
		if (!record || typeof record !== "object") return { id: partyId };
		const name = scalar((record as Raw).name) ?? scalar((record as Raw).title);
		return { id: partyId, ...(name ? { name: String(name) } : {}), record: record as Raw };
	} catch {
		return { id: partyId };
	}
}

async function testGroupId(client: PropstackClient, entity: "for_clients" | "for_properties"): Promise<number | undefined> {
	const found = (await client.listGroups(entity)).rows.find((group) => String(scalar(group.name)).trim().toUpperCase() === TEST_TAG)?.id;
	return typeof found === "number" ? found : undefined;
}

/** Probebetrieb: Kontakt und Objekt müssen das Merkmal MCP-TEST tragen; was sich nicht prüfen lässt, zählt als fehlend. */
async function assertTestDeal(client: PropstackClient, dealId: number, contact: Party | undefined, object: Party | undefined): Promise<void> {
	const missing: string[] = [];
	if (!contact?.record) missing.push(contact ? `Kontakt ${contact.id} nicht lesbar` : "kein Kontakt am Deal");
	else {
		const tag = await testGroupId(client, "for_clients");
		if (tag === undefined || !groupIdsOf(contact.record).includes(tag)) missing.push(`Kontakt ${contact.id} ohne Merkmal ${TEST_TAG}`);
	}
	if (object && !object.record) missing.push(`Objekt ${object.id} nicht lesbar`);
	else if (object?.record) {
		const tag = await testGroupId(client, "for_properties");
		if (tag === undefined || !groupIdsOf(object.record).includes(tag)) missing.push(`Objekt ${object.id} ohne Merkmal ${TEST_TAG}`);
	}
	if (missing.length) {
		throw new PropstackError(
			`Probebetrieb: set_deal_stage arbeitet bis zur Freigabe durch Florian nur an Test-Deals (Kontakt und Objekt mit Merkmal ${TEST_TAG}). Deal ${dealId}: ${missing.join(", ")}. Diese Phase bitte vorerst in Propstack setzen. Nichts gespeichert.`,
			403,
		);
	}
}

const named = (who: Party | undefined) => (who ? compact({ id: who.id, name: who.name }) : undefined);

export async function setDealStage(
	deps: WriteDeps & { testOnly?: boolean },
	input: z.infer<z.ZodObject<typeof setDealStageInput>>,
): Promise<ToolOutput> {
	const { client, user } = deps;
	const dealId = input.deal_id;
	const deal = await loadDeal(client, dealId);
	const index = stageIndex((await client.listDealPipelines()).rows);
	const pipelineId = positiveId(deal.deal_pipeline_id);
	const pipelineName = [...index.values()].find((stage) => stage.pipelineId === pipelineId)?.pipelineName;
	const currentId = positiveId(deal.deal_stage_id);
	const current = currentId === undefined ? undefined : index.get(currentId);
	const target = index.get(input.stage_id);

	if (pipelineId === undefined || pipelineName === undefined) {
		throw new PropstackError(`Die Pipeline von Deal ${dealId}${pipelineId ? ` (${pipelineId})` : ""} fehlt in der Pipeline-Liste von Propstack – Phase bitte in Propstack ändern.`, 409);
	}
	if (positiveId(deal.reservation_reason_id) !== undefined) {
		throw new PropstackError(`Deal ${dealId} ist abgesagt (Absagegrund gesetzt) – wieder aufnehmen nur in Propstack. Nichts gespeichert.`, 409);
	}
	const currentKind = current ? finalStage(current) : undefined;
	if (currentKind) {
		throw new PropstackError(`Deal ${dealId} steht auf ${stageLabel(currentId!, current)} (${currentKind}) – ändern nur in Propstack. Nichts gespeichert.`, 409);
	}
	if (!target || target.pipelineId !== pipelineId) {
		throw new PropstackError(`Phase ${input.stage_id} gehört nicht zur Pipeline „${pipelineName}“ von Deal ${dealId}. ${stageChoices(index, pipelineId)}`, 400);
	}
	const targetKind = finalStage(target);
	if (targetKind) {
		const why = targetKind === "Abschluss" ? "Marktentscheidung mit Folgen fürs Objekt" : "gehört zu einem Absagegrund";
		throw new PropstackError(
			`${stageLabel(input.stage_id, target)} ist eine ${targetKind}-Phase – die setzt ein Mensch in Propstack (${why}). Nichts gespeichert. ${stageChoices(index, pipelineId)}`,
			400,
		);
	}

	const contact = await party(positiveId(deal.client_id), (contactId) => client.getContact(contactId));
	const object = await party(positiveId(deal.property_id), (objectId) => client.getUnit(objectId));
	if ((deps.testOnly ?? DEAL_STAGE_TEST_ONLY) && !PROBE_DEALS.has(dealId)) await assertTestDeal(client, dealId, contact, object);

	const base = {
		deal_id: dealId,
		contact: named(contact),
		object: named(object),
		project_id: object ? undefined : positiveId(deal.project_id),
		pipeline: pipelineName,
		stage_before: currentId === undefined ? null : { id: currentId, name: current?.name.trim() },
	};
	if (currentId === input.stage_id) {
		return { count: 1, result: compact({ ...base, changed: false, note: `Deal steht schon auf ${stageLabel(currentId, current)} – nichts gespeichert.` }) };
	}

	// Write-Log ist fail-closed: ohne Eintrag wird nichts geschrieben
	const logId = await beginWrite(deps.db, {
		action: "update",
		before: { deal_stage_id: currentId ?? null, stage: current?.name.trim() ?? null },
		brokerId: user.brokerId,
		entity: "deal",
		entityId: dealId,
		overrideReason: null,
		request: { deal_stage_id: input.stage_id },
		tool: deps.logTool ?? "set_deal_stage",
		...writer(user),
		warnings: [],
	});
	try {
		await client.updateDeal(dealId, { deal_stage_id: input.stage_id });
	} catch (error) {
		await finishWrite(deps.db, logId, { error: (error as Error).message, status: "failed" });
		throw error;
	}

	// Gegenlesen: steht der Deal jetzt auf der angefragten Phase?
	let after: number | undefined;
	let readError: string | undefined;
	try {
		after = positiveId((await loadDeal(client, dealId)).deal_stage_id);
	} catch (error) {
		readError = error instanceof PropstackError ? error.message : "Fehler";
	}
	if (readError === undefined && after !== input.stage_id) {
		const shown = after === undefined ? "keiner Phase" : stageLabel(after, index.get(after));
		const message = `Propstack hat die Phase nicht übernommen – Deal ${dealId} steht laut Gegenlesen auf ${shown} (angefragt: ${stageLabel(input.stage_id, target)}).`;
		await finishWrite(deps.db, logId, { error: message, notApplied: ["deal_stage_id"], status: "failed" });
		throw new PropstackError(`${message} Bitte in Propstack prüfen.`, 0);
	}
	await finishWrite(deps.db, logId, { notApplied: [], status: readError ? "done_with_gaps" : "done" });

	return {
		count: 1,
		result: compact({
			...base,
			stage_after: { id: input.stage_id, name: target.name.trim() },
			changed: true,
			read_back: readError ? `nicht prüfbar (${readError}) – bitte in Propstack nachsehen` : "bestätigt",
			undo: currentId === undefined ? undefined : `set_deal_stage mit deal_id ${dealId} und stage_id ${currentId}`,
		}),
	};
}
