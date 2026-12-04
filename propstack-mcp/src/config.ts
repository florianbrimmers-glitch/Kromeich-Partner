// Sicherheitsrelevante Konstanten bewusst im Code statt als Variable:
// Eine fehlende oder falsch gesetzte Variable darf die Domain-Prüfung nie aushebeln.
export const ALLOWED_HOSTED_DOMAIN = "kromeichpartner.de";

/**
 * Ausnahme von Prüfung 3b (Entscheidung Florian, 20.11.2026): Personen ohne eigenen Propstack-Nutzer, die unter dem
 * Propstack-Nutzer einer Kollegin schreiben. Schlüssel = Google-Adresse der Person (klein geschrieben, in der erlaubten
 * Domain). Der Propstack-Nutzer steht mit E-Mail UND ID da: Wird er entfernt, umbenannt oder neu vergeben, läuft die
 * Ausnahme ins Leere, statt auf jemand anderen zu zeigen.
 * Bewusst im Code statt als Variable – wie die Domain. Entfernen heißt: Eintrag löschen und ausliefern; der Zugang
 * endet beim nächsten Token-Refresh (spätestens nach 1 h). Hat die Person später einen eigenen Propstack-Nutzer,
 * gilt automatisch der.
 */
/**
 * Sammelpostfächer (Freigabe Florian, 20.11.2026): in Propstack als technische Nutzer angelegt, aber keine Person.
 * Sie dürfen sich nie anmelden – unabhängig davon, ob die strenge Prüfung über die zweite Schnittstelle gerade greift.
 * Klein geschrieben.
 */
export const BLOCKED_LOGIN_EMAILS = ["info@kromeichpartner.de", "kontakt@kromeichpartner.de"];

export type BrokerAlias = { name: string; propstackEmail: string; propstackId: number };
export const BROKER_ALIASES: Record<string, BrokerAlias> = {
	"oguzhan.sahin@kromeichpartner.de": { name: "Oguzhan Sahin", propstackEmail: "lena.klinnert@kromeichpartner.de", propstackId: 254958 },
};

export const PROPSTACK_BASE_URL = "https://api.propstack.de/v1";
// Zweite Schnittstelle von Propstack: nur für Firmen-Datensätze und Verknüpfungen zwischen Kontakten (eigener Schlüssel).
export const PROPSTACK_BASE_URL_V2 = "https://api.propstack.de/v2";

// Laufzeit der MCP-Access-Tokens (Spezifikation: max. 1 h).
export const ACCESS_TOKEN_TTL_SECONDS = 60 * 60;

// KV-Cache Mail → Propstack-Nutzer (Spezifikation: TTL 1 h).
export const BROKER_CACHE_TTL_SECONDS = 60 * 60;

// Audit-Log: Aufbewahrung (Entscheidung Florian, Phase 2).
export const AUDIT_RETENTION_MONTHS = 12;

// Aggregation: max. Gruppen je Auswertung bzw. Deal-Seiten für Wertsummen
// (Propstack-Requests je Tool-Aufruf sind im Client auf 45 begrenzt).
export const AGGREGATE_MAX_GROUPS = 40;
export const DEAL_PAGE_SIZE = 200;
export const DEAL_MAX_PAGES = 40;

/** Objekt-Status, bei denen eine Einheit als aktiv gilt (status_logistik/aktiv): Vermarktung, Reserviert (Entscheidung Florian). */
export const ACTIVE_STATUSES = [163674, 163675];

// Bild-Upload per Einmal-Adresse (image_upload_url): öffentliche Basis-URL des Workers und Grenzen.
export const PUBLIC_BASE_URL = "https://propstack-mcp.kromeichpartner.workers.dev";
export const IMAGE_UPLOAD_TTL_SECONDS = 15 * 60;
export const IMAGE_UPLOAD_MAX_FILES = 20;
export const IMAGE_UPLOAD_MAX_BYTES = 15 * 1024 * 1024;

// Dokument-Upload per Einmal-Adresse (document_upload_url): ein Dokument je Adresse. Propstack nimmt die Datei nur als
// Base64 im JSON – der Worker kodiert sie selbst; die Grenze hält Speicher und Rechenzeit klein.
export const DOCUMENT_UPLOAD_TTL_SECONDS = 15 * 60;
export const DOCUMENT_UPLOAD_MAX_BYTES = 10 * 1024 * 1024;
