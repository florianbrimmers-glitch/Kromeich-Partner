import type { PropstackClient } from "../propstack-client";
import { scalar } from "./mappers";

// Eigentümer-Prüfung (Auftrag Florian, 03.12.2026).
// Live-Befund 26.11.2026, Projekt 623542 „Logistikpark Unna“: am Projekt „Frasers Property“ (35208811), an allen fünf
// Einheiten „Frasers Property Industrial“ (17366464) – zwei Firmenkontakte für denselben Eigentümer. Der Connector kann
// Verknüpfungen nicht lösen (keine Lösch-Werkzeuge), also meldet er eine Abweichung wenigstens sofort: im Ergebnis
// (`eigentuemer_abweichend`, maschinenlesbar) und bei create_object in der Prüfaufgabe.
// - Abweichung: Projekt und Einheit haben je mindestens einen Eigentümer, aber keinen gemeinsamen.
// - Kein Abbruch: Einheiten eines Parks können verschiedenen Eigentümern gehören (z. B. je Halle eine Objektgesellschaft).
// - Die Einzel-GETs von Einheit (new=1) und Projekt liefern relationships [{internal_name: "owner", client_id}]
//   (nur gelesen 03.12.2026: Einheit 6581028, Projekt 623542). Die Einheitenliste liefert sie nicht – je Einheit eine
//   Anfrage, deshalb höchstens MAX_UNITS_CHECKED Einheiten (Cloudflare-Grenze für Unteraufrufe).

type Raw = Record<string, unknown>;
export type OwnerRef = { id: number; name?: string };

export interface OwnerConflict {
	hinweis: string;
	projekt: { id: number; eigentuemer: OwnerRef[] };
	einheiten: { id: number | null; eigentuemer: OwnerRef[] }[];
}

export const MAX_UNITS_CHECKED = 10;
const MAX_NAMES = 5;

/** Eigentümer-IDs aus dem Einzel-GET. undefined = Propstack liefert die Liste nicht (dann nicht prüfbar). */
export function ownerIdsOf(record: Raw | null | undefined): number[] | undefined {
	const list = record?.relationships;
	if (!Array.isArray(list)) return undefined;
	const ids = list
		.filter((entry) => (entry as Raw)?.internal_name === "owner")
		.map((entry) => Number((entry as Raw).client_id ?? (entry as Raw).related_client_id))
		.filter((n) => Number.isInteger(n) && n > 0);
	return [...new Set(ids)];
}

/** Beide Seiten haben Eigentümer, aber keinen gemeinsamen. */
export const ownersDiffer = (a: number[], b: number[]): boolean => a.length > 0 && b.length > 0 && !a.some((id) => b.includes(id));

/** Namen nachschlagen (je Kontakt eine Anfrage, höchstens fünf) – schon bekannte werden nicht erneut gelesen. */
export async function ownerRefs(client: Pick<PropstackClient, "getContact">, ids: number[], known: OwnerRef[] = []): Promise<OwnerRef[]> {
	const out: OwnerRef[] = [];
	for (const id of ids) {
		const hit = known.find((ref) => ref.id === id && ref.name);
		if (hit || out.length >= MAX_NAMES) {
			out.push(hit ?? { id });
			continue;
		}
		try {
			const name = scalar(((await client.getContact(id)) as Raw | null)?.name);
			out.push(name === undefined || name === null || name === "" ? { id } : { id, name: String(name) });
		} catch {
			out.push({ id }); // Kontakt nicht lesbar → ohne Namen
		}
	}
	return out;
}

const label = (ref: OwnerRef) => (ref.name ? `„${ref.name}“ (${ref.id})` : String(ref.id));
const labels = (refs: OwnerRef[]) => refs.map(label).join(", ");

/** Text für Ergebnis, Write-Log und Prüfaufgabe. */
export function conflictHint(projectId: number, projectOwners: OwnerRef[], units: { id: number | null; eigentuemer: OwnerRef[] }[]): string {
	const unitPart = units.map((unit) => `${unit.id === null ? "diese Einheit" : `Einheit ${unit.id}`}: ${labels(unit.eigentuemer)}`).join("; ");
	return `Eigentümer weicht vom Projekt ab – Projekt ${projectId}: ${labels(projectOwners)}; ${unitPart}. Bitte prüfen, welcher stimmt (zwei Firmenkontakte für denselben Eigentümer?). Der Connector kann Verknüpfungen nicht entfernen – eine falsche entfernt ein Mensch in Propstack.`;
}

/** Hinweis, wenn ein Projekt oder Objekt nach dem Verknüpfen mehr als einen Eigentümer hat. */
export function extraOwnerHint(kind: "Projekt" | "Objekt", targetId: number, added: OwnerRef, others: OwnerRef[]): string {
	return `${kind} ${targetId} hat jetzt mehrere Eigentümer: ${label(added)} und ${labels(others)}. Der Connector kann Verknüpfungen nicht entfernen – ist einer falsch, entfernt ihn ein Mensch in Propstack.`;
}

/** Neue Einheit im Projekt (create_object): weicht ihr Eigentümer von dem des Projekts ab? */
export async function conflictForNewUnit(
	client: Pick<PropstackClient, "getContact">,
	projectId: number,
	project: Raw,
	owner: OwnerRef,
): Promise<OwnerConflict | undefined> {
	const projectOwners = ownerIdsOf(project);
	if (!projectOwners || !ownersDiffer([owner.id], projectOwners)) return undefined;
	const projekt = { eigentuemer: await ownerRefs(client, projectOwners), id: projectId };
	const einheiten = [{ eigentuemer: [owner], id: null }];
	return { einheiten, hinweis: conflictHint(projectId, projekt.eigentuemer, einheiten), projekt };
}

/** Nach dem Anlegen: die neue Einheit mit ihrer ID nennen. */
export function withUnitId(conflict: OwnerConflict, unitId: number): OwnerConflict {
	const einheiten = conflict.einheiten.map((unit) => (unit.id === null ? { ...unit, id: unitId } : unit));
	return { einheiten, hinweis: conflictHint(conflict.projekt.id, conflict.projekt.eigentuemer, einheiten), projekt: conflict.projekt };
}

export interface OwnerCheck {
	conflict?: OwnerConflict;
	/** Ziel hat außer dem neuen noch andere Eigentümer */
	extra?: { eigentuemer: OwnerRef[]; hinweis: string };
	note?: string;
}

/**
 * set_project_owner in der Rolle Eigentümer: weitere Eigentümer am Ziel und Abgleich Einheit ↔ Projekt.
 * Fehler beim Lesen brechen das Verknüpfen nie ab – sie stehen dann als Hinweis im Ergebnis.
 */
export async function checkOwners(
	client: Pick<PropstackClient, "getContact" | "getProject" | "getUnit" | "searchUnits">,
	target: { type: "project" | "object"; id: number },
	record: Raw,
	added: OwnerRef,
): Promise<OwnerCheck> {
	const out: OwnerCheck = {};
	try {
		const others = (ownerIdsOf(record) ?? []).filter((id) => id !== added.id);
		if (others.length) {
			const refs = await ownerRefs(client, others);
			out.extra = { eigentuemer: refs, hinweis: extraOwnerHint(target.type === "project" ? "Projekt" : "Objekt", target.id, added, refs) };
		}
		if (target.type === "object") {
			out.conflict = await conflictForUnit(client, target.id, record, added);
		} else {
			const { conflict, note } = await conflictForProject(client, target.id, record, added);
			out.conflict = conflict;
			out.note = note;
		}
	} catch (error) {
		out.note = `Eigentümer-Prüfung nicht vollständig: ${(error as Error).message}`;
	}
	return out;
}

/** Einheit bekommt einen Eigentümer (set_project_owner mit object_id): Abgleich mit dem Projekt der Einheit. */
export async function conflictForUnit(
	client: Pick<PropstackClient, "getContact" | "getProject">,
	unitId: number,
	unit: Raw,
	added: OwnerRef,
): Promise<OwnerConflict | undefined> {
	const projectId = Number(scalar(unit.project_id));
	if (!Number.isInteger(projectId) || projectId <= 0) return undefined;
	const unitOwners = [...new Set([...(ownerIdsOf(unit) ?? []), added.id])];
	const projectOwners = ownerIdsOf((await client.getProject(projectId)) as Raw | null);
	if (!projectOwners || !ownersDiffer(unitOwners, projectOwners)) return undefined;
	const everyone = await ownerRefs(client, [...new Set([...projectOwners, ...unitOwners])], [added]);
	const refsOf = (ids: number[]) => ids.map((id) => everyone.find((ref) => ref.id === id) ?? { id });
	const projekt = { eigentuemer: refsOf(projectOwners), id: projectId };
	const einheiten = [{ eigentuemer: refsOf(unitOwners), id: unitId }];
	return { einheiten, hinweis: conflictHint(projectId, projekt.eigentuemer, einheiten), projekt };
}

/**
 * Projekt bekommt einen Eigentümer (set_project_owner mit project_id): Abgleich mit den Einheiten des Projekts.
 * Höchstens 1 + MAX_UNITS_CHECKED + MAX_NAMES Anfragen – das Verknüpfen selbst braucht danach noch etwa fünf.
 */
export async function conflictForProject(
	client: Pick<PropstackClient, "getContact" | "getUnit" | "searchUnits">,
	projectId: number,
	project: Raw,
	added: OwnerRef,
): Promise<{ conflict?: OwnerConflict; note?: string }> {
	const projectOwners = [...new Set([...(ownerIdsOf(project) ?? []), added.id])];
	const list = await client.searchUnits({ page: 1, per: 100, project_id: projectId });
	const unitIds = list.rows.map((row) => Number(scalar((row as Raw).id))).filter((n) => Number.isInteger(n) && n > 0);
	const total = Math.max(list.total ?? 0, unitIds.length);
	const note = total > MAX_UNITS_CHECKED ? `Eigentümer nur an ${MAX_UNITS_CHECKED} von ${total} Einheiten geprüft` : undefined;
	const differing: { id: number; owners: number[] }[] = [];
	for (const unitId of unitIds.slice(0, MAX_UNITS_CHECKED)) {
		const owners = ownerIdsOf((await client.getUnit(unitId)) as Raw | null);
		if (owners && ownersDiffer(owners, projectOwners)) differing.push({ id: unitId, owners });
	}
	if (!differing.length) return { note };
	// Namen für alle beteiligten Kontakte in einem Durchgang (höchstens MAX_NAMES Anfragen)
	const everyone = await ownerRefs(client, [...new Set([...projectOwners, ...differing.flatMap((unit) => unit.owners)])], [added]);
	const refsOf = (ids: number[]) => ids.map((id) => everyone.find((ref) => ref.id === id) ?? { id });
	const projekt = { eigentuemer: refsOf(projectOwners), id: projectId };
	const einheiten = differing.map((unit) => ({ eigentuemer: refsOf(unit.owners), id: unit.id }));
	return { conflict: { einheiten, hinweis: conflictHint(projectId, projekt.eigentuemer, einheiten), projekt }, note };
}
