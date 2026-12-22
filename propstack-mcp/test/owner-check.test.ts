import { describe, expect, it } from "vitest";
import type { PropstackClient } from "../src/propstack-client";
import { conflictForNewUnit, ownerIdsOf, ownerRefs, ownersDiffer, withUnitId } from "../src/propstack/owner-check";

// Eigentümer-Prüfung (Auftrag Florian, 03.12.2026). Formen der Einzel-GETs nur gelesen am 03.12.2026:
// Projekt 623542 → relationships [{id: 8216018, name: null, internal_name: "owner", client_id: 35208811}],
// Einheit 6581028 (new=1) → relationships [{internal_name: "partner", client_id: 20141575}, {internal_name: "owner", client_id: 17366464}].

describe("Eigentümer-Prüfung – Bausteine", () => {
	it("ownerIdsOf: nur Eigentümer, ohne Doppelte; fehlt die Liste, ist nichts prüfbar", () => {
		const unit = {
			relationships: [
				{ client_id: 20141575, internal_name: "partner" },
				{ client_id: 17366464, internal_name: "owner" },
				{ internal_name: "owner", related_client_id: 17366464 },
				{ client_id: "kaputt", internal_name: "owner" },
			],
		};
		expect(ownerIdsOf(unit)).toEqual([17366464]);
		expect(ownerIdsOf({ relationships: [] })).toEqual([]);
		expect(ownerIdsOf({})).toBeUndefined();
		expect(ownerIdsOf(null)).toBeUndefined();
	});

	it("ownersDiffer: nur wenn beide Seiten Eigentümer haben und keiner gemeinsam ist", () => {
		expect(ownersDiffer([17366464], [35208811])).toBe(true);
		expect(ownersDiffer([17366464], [35208811, 17366464])).toBe(false);
		expect(ownersDiffer([], [35208811])).toBe(false);
		expect(ownersDiffer([17366464], [])).toBe(false);
	});

	it("ownerRefs: Namen nachschlagen, höchstens fünf Anfragen, Lesefehler ohne Namen; bekannte nicht erneut lesen", async () => {
		let reads = 0;
		const client = {
			getContact: async (id: number) => {
				reads++;
				if (id === 3) throw new Error("404");
				return { name: `Kontakt ${id}` };
			},
		} as unknown as PropstackClient;
		const refs = await ownerRefs(client, [1, 2, 3, 4, 5, 6, 7], [{ id: 2, name: "Schon bekannt" }]);
		expect(refs).toEqual([
			{ id: 1, name: "Kontakt 1" },
			{ id: 2, name: "Schon bekannt" },
			{ id: 3 },
			{ id: 4, name: "Kontakt 4" },
			{ id: 5, name: "Kontakt 5" },
			{ id: 6 },
			{ id: 7 },
		]);
		expect(reads).toBe(4);
	});

	it("neue Einheit: Abweichung erst ohne, nach dem Anlegen mit Einheiten-ID", async () => {
		const client = { getContact: async () => ({ name: "Frasers Property" }) } as unknown as PropstackClient;
		const project = { relationships: [{ client_id: 35208811, internal_name: "owner", name: null }] };
		const before = await conflictForNewUnit(client, 623542, project, { id: 17366464, name: "Frasers Property Industrial" });
		expect(before?.hinweis).toMatch(/Projekt 623542: „Frasers Property“ \(35208811\); diese Einheit: „Frasers Property Industrial“ \(17366464\)/);
		const after = withUnitId(before!, 6581028);
		expect(after.einheiten).toEqual([{ eigentuemer: [{ id: 17366464, name: "Frasers Property Industrial" }], id: 6581028 }]);
		expect(after.hinweis).toMatch(/Einheit 6581028: „Frasers Property Industrial“/);
		expect(await conflictForNewUnit(client, 623542, project, { id: 35208811 })).toBeUndefined();
	});
});
