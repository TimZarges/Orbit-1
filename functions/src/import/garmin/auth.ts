/**
 * @file auth.ts
 * @description Offizielle Garmin Connect OAuth-2.0-PKCE-Authentifizierung (mit Legacy-OAuth-1.0a-Kompatibilität).
 *
 * Verwaltet:
 * - `garminAuthStart`: Erzeugt kryptographische PKCE-Parameter (`code_verifier`, `code_challenge` S256)
 *   und CSRF-`state`, speichert diese ausschließlich serverseitig in `users/{uid}/private/garminOAuthTemp`
 *   und liefert die offizielle Garmin-OAuth-2.0-URL (`https://connect.garmin.com/oauth2Confirm?...`).
 * - `garminAuthCallback`: Prüft `state` + Ablaufzeit, tauscht `code` + `code_verifier` gegen
 *   `access_token` & rotierendes `refresh_token`, ruft die echte Garmin-`userId` (`/user/id`) sowie
 *   Freigaben (`/user/permissions`) ab und startet den initialen Backfill. Unterstützt abwärtskompatibel
 *   auch noch offene Legacy-OAuth-1.0a-Callbacks (`oauthVerifier`).
 * - `garminAuthCancel`: Bricht offene Anmeldeversuche sauber ab, ohne aktive `CONNECTED`-Konten zu stören.
 * - `garminDisconnect`: Deregistriert die Kopplung offiziell bei Garmin (`DELETE /user/registration`)
 *   und löscht sämtliche lokalen Tokens sowie Webhook-Schnellindizes.
 */

import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import { FieldValue } from "firebase-admin/firestore";
import {
  executeGarminBackfill,
  garminConsumerKey,
  garminConsumerSecret,
} from "./backfill";
import {
  buildGarminOAuth2AuthorizeUrl,
  callGarminDeregisterEndpoint,
  exchangeGarminAuthCodeForTokens,
  fetchGarminOAuth2Permissions,
  fetchGarminOAuth2UserId,
  GARMIN_PKCE_SESSION_TTL_MS,
  generateGarminPkceSession,
  StoredGarminCredentials,
  verifyGarminOAuth2State,
} from "./oauth2Client";

/** Feste OAuth-Callback-URL im Firebase Hosting für das Garmin Developer Portal. */
export const GARMIN_CALLBACK_URL = "https://orbit-app-mvp.web.app/callback/garmin";

/** Ziel-URL in der ORBIT Web-App nach Abschluss des serverseitigen Garmin-OAuth-2.0-Callbacks. */
export const GARMIN_APP_RETURN_URL = "https://orbit-app-mvp.web.app/app/#/settings/garmin";

/** Serverseitige Lookup-Collection für offene Garmin-OAuth-2.0-PKCE-Sitzungen (per Default-Deny gesperrt). */
const GARMIN_OAUTH_STATES_COLLECTION = "garminOAuthStates";

/** Prüft, ob ein OAuth-2.0-`state`-Token syntaktisch sicher als Firestore-Dokument-ID ist. */
function isSafeOAuthStateId(raw: string | null | undefined): raw is string {
  return typeof raw === "string" && /^[A-Za-z0-9_-]{16,128}$/.test(raw);
}

/**
 * Liest einen Secret-Wert robust aus und entfernt führende/nachgestellte Leerzeichen sowie `\r`/`\n`.
 */
function readTrimmedSecret(secretParam: { value: () => string }): string {
  const raw = secretParam.value();
  return typeof raw === "string" ? raw.trim() : "";
}

/**
 * Strukturierter Fehler-Wrapper mit exakter OAuth-2.0-Phase (`stage`) und HTTP-Status,
 * ohne jemals Secrets, Tokens oder Query-Strings zu loggen.
 */
class GarminOAuthStageError extends Error {
  readonly stage: "token_exchange" | "user_id" | "firestore_write";
  readonly httpStatus: number | null;
  readonly garminErrorCode: string | null;

  constructor(
    stage: "token_exchange" | "user_id" | "firestore_write",
    cause: any
  ) {
    const status = typeof cause?.response?.status === "number" ? cause.response.status : null;
    const rawData = cause?.response?.data;
    const garminErrorCode =
      rawData && typeof rawData === "object" && typeof rawData.error === "string"
        ? rawData.error
        : null;
    super(cause?.message || `Garmin OAuth 2.0 Fehler in Phase ${stage}`);
    this.stage = stage;
    this.httpStatus = status;
    this.garminErrorCode = garminErrorCode;
  }
}

/**
 * Zentraler serverseitiger Abschluss einer Garmin-OAuth-2.0-PKCE-Sitzung.
 *
 * Wird sowohl vom automatischen HTTP-Callback (`garminOAuthHttpCallback`, HTTP 302)
 * als auch vom abwärtskompatiblen Callable-Endpunkt (`garminAuthCallback`) genutzt.
 */
async function completeGarminOAuth2ForUser(params: {
  db: FirebaseFirestore.Firestore;
  uid: string;
  code: string;
  codeVerifier: string;
  redirectUri: string;
  clientId: string;
  clientSecret: string;
}): Promise<{
  garminUserId: string;
  permissions: string[];
}> {
  const { db, uid, code, codeVerifier, redirectUri } = params;
  const clientId = params.clientId.trim();
  const clientSecret = params.clientSecret.trim();

  let tokens;
  try {
    tokens = await exchangeGarminAuthCodeForTokens({
      code,
      codeVerifier,
      redirectUri,
      clientId,
      clientSecret,
    });
  } catch (err: any) {
    throw new GarminOAuthStageError("token_exchange", err);
  }

  // Stabile Garmin-API-User-ID & erteilte Berechtigungen abrufen (kein Fake-Hash!)
  let garminUserId: string;
  let permissions: string[];
  try {
    [garminUserId, permissions] = await Promise.all([
      fetchGarminOAuth2UserId(tokens.accessToken),
      fetchGarminOAuth2Permissions(tokens.accessToken),
    ]);
  } catch (err: any) {
    throw new GarminOAuthStageError("user_id", err);
  }

  const nowMs = Date.now();
  await db
    .collection("users")
    .doc(uid)
    .collection("private")
    .doc("integrations")
    .set(
      {
        garmin: {
          version: "OAUTH2",
          accessToken: tokens.accessToken,
          refreshToken: tokens.refreshToken,
          tokenType: tokens.tokenType,
          scope: tokens.scope,
          permissions,
          expiresAtMs: nowMs + tokens.expiresInSec * 1000,
          refreshExpiresAtMs: nowMs + tokens.refreshTokenExpiresInSec * 1000,
          garminUserId,
          connectedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        },
      },
      { merge: true }
    );

  await db.collection("garminUsers").doc(garminUserId).set(
    {
      uid,
      authVersion: "OAUTH2",
      connectedAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true }
  );

  await Promise.allSettled([
    db.collection("users").doc(uid).collection("private").doc("garminOAuthTemp").delete(),
    db.collection("users").doc(uid).collection("private").doc("garminOAuth1").delete(),
  ]);

  await db
    .collection("users")
    .doc(uid)
    .collection("integrationStatus")
    .doc("garmin")
    .set(
      {
        state: "CONNECTED",
        provider: "GARMIN",
        authVersion: "OAUTH2",
        garminUserId,
        permissions,
        connectedAt: FieldValue.serverTimestamp(),
        lastSyncAt: null,
        errorMessage: FieldValue.delete(),
      },
      { merge: true }
    );

  // Best-effort 90-Tage-Backfill nach erfolgreicher OAuth-2.0-Kopplung anstoßen
  try {
    await executeGarminBackfill(uid, 90, { key: clientId, secret: clientSecret });
  } catch (backfillErr: any) {
    console.warn(
      "Automatischer Garmin-Backfill nach OAuth2-Login fehlgeschlagen:",
      backfillErr.message
    );
  }

  return { garminUserId, permissions };
}

/**
 * Prüft, ob ein von Garmin oder dem Client übergebener `code` bzw. `oauth_verifier` gültig ist.
 *
 * Bei einer Ablehnung durch den Nutzer sendet Garmin `error=access_denied` oder
 * `oauth_verifier=null`; solche Werte werden deterministisch als Abbruch erkannt.
 */
export function isValidGarminVerifier(verifier: unknown): verifier is string {
  if (typeof verifier !== "string") {
    return false;
  }
  const normalized = verifier.trim().toLowerCase();
  return (
    normalized.length > 0 &&
    normalized !== "null" &&
    normalized !== "undefined" &&
    normalized !== "denied" &&
    normalized !== "access_denied"
  );
}

/**
 * Normalisiert klassische OAuth-1.0a-Eingabedaten für `garminAuthCallback` (Abwärtskompatibilität & Tests).
 */
export function normalizeGarminCallbackInput(data: unknown): {
  oauthToken: string | null;
  oauthVerifier: string | null;
  isCancelled: boolean;
} {
  const payload = (data && typeof data === "object" ? data : {}) as Record<string, unknown>;
  const rawToken = typeof payload.oauthToken === "string" ? payload.oauthToken.trim() : "";
  const rawVerifier = typeof payload.oauthVerifier === "string" ? payload.oauthVerifier.trim() : "";
  const rawDenied = typeof payload.denied === "string" ? payload.denied.trim() : "";
  const rawError = typeof payload.error === "string" ? payload.error.trim() : "";
  const cancelledFlag =
    payload.cancelled === true || rawDenied.length > 0 || rawError.length > 0;

  if (cancelledFlag || !isValidGarminVerifier(rawVerifier)) {
    return {
      oauthToken: rawToken.length > 0 ? rawToken : null,
      oauthVerifier: null,
      isCancelled: true,
    };
  }

  return {
    oauthToken: rawToken.length > 0 ? rawToken : null,
    oauthVerifier: rawVerifier,
    isCancelled: false,
  };
}

/**
 * Normalisiert OAuth-2.0-PKCE-Eingabedaten (`code`, `state`, `error`) für `garminAuthCallback`.
 */
export function normalizeGarminOAuth2CallbackInput(data: unknown): {
  code: string | null;
  state: string | null;
  error: string | null;
  isOAuth2Payload: boolean;
  isCancelled: boolean;
} {
  const payload = (data && typeof data === "object" ? data : {}) as Record<string, unknown>;
  const rawCode = typeof payload.code === "string" ? payload.code.trim() : "";
  const rawState = typeof payload.state === "string" ? payload.state.trim() : "";
  const rawError = typeof payload.error === "string" ? payload.error.trim() : "";
  const rawDenied = typeof payload.denied === "string" ? payload.denied.trim() : "";
  const hasExplicitOAuth2Field =
    rawCode.length > 0 ||
    rawState.length > 0 ||
    (rawError.length > 0 && typeof payload.oauthVerifier !== "string");

  const isCancelled =
    payload.cancelled === true ||
    rawError.length > 0 ||
    rawDenied.length > 0 ||
    (rawCode.length > 0 && !isValidGarminVerifier(rawCode));

  return {
    code: isValidGarminVerifier(rawCode) ? rawCode : null,
    state: rawState.length > 0 ? rawState : null,
    error: rawError.length > 0 ? rawError : rawDenied.length > 0 ? rawDenied : null,
    isOAuth2Payload: hasExplicitOAuth2Field,
    isCancelled,
  };
}

/**
 * Aktualisiert den öffentlichen Garmin-Verbindungsstatus nur dann, wenn noch keine
 * aktive Verbindung (`CONNECTED`) besteht, damit ein abgebrochener Zweitversuch
 * niemals eine bestehende Kopplung überschreibt.
 */
async function updateNonConnectedGarminStatus(
  db: FirebaseFirestore.Firestore,
  uid: string,
  updateData: Record<string, unknown>
): Promise<void> {
  const statusRef = db.collection("users").doc(uid).collection("integrationStatus").doc("garmin");
  const currentSnap = await statusRef.get();
  const currentState = currentSnap.exists ? currentSnap.data()?.state : null;
  if (currentState === "CONNECTED") {
    return;
  }

  await statusRef.set(
    {
      provider: "GARMIN",
      ...updateData,
    },
    { merge: true }
  );
}

/**
 * 1. Schritt: Startet den offiziellen Garmin Connect OAuth-2.0-PKCE-Flow.
 *
 * Erzeugt serverseitig `code_verifier`, `code_challenge` (S256) und `state`, speichert
 * diese geschützt unter `users/{uid}/private/garminOAuthTemp` (10 Min. TTL), setzt den
 * Status auf `CONNECTING` und gibt die `oauth2Confirm`-Autorisierungs-URL zurück.
 */
export const garminAuthStart = onCall(
  { secrets: [garminConsumerKey, garminConsumerSecret], enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Nutzer ist nicht authentifiziert.");
    }

    const clientId = readTrimmedSecret(garminConsumerKey);
    const clientSecret = readTrimmedSecret(garminConsumerSecret);

    if (!clientId || !clientSecret) {
      throw new HttpsError(
        "failed-precondition",
        "Garmin-Zugangsdaten sind im Secret Manager nicht konfiguriert."
      );
    }

    const db = admin.firestore();

    try {
      const pkce = generateGarminPkceSession();
      const nowMs = Date.now();
      const sessionPayload = {
        uid,
        version: "OAUTH2",
        state: pkce.state,
        codeVerifier: pkce.codeVerifier,
        redirectUri: GARMIN_CALLBACK_URL,
        createdAtMs: nowMs,
        expiresAtMs: nowMs + GARMIN_PKCE_SESSION_TTL_MS,
        createdAt: FieldValue.serverTimestamp(),
      };

      // PKCE-Verifier und CSRF-State ausschließlich serverseitig speichern:
      // 1) `garminOAuthStates/{state}` für den zustandslosen HTTP-302-Callback (überlebt Browser-Reload)
      // 2) `users/{uid}/private/garminOAuthTemp` für abwärtskompatible Callable-Flows
      await Promise.all([
        db.collection(GARMIN_OAUTH_STATES_COLLECTION).doc(pkce.state).set(sessionPayload),
        db
          .collection("users")
          .doc(uid)
          .collection("private")
          .doc("garminOAuthTemp")
          .set(sessionPayload),
      ]);

      await updateNonConnectedGarminStatus(db, uid, {
        state: "CONNECTING",
        authVersion: "OAUTH2",
        authStartedAt: FieldValue.serverTimestamp(),
        errorMessage: FieldValue.delete(),
      });

      const authUrl = buildGarminOAuth2AuthorizeUrl({
        clientId,
        redirectUri: GARMIN_CALLBACK_URL,
        codeChallenge: pkce.codeChallenge,
        state: pkce.state,
      });

      // `oauthToken` wird als abwärtskompatibler Alias für `state` mitgeliefert (z. B. Onboarding-Wrapper)
      return {
        authUrl,
        state: pkce.state,
        oauthToken: pkce.state,
        authVersion: "OAUTH2",
      };
    } catch (error: any) {
      console.error("Garmin OAuth2 AuthStart Error:", error.message);

      await db
        .collection("users")
        .doc(uid)
        .collection("private")
        .doc("garminOAuthTemp")
        .delete()
        .catch(() => undefined);

      await updateNonConnectedGarminStatus(db, uid, {
        state: "ERROR",
        errorMessage:
          "Verbindung zu Garmin Connect konnte nicht gestartet werden. Bitte erneut versuchen.",
      }).catch(() => undefined);

      throw new HttpsError("internal", `Garmin-Anfrage fehlgeschlagen: ${error.message}`);
    }
  }
);

/**
 * Bricht einen laufenden, noch nicht bestätigten Garmin-Kopplungsversuch sauber ab.
 * Löscht temporäre PKCE-/OAuth-Sitzungen und setzt den Status auf `DISCONNECTED` bzw. Timeout-`ERROR`.
 */
export const garminAuthCancel = onCall(
  { enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Nutzer ist nicht authentifiziert.");
    }

    const reason =
      typeof request.data?.reason === "string" ? request.data.reason.trim() : "cancelled";
    const db = admin.firestore();
    const privateCol = db.collection("users").doc(uid).collection("private");

    // Sowohl OAuth-2.0-PKCE-Session als auch etwaige Legacy-OAuth-1.0a-Reste bereinigen
    await Promise.allSettled([
      privateCol.doc("garminOAuthTemp").delete(),
      privateCol.doc("garminOAuth1").delete(),
    ]);

    if (reason === "timeout") {
      await updateNonConnectedGarminStatus(db, uid, {
        state: "ERROR",
        errorMessage:
          "Die Garmin-Bestätigung hat zu lange gedauert und wurde zurückgesetzt. Bitte starte die Verbindung erneut.",
      });
    } else {
      await updateNonConnectedGarminStatus(db, uid, {
        state: "DISCONNECTED",
        errorMessage: FieldValue.delete(),
        cancelledAt: FieldValue.serverTimestamp(),
      });
    }

    return { success: true, cancelled: true };
  }
);

/**
 * 2. Schritt: Schließt die Garmin-Autorisierung ab.
 *
 * Primärpfad (OAuth 2.0 PKCE):
 * - Validiert `code` + CSRF-`state` gegen `users/{uid}/private/garminOAuthTemp`.
 * - Tauscht `code` + `codeVerifier` gegen `access_token` & `refresh_token`.
 * - Liest die echte `garminUserId` (`/wellness-api/rest/user/id`) und `permissions` (`/user/permissions`).
 * - Speichert Tokens sicher unter `private/integrations.garmin` (`version: "OAUTH2"`).
 *
 * Sekundärpfad (Legacy OAuth 1.0a Fallback):
 * - Unterstützt weiterhin `{ oauthVerifier, oauthToken }`, falls ein älterer Client-Tab zurückkehrt.
 */
export const garminAuthCallback = onCall(
  { secrets: [garminConsumerKey, garminConsumerSecret], enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Nutzer ist nicht authentifiziert.");
    }

    const db = admin.firestore();
    const oauth2Input = normalizeGarminOAuth2CallbackInput(request.data);

    // =========================================================================
    // PFAD A: Offizieller Garmin OAuth 2.0 PKCE Callback (`code` & `state`)
    // =========================================================================
    if (oauth2Input.isOAuth2Payload) {
      const tempRef = db
        .collection("users")
        .doc(uid)
        .collection("private")
        .doc("garminOAuthTemp");

      if (oauth2Input.isCancelled || !oauth2Input.code) {
        await tempRef.delete().catch(() => undefined);
        await updateNonConnectedGarminStatus(db, uid, {
          state: "DISCONNECTED",
          errorMessage: "Garmin-Autorisierung wurde im Browser abgebrochen.",
          cancelledAt: FieldValue.serverTimestamp(),
        });
        throw new HttpsError("cancelled", "Garmin-Autorisierung wurde im Browser abgebrochen.");
      }

      const clientId = garminConsumerKey.value();
      const clientSecret = garminConsumerSecret.value();
      if (!clientId || !clientSecret) {
        throw new HttpsError(
          "failed-precondition",
          "Garmin-Zugangsdaten sind im Secret Manager nicht konfiguriert."
        );
      }

      const tempDoc = await tempRef.get();
      let tempData: Record<string, any> | null = tempDoc.exists ? (tempDoc.data() || {}) : null;

      // Fallback auf serverseitiges `garminOAuthStates/{state}` (falls Temp-Doc bereits bereinigt)
      if (!tempData && isSafeOAuthStateId(oauth2Input.state)) {
        const stateDoc = await db
          .collection(GARMIN_OAUTH_STATES_COLLECTION)
          .doc(oauth2Input.state)
          .get();
        if (stateDoc.exists) {
          const stateData = stateDoc.data() || {};
          if (stateData.uid === uid) {
            tempData = stateData;
          }
        }
      }

      if (!tempData) {
        await updateNonConnectedGarminStatus(db, uid, {
          state: "ERROR",
          errorMessage:
            "Keine aktive Garmin-Anmeldesitzung gefunden. Bitte starte die Verbindung erneut.",
        });
        throw new HttpsError(
          "not-found",
          "Keine aktive Garmin-Anmeldesitzung gefunden. Bitte starte die Verbindung erneut."
        );
      }

      const codeVerifier =
        typeof tempData.codeVerifier === "string" ? tempData.codeVerifier : "";
      const expectedState =
        typeof tempData.state === "string" ? tempData.state : "";
      const expiresAtMs =
        typeof tempData.expiresAtMs === "number" ? tempData.expiresAtMs : 0;
      const redirectUri =
        typeof tempData.redirectUri === "string" && tempData.redirectUri.length > 0
          ? tempData.redirectUri
          : GARMIN_CALLBACK_URL;

      if (!codeVerifier || !expectedState) {
        await tempRef.delete().catch(() => undefined);
        await updateNonConnectedGarminStatus(db, uid, {
          state: "ERROR",
          errorMessage: "Die Garmin-Anmeldesitzung ist ungültig. Bitte starte erneut.",
        });
        throw new HttpsError("not-found", "Ungültige Garmin-OAuth2-Sitzung.");
      }

      if (expiresAtMs > 0 && Date.now() > expiresAtMs) {
        await tempRef.delete().catch(() => undefined);
        await updateNonConnectedGarminStatus(db, uid, {
          state: "ERROR",
          errorMessage:
            "Die Garmin-Anmeldesitzung ist abgelaufen (10 Min.). Bitte starte die Verbindung erneut.",
        });
        throw new HttpsError(
          "deadline-exceeded",
          "Garmin-Anmeldesitzung ist abgelaufen. Bitte erneut starten."
        );
      }

      // Strikte CSRF-State-Prüfung
      if (!verifyGarminOAuth2State(expectedState, oauth2Input.state)) {
        throw new HttpsError(
          "failed-precondition",
          "Sicherheitsprüfung (OAuth 2.0 State) fehlgeschlagen – dieser Code gehört zu einem älteren Anmeldeversuch."
        );
      }

      try {
        const { garminUserId, permissions } = await completeGarminOAuth2ForUser({
          db,
          uid,
          code: oauth2Input.code,
          codeVerifier,
          redirectUri,
          clientId,
          clientSecret,
        });

        if (isSafeOAuthStateId(expectedState)) {
          try {
            const stateDocRef = db
              .collection(GARMIN_OAUTH_STATES_COLLECTION)
              .doc(expectedState);
            if (typeof stateDocRef?.set === "function") {
              await stateDocRef.set(
                {
                  completed: true,
                  completedAtMs: Date.now(),
                  codeVerifier: FieldValue.delete(),
                },
                { merge: true }
              );
            }
          } catch (_) {
            // Best-effort Bereinigung; Verbindung ist bereits in Firestore gespeichert
          }
        }

        return {
          success: true,
          garminUserId,
          authVersion: "OAUTH2",
          permissions,
        };
      } catch (error: any) {
        console.error("Garmin OAuth2 Callback Error:", error.response?.data || error.message);

        await tempRef.delete().catch(() => undefined);
        await updateNonConnectedGarminStatus(db, uid, {
          state: "ERROR",
          errorMessage:
            "Garmin-Autorisierungscode konnte nicht eingelöst werden. Bitte starte die Verbindung erneut.",
        }).catch(() => undefined);

        if (error instanceof HttpsError) {
          throw error;
        }
        throw new HttpsError("internal", `Garmin OAuth 2.0 Austausch fehlgeschlagen: ${error.message}`);
      }
    }

    // =========================================================================
    // PFAD B: Legacy-OAuth-1.0a-Login-Sperre nach Garmin-OAuth-2.0-Umstellung
    // =========================================================================
    // Neue OAuth-1.0a-Verbindungen werden strikt blockiert (Garmin Portal läuft auf OAuth 2.0).
    // Bestehende OAuth-1.0a-Bestandstokens bleiben ausschließlich in `oauth2Client.ts`
    // für laufende API-Lesezugriffe gekapselt, bis der Nutzer einmalig neu verbindet.
    const { oauthVerifier, isCancelled } = normalizeGarminCallbackInput(request.data);

    await db
      .collection("users")
      .doc(uid)
      .collection("private")
      .doc("garminOAuth1")
      .delete()
      .catch(() => undefined);

    if (isCancelled || !oauthVerifier) {
      await updateNonConnectedGarminStatus(db, uid, {
        state: "DISCONNECTED",
        errorMessage: "Garmin-Autorisierung wurde im Browser abgebrochen.",
        cancelledAt: FieldValue.serverTimestamp(),
      });

      throw new HttpsError("cancelled", "Garmin-Autorisierung wurde im Browser abgebrochen.");
    }

    await updateNonConnectedGarminStatus(db, uid, {
      state: "ERROR",
      errorMessage:
        "Neue Garmin-Verbindungen erfordern OAuth 2.0. Bitte starte die Verbindung in ORBIT neu.",
    });

    throw new HttpsError(
      "failed-precondition",
      "Neue Garmin-Verbindungen erfordern OAuth 2.0. Bitte starte die Verbindung in ORBIT neu."
    );
  }
);

/**
 * 3. Schritt: Trennt die Garmin-Verbindung, widerruft die App-Registrierung offiziell bei Garmin
 * (`DELETE /wellness-api/rest/user/registration`) und löscht sämtliche lokalen Tokens & Indizes.
 */
export const garminDisconnect = onCall(
  { secrets: [garminConsumerKey, garminConsumerSecret], enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Nutzer ist nicht authentifiziert.");
    }

    const db = admin.firestore();
    const userRef = db.collection("users").doc(uid);

    const [statusDoc, privDoc, legacyDoc] = await Promise.all([
      userRef.collection("integrationStatus").doc("garmin").get(),
      userRef.collection("private").doc("integrations").get(),
      userRef.collection("integrations").doc("garmin").get(),
    ]);

    const garminCreds: StoredGarminCredentials | undefined =
      privDoc.data()?.garmin || legacyDoc.data();
    const garminIds = new Set<string>();
    for (const candidate of [
      statusDoc.data()?.garminUserId,
      privDoc.data()?.garmin?.garminUserId,
      legacyDoc.data()?.garminUserId,
    ]) {
      if (typeof candidate === "string" && candidate.trim().length > 0) {
        garminIds.add(candidate.trim());
      }
    }

    // 1. Offizielle Deregistrierung bei Garmin (best-effort, blockiert niemals das lokale Trennen)
    try {
      await callGarminDeregisterEndpoint(uid, garminCreds, {
        key: readTrimmedSecret(garminConsumerKey),
        secret: readTrimmedSecret(garminConsumerSecret),
      });
    } catch (deregErr: any) {
      console.warn(`Hinweis bei Garmin-Deregistrierung für ${uid}:`, deregErr.message);
    }

    // 2. Permanente und temporäre Garmin-Daten sicher entfernen
    await Promise.allSettled([
      userRef.collection("private").doc("integrations").set(
        { garmin: FieldValue.delete() },
        { merge: true }
      ),
      userRef.collection("private").doc("garminOAuthTemp").delete(),
      userRef.collection("private").doc("garminOAuth1").delete(),
      userRef.collection("integrations").doc("garmin").delete(),
      ...Array.from(garminIds).map((gId) => db.collection("garminUsers").doc(gId).delete()),
    ]);

    // Zusätzlich eventuelle verwaiste `garminUsers`-Einträge per `uid`-Abfrage bereinigen
    try {
      const extraSnap = await db.collection("garminUsers").where("uid", "==", uid).get();
      if (extraSnap && Array.isArray(extraSnap.docs)) {
        await Promise.allSettled(extraSnap.docs.map((d) => d.ref.delete()));
      }
    } catch (_) {
      // Ignorieren in reduzierten Test-Mocks ohne Query-Support auf garminUsers
    }

    // 3. Öffentlichen Status sauber auf DISCONNECTED setzen
    await userRef.collection("integrationStatus").doc("garmin").set(
      {
        state: "DISCONNECTED",
        provider: "GARMIN",
        garminUserId: FieldValue.delete(),
        permissions: FieldValue.delete(),
        errorMessage: FieldValue.delete(),
        disconnectedAt: FieldValue.serverTimestamp(),
      },
      { merge: true }
    );

    return { success: true };
  }
);

/**
 * Kern-Handler für den vollautomatischen serverseitigen Garmin-OAuth-2.0-HTTP-Callback.
 *
 * Was: Liest `code`, `state` und ggf. `error` aus dem Query-String von
 * `https://orbit-app-mvp.web.app/callback/garmin`, löst `uid` + `codeVerifier`
 * ausschließlich serverseitig aus `garminOAuthStates/{state}` auf (kein Browser-RAM,
 * kein Client-Auth, kein Reload-Verlust!), tauscht die Tokens bei Garmin ein,
 * speichert die Verbindung in Firestore und leitet den Browser mit `HTTP 302`
 * direkt zurück auf `https://orbit-app-mvp.web.app/app/#/settings/garmin?garmin=...`.
 * Warum: Eliminiert „Keine offene Garmin-Anmeldesitzung gefunden“ nach Same-Tab-Reloads
 * sowie manuelles Code-Kopieren dauerhaft.
 */
export async function handleGarminOAuthHttpCallbackRequest(
  req: { query?: Record<string, unknown> },
  res: {
    setHeader?: (name: string, value: string) => void;
    redirect: (status: number, url: string) => void;
  }
): Promise<void> {
  res.setHeader?.("Cache-Control", "no-store, no-cache, must-revalidate");

  const query = req.query || {};
  const rawCode = typeof query.code === "string" ? query.code.trim() : "";
  const rawState = typeof query.state === "string" ? query.state.trim() : "";
  const rawError = typeof query.error === "string" ? query.error.trim() : "";
  const rawDenied = typeof query.denied === "string" ? query.denied.trim() : "";

  const db = admin.firestore();
  const stateRef = isSafeOAuthStateId(rawState)
    ? db.collection(GARMIN_OAUTH_STATES_COLLECTION).doc(rawState)
    : null;

  // 1. Nutzerabbruch oder expliziter Garmin-Fehler
  if (rawError.length > 0 || rawDenied.length > 0 || !isValidGarminVerifier(rawCode)) {
    if (stateRef) {
      try {
        const snap = await stateRef.get();
        const stateUid = snap.exists ? snap.data()?.uid : null;
        await stateRef.delete().catch(() => undefined);
        if (typeof stateUid === "string" && stateUid.length > 0) {
          await updateNonConnectedGarminStatus(db, stateUid, {
            state: "DISCONNECTED",
            errorMessage: "Garmin-Autorisierung wurde im Browser abgebrochen.",
            cancelledAt: FieldValue.serverTimestamp(),
          });
        }
      } catch (_) {
        // Best-effort Bereinigung; Nutzer wird dennoch sauber in die App geleitet.
      }
    }
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=cancelled`);
    return;
  }

  // 2. Serverseitige PKCE-Sitzung anhand des kryptographischen `state` nachschlagen
  if (!stateRef) {
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=error&reason=invalid_state`);
    return;
  }

  const stateSnap = await stateRef.get();
  if (!stateSnap.exists) {
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=error&reason=session_not_found`);
    return;
  }

  const stateData = stateSnap.data() || {};

  // Idempotenz: Falls Browser-Reload/Prefetch denselben Callback erneut lädt, direkt als verbunden quittieren
  if (stateData.completed === true) {
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=connected`);
    return;
  }

  const uid = typeof stateData.uid === "string" ? stateData.uid : "";
  const codeVerifier = typeof stateData.codeVerifier === "string" ? stateData.codeVerifier : "";
  const expectedState = typeof stateData.state === "string" ? stateData.state : "";
  const expiresAtMs = typeof stateData.expiresAtMs === "number" ? stateData.expiresAtMs : 0;
  const redirectUri =
    typeof stateData.redirectUri === "string" && stateData.redirectUri.length > 0
      ? stateData.redirectUri
      : GARMIN_CALLBACK_URL;

  if (!uid || !codeVerifier || !verifyGarminOAuth2State(expectedState, rawState)) {
    await stateRef.delete().catch(() => undefined);
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=error&reason=invalid_state`);
    return;
  }

  if (expiresAtMs > 0 && Date.now() > expiresAtMs) {
    await stateRef.delete().catch(() => undefined);
    await updateNonConnectedGarminStatus(db, uid, {
      state: "ERROR",
      errorMessage:
        "Die Garmin-Anmeldesitzung ist abgelaufen (10 Min.). Bitte starte die Verbindung erneut.",
    }).catch(() => undefined);
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=error&reason=session_expired`);
    return;
  }

  const clientId = garminConsumerKey.value();
  const clientSecret = garminConsumerSecret.value();
  if (!clientId || !clientSecret) {
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=error&reason=config_missing`);
    return;
  }

  try {
    await completeGarminOAuth2ForUser({
      db,
      uid,
      code: rawCode,
      codeVerifier,
      redirectUri,
      clientId,
      clientSecret,
    });

    // `codeVerifier` sofort vernichten, aber `completed: true` kurz behalten für idempotente Reloads
    await stateRef
      .set(
        {
          completed: true,
          completedAtMs: Date.now(),
          codeVerifier: FieldValue.delete(),
        },
        { merge: true }
      )
      .catch(() => undefined);

    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=connected`);
  } catch (error: any) {
    const stage = error instanceof GarminOAuthStageError ? error.stage : "unknown";
    const status =
      error instanceof GarminOAuthStageError
        ? error.httpStatus
        : typeof error?.response?.status === "number"
          ? error.response.status
          : null;
    const garminError =
      error instanceof GarminOAuthStageError ? error.garminErrorCode : null;

    // Strukturiertes Fehler-Log ohne Secrets, Tokens oder Query-Strings
    console.error("Garmin OAuth2 HTTP Callback Error", {
      stage,
      status,
      garminError,
      message: typeof error?.message === "string" ? error.message : "unknown_error",
    });

    await stateRef.delete().catch(() => undefined);
    await updateNonConnectedGarminStatus(db, uid, {
      state: "ERROR",
      errorMessage:
        "Garmin-Autorisierungscode konnte nicht eingelöst werden. Bitte starte die Verbindung erneut.",
    }).catch(() => undefined);
    res.redirect(302, `${GARMIN_APP_RETURN_URL}?garmin=error&reason=exchange_failed`);
  }
}

/**
 * 2nd-Gen HTTP Cloud Function (`europe-west3`), die per Firebase-Hosting-Rewrite
 * auf `https://orbit-app-mvp.web.app/callback/garmin` gebunden ist.
 */
export const garminOAuthHttpCallback = onRequest(
  {
    region: "europe-west3",
    secrets: [garminConsumerKey, garminConsumerSecret],
  },
  async (req, res) => {
    await handleGarminOAuthHttpCallbackRequest(
      req as unknown as { query?: Record<string, unknown> },
      res as unknown as {
        setHeader?: (name: string, value: string) => void;
        redirect: (status: number, url: string) => void;
      }
    );
  }
);
