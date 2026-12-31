import { onRequest } from "firebase-functions/v2/https";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { defineSecret } from "firebase-functions/params";
import * as admin from "firebase-admin";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import axios from "axios";
import * as crypto from "crypto";
import * as zlib from "zlib";
import {
  garminConsumerKey,
  garminConsumerSecret,
} from "./backfill";
import {
  getGarminRequestHeaders,
  hasValidGarminCredentials,
} from "./oauth2Client";
import {
  ActivityLap,
  ActivityStreams,
  expandStreamsTo,
  getActiveCoachIdForActivities,
  initStreams,
  parseActivityAndSave,
} from "../activityParser";

/**
 * Shared Secret für eingehende Garmin-PING-/PUSH-Webhooks (`?secret=...` oder Header `x-garmin-webhook-secret`).
 *
 * Warum: Garmin sendet bei PING-/PUSH-Webhooks keine frei konfigurierbaren Custom-Header,
 * sondern ruft die im Developer Portal hinterlegte HTTPS-URL inkl. Query-Parameter auf.
 */
export const garminWebhookSecret = defineSecret("GARMIN_WEBHOOK_SECRET");

/**
 * Erlaubte Garmin-API-Hosts für ausgehende Webhook-`callbackURL`-Abrufe.
 *
 * Warum: Verhindert SSRF sowie Exfiltration von OAuth-2.0-Bearer-Tokens an fremde
 * oder interne Ziele (z. B. Cloud-Metadata-IP `169.254.169.254` oder Angreifer-Domains).
 */
export const ALLOWED_GARMIN_CALLBACK_HOSTS: ReadonlySet<string> = new Set([
  "apis.garmin.com",
  "healthapi.garmin.com",
]);

/** Aufbewahrungsdauer (TTL) für rohe Garmin-Webhook-Events in Tagen (30 Tage). */
export const WEBHOOK_EVENT_TTL_DAYS = 30;

/** Maximale zulässige Payload-Größe eines eingehenden Garmin-Webhooks (12 MiB für lange 1-Hz-PUSH-Events). */
export const MAX_WEBHOOK_PAYLOAD_BYTES = 12 * 1024 * 1024;

/** Ab dieser Rohgröße (200 KB) wird der Webhook-Payload Gzip-komprimiert in Cloud Storage ausgelagert. */
export const WEBHOOK_STORAGE_OFFLOAD_THRESHOLD_BYTES = 200 * 1024;

/** Kanonisches Storage-Präfix für temporär ausgelagerte Garmin-Webhook-Payloads (Clients: Deny-All). */
export const WEBHOOK_PAYLOAD_STORAGE_PREFIX = "system/webhookPayloads/";

/** Maximale Anzahl zulässiger Webhook-Anfragen pro Quelle innerhalb des Zeitfensters. */
export const WEBHOOK_RATE_LIMIT_MAX = 120;

/** Zeitfenster für das Webhook-Rate-Limiting in Millisekunden (60 Sekunden). */
export const WEBHOOK_RATE_LIMIT_WINDOW_MS = 60_000;

/** Interner In-Memory-Speicher für das Rate-Limiting eingehender Webhook-Anfragen. */
const webhookRateLimitBuckets = new Map<string, { count: number; windowStartMs: number }>();

/**
 * Setzt den internen Webhook-Rate-Limit-Zähler zurück (ausschließlich für Unit-Tests).
 */
export function resetWebhookRateLimitForTesting(): void {
  webhookRateLimitBuckets.clear();
}

/**
 * Prüft das Rate-Limit pro anfragender Quelle (IP-Adresse oder Garmin-User-ID).
 *
 * @param sourceKey Eindeutiger Schlüssel der Quelle (z. B. Client-IP)
 * @param nowMs Aktueller Zeitstempel in Millisekunden
 * @param maxRequests Optionales Limit pro Zeitfenster
 * @returns `true`, wenn die Anfrage zulässig ist; `false` bei Überschreitung (HTTP 429)
 */
export function checkWebhookRateLimit(
  sourceKey: string,
  nowMs: number = Date.now(),
  maxRequests: number = WEBHOOK_RATE_LIMIT_MAX
): boolean {
  const key = sourceKey.trim() || "unknown";
  const existing = webhookRateLimitBuckets.get(key);
  if (!existing || nowMs - existing.windowStartMs >= WEBHOOK_RATE_LIMIT_WINDOW_MS) {
    webhookRateLimitBuckets.set(key, { count: 1, windowStartMs: nowMs });
    return true;
  }
  if (existing.count >= maxRequests) {
    return false;
  }
  existing.count += 1;
  return true;
}

/**
 * Validiert eine Garmin-`callbackURL` strikt gegen SSRF- und Token-Diebstahl-Angriffe.
 *
 * Was: Erlaubt ausschließlich HTTPS-URLs ohne Benutzerdaten auf offiziellen Garmin-Hosts
 * (`apis.garmin.com`, `healthapi.garmin.com`) auf Standardport 443 ohne Pfad-Traversal.
 * Warum: Verhindert, dass ein gefälschter Webhook das Live-OAuth2-Token an fremde Server
 * oder interne Cloud-Metadata-Endpunkte (`169.254.169.254`) sendet.
 *
 * @param rawUrl Die zu prüfende `callbackURL`
 * @returns Ergebnisobjekt mit `valid`-Flag und maschinenlesbarem Ablehnungsgrund
 */
export function validateGarminCallbackUrl(rawUrl: unknown): {
  valid: boolean;
  reason?: string;
} {
  if (typeof rawUrl !== "string" || rawUrl.trim().length === 0) {
    return { valid: false, reason: "empty_url" };
  }
  if (rawUrl.length > 2048) {
    return { valid: false, reason: "url_too_long" };
  }

  let parsed: URL;
  try {
    parsed = new URL(rawUrl);
  } catch {
    return { valid: false, reason: "malformed_url" };
  }

  // Nur HTTPS zulassen — verhindert unverschlüsselten Token-Transfer & lokale Protokolle
  if (parsed.protocol !== "https:") {
    return { valid: false, reason: "non_https_protocol" };
  }

  // Keine eingebetteten Zugangsdaten (`https://user:pass@...`)
  if (parsed.username !== "" || parsed.password !== "") {
    return { valid: false, reason: "embedded_credentials" };
  }

  // Keine abweichenden Ports zulassen
  if (parsed.port !== "" && parsed.port !== "443") {
    return { valid: false, reason: "disallowed_port" };
  }

  // Strikte Host-Allowlist (schließt IP-Literale, localhost, 169.254.169.254 & Fremddomains aus)
  const host = parsed.hostname.toLowerCase();
  if (!ALLOWED_GARMIN_CALLBACK_HOSTS.has(host)) {
    return { valid: false, reason: "disallowed_host" };
  }

  // Kein Path-Traversal im Pfadteil der Roh-URL (Query-Parameter wie `token=...` bleiben unberührt)
  const rawBeforeQuery = rawUrl.split(/[?#]/)[0];
  const lowerBeforeQuery = rawBeforeQuery.toLowerCase();
  if (
    rawBeforeQuery.includes("..") ||
    lowerBeforeQuery.includes("%2e") ||
    parsed.pathname.includes("..")
  ) {
    return { valid: false, reason: "path_traversal" };
  }

  // Nur offizielle Garmin-API-Pfadpräfixe zulassen
  const allowedPathPrefixes = [
    "/wellness-api/",
    "/activity-api/",
    "/training-api/",
  ];
  if (!allowedPathPrefixes.some((prefix) => parsed.pathname.startsWith(prefix))) {
    return { valid: false, reason: "disallowed_path" };
  }

  return { valid: true };
}

/**
 * Entfernt sämtliche Query-Parameter (insbesondere sensible OAuth-2.0-`token`-Parameter)
 * sowie Fragmente aus einer Garmin-`callbackURL`, bevor sie in Logs ausgegeben wird.
 *
 * Warum: Garmin OAuth 2.0 PING-URLs enthalten kurzlebige Zugangs-Tokens im Query-String
 * (`?id=...&token=...`), die niemals in Cloud Logging landen dürfen.
 *
 * @param rawUrl Die rohe `callbackURL`
 * @returns Bereinigte URL im Format `origin + pathname` oder `"[invalid-url]"`
 */
export function sanitizeGarminCallbackUrlForLog(rawUrl: unknown): string {
  if (typeof rawUrl !== "string" || rawUrl.trim().length === 0) {
    return "[empty-url]";
  }
  try {
    const parsed = new URL(rawUrl);
    return `${parsed.origin}${parsed.pathname}`;
  } catch {
    return "[invalid-url]";
  }
}

/**
 * Prüft rekursiv alle Einträge eines Garmin-Webhook-Payloads auf unzulässige `callbackURL`-Werte.
 *
 * @param payload Der eingehende Webhook-Body
 * @returns Erster Verstoß (`url`, `reason`) oder `null`, falls alle URLs konform sind
 */
export function findDisallowedCallbackUrlInPayload(
  payload: unknown
): { url: string; reason: string } | null {
  if (!payload || typeof payload !== "object") return null;

  for (const value of Object.values(payload as Record<string, unknown>)) {
    if (!Array.isArray(value)) continue;
    for (const item of value) {
      if (!item || typeof item !== "object") continue;
      const rawUrl = (item as Record<string, unknown>).callbackURL;
      if (rawUrl !== undefined && rawUrl !== null && rawUrl !== "") {
        const check = validateGarminCallbackUrl(rawUrl);
        if (!check.valid) {
          return {
            url: typeof rawUrl === "string" ? rawUrl : String(rawUrl),
            reason: check.reason || "invalid_callback_url",
          };
        }
      }
    }
  }
  return null;
}

/**
 * Vergleicht zwei Zeichenketten zeitkonstant gegen Timing-Angriffe.
 *
 * @param a Erster String
 * @param b Zweiter String
 * @returns `true` bei byteweiser Übereinstimmung
 */
function timingSafeEqualString(a: string, b: string): boolean {
  const bufA = Buffer.from(a, "utf8");
  const bufB = Buffer.from(b, "utf8");
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

/**
 * Extrahiert ein einzelnes Pfad-Segment als Webhook-Secret aus `req.path` (z. B. `/abc` oder `/abc/` -> `"abc"`).
 *
 * Warum: Das Garmin Developer Portal streicht `?secret=...`-Query-Parameter beim Speichern;
 * ein einzelnes Pfad-Segment hinter `/garminWebhook/<secret>` bleibt hingegen 1:1 erhalten.
 * Leere Pfade (`/`), mehrteilige Pfade (`/abc/extra`) oder URL-codierte Trennzeichen (`%2f`, `%5c`, `%2e`)
 * werden strikt abgewiesen.
 */
function extractSinglePathSecret(rawPath: unknown): string | undefined {
  if (typeof rawPath !== "string") return undefined;
  const trimmedOuter = rawPath.trim();
  if (!trimmedOuter || trimmedOuter === "/") return undefined;

  // Führenden Slash und höchstens einen abschließenden Slash normalisieren
  const withoutLeading = trimmedOuter.startsWith("/") ? trimmedOuter.slice(1) : trimmedOuter;
  const normalized = withoutLeading.endsWith("/")
    ? withoutLeading.slice(0, -1)
    : withoutLeading;

  if (normalized.length === 0) return undefined;

  // Mehrteilige Pfade (`/abc/extra`) oder codierte Trennzeichen/Traversal strikt ablehnen
  const lower = normalized.toLowerCase();
  if (
    normalized.includes("/") ||
    normalized.includes("\\") ||
    normalized.includes("?") ||
    normalized.includes("#") ||
    lower.includes("%2f") ||
    lower.includes("%5c") ||
    lower.includes("%2e")
  ) {
    return undefined;
  }

  return normalized;
}

/**
 * Extrahiert einen Query-Parameter (`secret` oder `token`) als Fallback aus `req.originalUrl`,
 * falls Express/Proxy `req.query` nicht befüllt hat.
 */
function extractOriginalUrlQuerySecret(rawOriginalUrl: unknown): string | undefined {
  if (typeof rawOriginalUrl !== "string" || rawOriginalUrl.trim().length === 0) {
    return undefined;
  }
  try {
    const parsed = new URL(rawOriginalUrl, "https://placeholder.local");
    const s = parsed.searchParams.get("secret");
    if (s !== null && s.length > 0) return s;
    const t = parsed.searchParams.get("token");
    if (t !== null && t.length > 0) return t;
    return undefined;
  } catch {
    return undefined;
  }
}

/**
 * Prüft die Authentifizierung eines eingehenden Garmin-Webhooks über konfiguriertes
 * Shared-Secret (`x-garmin-webhook-secret`, `?secret=...`, `?token=...`, `originalUrl`-Query-Fallback
 * oder genau ein Pfad-Segment `/garminWebhook/<secret>`) oder HMAC-SHA256-Signatur
 * (`x-garmin-signature` / `x-hub-signature-256`).
 *
 * @param req Eingehender HTTP-Request
 * @param expectedWebhookSecret Konfiguriertes Webhook-Secret (`GARMIN_WEBHOOK_SECRET`)
 * @param consumerSecret Optionales Garmin-Consumer-Secret für HMAC-Prüfung
 * @returns Prüfergebnis (`ok`, `status`, `reason`)
 */
export function verifyGarminWebhookAuth(
  req: {
    headers?: Record<string, string | string[] | undefined>;
    query?: Record<string, unknown>;
    path?: string;
    originalUrl?: string;
    rawBody?: Buffer | string;
    body?: unknown;
  },
  expectedWebhookSecret?: string,
  consumerSecret?: string
): { ok: boolean; status?: number; reason?: string } {
  const headers = req.headers || {};
  const getHeader = (name: string): string | undefined => {
    const val = headers[name] ?? headers[name.toLowerCase()];
    if (Array.isArray(val)) return val[0];
    return typeof val === "string" ? val : undefined;
  };
  const getQueryParam = (name: string): string | undefined => {
    const val = req.query?.[name];
    if (Array.isArray(val)) return typeof val[0] === "string" ? val[0] : undefined;
    return typeof val === "string" ? val : undefined;
  };

  // 1. Optionales HMAC-SHA256-Signaturverfahren prüfen, falls Header mitgesendet wurde
  const sigHeader = getHeader("x-garmin-signature") || getHeader("x-hub-signature-256");
  if (sigHeader && consumerSecret) {
    const cleanSig = sigHeader.replace(/^sha256=/i, "").trim();
    const bodyBuf = Buffer.isBuffer(req.rawBody)
      ? req.rawBody
      : typeof req.rawBody === "string"
      ? Buffer.from(req.rawBody, "utf8")
      : Buffer.from(JSON.stringify(req.body ?? {}), "utf8");
    const expectedHmac = crypto
      .createHmac("sha256", consumerSecret.trim())
      .update(bodyBuf)
      .digest("hex");
    if (timingSafeEqualString(cleanSig.toLowerCase(), expectedHmac.toLowerCase())) {
      return { ok: true };
    }
    return { ok: false, status: 403, reason: "invalid_signature" };
  }

  // 2. Strikte Fail-Closed Shared-Secret-Verifikation (`GARMIN_WEBHOOK_SECRET`)
  // Ist weder eine gültige HMAC-Signatur noch ein konfiguriertes Shared-Secret vorhanden,
  // weist der Webhook jede Anfrage ab (kein Fail-Open-Bypass!).
  const trimmedExpected =
    typeof expectedWebhookSecret === "string" ? expectedWebhookSecret.trim() : "";
  if (trimmedExpected.length === 0) {
    return { ok: false, status: 500, reason: "webhook_secret_not_configured" };
  }

  // Garmin PING-Webhooks senden keine Custom-Header mit und das Portal streicht `?secret=...`;
  // daher Header, Query (`req.query` + `req.originalUrl`-Fallback) und einzelnes Pfad-Segment prüfen.
  const headerSecret = getHeader("x-garmin-webhook-secret");
  const querySecret = getQueryParam("secret");
  const queryToken = getQueryParam("token");
  const originalUrlSecret = extractOriginalUrlQuerySecret(req.originalUrl);
  const pathSecret = extractSinglePathSecret(req.path);
  const rawProvided =
    headerSecret ?? querySecret ?? queryToken ?? originalUrlSecret ?? pathSecret;
  const trimmedProvided = typeof rawProvided === "string" ? rawProvided.trim() : "";
  if (!trimmedProvided) {
    return { ok: false, status: 401, reason: "missing_webhook_secret" };
  }
  if (!timingSafeEqualString(trimmedProvided, trimmedExpected)) {
    return { ok: false, status: 403, reason: "invalid_webhook_secret" };
  }

  return { ok: true };
}

/**
 * Mappt Garmin-Aktivitätstypen auf die standardisierten ORBIT-Sportarten.
 */
export function mapGarminSport(rawType?: string): { sport: string; subSport?: string } {
  if (!rawType) return { sport: "OTHER" };
  const type = rawType.toUpperCase();
  if (type.includes("CYCLING") || type.includes("BIKE") || type.includes("BIK") || type.includes("RIDE") || type.includes("VELO")) {
    return { sport: "BIKE" };
  }
  if (type.includes("RUN") || type.includes("JOG")) {
    return { sport: "RUN" };
  }
  if (type.includes("SWIM")) {
    if (type.includes("OPEN_WATER")) {
      return { sport: "SWIM", subSport: "OPEN_WATER" };
    }
    if (type.includes("LAP") || type.includes("POOL")) {
      return { sport: "SWIM", subSport: "POOL" };
    }
    return { sport: "SWIM" };
  }
  if (type.includes("STRENGTH") || type.includes("FITNESS") || type.includes("WEIGHT")) {
    return { sport: "STRENGTH" };
  }
  if (type.includes("MULTI") || type.includes("TRIATHLON")) {
    return { sport: "MULTISPORT" };
  }
  return { sport: "OTHER" };
}

/**
 * Ermittelt die ORBIT-Benutzer-ID anhand der Garmin-Benutzer-ID.
 * Prüft zuerst den Schnellindex garminUsers/{garminUserId} und nutzt collectionGroup als Fallback.
 */
export async function getUidForGarminUser(garminUserId: string): Promise<string | null> {
  const db = admin.firestore();

  // 1. Direkter Primärschlüssel-Lookup
  const directDoc = await db.collection("garminUsers").doc(garminUserId).get();
  if (directDoc.exists && directDoc.data()?.uid) {
    return directDoc.data()!.uid;
  }

  // 2. Fallback: collectionGroup über integrationStatus
  const statusDocs = await db.collectionGroup("integrationStatus")
    .where("garminUserId", "==", garminUserId)
    .limit(1)
    .get();

  if (!statusDocs.empty) {
    const uid = statusDocs.docs[0].ref.parent.parent?.id;
    if (uid) {
      // Schnellindex für zukünftige Anfragen reparieren/aktualisieren
      await db.collection("garminUsers").doc(garminUserId).set({
        uid,
        updatedAt: FieldValue.serverTimestamp(),
      }, { merge: true });
      return uid;
    }
  }

  return null;
}

/**
 * Prüft, ob ein Garmin-Webhook-Item bereits Inline-Daten (Push) enthält
 * oder lediglich ein Ping-Objekt mit callbackURL ist.
 */
export function hasInlineSummaryData(item: any): boolean {
  if (!item || typeof item !== "object") return false;
  return (
    item.summaryId !== undefined ||
    item.activityId !== undefined ||
    item.durationInSeconds !== undefined ||
    item.calendarDate !== undefined ||
    Array.isArray(item.samples) ||
    (item.summary !== undefined && typeof item.summary === "object") ||
    item.restingHeartRateInBeatsPerMinute !== undefined ||
    item.lastNightAvg !== undefined ||
    item.weightInGrams !== undefined ||
    item.vo2Max !== undefined ||
    item.averageStressLevel !== undefined ||
    item.steps !== undefined ||
    item.totalSteps !== undefined
  );
}

/**
 * Löst eine Liste von Webhook-Einträgen auf:
 * - Liegen die Summary-Felder direkt im Payload (Push) -> direkt zurückgeben.
 * - Enthält das Item eine `callbackURL` (Ping) -> `callbackURL` mit OAuth 1.0a signiert abrufen.
 */
export async function resolveGarminWebhookItems(
  rawItems: any[],
  secrets?: { key: string; secret: string }
): Promise<any[]> {
  if (!Array.isArray(rawItems) || rawItems.length === 0) return [];

  const resolved: any[] = [];

  for (const item of rawItems) {
    if (!item || typeof item !== "object") continue;

    if (hasInlineSummaryData(item)) {
      resolved.push(item);
      continue;
    }

    if (typeof item.callbackURL === "string" && item.callbackURL.length > 0) {
      // Sicherheits-Check: Strikt nur offizielle Garmin-HTTPS-URLs zulassen (SSRF- & Token-Schutz)
      const urlCheck = validateGarminCallbackUrl(item.callbackURL);
      if (!urlCheck.valid) {
        console.warn(
          `resolveGarminWebhookItems: Unzulässige callbackURL blockiert (${urlCheck.reason})`
        );
        continue;
      }

      const garminUserId = item.userId;
      if (!garminUserId) continue;

      const db = admin.firestore();

      const uid = await getUidForGarminUser(garminUserId);
      if (!uid) {
        console.warn(`resolveGarminWebhookItems: Kein ORBIT-Nutzer für garminUserId ${garminUserId}`);
        continue;
      }

      const tokenDoc = await db.collection("users").doc(uid).collection("private").doc("integrations").get();
      const garminData = tokenDoc.data()?.garmin;
      if (!hasValidGarminCredentials(garminData)) {
        console.warn(`resolveGarminWebhookItems: Fehlende OAuth-Tokens für Nutzer ${uid}`);
        continue;
      }

      const key = secrets?.key || garminConsumerKey.value();
      const secret = secrets?.secret || garminConsumerSecret.value();
      if (!key || !secret) {
        console.warn("resolveGarminWebhookItems: Garmin Consumer Secrets nicht verfügbar");
        continue;
      }

      try {
        const requestData = { url: item.callbackURL, method: "GET" };
        const authHeader = await getGarminRequestHeaders(
          uid,
          requestData,
          { key, secret },
          garminData
        );

        // Redirects strikt verbieten (maxRedirects: 0), damit der OAuth-Header niemals umgeleitet wird
        const response = await axios.get(item.callbackURL, {
          headers: authHeader,
          maxRedirects: 0,
          timeout: 15000,
          validateStatus: (status) => status >= 200 && status < 300,
        });
        const fetchedData = response.data;

        if (Array.isArray(fetchedData)) {
          for (const entry of fetchedData) {
            if (entry && typeof entry === "object") {
              resolved.push({ userId: entry.userId || garminUserId, ...entry });
            }
          }
        } else if (fetchedData && typeof fetchedData === "object") {
          resolved.push({ userId: fetchedData.userId || garminUserId, ...fetchedData });
        }
      } catch (err: any) {
        const safeUrl = sanitizeGarminCallbackUrlForLog(item.callbackURL);
        console.error(`Fehler beim Abruf der Garmin callbackURL (${safeUrl}):`, err.message);
      }
    }
  }

  return resolved;
}

/**
 * Extrahiert aus einem Garmin `activityDetails`-Objekt die 1Hz-Zeitreihen (`samples`:
 * Watt, HF, Kadenz, Speed, GPS-Koordinaten, Höhe, Temperatur, Links/Rechts-Balance)
 * sowie `laps` im selben Format wie beim .fit/.tcx/.gpx-Upload.
 */
export function extractGarminStreamsAndLaps(
  act: any,
  startTimeInSeconds?: number,
  durationSec?: number
): {
  streams: ActivityStreams | null;
  laps: ActivityLap[];
  computedSummary: {
    avgHr?: number;
    maxHr?: number;
    avgPowerW?: number;
    maxPowerW?: number;
    avgCadence?: number;
    elevationGainM?: number;
  };
} {
  const summaryObj = act?.summary && typeof act.summary === "object" ? act.summary : {};
  const baseStartSec =
    startTimeInSeconds ??
    summaryObj.startTimeInSeconds ??
    act?.startTimeInSeconds ??
    0;
  const baseDurationSec = Math.max(
    1,
    Math.ceil(
      durationSec ??
        summaryObj.durationInSeconds ??
        act?.durationInSeconds ??
        0
    )
  );

  const rawSamples = Array.isArray(act?.samples) ? act.samples : [];
  let streams: ActivityStreams | null = null;

  let hrSum = 0;
  let hrCount = 0;
  let maxHr = 0;
  let powerSum = 0;
  let powerCount = 0;
  let maxPower = 0;
  let cadSum = 0;
  let cadCount = 0;
  let elevationGain = 0;
  let prevAlt: number | null = null;

  if (rawSamples.length > 0) {
    streams = initStreams(baseDurationSec);

    for (let i = 0; i < rawSamples.length; i++) {
      const s = rawSamples[i];
      if (!s || typeof s !== "object") continue;

      let offset = i;
      if (typeof s.timerDurationInSeconds === "number") {
        offset = Math.round(s.timerDurationInSeconds);
      } else if (typeof s.clockDurationInSeconds === "number") {
        offset = Math.round(s.clockDurationInSeconds);
      } else if (typeof s.offsetInSeconds === "number") {
        offset = Math.round(s.offsetInSeconds);
      } else if (typeof s.startTimeInSeconds === "number" && baseStartSec > 0) {
        offset = Math.round(s.startTimeInSeconds - baseStartSec);
      }

      if (offset < 0 || offset > Math.max(baseDurationSec * 2, 86400)) {
        continue;
      }

      expandStreamsTo(streams, offset);

      const hr = s.heartRate ?? s.heartRateInBeatsPerMinute;
      if (typeof hr === "number") {
        streams.heartRate[offset] = hr;
        hrSum += hr;
        hrCount++;
        if (hr > maxHr) maxHr = hr;
      }

      const power = s.powerInWatts ?? s.power;
      if (typeof power === "number") {
        streams.power[offset] = power;
        powerSum += power;
        powerCount++;
        if (power > maxPower) maxPower = power;
      }

      const cadence =
        s.bikeCadenceInRPM ??
        s.stepsPerMinute ??
        s.runCadenceInStepsPerMinute ??
        s.swimCadenceInStrokesPerMinute ??
        s.cadence;
      if (typeof cadence === "number") {
        streams.cadence[offset] = cadence;
        cadSum += cadence;
        cadCount++;
      }

      const speed = s.speedMetersPerSecond ?? s.speed;
      if (typeof speed === "number") {
        streams.speed[offset] = speed;
      }

      const altitude = s.elevationInMeters ?? s.altitudeInMeters ?? s.altitude;
      if (typeof altitude === "number") {
        streams.altitude[offset] = altitude;
        if (prevAlt !== null && altitude > prevAlt) {
          elevationGain += altitude - prevAlt;
        }
        prevAlt = altitude;
      }

      const lat = s.latitudeInDegree ?? s.latitude ?? s.lat;
      if (typeof lat === "number") {
        streams.positionLat[offset] = lat;
      }

      const lng = s.longitudeInDegree ?? s.longitude ?? s.lng ?? s.lon;
      if (typeof lng === "number") {
        streams.positionLng[offset] = lng;
      }

      const temp = s.airTemperatureCelcius ?? s.temperatureCelsius ?? s.temperature;
      if (typeof temp === "number") {
        streams.temperature[offset] = temp;
      }

      const lrBalance = s.leftRightBalance ?? s.pedalBalance;
      if (typeof lrBalance === "number") {
        streams.leftRightBalance[offset] = lrBalance;
      }
    }

    streams.length = streams.time.length;
  }

  const rawLaps = Array.isArray(act?.laps) ? act.laps : [];
  const laps: ActivityLap[] = rawLaps.map((lap: any, idx: number) => {
    const avgHr = lap.averageHeartRateInBeatsPerMinute ?? lap.avgHr;
    const maxHr = lap.maxHeartRateInBeatsPerMinute ?? lap.maxHr;
    const avgPowerW = lap.averagePowerInWatts ?? lap.avgPowerW;
    const maxPowerW = lap.maxPowerInWatts ?? lap.maxPowerW;
    const avgCadence =
      lap.averageBikeCadenceInRoundsPerMinute ??
      lap.averageRunCadenceInStepsPerMinute ??
      lap.avgCadence;
    const avgSpeedMps = lap.averageSpeedInMetersPerSecond ?? lap.avgSpeedMps;
    const elevationGainM = lap.totalElevationGainInMeters ?? lap.elevationGainM;

    const cleanLap: ActivityLap = {
      index: idx + 1,
      startTimeUtcSec:
        typeof lap.startTimeInSeconds === "number" ? lap.startTimeInSeconds : baseStartSec,
      durationSec: Math.round(lap.durationInSeconds ?? lap.totalTimerTimeInSeconds ?? 0),
      distanceM: Math.round(lap.distanceInMeters ?? lap.totalDistanceInMeters ?? 0),
    };

    // Nur definierte, endliche Sensorwerte übernehmen (verhindert Firestore undefined-Fehler)
    if (typeof avgHr === "number" && Number.isFinite(avgHr)) cleanLap.avgHr = avgHr;
    if (typeof maxHr === "number" && Number.isFinite(maxHr)) cleanLap.maxHr = maxHr;
    if (typeof avgPowerW === "number" && Number.isFinite(avgPowerW)) cleanLap.avgPowerW = avgPowerW;
    if (typeof maxPowerW === "number" && Number.isFinite(maxPowerW)) cleanLap.maxPowerW = maxPowerW;
    if (typeof avgCadence === "number" && Number.isFinite(avgCadence)) cleanLap.avgCadence = avgCadence;
    if (typeof avgSpeedMps === "number" && Number.isFinite(avgSpeedMps)) cleanLap.avgSpeedMps = avgSpeedMps;
    if (typeof elevationGainM === "number" && Number.isFinite(elevationGainM)) {
      cleanLap.elevationGainM = elevationGainM;
    }

    return cleanLap;
  });

  return {
    streams,
    laps,
    computedSummary: {
      avgHr: hrCount > 0 ? Math.round(hrSum / hrCount) : undefined,
      maxHr: maxHr > 0 ? maxHr : undefined,
      avgPowerW: powerCount > 0 ? Math.round(powerSum / powerCount) : undefined,
      maxPowerW: maxPower > 0 ? maxPower : undefined,
      avgCadence: cadCount > 0 ? Math.round(cadSum / cadCount) : undefined,
      elevationGainM: elevationGain > 0 ? Math.round(elevationGain) : undefined,
    },
  };
}

/**
 * Entfernt rekursiv alle `undefined`-Properties aus Plain-Objects und Arrays vor
 * Firestore-Schreibzugriffen.
 *
 * Was: Bereinigt verschachtelte Payloads (z. B. `laps[]` ohne Puls/Leistung),
 * ohne spezielle Firestore-Objekte (`Timestamp`, `FieldValue`, `Date`, `Buffer`)
 * zu beschädigen.
 * Warum: Firestore lehnt Schreibzugriffe mit explizitem `undefined` hart ab
 * (`Cannot use "undefined" as a Firestore value`), was sonst den gesamten
 * `processGarminWebhook`-Trigger abbrechen lässt.
 *
 * @param value Beliebiger zu bereinigender Wert
 * @returns Bereinigter Wert ohne `undefined`-Felder
 */
export function stripUndefinedDeep<T>(value: T): T {
  if (value === null || value === undefined || typeof value !== "object") {
    return value;
  }

  // Arrays rekursiv bereinigen und nackte undefined-Einträge entfernen
  if (Array.isArray(value)) {
    return value
      .filter((item) => item !== undefined)
      .map((item) => stripUndefinedDeep(item)) as unknown as T;
  }

  // Spezielle Instanzen (Firestore Timestamp, FieldValue, Date, Buffer etc.) unverändert belassen
  const proto = Object.getPrototypeOf(value);
  if (proto !== Object.prototype && proto !== null) {
    return value;
  }

  const out: Record<string, unknown> = {};
  for (const [key, entry] of Object.entries(value as Record<string, unknown>)) {
    if (entry !== undefined) {
      out[key] = stripUndefinedDeep(entry);
    }
  }
  return out as T;
}

/**
 * Testbare Kern-Logik für eingehende Garmin-Webhook-HTTP-Requests.
 *
 * Was: Prüft HTTP-Methode, Rate-Limit, Authentifizierung, Payload-Größe und
 * `callbackURL`-Allowlist, bevor der Roh-Payload in `webhookEvents` gespeichert wird.
 * Warum: Blockiert gefälschte Webhooks, SSRF-Versuche und DoS-Fluten bereits am
 * HTTP-Eingang ohne Token-Zugriff.
 *
 * @param req HTTP-Request
 * @param res HTTP-Response
 * @param options Optionale Test-/Konfigurations-Overrides
 */
export async function handleGarminWebhookRequest(
  req: any,
  res: any,
  options?: {
    webhookSecret?: string;
    consumerSecret?: string;
    maxPayloadBytes?: number;
    maxRateLimit?: number;
  }
): Promise<void> {
  // Garmin Health / Activity API sendet gelegentlich GET oder HEAD zur URL-Validierung
  if (req.method === "GET" || req.method === "HEAD") {
    res.status(200).send("OK");
    return;
  }

  // Sicherheits-Check 1: Nur POST erlaubt für Payloads
  if (req.method !== "POST") {
    res.status(405).send("Method Not Allowed");
    return;
  }

  // Sicherheits-Check 2: Rate-Limiting pro Quell-IP
  const forwardedFor = req.headers?.["x-forwarded-for"];
  const sourceIp =
    (typeof forwardedFor === "string" ? forwardedFor.split(",")[0].trim() : undefined) ||
    req.ip ||
    "unknown";
  if (!checkWebhookRateLimit(sourceIp, Date.now(), options?.maxRateLimit)) {
    res.status(429).send("Too Many Requests");
    return;
  }

  // Sicherheits-Check 3: Webhook-Authentifizierung (Secret oder HMAC-Signatur)
  const expectedSecret = options?.webhookSecret ?? process.env.GARMIN_WEBHOOK_SECRET;
  const consumerSec = options?.consumerSecret;
  const authCheck = verifyGarminWebhookAuth(req, expectedSecret, consumerSec);
  if (!authCheck.ok) {
    const rawHeaderVal =
      req.headers?.["x-garmin-webhook-secret"] ?? req.headers?.["X-Garmin-Webhook-Secret"];
    const headerStr = Array.isArray(rawHeaderVal)
      ? rawHeaderVal[0]
      : typeof rawHeaderVal === "string"
      ? rawHeaderVal
      : undefined;
    const rawQSecret = req.query?.secret;
    const qSecretStr = Array.isArray(rawQSecret)
      ? (typeof rawQSecret[0] === "string" ? rawQSecret[0] : undefined)
      : typeof rawQSecret === "string"
      ? rawQSecret
      : undefined;
    const rawQToken = req.query?.token;
    const qTokenStr = Array.isArray(rawQToken)
      ? (typeof rawQToken[0] === "string" ? rawQToken[0] : undefined)
      : typeof rawQToken === "string"
      ? rawQToken
      : undefined;
    const originalUrlSecret = extractOriginalUrlQuerySecret(req.originalUrl);
    const pathSecret = extractSinglePathSecret(req.path);
    const rawProvided =
      headerStr ?? qSecretStr ?? qTokenStr ?? originalUrlSecret ?? pathSecret;

    // Strukturiertes, vollständig secret-freies Reject-Logging (keine Secret-Werte, Hashes, Pfade, originalUrl oder UIDs)
    console.warn(
      JSON.stringify({
        stage: "webhook_auth",
        status: authCheck.status || 403,
        reason: authCheck.reason || "forbidden",
        hasQuerySecret: typeof qSecretStr === "string" && qSecretStr.length > 0,
        hasQueryToken: typeof qTokenStr === "string" && qTokenStr.length > 0,
        hasHeaderSecret: typeof headerStr === "string" && headerStr.length > 0,
        hasPathSecret: typeof pathSecret === "string" && pathSecret.length > 0,
        hasOriginalUrlSecret:
          typeof originalUrlSecret === "string" && originalUrlSecret.length > 0,
        expectedHadWhitespace:
          typeof expectedSecret === "string" && expectedSecret !== expectedSecret.trim(),
        providedHadWhitespace:
          typeof rawProvided === "string" && rawProvided !== rawProvided.trim(),
      })
    );
    res.status(authCheck.status || 403).send("Forbidden");
    return;
  }

  // Sicherheits-Check 4: Payload-Größenlimit (Schutz vor Memory-/Storage-DoS; 12 MiB für lange 1-Hz-Events)
  const maxBytes = options?.maxPayloadBytes ?? MAX_WEBHOOK_PAYLOAD_BYTES;
  const contentLengthHeader = Number(req.headers?.["content-length"] || 0);
  const rawPayloadBuffer = Buffer.isBuffer(req.rawBody)
    ? req.rawBody
    : typeof req.rawBody === "string"
    ? Buffer.from(req.rawBody, "utf8")
    : null;
  const initialByteLen = rawPayloadBuffer
    ? rawPayloadBuffer.length
    : Buffer.byteLength(JSON.stringify(req.body ?? {}), "utf8");
  if (contentLengthHeader > maxBytes || initialByteLen > maxBytes) {
    res.status(413).send("Payload Too Large");
    return;
  }

  const payload = req.body;
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    res.status(400).send("Invalid Payload");
    return;
  }

  // Sicherheits-Check 5: Alle enthaltenen callbackURLs sofort gegen Allowlist prüfen
  const disallowed = findDisallowedCallbackUrlInPayload(payload);
  if (disallowed) {
    console.warn(`Garmin Webhook blockiert: Unzulässige callbackURL (${disallowed.reason})`);
    res.status(403).send("Disallowed callbackURL");
    return;
  }

  // Passive Move-IQ-Events (Alltagsbewegung ohne aktiven Trainingsstart) niemals importieren:
  // Enthält der Webhook ausschließlich `moveIQActivities`, direkt mit 200 OK quittieren (kein Retry-Loop, 0 Firestore-Writes).
  const moveIqList = Array.isArray((payload as Record<string, unknown>).moveIQActivities)
    ? ((payload as Record<string, unknown>).moveIQActivities as unknown[])
    : [];
  const otherPayloadKeys = Object.keys(payload as Record<string, unknown>).filter(
    (k) => k !== "moveIQActivities" && Array.isArray((payload as Record<string, unknown>)[k]) &&
      ((payload as Record<string, unknown>)[k] as unknown[]).length > 0
  );
  if (moveIqList.length > 0 && otherPayloadKeys.length === 0) {
    console.info(
      JSON.stringify({
        event: "ignored_moveiq_events",
        count: moveIqList.length,
        stage: "webhook_ingest",
      })
    );
    res.status(200).send("OK");
    return;
  }

  try {
    // Roh-Payload inkl. TTL-Feld `expiresAt` (30 Tage) ablegen für asynchrone Bearbeitung (Antwortzeit <= 3s).
    // Große Payloads (> 200 KB) werden Gzip-komprimiert in Cloud Storage ausgelagert, um das
    // 1-MiB-Firestore-Dokumentlimit zuverlässig zu umgehen.
    const expiresAt = Timestamp.fromMillis(
      Date.now() + WEBHOOK_EVENT_TTL_DAYS * 24 * 60 * 60 * 1000
    );
    const payloadBuffer = rawPayloadBuffer ?? Buffer.from(JSON.stringify(payload), "utf8");

    if (payloadBuffer.length > WEBHOOK_STORAGE_OFFLOAD_THRESHOLD_BYTES) {
      const eventRef = admin.firestore().collection("webhookEvents").doc();
      const storagePath = `${WEBHOOK_PAYLOAD_STORAGE_PREFIX}${eventRef.id}.json.gz`;
      const compressed = zlib.gzipSync(payloadBuffer);

      // 1. Zuerst Gzip-Payload vollständig in Cloud Storage hochladen
      await admin
        .storage()
        .bucket()
        .file(storagePath)
        .save(compressed, {
          contentType: "application/gzip",
          metadata: {
            metadata: {
              source: "GARMIN_WEBHOOK_OFFLOAD",
            },
          },
        });

      // 2. Danach das schlanke Pointer-Dokument (< 1 KB) in Firestore schreiben;
      // bei Firestore-Fehler die hochgeladene Datei best-effort sofort wieder aufräumen (keine Waisen).
      try {
        await eventRef.set({
          source: "GARMIN",
          payloadStoragePath: storagePath,
          payloadBytes: payloadBuffer.length,
          payloadCompressedBytes: compressed.length,
          status: "RECEIVED",
          receivedAt: FieldValue.serverTimestamp(),
          expiresAt,
        });
      } catch (firestoreErr) {
        await deleteWebhookPayloadFileBestEffort(storagePath);
        throw firestoreErr;
      }
    } else {
      await admin.firestore().collection("webhookEvents").add({
        source: "GARMIN",
        payload: payload,
        status: "RECEIVED",
        receivedAt: FieldValue.serverTimestamp(),
        expiresAt,
      });
    }

    // Garmin verlangt 200 OK oder 202 Accepted
    res.status(200).send("OK");
  } catch (error: any) {
    // Strukturiertes, secret- und payload-freies Fehler-Logging; HTTP 500 ermöglicht sauberen Garmin-Retry
    console.error(
      JSON.stringify({
        stage: "webhook_ingest",
        errorCode: error?.code ?? "unknown",
        message: typeof error?.message === "string" ? error.message.slice(0, 200) : "ingestion_failed",
      })
    );
    res.status(500).send("Internal Server Error");
  }
}

/**
 * Validiert einen ausgelagerten `payloadStoragePath` strikt gegen Path-Traversal und fremde Buckets/Pfade.
 * Erlaubt ausschließlich genau eine `.json.gz`-Datei direkt unter `system/webhookPayloads/`.
 */
export function isSafeWebhookPayloadStoragePath(rawPath: unknown): rawPath is string {
  if (typeof rawPath !== "string") return false;
  const trimmed = rawPath.trim();
  if (
    !trimmed.startsWith(WEBHOOK_PAYLOAD_STORAGE_PREFIX) ||
    !trimmed.endsWith(".json.gz")
  ) {
    return false;
  }
  const lower = trimmed.toLowerCase();
  if (
    trimmed.includes("..") ||
    trimmed.includes("\\") ||
    lower.includes("%2e") ||
    lower.includes("%2f") ||
    lower.includes("%5c")
  ) {
    return false;
  }
  const fileName = trimmed.slice(WEBHOOK_PAYLOAD_STORAGE_PREFIX.length);
  return fileName.length > ".json.gz".length && !fileName.includes("/");
}

/**
 * Löscht eine temporär ausgelagerte Webhook-Payload-Datei best-effort aus Cloud Storage.
 * Fängt `404` / bereits gelöschte Dateien sauber ab.
 */
async function deleteWebhookPayloadFileBestEffort(storagePath: string): Promise<void> {
  if (!isSafeWebhookPayloadStoragePath(storagePath)) return;
  try {
    await admin.storage().bucket().file(storagePath).delete({ ignoreNotFound: true });
  } catch (err: any) {
    const code = err?.code;
    const msg = String(err?.message ?? "");
    if (code === 404 || msg.includes("No such object") || msg.includes("Not Found")) {
      return;
    }
    console.warn(
      JSON.stringify({
        stage: "webhook_payload_cleanup",
        errorCode: code ?? "unknown",
        message: msg.slice(0, 160),
      })
    );
  }
}

/**
 * Lädt den Garmin-Webhook-Payload aus einem `webhookEvents`-Dokument (inline oder
 * per validiertem `payloadStoragePath` mit Gzip-Bomben-Schutz `maxOutputLength`).
 */
export async function resolveWebhookPayloadFromEventData(
  data: Record<string, unknown>,
  maxOutputLength: number = MAX_WEBHOOK_PAYLOAD_BYTES
): Promise<{ payload: any; storagePath?: string }> {
  const rawStoragePath = data.payloadStoragePath;
  if (rawStoragePath !== undefined && rawStoragePath !== null && rawStoragePath !== "") {
    if (!isSafeWebhookPayloadStoragePath(rawStoragePath)) {
      throw new Error("Invalid payloadStoragePath");
    }
    const [compressedBuf] = await admin.storage().bucket().file(rawStoragePath).download();
    const decompressed = zlib.gunzipSync(compressedBuf, { maxOutputLength });
    const parsed = JSON.parse(decompressed.toString("utf8"));
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      throw new Error("Invalid offloaded webhook payload JSON");
    }
    return { payload: parsed, storagePath: rawStoragePath };
  }
  return { payload: data.payload || {} };
}

/**
 * Der HTTPS-Endpunkt, den Garmin aufruft.
 * Muss öffentlich erreichbar sein und innerhalb von <= 3 Sekunden mit HTTP 200 OK antworten.
 * Unterstützt auch GET-Pings für die Endpunkt-Verifizierung von Garmin.
 */
export const garminWebhook = onRequest(
  {
    secrets: [garminConsumerKey, garminConsumerSecret, garminWebhookSecret],
    memory: "512MiB",
    timeoutSeconds: 120,
  },
  async (req, res) => {
    let consumerSec: string | undefined;
    try {
      consumerSec = garminConsumerSecret.value();
    } catch {
      consumerSec = undefined;
    }
    let webhookSec: string | undefined;
    try {
      webhookSec = garminWebhookSecret.value() || process.env.GARMIN_WEBHOOK_SECRET;
    } catch {
      webhookSec = process.env.GARMIN_WEBHOOK_SECRET;
    }
    await handleGarminWebhookRequest(req, res, {
      webhookSecret: webhookSec,
      consumerSecret: consumerSec,
    });
  }
);

/**
 * Verarbeitet einen Garmin-Webhook-Payload über alle 20 Endpunkt-Kategorien hinweg
 * (inkl. binärer `.fit`-Downloads über `activityFiles` sowie `activities`, `activityDetails` und Health-Metriken).
 */
export async function processGarminWebhookPayload(
  payload: any,
  secrets?: { key: string; secret: string }
): Promise<{
  activitiesProcessed: number;
  filesProcessed: number;
  healthProcessed: number;
  fileLogs: string[];
}> {
  let activitiesProcessed = 0;
  let filesProcessed = 0;
  let healthProcessed = 0;
  const fileLogs: string[] = [];

  if (!payload || typeof payload !== "object") {
    return { activitiesProcessed, filesProcessed, healthProcessed, fileLogs };
  }

  // 1. De-Registrierungen verarbeiten (Nutzer hat App bei Garmin getrennt)
  if (Array.isArray(payload.deregistrations)) {
    for (const dereg of payload.deregistrations) {
      if (dereg.userId) {
        await handleDeregistration(dereg.userId);
      }
    }
  }

  // 1b. Berechtigungsänderungen verarbeiten (Garmin OAuth 2.0 userPermissionsChange)
  if (Array.isArray(payload.userPermissionsChange)) {
    for (const permChange of payload.userPermissionsChange) {
      if (permChange?.userId && Array.isArray(permChange.permissions)) {
        const uid = await getUidForGarminUser(String(permChange.userId));
        if (uid) {
          const cleanPerms = permChange.permissions.filter(
            (p: unknown): p is string => typeof p === "string"
          );
          const db = admin.firestore();
          await Promise.allSettled([
            db
              .collection("users")
              .doc(uid)
              .collection("integrationStatus")
              .doc("garmin")
              .set({ permissions: cleanPerms, updatedAt: FieldValue.serverTimestamp() }, { merge: true }),
            db
              .collection("users")
              .doc(uid)
              .collection("private")
              .doc("integrations")
              .set({ garmin: { permissions: cleanPerms } }, { merge: true }),
          ]);
        }
      }
    }
  }

  // 1c. Passive Move-IQ-Events explizit ignorieren (keine echten Trainings, kein Retry-Loop)
  if (Array.isArray(payload.moveIQActivities) && payload.moveIQActivities.length > 0) {
    console.info(
      JSON.stringify({
        event: "ignored_moveiq_events",
        count: payload.moveIQActivities.length,
        stage: "webhook_worker",
      })
    );
  }

  // 2. Aktivitäten-Summaries & Details verarbeiten (Push & Ping/callbackURL; strikt ohne moveIQActivities)
  const rawActivities = [
    ...(Array.isArray(payload.activities) ? payload.activities : []),
    ...(Array.isArray(payload.activityDetails) ? payload.activityDetails : []),
    ...(Array.isArray(payload.manuallyUpdatedActivities) ? payload.manuallyUpdatedActivities : []),
  ];

  if (rawActivities.length > 0) {
    const resolvedActivities = await resolveGarminWebhookItems(rawActivities, secrets);
    for (const act of resolvedActivities) {
      await handleGarminActivity(act);
      activitiesProcessed++;
    }
  }

  // 3. Originale binäre FIT-Aktivitätsdateien (activityFiles) herunterladen und parsen
  if (Array.isArray(payload.activityFiles) && payload.activityFiles.length > 0) {
    for (const fileItem of payload.activityFiles) {
      const logMsg = await handleGarminActivityFile(fileItem, secrets);
      fileLogs.push(logMsg);
      filesProcessed++;
    }
  }

  // 4. Sämtliche Gesundheits- & Telemetrie-Metriken verarbeiten (Push & Ping/callbackURL)
  const healthCategories: Array<{
    key: string;
    type:
      | "daily"
      | "sleep"
      | "hrv"
      | "epoch"
      | "bodyComp"
      | "stress"
      | "userMetrics"
      | "pulseox"
      | "respiration"
      | "skinTemp"
      | "healthSnapshot"
      | "bloodPressure"
      | "mct";
  }> = [
    { key: "dailies", type: "daily" },
    { key: "sleeps", type: "sleep" },
    { key: "hrv", type: "hrv" },
    { key: "epochs", type: "epoch" },
    { key: "bodyComps", type: "bodyComp" },
    { key: "stressDetails", type: "stress" },
    { key: "userMetrics", type: "userMetrics" },
    { key: "pulseox", type: "pulseox" },
    { key: "allDayRespiration", type: "respiration" },
    { key: "skinTemp", type: "skinTemp" },
    { key: "healthSnapshot", type: "healthSnapshot" },
    { key: "bloodPressures", type: "bloodPressure" },
    { key: "mct", type: "mct" },
    { key: "menstrualCycleTracking", type: "mct" },
  ];

  for (const cat of healthCategories) {
    if (Array.isArray(payload[cat.key]) && payload[cat.key].length > 0) {
      const resolvedItems = await resolveGarminWebhookItems(payload[cat.key], secrets);
      for (const item of resolvedItems) {
        await handleDailyMetrics(item, cat.type);
        healthProcessed++;
      }
    }
  }

  return { activitiesProcessed, filesProcessed, healthProcessed, fileLogs };
}

/**
 * Lädt eine binäre Garmin `.fit`-Datei über die `callbackURL` eines `activityFiles`-Events herunter,
 * archiviert sie verlustfrei in Cloud Storage und parst sämtliche 1Hz-Streams & Laps über `@garmin/fitsdk`.
 */
export async function handleGarminActivityFile(
  fileItem: any,
  secrets?: { key: string; secret: string }
): Promise<string> {
  if (!fileItem || typeof fileItem !== "object") return "skip_empty";

  const garminUserId = fileItem.userId;
  if (!garminUserId) return "skip_no_userid";

  const uid = await getUidForGarminUser(garminUserId);
  if (!uid) return `skip_no_uid_for_${garminUserId}`;

  const rawId = fileItem.activityId
    ? String(fileItem.activityId)
    : fileItem.summaryId
    ? String(fileItem.summaryId).replace(/-file$/, "")
    : String(fileItem.startTimeInSeconds || Date.now());
  const targetActivityId = `garmin_${rawId}`;

  const db = admin.firestore();
  const bucket = admin.storage().bucket();
  const archiveFile = bucket.file(`users/${uid}/rawActivities/${targetActivityId}.fit`);

  let fitBuffer: Buffer | null = null;
  const diagParts: string[] = [];

  // 1. Prüfen, ob die FIT-Datei bereits in Cloud Storage archiviert wurde (da Garmin callbackURL oft Single-Use ist)
  try {
    const [exists] = await archiveFile.exists();
    diagParts.push(`arch=${exists}`);
    if (exists) {
      const [downloaded] = await archiveFile.download();
      if (downloaded && downloaded.length > 0) {
        fitBuffer = downloaded;
        diagParts.push(`archBytes=${fitBuffer.length}`);
      }
    }
  } catch (archErr: any) {
    diagParts.push(`archErr=${archErr.message}`);
  }

  // 2. Falls noch nicht archiviert, per OAuth 2.0 Bearer (bzw. Legacy OAuth 1.0a) von Garmin callbackURL herunterladen
  if (!fitBuffer && typeof fileItem.callbackURL === "string" && fileItem.callbackURL.length > 0) {
    // Sicherheits-Check: Strikte URL-Allowlist gegen SSRF & Token-Exfiltration
    const urlCheck = validateGarminCallbackUrl(fileItem.callbackURL);
    if (!urlCheck.valid) {
      diagParts.push(`blocked_url=${urlCheck.reason}`);
      return `activityFile(${targetActivityId}): ${diagParts.join(" ")}`;
    }

    const tokenDoc = await db.collection("users").doc(uid).collection("private").doc("integrations").get();
    const garminData = tokenDoc.data()?.garmin;
    const key = secrets?.key || garminConsumerKey.value();
    const secret = secrets?.secret || garminConsumerSecret.value();

    if (hasValidGarminCredentials(garminData) && key && secret) {
      try {
        const authHeader = await getGarminRequestHeaders(
          uid,
          { url: fileItem.callbackURL, method: "GET" },
          { key, secret },
          garminData
        );
        // Redirects strikt deaktivieren (maxRedirects: 0), um Token-Weiterleitung auszuschließen
        const res = await axios.get(fileItem.callbackURL, {
          headers: authHeader,
          responseType: "arraybuffer",
          timeout: 15000,
          maxRedirects: 0,
          validateStatus: (status) => status >= 200 && status < 300,
        });
        diagParts.push(`dlStatus=${res.status}`);
        if (res.data) {
          fitBuffer = Buffer.from(res.data);
          diagParts.push(`dlBytes=${fitBuffer.length}`);
          diagParts.push(`hex=${fitBuffer.subarray(0, 14).toString("hex")}`);
          // Sofort in Cloud Storage sichern, bevor geparst wird
          try {
            await archiveFile.save(fitBuffer, {
              contentType: "application/octet-stream",
              metadata: {
                source: "GARMIN_ACTIVITY_FILE",
                activityId: targetActivityId,
                athleteId: uid,
              },
            });
          } catch (saveErr: any) {
            diagParts.push(`saveErr=${saveErr.message}`);
          }
        }
      } catch (dlErr: any) {
        const errBody = dlErr.response?.data
          ? Buffer.isBuffer(dlErr.response.data)
            ? dlErr.response.data.toString("utf-8").substring(0, 200)
            : JSON.stringify(dlErr.response.data).substring(0, 200)
          : dlErr.message;
        diagParts.push(`dlErr=${dlErr.response?.status}:${errBody}`);
      }
    } else {
      diagParts.push("missing_tokens_or_secrets");
    }
  }

  // 3. FIT-Buffer mit @garmin/fitsdk parsen und in Firestore/Storage speichern
  if (fitBuffer && fitBuffer.length > 0) {
    try {
      const extHint =
        typeof fileItem.fileType === "string" && fileItem.fileType.toUpperCase() === "TCX"
          ? `${targetActivityId}.tcx`
          : typeof fileItem.fileType === "string" && fileItem.fileType.toUpperCase() === "GPX"
          ? `${targetActivityId}.gpx`
          : `${targetActivityId}.fit`;

      const saved = await parseActivityAndSave(uid, targetActivityId, fitBuffer, "GARMIN", extHint);
      const actDocSnap = await db.collection("activities").doc(saved.activityId).get();
      const actData = actDocSnap.data() || {};

      // Titel und externe ID aus Garmin-Metadaten anreichern
      const customTitle =
        fileItem.activityName ||
        (actData.title && !String(actData.title).startsWith("Import ")
          ? actData.title
          : `Garmin ${actData.sport || "Training"}`);

      const enriched: Record<string, any> = {
        ...actData,
        title: customTitle,
        source: "GARMIN",
        externalId: rawId,
        metricsVersion: null,
      };
      if (fileItem.deviceName) {
        enriched.deviceName = fileItem.deviceName;
      }

      // Kanonische Ablage ausschließlich in Root-Collection `activities/{id}` (kein Doppel-Spiegel)
      await db.collection("activities").doc(saved.activityId).set(enriched, { merge: true });

      await db.collection("users").doc(uid).collection("integrationStatus").doc("garmin").set(
        {
          lastSyncAt: FieldValue.serverTimestamp(),
          "backfill.receivedActivities": FieldValue.increment(1),
        },
        { merge: true }
      );

      return `ok_fit_${saved.activityId}_bytes_${fitBuffer.length} (${diagParts.join(",")})`;
    } catch (parseErr: any) {
      diagParts.push(`parseErr=${parseErr.message}`);
    }
  }

  // 4. Fallback: Falls kein FIT-Buffer verfügbar war, zumindest die Summary-Metadaten speichern
  await handleGarminActivity(fileItem);
  return `fallback_summary_${targetActivityId} (${diagParts.join(",")})`;
}

/**
 * Kernverarbeitung eines einzelnen `webhookEvents`-Dokuments (inline oder per Storage-Offload).
 * Räumt eine ausgelagerte `.json.gz`-Datei ausschließlich nach Erreichen eines terminalen Status
 * (`PROCESSED` oder `FAILED`) auf.
 */
export async function processGarminWebhookEventDoc(
  docRef: { update: (data: Record<string, unknown>) => Promise<unknown> },
  data: Record<string, unknown>
): Promise<void> {
  if (data.source !== "GARMIN" || data.status !== "RECEIVED") return;

  const rawStoragePath =
    typeof data.payloadStoragePath === "string" ? data.payloadStoragePath : undefined;
  let terminalReached = false;

  try {
    const { payload } = await resolveWebhookPayloadFromEventData(data);
    await processGarminWebhookPayload(payload);

    // Event als verarbeitet markieren (terminaler Status)
    await docRef.update({
      status: "PROCESSED",
      processedAt: FieldValue.serverTimestamp(),
    });
    terminalReached = true;
  } catch (e: any) {
    console.error(
      JSON.stringify({
        stage: "webhook_worker",
        errorCode: e?.code ?? "unknown",
        message: typeof e?.message === "string" ? e.message.slice(0, 200) : "worker_failed",
      })
    );
    await docRef.update({
      status: "FAILED",
      error: e?.message || String(e),
    });
    terminalReached = true;
  } finally {
    // Ausgelagerte Temp-Datei nur bei terminalem Status löschen (und nur bei validem Pfad)
    if (terminalReached && rawStoragePath && isSafeWebhookPayloadStoragePath(rawStoragePath)) {
      await deleteWebhookPayloadFileBestEffort(rawStoragePath);
    }
  }
}

/**
 * Asynchrone Hintergrund-Verarbeitung der Webhook-Payloads via Firestore Trigger.
 * Unterstützt sowohl Push-Payloads (inline oder Storage-Offload) als auch Ping-Payloads (callbackURL).
 */
export const processGarminWebhook = onDocumentCreated(
  {
    document: "webhookEvents/{docId}",
    secrets: [garminConsumerKey, garminConsumerSecret],
    memory: "512MiB",
    timeoutSeconds: 120,
  },
  async (event) => {
    const doc = event.data;
    if (!doc) return;
    await processGarminWebhookEventDoc(doc.ref, doc.data());
  }
);

/**
 * Parst und speichert eine Garmin-Aktivität (bzw. `activityDetails` inkl. `samples` & `laps`)
 * verlustfrei in der `activities`-Collection und komprimiert Zeitreihen in Cloud Storage.
 * Prüft Duplikate per Hash aus (athleteId, startTime, duration, sportType).
 */
export async function handleGarminActivity(act: any) {
  // In activityDetails können Summary-Felder unter act.summary liegen
  const summarySource = act?.summary && typeof act.summary === "object"
    ? { ...act.summary, ...act, userId: act.userId || act.summary.userId }
    : act;

  const garminUserId = summarySource?.userId;
  if (!garminUserId) return;

  // Defensiver Schutz: Passive Move-IQ-Einträge niemals als Trainingsaktivität speichern
  if (summarySource?.isMoveIQ === true || summarySource?.moveIQ === true) {
    console.info(
      JSON.stringify({
        event: "ignored_moveiq_events",
        count: 1,
        stage: "activity_guard",
      })
    );
    return;
  }

  const uid = await getUidForGarminUser(garminUserId);
  if (!uid) {
    console.warn(`handleGarminActivity: Kein ORBIT-Nutzer für garminUserId ${garminUserId} gefunden`);
    return;
  }

  const rawId = summarySource.activityId
    ? String(summarySource.activityId)
    : (summarySource.summaryId ? String(summarySource.summaryId).replace(/-detail$/, "") : null);
  if (!rawId) {
    console.warn("handleGarminActivity: Fehlende summaryId/activityId");
    return;
  }

  const startTimeInSeconds = typeof summarySource.startTimeInSeconds === "number"
    ? summarySource.startTimeInSeconds
    : (summarySource.startTimeGMT
      ? Math.floor(new Date(summarySource.startTimeGMT).getTime() / 1000)
      : Math.floor(Date.now() / 1000));
  const startTimeOffsetInSeconds = typeof summarySource.startTimeOffsetInSeconds === "number"
    ? summarySource.startTimeOffsetInSeconds
    : 0;

  const utcOffsetMinutes = Math.round(startTimeOffsetInSeconds / 60);
  const localDate = new Date((startTimeInSeconds + startTimeOffsetInSeconds) * 1000)
    .toISOString()
    .split("T")[0];

  const { sport, subSport } = mapGarminSport(summarySource.activityType || summarySource.sport);
  const durationSec =
    summarySource.durationInSeconds ||
    summarySource.activeTimeInSeconds ||
    summarySource.elapsedDurationInSeconds ||
    0;
  const distanceM = summarySource.distanceInMeters || 0;

  // Duplikat-Hash gemäß Anforderung 18.2: sha256(athleteId_startTime_duration_sport)
  const duplicateHash = crypto
    .createHash("sha256")
    .update(`${uid}_${startTimeInSeconds}_${Math.round(durationSec)}_${sport}`)
    .digest("hex");

  const db = admin.firestore();

  // Prüfung auf bestehendes Duplikat
  const existingByHash = await db.collection("activities")
    .where("athleteId", "==", uid)
    .where("duplicateHash", "==", duplicateHash)
    .limit(1)
    .get();

  let targetActivityId = `garmin_${rawId}`;
  let activityDocRef = db.collection("activities").doc(targetActivityId);

  if (!existingByHash.empty) {
    // Bestehendes Dokument weiterverwenden
    activityDocRef = existingByHash.docs[0].ref;
    targetActivityId = activityDocRef.id;
  }

  // Streams (samples) & Laps extrahieren, falls in activityDetails enthalten
  const { streams, laps, computedSummary } = extractGarminStreamsAndLaps(
    act,
    startTimeInSeconds,
    durationSec
  );

  const summary: Record<string, any> = {};
  const avgHr = summarySource.averageHeartRateInBeatsPerMinute ?? computedSummary.avgHr;
  const maxHr = summarySource.maxHeartRateInBeatsPerMinute ?? computedSummary.maxHr;
  const avgPowerW = summarySource.averagePowerInWatts ?? computedSummary.avgPowerW;
  const maxPowerW = summarySource.maxPowerInWatts ?? computedSummary.maxPowerW;
  const avgCadence =
    summarySource.averageBikeCadenceInRoundsPerMinute ??
    summarySource.averageRunCadenceInStepsPerMinute ??
    computedSummary.avgCadence;
  const elevationGainM = summarySource.totalElevationGainInMeters ?? computedSummary.elevationGainM;

  if (typeof avgHr === "number") summary.avgHr = avgHr;
  if (typeof maxHr === "number") summary.maxHr = maxHr;
  if (typeof avgPowerW === "number") summary.avgPowerW = avgPowerW;
  if (typeof maxPowerW === "number") summary.maxPowerW = maxPowerW;
  if (typeof avgCadence === "number") summary.avgCadence = avgCadence;
  if (typeof elevationGainM === "number") summary.elevationGainM = elevationGainM;

  if (typeof summarySource.averageSpeedInMetersPerSecond === "number" && summarySource.averageSpeedInMetersPerSecond > 0) {
    summary.avgPaceSecPerKm = Math.round(1000 / summarySource.averageSpeedInMetersPerSecond);
  } else if (distanceM > 0 && durationSec > 0) {
    summary.avgPaceSecPerKm = Math.round((durationSec / distanceM) * 1000);
  }
  if (typeof summarySource.steps === "number") summary.steps = summarySource.steps;

  const activeCoachId = await getActiveCoachIdForActivities(uid);

  // Vor jedem Stream- oder Firestore-Write prüfen, ob bereits eine hochauflösende .fit-Datei
  // (via `handleGarminActivityFile`) für diese Aktivität verarbeitet wurde.
  // Hintergrund: `activityDetails`-Webhooks treffen oft Millisekunden nach `.fit` ein und dürfen
  // niemals die vollständigen .fit-1-Hz-Streams, `gpxPreviewPoints`, `rawFilePath` oder `.fit`-Laps überschreiben.
  let existingData: Record<string, any> | undefined;
  if (typeof activityDocRef.get === "function") {
    try {
      const existingSnap = await activityDocRef.get();
      if (existingSnap?.exists) {
        existingData = existingSnap.data();
      }
    } catch (_) {
      // Fallback für vereinfachte Test-Mocks
    }
  }
  const existingRaw = existingData?.rawFilePath;
  const preserveFitData =
    typeof existingRaw === "string" && existingRaw.toLowerCase().endsWith(".fit");
  const existingLaps = existingData?.laps;
  const hasExistingLaps = Array.isArray(existingLaps) && existingLaps.length > 0;

  const activityData: Record<string, any> = {
    athleteId: uid,
    coachId: activeCoachId,
    startTimeUtc: Timestamp.fromMillis(startTimeInSeconds * 1000),
    utcOffsetMinutes,
    localDate,
    sport,
    title: summarySource.activityName || `Garmin ${sport}`,
    source: "GARMIN",
    externalId: rawId,
    duplicateHash,
    durationSec: Math.round(durationSec),
    distanceM: Math.round(distanceM),
    summary,
    processing: { state: "READY" },
    createdAt: FieldValue.serverTimestamp(),
  };

  if (subSport) {
    activityData.subSport = subSport;
  }

  // Laps nur schreiben, wenn noch keine .fit-Laps vorhanden sind
  if (laps.length > 0 && !(preserveFitData && hasExistingLaps)) {
    activityData.laps = laps;
  }

  // Sekunden-Streams (samples) aus activityDetails nur dann in Storage schreiben,
  // wenn KEINE priorisierte .fit-Datei vorliegt (Schutz vor Stream-/GPS-Überschreibung)
  const bucket = admin.storage().bucket();
  if (!preserveFitData && streams && streams.length > 0) {
    const streamJson = JSON.stringify(streams);
    const streamGz = zlib.gzipSync(Buffer.from(streamJson, "utf-8"));
    const streamsPath = `users/${uid}/streams/${targetActivityId}.json.gz`;

    const streamFile = bucket.file(streamsPath);
    await streamFile.save(streamGz, {
      contentType: "application/gzip",
      metadata: { contentEncoding: "gzip" },
    });

    activityData.streamsPath = streamsPath;
  }

  // Unveränderte Original-Daten archivieren (separater .json-Pfad, .fit bleibt unberührt)
  const rawPayloadJson = JSON.stringify(act);
  const rawFilePath = `users/${uid}/rawActivities/${targetActivityId}.json`;
  const rawFile = bucket.file(rawFilePath);
  await rawFile.save(Buffer.from(rawPayloadJson, "utf-8"), {
    contentType: "application/json",
    metadata: {
      source: "GARMIN_WEBHOOK",
      uploadedAt: new Date().toISOString(),
      athleteId: uid,
      activityId: targetActivityId,
    },
  });

  if (!preserveFitData) {
    activityData.rawFilePath = rawFilePath;
  }

  // Rekursiv alle `undefined`-Werte strippen (verhindert Firestore-Absturz z. B. bei laps[].avgHr)
  const sanitizedActivityData = stripUndefinedDeep(activityData);

  // Kanonische Ablage ausschließlich in der Top-Level-Collection `activities/{id}` (kein Doppel-Spiegel)
  await activityDocRef.set(sanitizedActivityData, { merge: true });

  // Falls Backfill aktiv ist, Zähler hochzählen
  await db.collection("users").doc(uid).collection("integrationStatus").doc("garmin").set({
    lastSyncAt: FieldValue.serverTimestamp(),
    "backfill.receivedActivities": FieldValue.increment(1),
  }, { merge: true });
}

/**
 * Verarbeitet eingehende Health-Objekte von Garmin und führt sie per Upsert zusammen.
 * Schreibt in users/{uid}/dailyMetrics/{localDate} per { merge: true } und sichert
 * erweiterte Rohfelder für zukünftige Auswertungen.
 */
export async function handleDailyMetrics(
  item: any,
  type:
    | "daily"
    | "sleep"
    | "hrv"
    | "epoch"
    | "bodyComp"
    | "stress"
    | "userMetrics"
    | "pulseox"
    | "respiration"
    | "skinTemp"
    | "healthSnapshot"
    | "bloodPressure"
    | "mct"
) {
  const garminUserId = item.userId;
  if (!garminUserId) return;

  const uid = await getUidForGarminUser(garminUserId);
  if (!uid) {
    console.warn(`handleDailyMetrics: Kein ORBIT-Nutzer für garminUserId ${garminUserId} gefunden`);
    return;
  }

  const db = admin.firestore();

  // localDate ermitteln
  let localDate = item.calendarDate;
  if (!localDate && typeof item.startTimeInSeconds === "number") {
    const offset = typeof item.startTimeOffsetInSeconds === "number" ? item.startTimeOffsetInSeconds : 0;
    localDate = new Date((item.startTimeInSeconds + offset) * 1000).toISOString().split("T")[0];
  }

  if (!localDate || typeof localDate !== "string") {
    console.warn(`handleDailyMetrics: Fehlendes localDate für Typ ${type}`);
    return;
  }

  const updateData: Record<string, any> = {
    source: "GARMIN",
    updatedAt: FieldValue.serverTimestamp(),
  };

  if (type === "daily") {
    if (typeof item.restingHeartRateInBeatsPerMinute === "number") {
      updateData.restingHrBpm = item.restingHeartRateInBeatsPerMinute;
    }
    if (typeof item.averageStressLevel === "number") {
      updateData.stress = item.averageStressLevel;
    }
    const steps = item.steps ?? item.totalSteps;
    if (typeof steps === "number") {
      updateData.steps = steps;
    }
    if (typeof item.bodyBatteryChargedValue === "number" || typeof item.bodyBattery === "number") {
      updateData.bodyBattery = item.bodyBattery ?? item.bodyBatteryChargedValue;
    }
    if (typeof item.activeKilocalories === "number") {
      updateData.activeKcal = item.activeKilocalories;
    }
    if (typeof item.bmrKilocalories === "number") {
      updateData.bmrKcal = item.bmrKilocalories;
    }
  } else if (type === "sleep") {
    if (typeof item.durationInSeconds === "number") {
      updateData.sleepSeconds = item.durationInSeconds;
    }
    const sleepScore = item.overallSleepScore?.value ?? item.sleepScore;
    if (typeof sleepScore === "number") {
      updateData.sleepScore = sleepScore;
    }
    if (typeof item.deepSleepDurationInSeconds === "number") {
      updateData.deepSleepSeconds = item.deepSleepDurationInSeconds;
    }
    if (typeof item.remSleepInSeconds === "number") {
      updateData.remSleepSeconds = item.remSleepInSeconds;
    }
    if (typeof item.lightSleepDurationInSeconds === "number") {
      updateData.lightSleepSeconds = item.lightSleepDurationInSeconds;
    }
  } else if (type === "hrv") {
    const hrvValue = item.lastNightAvg ?? item.hrv;
    if (typeof hrvValue === "number") {
      updateData.hrvMs = hrvValue;
    }
    if (typeof item.weeklyAvg === "number") {
      updateData.hrvWeeklyAvg = item.weeklyAvg;
    }
    if (typeof item.lastNight5MinHigh === "number") {
      updateData.hrv5MinHighMs = item.lastNight5MinHigh;
    }
  } else if (type === "epoch") {
    if (typeof item.steps === "number") {
      updateData.steps = FieldValue.increment(item.steps);
    }
  } else if (type === "bodyComp") {
    if (typeof item.weightInGrams === "number") {
      updateData.weightKg = +(item.weightInGrams / 1000).toFixed(1);
    }
    if (typeof item.bodyFatPercentage === "number") {
      updateData.bodyFatPct = +item.bodyFatPercentage.toFixed(1);
    }
    if (typeof item.bmi === "number") {
      updateData.bmi = +item.bmi.toFixed(1);
    }
  } else if (type === "stress") {
    if (typeof item.averageStressLevel === "number") {
      updateData.stress = item.averageStressLevel;
    }
    if (typeof item.maxStressLevel === "number") {
      updateData.maxStress = item.maxStressLevel;
    }
  } else if (type === "userMetrics") {
    if (typeof item.vo2Max === "number") {
      updateData.vo2Max = item.vo2Max;
    }
    if (typeof item.vo2MaxCycling === "number") {
      updateData.vo2MaxCycling = item.vo2MaxCycling;
    }
    if (typeof item.fitnessAge === "number") {
      updateData.fitnessAge = item.fitnessAge;
    }
  } else if (type === "pulseox") {
    if (typeof item.averageSpo2 === "number" || typeof item.lowestSpo2 === "number") {
      updateData.spo2Avg = item.averageSpo2;
      updateData.spo2Lowest = item.lowestSpo2;
    }
  } else if (type === "respiration") {
    if (typeof item.avgWakingRespirationValue === "number") {
      updateData.respirationWakingAvg = item.avgWakingRespirationValue;
    }
    if (typeof item.avgSleepRespirationValue === "number") {
      updateData.respirationSleepAvg = item.avgSleepRespirationValue;
    }
  } else if (type === "skinTemp") {
    if (typeof item.avgDeviationCelsius === "number") {
      updateData.skinTempDeviationC = item.avgDeviationCelsius;
    }
  } else if (type === "bloodPressure") {
    if (typeof item.systolic === "number") {
      updateData.systolicBp = item.systolic;
    }
    if (typeof item.diastolic === "number") {
      updateData.diastolicBp = item.diastolic;
    }
  }

  // Idempotenter Upsert (Merge): Bestehende Felder des Tages bleiben erhalten
  await db.collection("users").doc(uid).collection("dailyMetrics").doc(localDate).set(updateData, { merge: true });

  // Status und Backfill-Statistik aktualisieren
  await db.collection("users").doc(uid).collection("integrationStatus").doc("garmin").set({
    lastSyncAt: FieldValue.serverTimestamp(),
    "backfill.receivedHealthDays": FieldValue.increment(1),
  }, { merge: true });
}

/**
 * Entfernt die Tokens und den Verbindungsstatus, wenn der Nutzer die Verknüpfung bei Garmin widerruft.
 */
async function handleDeregistration(garminUserId: string) {
  const db = admin.firestore();
  const uid = await getUidForGarminUser(garminUserId);

  if (uid) {
    // 1. Tokens sicher löschen (Art. 17 DSGVO; `.set(..., { merge: true })` verhindert NOT_FOUND nach deleteAccount)
    await db
      .collection("users")
      .doc(uid)
      .collection("private")
      .doc("integrations")
      .set({ garmin: FieldValue.delete() }, { merge: true })
      .catch(() => undefined);

    // 2. Status auf DISCONNECTED setzen
    await db
      .collection("users")
      .doc(uid)
      .collection("integrationStatus")
      .doc("garmin")
      .set(
        {
          state: "DISCONNECTED",
          garminUserId: FieldValue.delete(),
          permissions: FieldValue.delete(),
          disconnectedAt: FieldValue.serverTimestamp(),
        },
        { merge: true }
      )
      .catch(() => undefined);

    // 3. Schnellindex löschen
    await db.collection("garminUsers").doc(garminUserId).delete().catch(() => undefined);
  }
}
