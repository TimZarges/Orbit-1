/**
 * @file oauth2Client.ts
 * @description Offizieller Garmin Connect OAuth-2.0-PKCE-Client und Dual-Mode-Auth-Adapter.
 *
 * Implementiert den von Garmin Connect geforderten OAuth-2.0-Flow mit PKCE (S256):
 * - Autorisierungs-URL (`https://connect.garmin.com/oauth2Confirm`)
 * - Token-Austausch & Token-Rotation (`https://diauth.garmin.com/di-oauth2-service/oauth/token`)
 * - Transaktional koordinierter Refresh-Token-Wechsel (Garmin rotiert `refresh_token` bei jedem Refresh)
 * - Abruf der stabilen Garmin-API-User-ID (`/wellness-api/rest/user/id`) und Freigaben (`/user/permissions`)
 * - Offizielle Deregistrierung (`DELETE /wellness-api/rest/user/registration`)
 * - Abwärtskompatibler Dual-Mode-Header-Generator (`Bearer <access_token>` für OAuth 2.0,
 *   HMAC-SHA1 für bestehende Legacy-OAuth-1.0a-Verbindungen).
 */

import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import axios from "axios";
import * as crypto from "crypto";
import { getOAuthClient } from "./backfill";

/** Offizieller Garmin OAuth-2.0-Autorisierungs-Endpunkt (Nutzer-Login & Freigabe). */
export const GARMIN_OAUTH2_AUTHORIZE_URL = "https://connect.garmin.com/oauth2Confirm";

/** Offizieller Garmin OAuth-2.0-Token-Endpunkt für Code-Exchange und Refresh-Rotation. */
export const GARMIN_OAUTH2_TOKEN_URL = "https://diauth.garmin.com/di-oauth2-service/oauth/token";

/** Basis-URL der Garmin Wellness / Health / Activity REST-API. */
export const GARMIN_WELLNESS_API_BASE = "https://apis.garmin.com/wellness-api/rest";

/** Sicherheitspuffer (5 Minuten) vor Ablauf des Access-Tokens für proaktiven Refresh. */
export const GARMIN_TOKEN_REFRESH_BUFFER_MS = 5 * 60 * 1000;

/** Gültigkeitsdauer einer offenen PKCE-Anmeldesitzung (10 Minuten). */
export const GARMIN_PKCE_SESSION_TTL_MS = 10 * 60 * 1000;

/** Standard-Timeout für Garmin-OAuth2-Token- und User-Requests (10 Sekunden). */
const GARMIN_OAUTH2_HTTP_TIMEOUT_MS = 10000;

/** Struktur einer erzeugten PKCE-Anmeldesitzung (RFC 7636, Methode S256). */
export interface GarminPkceSession {
  /** Kryptographisch zufälliger Verifier (43–128 URL-sichere Zeichen). */
  codeVerifier: string;
  /** Base64URL-kodierter SHA-256-Hash des `codeVerifier`. */
  codeChallenge: string;
  /** Zufälliges CSRF-Schutz-Token für den OAuth-2.0-Callback. */
  state: string;
}

/** Antwortstruktur des Garmin-OAuth-2.0-Token-Endpunkts. */
export interface GarminOAuth2TokenResponse {
  accessToken: string;
  refreshToken: string;
  tokenType: string;
  expiresInSec: number;
  refreshTokenExpiresInSec: number;
  scope: string;
}

/** Gespeicherte Garmin-Credentials unter `users/{uid}/private/integrations.garmin`. */
export interface StoredGarminCredentials {
  version?: "OAUTH2" | "OAUTH1";
  // OAuth 2.0 Felder
  accessToken?: string;
  refreshToken?: string;
  tokenType?: string;
  expiresAtMs?: number;
  refreshExpiresAtMs?: number;
  scope?: string;
  permissions?: string[];
  // Legacy OAuth 1.0a Felder
  oauthToken?: string;
  oauthTokenSecret?: string;
  // Gemeinsame Felder
  garminUserId?: string;
  connectedAt?: unknown;
  updatedAt?: unknown;
}

/**
 * Prüft, ob ein gespeichertes Garmin-Integrations-Objekt nutzbare OAuth-2.0- oder
 * Legacy-OAuth-1.0a-Zugangsdaten enthält.
 *
 * @param garminData - Aus `users/{uid}/private/integrations` gelesenes `garmin`-Objekt.
 * @returns `true`, wenn entweder OAuth-2.0-Tokens oder OAuth-1.0a-Tokens vorliegen.
 */
export function hasValidGarminCredentials(
  garminData: StoredGarminCredentials | undefined | null
): garminData is StoredGarminCredentials {
  if (!garminData || typeof garminData !== "object") {
    return false;
  }
  const hasOAuth2 =
    typeof garminData.accessToken === "string" &&
    garminData.accessToken.trim().length > 0;
  const hasOAuth1 =
    typeof garminData.oauthToken === "string" &&
    garminData.oauthToken.trim().length > 0 &&
    typeof garminData.oauthTokenSecret === "string" &&
    garminData.oauthTokenSecret.trim().length > 0;
  return hasOAuth2 || hasOAuth1;
}

/**
 * Erzeugt ein kryptographisch sicheres PKCE-Schlüsselpaar (`code_verifier`, `code_challenge` S256)
 * sowie einen zufälligen `state`-Parameter gegen CSRF-Angriffe.
 *
 * @returns Frische PKCE-Sitzungsparameter gemäß RFC 7636.
 */
export function generateGarminPkceSession(): GarminPkceSession {
  // 48 Zufallsbytes ergeben 64 URL-sichere Base64URL-Zeichen (innerhalb 43..128 Zeichen gemäß RFC 7636)
  const codeVerifier = crypto.randomBytes(48).toString("base64url");
  const codeChallenge = crypto
    .createHash("sha256")
    .update(codeVerifier)
    .digest("base64url");
  const state = crypto.randomBytes(24).toString("base64url");

  return {
    codeVerifier,
    codeChallenge,
    state,
  };
}

/**
 * Baut die offizielle Garmin-OAuth-2.0-Autorisierungs-URL (`connect.garmin.com/oauth2Confirm`)
 * mit PKCE-Challenge (`S256`) und `state`.
 *
 * @param params - Client-ID, Redirect-URI, PKCE-Challenge und CSRF-State.
 * @returns Vollständige HTTPS-Autorisierungs-URL für den Browser-Redirect.
 */
export function buildGarminOAuth2AuthorizeUrl(params: {
  clientId: string;
  redirectUri: string;
  codeChallenge: string;
  state: string;
}): string {
  const url = new URL(GARMIN_OAUTH2_AUTHORIZE_URL);
  url.searchParams.set("response_type", "code");
  url.searchParams.set("client_id", params.clientId.trim());
  url.searchParams.set("redirect_uri", params.redirectUri.trim());
  url.searchParams.set("code_challenge", params.codeChallenge.trim());
  url.searchParams.set("code_challenge_method", "S256");
  url.searchParams.set("state", params.state.trim());
  return url.toString();
}

/**
 * Vergleicht den zurückgegebenen OAuth-2.0-`state`-Parameter zeitkonstant mit dem
 * serverseitig hinterlegten Sitzungs-State, um CSRF- und Replay-Angriffe abzuwehren.
 *
 * @param expectedState - Serverseitig gespeicherter `state`.
 * @param actualState - Vom Callback übermittelter `state`.
 * @returns `true` bei exakter Übereinstimmung.
 */
export function verifyGarminOAuth2State(
  expectedState: unknown,
  actualState: unknown
): boolean {
  if (typeof expectedState !== "string" || typeof actualState !== "string") {
    return false;
  }
  const expectedBuf = Buffer.from(expectedState.trim(), "utf8");
  const actualBuf = Buffer.from(actualState.trim(), "utf8");
  if (expectedBuf.length === 0 || expectedBuf.length !== actualBuf.length) {
    return false;
  }
  return crypto.timingSafeEqual(expectedBuf, actualBuf);
}

/**
 * Parst und validiert die JSON-Antwort des Garmin-OAuth-2.0-Token-Endpunkts.
 */
function parseTokenResponse(raw: unknown): GarminOAuth2TokenResponse {
  const data = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  const accessToken = typeof data.access_token === "string" ? data.access_token.trim() : "";
  const refreshToken = typeof data.refresh_token === "string" ? data.refresh_token.trim() : "";
  if (!accessToken || !refreshToken) {
    throw new Error("Garmin OAuth 2.0 Antwort enthält kein gültiges access_token/refresh_token.");
  }
  const tokenType = typeof data.token_type === "string" ? data.token_type : "Bearer";
  const expiresInSec =
    typeof data.expires_in === "number" && data.expires_in > 0
      ? data.expires_in
      : 86400;
  const refreshTokenExpiresInSec =
    typeof data.refresh_token_expires_in === "number" && data.refresh_token_expires_in > 0
      ? data.refresh_token_expires_in
      : 7776000; // ~90 Tage Garmin-Standard
  const scope = typeof data.scope === "string" ? data.scope : "";

  return {
    accessToken,
    refreshToken,
    tokenType,
    expiresInSec,
    refreshTokenExpiresInSec,
    scope,
  };
}

/**
 * Tauscht einen einmaligen Garmin-OAuth-2.0-Autorisierungscode (`code`) samt PKCE-`codeVerifier`
 * gegen `access_token` und rotierendes `refresh_token` ein.
 *
 * @param params - Code, PKCE-Verifier, Redirect-URI sowie Client-ID & Client-Secret.
 * @returns Validierte Token-Antwort von `diauth.garmin.com`.
 */
export async function exchangeGarminAuthCodeForTokens(params: {
  code: string;
  codeVerifier: string;
  redirectUri: string;
  clientId: string;
  clientSecret: string;
}): Promise<GarminOAuth2TokenResponse> {
  // Geheimnisse und Parameter strikt trimmen, um 401 durch Trailing-Newlines (\n) auszuschließen
  const body = new URLSearchParams({
    grant_type: "authorization_code",
    client_id: params.clientId.trim(),
    client_secret: params.clientSecret.trim(),
    code: params.code.trim(),
    code_verifier: params.codeVerifier.trim(),
    redirect_uri: params.redirectUri.trim(),
  });

  const response = await axios.post(GARMIN_OAUTH2_TOKEN_URL, body.toString(), {
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
      Accept: "application/json",
    },
    timeout: GARMIN_OAUTH2_HTTP_TIMEOUT_MS,
  });

  return parseTokenResponse(response.data);
}

/**
 * Erneuert ein abgelaufenes Garmin-OAuth-2.0-`access_token` über `grant_type=refresh_token`.
 * Wichtig: Garmin rotiert das `refresh_token` bei jedem Aufruf – das neue Paar muss sofort
 * persistent gespeichert werden.
 *
 * @param params - Aktuelles `refreshToken` sowie Client-ID & Client-Secret.
 * @returns Neues `access_token` und neues rotiertes `refresh_token`.
 */
export async function refreshGarminOAuth2Tokens(params: {
  refreshToken: string;
  clientId: string;
  clientSecret: string;
}): Promise<GarminOAuth2TokenResponse> {
  // Geheimnisse und Refresh-Token strikt trimmen (Schutz vor Trailing-Newlines aus Secret Manager)
  const body = new URLSearchParams({
    grant_type: "refresh_token",
    client_id: params.clientId.trim(),
    client_secret: params.clientSecret.trim(),
    refresh_token: params.refreshToken.trim(),
  });

  const response = await axios.post(GARMIN_OAUTH2_TOKEN_URL, body.toString(), {
    headers: {
      "Content-Type": "application/x-www-form-urlencoded",
      Accept: "application/json",
    },
    timeout: GARMIN_OAUTH2_HTTP_TIMEOUT_MS,
  });

  return parseTokenResponse(response.data);
}

/**
 * Ruft die stabile, eindeutige Garmin-API-Nutzer-ID (`userId`) über den Wellness-Endpunkt ab.
 * Diese ID bleibt über Token-Erneuerungen hinweg konstant und dient der Zuordnung aller Webhooks.
 *
 * Gemäß Zero-Fake-Policy (`AGENTS.md` Regel 0) wird kein künstlicher Hash-Fallback erzeugt.
 *
 * @param accessToken - Gültiges OAuth-2.0-Access-Token.
 * @returns Stabile Garmin-User-ID.
 */
export async function fetchGarminOAuth2UserId(accessToken: string): Promise<string> {
  const response = await axios.get(`${GARMIN_WELLNESS_API_BASE}/user/id`, {
    headers: {
      Authorization: `Bearer ${accessToken}`,
      Accept: "application/json",
    },
    timeout: GARMIN_OAUTH2_HTTP_TIMEOUT_MS,
  });

  const userId = response.data?.userId;
  if (typeof userId !== "string" || userId.trim().length === 0) {
    throw new Error("Garmin User-ID konnte nicht vom Endpunkt /wellness-api/rest/user/id gelesen werden.");
  }
  return userId.trim();
}

/**
 * Fragt die vom Athleten bei Garmin erteilten Datenfreigaben (z. B. `ACTIVITY_EXPORT`,
 * `HEALTH_EXPORT`) über `/wellness-api/rest/user/permissions` ab.
 *
 * @param accessToken - Gültiges OAuth-2.0-Access-Token.
 * @returns Liste der aktiven Garmin-Berechtigungen (leer, falls Endpunkt optional nicht antwortet).
 */
export async function fetchGarminOAuth2Permissions(accessToken: string): Promise<string[]> {
  try {
    const response = await axios.get(`${GARMIN_WELLNESS_API_BASE}/user/permissions`, {
      headers: {
        Authorization: `Bearer ${accessToken}`,
        Accept: "application/json",
      },
      timeout: GARMIN_OAUTH2_HTTP_TIMEOUT_MS,
    });

    const raw = response.data;
    const list = Array.isArray(raw)
      ? raw
      : Array.isArray(raw?.permissions)
        ? raw.permissions
        : [];
    return list
      .filter((entry: unknown): entry is string => typeof entry === "string" && entry.trim().length > 0)
      .map((entry: string) => entry.trim());
  } catch (err: any) {
    console.warn("Hinweis: Garmin /user/permissions konnte nicht gelesen werden:", err.message);
    return [];
  }
}

/**
 * Liefert ein gültiges OAuth-2.0-Access-Token für `uid` und führt bei Bedarf
 * transaktional koordiniert einen Token-Refresh inkl. Refresh-Token-Rotation durch.
 *
 * Warum Transaktion: Bei parallelen Webhook-Pings (`activities` + `activityFiles` + `dailies`)
 * verhindert das erneute Einlesen innerhalb der Firestore-Transaktion, dass ein zweiter Worker
 * ein bereits rotiertes (und damit ungültiges) `refresh_token` einlöst.
 */
export async function getValidGarminOAuth2AccessToken(
  uid: string,
  secrets: { key: string; secret: string },
  forceRefresh = false
): Promise<string> {
  const db = admin.firestore();
  const privRef = db.collection("users").doc(uid).collection("private").doc("integrations");

  const snap = await privRef.get();
  const garmin: StoredGarminCredentials | undefined = snap.data()?.garmin;
  if (!garmin?.accessToken) {
    throw new Error("Keine Garmin-OAuth-2.0-Tokens für diesen Nutzer hinterlegt.");
  }

  const nowMs = Date.now();
  const expiresAtMs = typeof garmin.expiresAtMs === "number" ? garmin.expiresAtMs : nowMs + 3600_000;
  if (!forceRefresh && nowMs < expiresAtMs - GARMIN_TOKEN_REFRESH_BUFFER_MS) {
    return garmin.accessToken;
  }

  if (!garmin.refreshToken) {
    throw new Error("Garmin Access-Token ist abgelaufen und kein Refresh-Token vorhanden.");
  }

  try {
    // Falls `runTransaction` in Unit-Test-Mocks nicht hinterlegt ist, sauber auf direkten Ablauf zurückfallen
    if (typeof db.runTransaction === "function") {
      return await db.runTransaction(async (tx) => {
        const freshSnap = await tx.get(privRef);
        const freshGarmin: StoredGarminCredentials | undefined = freshSnap.data()?.garmin;
        if (!freshGarmin?.accessToken || !freshGarmin.refreshToken) {
          throw new Error("Garmin-Tokens wurden zwischenzeitlich getrennt.");
        }

        const freshExpiresAt =
          typeof freshGarmin.expiresAtMs === "number" ? freshGarmin.expiresAtMs : 0;
        if (!forceRefresh && Date.now() < freshExpiresAt - GARMIN_TOKEN_REFRESH_BUFFER_MS) {
          // Ein paralleler Worker hat das Token soeben erfolgreich rotiert
          return freshGarmin.accessToken;
        }

        const refreshed = await refreshGarminOAuth2Tokens({
          refreshToken: freshGarmin.refreshToken,
          clientId: secrets.key,
          clientSecret: secrets.secret,
        });

        const refreshedNow = Date.now();
        tx.set(
          privRef,
          {
            garmin: {
              ...freshGarmin,
              version: "OAUTH2",
              accessToken: refreshed.accessToken,
              refreshToken: refreshed.refreshToken,
              tokenType: refreshed.tokenType,
              scope: refreshed.scope || freshGarmin.scope || "",
              expiresAtMs: refreshedNow + refreshed.expiresInSec * 1000,
              refreshExpiresAtMs: refreshedNow + refreshed.refreshTokenExpiresInSec * 1000,
              updatedAt: FieldValue.serverTimestamp(),
            },
          },
          { merge: true }
        );

        return refreshed.accessToken;
      });
    }

    // Fallback für vereinfachte Firestore-Mocks ohne Transaktions-Engine
    const refreshed = await refreshGarminOAuth2Tokens({
      refreshToken: garmin.refreshToken,
      clientId: secrets.key,
      clientSecret: secrets.secret,
    });
    const refreshedNow = Date.now();
    await privRef.set(
      {
        garmin: {
          ...garmin,
          version: "OAUTH2",
          accessToken: refreshed.accessToken,
          refreshToken: refreshed.refreshToken,
          tokenType: refreshed.tokenType,
          expiresAtMs: refreshedNow + refreshed.expiresInSec * 1000,
          refreshExpiresAtMs: refreshedNow + refreshed.refreshTokenExpiresInSec * 1000,
          updatedAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );
    return refreshed.accessToken;
  } catch (err: any) {
    const status = err.response?.status;
    if (status === 400 || status === 401) {
      // Abgelaufenes oder widerrufenes Refresh-Token ehrlich im öffentlichen Status dokumentieren
      await db
        .collection("users")
        .doc(uid)
        .collection("integrationStatus")
        .doc("garmin")
        .set(
          {
            state: "ERROR",
            errorMessage: "Garmin-Sitzung abgelaufen – bitte verbinde dein Garmin-Konto erneut.",
            updatedAt: FieldValue.serverTimestamp(),
          },
          { merge: true }
        )
        .catch(() => undefined);
    }
    throw err;
  }
}

/**
 * Erzeugt die passenden HTTP-Autorisierungs-Header für einen Garmin-API-Aufruf:
 * - **OAuth 2.0 (Standard):** `Authorization: Bearer <access_token>` (inkl. automatischem Refresh vor Ablauf).
 * - **OAuth 1.0a (Legacy-Bestandsnutzer):** `Authorization: OAuth ...` (`HMAC-SHA1`).
 *
 * @param uid - ORBIT-Nutzer-ID.
 * @param requestData - Ziel-URL und HTTP-Methode (für Legacy-OAuth-1.0a-Signatur).
 * @param secrets - Garmin Client-ID (`key`) und Client-Secret (`secret`).
 * @param cachedGarminData - Optional bereits gelesene Garmin-Credentials zur Read-Vermeidung.
 * @returns HTTP-Header-Objekt mit gültigem `Authorization`-Header.
 */
export async function getGarminRequestHeaders(
  uid: string,
  requestData: { url: string; method: string },
  secrets: { key: string; secret: string },
  cachedGarminData?: StoredGarminCredentials
): Promise<Record<string, string>> {
  let garminData = cachedGarminData;
  if (!garminData) {
    const snap = await admin
      .firestore()
      .collection("users")
      .doc(uid)
      .collection("private")
      .doc("integrations")
      .get();
    garminData = snap.data()?.garmin;
  }

  if (!hasValidGarminCredentials(garminData)) {
    throw new Error("Keine gültigen Garmin-Zugangsdaten vorhanden.");
  }

  // 1. Moderner OAuth-2.0-Pfad (Bearer Token + Auto-Refresh)
  if (garminData.version === "OAUTH2" || garminData.accessToken) {
    const nowMs = Date.now();
    const isFresh =
      typeof garminData.accessToken === "string" &&
      garminData.accessToken.length > 0 &&
      (typeof garminData.expiresAtMs !== "number" ||
        nowMs < garminData.expiresAtMs - GARMIN_TOKEN_REFRESH_BUFFER_MS);

    const token = isFresh
      ? garminData.accessToken!
      : await getValidGarminOAuth2AccessToken(uid, secrets);

    return {
      Authorization: `Bearer ${token}`,
    };
  }

  // 2. Abwärtskompatibler Legacy-OAuth-1.0a-Pfad für bestehende V1.0.3-Verbindungen
  const oauth = getOAuthClient(secrets.key, secrets.secret);
  const signed = oauth.toHeader(
    oauth.authorize(requestData, {
      key: garminData.oauthToken,
      secret: garminData.oauthTokenSecret,
    })
  );
  return { ...signed };
}

/**
 * Widerruft die App-Registrierung des Nutzers offiziell bei Garmin
 * (`DELETE https://apis.garmin.com/wellness-api/rest/user/registration`),
 * sowohl für OAuth-2.0-Bearer-Tokens als auch für Legacy-OAuth-1.0a-Tokens.
 *
 * @param uid - ORBIT-Nutzer-ID.
 * @param garminData - Gespeicherte Garmin-Credentials.
 * @param secrets - Garmin Client-ID & Client-Secret.
 */
export async function callGarminDeregisterEndpoint(
  uid: string,
  garminData: StoredGarminCredentials | undefined,
  secrets: { key?: string; secret?: string }
): Promise<boolean> {
  if (!hasValidGarminCredentials(garminData)) {
    return false;
  }
  const key = secrets.key;
  const secret = secrets.secret;
  if (!key || !secret) {
    return false;
  }

  const url = `${GARMIN_WELLNESS_API_BASE}/user/registration`;
  const headers = await getGarminRequestHeaders(
    uid,
    { url, method: "DELETE" },
    { key, secret },
    garminData
  );

  await axios.delete(url, {
    headers,
    timeout: 5000,
  });
  return true;
}
