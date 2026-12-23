import { z } from "zod";
import { PropstackError } from "../propstack-client";
import { loadFieldDefs } from "../propstack/field-rules";
import { close, findPlace, type PlaceHit } from "../propstack/geo";
import { compact, scalar } from "../propstack/mappers";
import { beginWrite, finishWrite, writer } from "../write-log";
import { testGroupId } from "./deal-tools";
import { id, optionalText } from "./params";
import type { ToolOutput } from "./read-tools";
import { asObjectOrThrow, createdId, groupIdsOf, notApplied, originNote, rawValue, TEST_TAG, type WriteDeps } from "./write-tools";

// Suchprofil (Gesuch) anlegen (Auftrag Florian, 22.12.2026). Genutzt wird es für den Abgleich mit Objekten in Propstack;
// ein automatischer Versand an Suchprofile ist laut Florian nicht eingeschaltet – deshalb entsteht das Profil aktiv.
// Befunde (nur gelesen 22.12.2026, 269 Profile, 1.128 vermarktete Einheiten):
// - Fläche: total_floor_space(_to) ist ein Bereich (12 Profile), das Team nutzt meist das eigene Feld „Lagerfläche“ (84) –
//   dort steht nur ein Wert, ob er „ab“ bedeutet, ist offen. Hier deshalb der Bereich. Obergrenze nur auf Wunsch: Von 157
//   Miethallen über 12.000 m² sind 66 ab höchstens 10.000 m² teilbar (auch Rheine, 19.099 m², für COSCO mit 10.000 m²).
// - Ort: Umkreis statt Bundesland. Ein Bundesland ist nur an 392 Einheiten gepflegt; „NRW“ als Dortmund mit 110 km trifft
//   458 von 478 NRW-Einheiten mit Koordinaten, das Feld Bundesland nur 288 von 564. Ohne Koordinaten (235) trifft nichts.
// - „Aktiv?“ (eigenes Feld der Objekte) hält nicht mehr vermarktete Objekte heraus, so macht es das Team bei Mietgesuchen.
// - Die Trefferliste liefert die Schnittstelle nicht; sie steht nur in der Oberfläche. Dort am 23.12.2026 gegengeprüft: Das
//   Probe-Profil zeigt genau die 7 Einheiten, die nach diesen Feldern passen.

/** true = nur Testkontakte (Merkmal MCP-TEST). Freigegeben 23.12.2026, siehe README. */
export const SEARCH_PROFILE_TEST_ONLY = false;

type Raw = Record<string, unknown>;

/** Objektarten „Halle/Produktion“ wie in 56 von Hand angelegten Profilen; 1.042 der 1.128 vermarkteten Einheiten sind HALL. */
const HALL_CATEGORIES = [
	"HALL",
	"INDUSTRY_HALL",
	"INDUSTRY_HALL_WITH_OPEN_AREA",
	"STORAGE_HALL",
	"STORAGE_AREA",
	"STORAGE_WITH_OPEN_AREA",
	"HIGH_LACK_STORAGE",
	"MULTIDECK_CABINET_STORAGE",
	"COLD_STORAGE",
	"SHIPPING_STORAGE",
	"SHOWROOM_SPACE",
	"SERVICE_AREA",
	"REPAIR_SHOP",
];

/** Fehlt eins davon, passt das Profil zu fast allem – dann wird es inaktiv gestellt. */
const CRITICAL = ["lat", "lng", "marketing_type", "radius", "rs_types", "total_floor_space"];

export const createSearchProfileInput = {
	contact_id: id.describe("Kontakt, zu dem das Gesuch gehört (über search_contacts)"),
	marketing_type: z.enum(["RENT", "BUY"]).describe("RENT = Miete, BUY = Kauf"),
	area_from: z.number().int().min(50).max(500_000).describe("Fläche ab, in m² (Hallenfläche + Mezzanine, ohne Büro). Bei „ca. 10.000 m²“ etwas darunter ansetzen, z. B. 8000"),
	area_to: z
		.number()
		.int()
		.min(50)
		.max(1_000_000)
		.optional()
		.describe("Fläche bis, in m² – nur, wenn der Kunde wirklich eine Obergrenze nennt: Größere Hallen, die teilbar sind, fallen sonst aus dem Abgleich"),
	place: z
		.string()
		.trim()
		.min(2)
		.max(100)
		.describe("Mittelpunkt des Umkreises: Stadt, bei Bedarf mit PLZ oder Bundesland – „Köln“, „48432 Rheine“, „Neustadt, Sachsen“. Für ein Bundesland eine Stadt in der Mitte mit großem Umkreis, z. B. NRW = Dortmund mit 110 km"),
	radius_km: z.number().int().min(1).max(300).describe("Umkreis in km"),
	note: optionalText(2000).describe("Weitere Wünsche aus der Anfrage, z. B. Rampentore, WGK, Einzug. Wird nur angezeigt, nicht abgeglichen"),
};

type SearchProfileInput = z.infer<z.ZodObject<typeof createSearchProfileInput>>;

const numberOf = (value: unknown): number | undefined => {
	const raw = scalar(rawValue(value));
	const n = typeof raw === "string" && raw.trim() ? Number(raw) : raw;
	return typeof n === "number" && Number.isFinite(n) && n !== 0 ? n : undefined;
};

const custom = (row: Raw, key: string): unknown => ((row.custom_fields ?? {}) as Raw)[key];
const areaFrom = (row: Raw) => numberOf(row.total_floor_space) ?? numberOf(custom(row, "lagerflache")) ?? numberOf(row.industrial_area);
const areaTo = (row: Raw) => numberOf(row.total_floor_space_to) ?? numberOf(row.industrial_area_to);
const list = (value: unknown): string[] => (Array.isArray(value) ? value.map(String).filter(Boolean) : []);
const squareMetres = (n: number) => n.toLocaleString("de-DE");

/** Ein Profil in Worten – für Dubletten, vorhandene Profile und die Bestätigung. */
export function describeProfile(row: Raw): Raw {
	const [from, to, lat, lng, radius] = [areaFrom(row), areaTo(row), numberOf(row.lat), numberOf(row.lng), numberOf(row.radius)];
	const where = [
		radius && lat && lng ? `Umkreis ${Math.round(radius / 1000)} km um ${lat.toFixed(3)}/${lng.toFixed(3)}` : "",
		...list(row.cities),
		...list(row.regions),
		Array.isArray(row.polygon) && row.polygon.length ? "gezeichnetes Gebiet" : "",
	].filter(Boolean);
	return compact({
		id: row.id,
		active: row.active === true,
		marketing: row.marketing_type === "RENT" ? "Miete" : row.marketing_type === "BUY" ? "Kauf" : undefined,
		area: from && to ? `${squareMetres(from)}–${squareMetres(to)} m²` : from ? `ab ${squareMetres(from)} m²` : to ? `bis ${squareMetres(to)} m²` : "ohne Fläche",
		location: where.length ? where.join(", ") : "ohne Ort",
		types: list(row.rs_types),
		created: typeof row.created_at === "string" ? row.created_at.slice(0, 10) : undefined,
	});
}

/** Abstand zweier Punkte in km. */
function distanceKm(a: { lat: number; lng: number }, b: { lat: number; lng: number }): number {
	const rad = Math.PI / 180;
	const h = Math.sin(((b.lat - a.lat) * rad) / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(((b.lng - a.lng) * rad) / 2) ** 2;
	return 12_742 * Math.asin(Math.sqrt(h));
}

/** Gleiches Gesuch: aktiv, gleiche Vermarktung und Fläche, Mittelpunkt und Umkreis höchstens 10 km auseinander. */
export function sameProfile(row: Raw, input: SearchProfileInput, hit: PlaceHit): boolean {
	const [lat, lng, radius] = [numberOf(row.lat), numberOf(row.lng), numberOf(row.radius)];
	if (row.active !== true || row.marketing_type !== input.marketing_type || !lat || !lng || !radius) return false;
	return areaFrom(row) === input.area_from && areaTo(row) === input.area_to && distanceKm({ lat, lng }, hit) <= 10 && Math.abs(radius / 1000 - input.radius_km) <= 10;
}

/** Was hat Propstack nicht übernommen? Koordinaten mit Toleranz, „Aktiv?“ über das eigene Feld. */
function missingFields(wanted: Raw, activeOption: number | undefined, stored: Raw): string[] {
	const { lat, lng, ...rest } = wanted;
	const missing = notApplied(rest, stored);
	if (!close(numberOf(stored.lat), lat as number)) missing.push("lat");
	if (!close(numberOf(stored.lng), lng as number)) missing.push("lng");
	const active = rawValue(custom(stored, "aktiv"));
	if (activeOption !== undefined && !(Array.isArray(active) ? active : [active]).map(Number).includes(activeOption)) missing.push("aktiv");
	return missing;
}

export async function createSearchProfile(deps: WriteDeps & { testOnly?: boolean }, input: SearchProfileInput): Promise<ToolOutput> {
	const { client, user } = deps;
	if (input.area_to !== undefined && input.area_to < input.area_from) throw new PropstackError("area_to ist kleiner als area_from.", 400);
	const contact = await asObjectOrThrow(client.getContact(input.contact_id));
	const contactName = scalar(contact.name);
	if (contact.archived === true) throw new PropstackError(`Kontakt ${input.contact_id} ist archiviert – kein Suchprofil angelegt.`, 409);
	if (deps.testOnly ?? SEARCH_PROFILE_TEST_ONLY) {
		const tag = await testGroupId(client, "for_clients");
		if (tag === undefined || !groupIdsOf(contact).includes(tag)) {
			throw new PropstackError(
				`Probebetrieb: create_search_profile arbeitet bis zur Freigabe durch Florian nur an Testkontakten (Merkmal ${TEST_TAG}). Kontakt ${input.contact_id} hat es nicht. Dieses Suchprofil bitte vorerst in Propstack anlegen. Nichts gespeichert.`,
				403,
			);
		}
	}

	const place = await findPlace(input.place, deps.fetchFn);
	if (!place.ok) {
		const text = {
			mehrdeutig: `„${input.place}“ ist mehrdeutig: ${place.options.join(" · ")}. Bitte den Nutzer fragen und mit PLZ oder Bundesland angeben, z. B. „Neustadt, Sachsen“.`,
			"nicht erreichbar": "Die Ortssuche (OpenStreetMap) antwortet gerade nicht – bitte gleich noch einmal versuchen.",
			"nicht gefunden": `Ort „${input.place}“ nicht gefunden. Eine Stadt angeben; für ein Bundesland eine Stadt in der Mitte mit großem Umkreis.`,
		}[place.reason];
		throw new PropstackError(`${text} Nichts gespeichert.`, 400);
	}

	const existing = (await client.listSavedQueries({ client: input.contact_id, per: 100 })).rows.filter((row) => Number(row.client_id) === input.contact_id);
	const duplicates = existing.filter((row) => sameProfile(row, input, place.hit));
	if (duplicates.length) {
		return {
			count: 0,
			result: {
				created: false,
				blocked: "Dublette",
				duplicates: duplicates.map(describeProfile),
				hint: "Der Kontakt hat dieses Gesuch schon – nichts angelegt. Abweichungen bitte am vorhandenen Profil in Propstack ändern.",
			},
		};
	}

	const activeOption = (await loadFieldDefs(client, "for_properties")).get("aktiv")?.options?.find((option) => option.name.trim().toLowerCase() === "aktiv")?.id;
	const wanted: Raw = {
		active: true,
		broker_id: user.brokerId,
		lat: place.hit.lat,
		lng: place.hit.lng,
		marketing_type: input.marketing_type,
		note: [input.note, originNote(user, deps.now?.() ?? new Date(), "Angelegt")].filter(Boolean).join("\n\n"),
		radius: input.radius_km * 1000,
		rs_categories: HALL_CATEGORIES,
		rs_types: ["INDUSTRY"],
		total_floor_space: input.area_from,
		...(input.area_to !== undefined ? { total_floor_space_to: input.area_to } : {}),
	};
	const payload: Raw = { client_id: input.contact_id, ...wanted, ...(activeOption !== undefined ? { partial_custom_fields: { aktiv: [activeOption] } } : {}) };

	const hints = [
		input.area_to !== undefined && input.marketing_type === "RENT" ? "Mit Obergrenze fallen größere Hallen heraus, auch wenn sie teilbar sind." : "",
		place.others.length ? `Weitere Orte mit diesem Namen: ${place.others.join(" · ")}.` : "",
		existing.some((row) => row.active === true) ? "Der Kontakt hat schon andere aktive Suchprofile (existing_profiles) – überholte bitte in Propstack inaktiv stellen." : "",
		contact.gdpr_status === 3 ? "Der Kontakt hat seine Einwilligung widerrufen – vor dem Ansprechen klären." : "",
		activeOption === undefined ? "Das Feld „Aktiv?“ wurde nicht gefunden – der Abgleich kann auch Objekte zeigen, die nicht mehr vermarktet werden." : "",
	].filter(Boolean);

	const logId = await beginWrite(deps.db, {
		action: "create",
		before: null,
		brokerId: user.brokerId,
		entity: "search_profile",
		entityId: null,
		overrideReason: null,
		request: payload,
		tool: "create_search_profile",
		...writer(user),
		warnings: hints,
	});
	let profileId: number;
	try {
		profileId = createdId(await client.createSavedQuery(payload));
	} catch (error) {
		await finishWrite(deps.db, logId, { error: (error as Error).message, status: "failed" });
		throw error;
	}

	// Gegenlesen; Fehlendes einzeln nachsetzen; bleibt ein Pflichtkriterium offen, das Profil inaktiv stellen (löschen geht nicht)
	const read = () => asObjectOrThrow(client.getSavedQuery(profileId));
	const errors: string[] = [];
	let stored: Raw | undefined;
	let missing: string[] = [];
	try {
		stored = await read();
		missing = missingFields(wanted, activeOption, stored);
		if (missing.length) {
			for (const key of missing) {
				try {
					await client.updateSavedQuery(profileId, key === "aktiv" ? { custom_fields: { aktiv: [activeOption] } } : { [key]: wanted[key] });
				} catch (error) {
					errors.push(`${key}: ${(error as Error).message}`);
				}
			}
			stored = await read();
			missing = missingFields(wanted, activeOption, stored);
		}
		if (missing.some((key) => CRITICAL.includes(key))) {
			await client.updateSavedQuery(profileId, { active: false });
			stored = await read();
		}
	} catch (error) {
		errors.push(`Gegenlesen: ${(error as Error).message}`);
	}
	const critical = missing.filter((key) => CRITICAL.includes(key));
	const active = stored?.active === true;
	await finishWrite(deps.db, logId, {
		entityId: profileId,
		error: errors.length ? errors.join(" | ") : null,
		notApplied: missing,
		status: missing.length || errors.length ? "done_with_gaps" : "done",
	});

	const warning = critical.length
		? `Propstack hat Pflichtangaben nicht übernommen (${critical.join(", ")}). ${active ? "Das Profil ist noch AKTIV und liefert falsche Treffer – bitte sofort in Propstack inaktiv stellen." : "Das Profil ist deshalb inaktiv gestellt – bitte in Propstack vervollständigen."}`
		: errors.some((error) => error.startsWith("Gegenlesen"))
			? "Das Profil ist angelegt, ließ sich aber nicht vollständig prüfen – bitte in Propstack ansehen."
			: undefined;
	return {
		count: 1,
		result: compact({
			created: true,
			id: profileId,
			active,
			warning,
			contact: compact({ id: input.contact_id, name: contactName }),
			place_found: `${place.hit.label} (${input.radius_km} km Umkreis)`,
			profile: stored ? describeProfile(stored) : undefined,
			not_applied: missing,
			write_errors: errors,
			hints,
			existing_profiles: existing.map(describeProfile),
			next: "Die passenden Objekte zeigt Propstack am Kontakt beim Suchprofil.",
		}),
	};
}
