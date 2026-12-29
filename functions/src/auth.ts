/**
 * @file auth.ts
 * @description Authentifizierungs- und DSGVO-Cloud Functions für ORBIT (europe-west3).
 * Verwaltet initiale Rollenzuweisungen (Athlet/Coach), vollständige Kontolöschungen
 * gemäß Art. 17 DSGVO ("Recht auf Vergessenwerden") sowie Datenexporte nach Art. 20 DSGVO.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import {
  garminConsumerKey,
  garminConsumerSecret,
} from "./import/garmin/backfill";
import {
  callGarminDeregisterEndpoint,
  hasValidGarminCredentials,
} from "./import/garmin/oauth2Client";
import { claimCoachInvitesForAthlete } from "./coach";

if (!admin.apps.length) {
  admin.initializeApp();
}

/**
 * Weist einem frisch registrierten Nutzer seine initiale Rolle (ATHLETE oder TRAINER) zu
 * und legt das initiale Nutzerdokument inklusive Profil, Einheiten, Benachrichtigungseinstellungen
 * und Schwellenwerthistorie in Firestore an.
 *
 * @throws {HttpsError} unauthenticated - Wenn der Nutzer nicht angemeldet ist.
 * @throws {HttpsError} invalid-argument - Bei ungültiger Rolle.
 * @throws {HttpsError} already-exists - Wenn bereits eine Rolle hinterlegt wurde.
 */
export const setInitialRole = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "User must be logged in.");
  }

  const { role, profile, consents, thresholds, settings } = request.data;
  
  if (role !== "ATHLETE" && role !== "TRAINER") {
    throw new HttpsError("invalid-argument", "Invalid role specified.");
  }

  const userRef = admin.firestore().collection("users").doc(uid);
  const userDoc = await userRef.get();

  if (userDoc.exists) {
    const data = userDoc.data();
    if (data?.role) {
      throw new HttpsError("already-exists", "Role is already set.");
    }
  }

  const batch = admin.firestore().batch();
  
  // Set custom claims
  await admin.auth().setCustomUserClaims(uid, { role });

  const now = admin.firestore.FieldValue.serverTimestamp();
  let normalizedEmail =
    typeof request.auth?.token.email === "string"
      ? request.auth.token.email.trim().toLowerCase()
      : "";
  if (!normalizedEmail) {
    try {
      const authRecord = await admin.auth().getUser(uid);
      normalizedEmail = (authRecord.email || "").trim().toLowerCase();
    } catch (_) {
      // Optional in isolierten Unit-Tests ohne Auth-Backend
    }
  }

  const allowedExperienceLevels = new Set(["beginner", "advanced", "expert"]);
  const rawExpLevel =
    typeof settings?.experienceLevel === "string"
      ? settings.experienceLevel.trim().toLowerCase()
      : "";
  const normalizedExperienceLevel = allowedExperienceLevels.has(rawExpLevel)
    ? rawExpLevel
    : "beginner";

  const allowedCoachModes = new Set(["simpleDownload", "fullAnalysis"]);
  const rawCoachMode =
    typeof settings?.coachMode === "string" ? settings.coachMode.trim() : "";
  const normalizedCoachMode = allowedCoachModes.has(rawCoachMode)
    ? rawCoachMode
    : "fullAnalysis";

  const allowedThemeModes = new Set(["system", "light", "dark"]);
  const rawThemeMode =
    typeof settings?.themeMode === "string" ? settings.themeMode.trim() : "";
  const normalizedThemeMode = allowedThemeModes.has(rawThemeMode)
    ? rawThemeMode
    : "system";

  const normalizedCountryCode =
    typeof settings?.countryCode === "string" &&
    /^[A-Za-z]{2}$/.test(settings.countryCode.trim())
      ? settings.countryCode.trim().toUpperCase()
      : "DE";

  batch.set(userRef, {
    uid,
    ...(normalizedEmail ? { email: normalizedEmail } : {}),
    createdAt: now,
    role,
    onboardingCompleted: true,
    trainerVerified: false,
    coachId: null,
    ...(role === "TRAINER" ? { coachMode: normalizedCoachMode } : {}),
    profile: {
      ...profile,
      timezone: profile?.timezone || "Europe/Berlin",
    },
    settings: {
      units: settings?.units === "imperial" ? "imperial" : "metric",
      language: settings?.language === "en" ? "en" : "de",
      countryCode: normalizedCountryCode,
      themeMode: normalizedThemeMode,
      experienceLevel: normalizedExperienceLevel,
      ...(role === "TRAINER" ? { coachMode: normalizedCoachMode } : {}),
      notifications: {
        chat: true,
        newPlannedWorkout: true,
        dailyReminder: false,
        newActivity: true,
        weeklySummary: true,
      },
    },
    consents: {
      healthData: consents?.healthData || null,
      privacyVersion: consents?.privacyVersion || "v1",
      termsVersion: consents?.termsVersion || "v1",
    },
  }, { merge: true });

  // Revisionssicheres, unveränderliches Art.-7-/Art.-9-DSGVO-Einwilligungsprotokoll anlegen
  if (consents?.healthData) {
    const consentDocRef = userRef
      .collection("consents")
      .doc(`registration_${Date.now()}`);
    batch.set(consentDocRef, {
      type: "GDPR_ART9_HEALTH_AND_TERMS",
      version:
        typeof consents?.healthData?.version === "string"
          ? consents.healthData.version
          : (typeof consents?.privacyVersion === "string"
            ? consents.privacyVersion
            : "v2.0"),
      granted: true,
      accepted: true,
      consentGiven: true,
      source: "REGISTRATION",
      createdAt: now,
    });
  }

  if (thresholds && typeof thresholds === "object" && !thresholds.autoEstimate) {
    const thresholdDocRef = userRef.collection("thresholdHistory").doc("initial");
    const todayIso = new Date().toISOString().split("T")[0];
    batch.set(thresholdDocRef, {
      effectiveFrom: todayIso,
      ...(typeof thresholds.restingHrBpm === "number" ? { restingHrBpm: thresholds.restingHrBpm } : {}),
      ...(typeof thresholds.maxHrBpm === "number" ? { maxHrBpm: thresholds.maxHrBpm } : {}),
      ...(typeof thresholds.ftpW === "number" ? { ftpW: thresholds.ftpW } : {}),
      ...(typeof thresholds.runThresholdPaceSecPerKm === "number"
        ? { runThresholdPaceSecPerKm: thresholds.runThresholdPaceSecPerKm }
        : {}),
      ...(typeof thresholds.swimCssSecPer100m === "number"
        ? { swimCssSecPer100m: thresholds.swimCssSecPer100m }
        : {}),
      source: "MANUAL",
      createdAt: now,
    });
  }

  await batch.commit();

  // Offene E-Mail-Einladungen von Coaches automatisch als PENDING-Anfrage übernehmen
  if (role === "ATHLETE" && normalizedEmail) {
    try {
      await claimCoachInvitesForAthlete(admin.firestore(), uid, normalizedEmail);
    } catch (_) {
      // Einladungs-Übernahme darf die Registrierung niemals blockieren
    }
  }

  return { success: true };
});

/** Maximale Anzahl Schreiboperationen pro Firestore-WriteBatch (sicher unter 500er-Limit). */
export const FIRESTORE_BATCH_CHUNK_SIZE = 400;

/**
 * Hilfsfunktion: Löscht alle Dokumente einer Firestore-Query paginiert in
 * Batches von maximal 400 Schreiboperationen (innerhalb des 500er-Limits, OOM-sicher).
 */
async function deleteQueryInBatches(
  db: admin.firestore.Firestore,
  query: admin.firestore.Query
): Promise<number> {
  let deleted = 0;

  // eslint-disable-next-line no-constant-condition
  while (true) {
    const snapshot = await query.limit(FIRESTORE_BATCH_CHUNK_SIZE).get();
    if (snapshot.empty) break;

    const batch = db.batch();
    for (const doc of snapshot.docs) {
      batch.delete(doc.ref);
    }
    await batch.commit();
    deleted += snapshot.docs.length;

    if (snapshot.docs.length < FIRESTORE_BATCH_CHUNK_SIZE) break;
  }
  return deleted;
}

/**
 * Hilfsfunktion: Führt eine beliebige Liste von Firestore-Batch-Operationen (Delete/Update)
 * sicher in 400er-Chunks aus, damit auch große Coach-Kader (> 250 Athleten) niemals am
 * 500-Operationen-Limit scheitern.
 */
async function commitBatchOpsInChunks(
  db: admin.firestore.Firestore,
  ops: Array<(batch: admin.firestore.WriteBatch) => void>
): Promise<number> {
  if (ops.length === 0) return 0;
  let batchesCommitted = 0;
  for (let i = 0; i < ops.length; i += FIRESTORE_BATCH_CHUNK_SIZE) {
    const batch = db.batch();
    for (const applyOp of ops.slice(i, i + FIRESTORE_BATCH_CHUNK_SIZE)) {
      applyOp(batch);
    }
    await batch.commit();
    batchesCommitted++;
  }
  return batchesCommitted;
}

/**
 * Hilfsfunktion: Liest eine Firestore-Query paginiert in 400er-Chunks aus (Art. 20 DSGVO),
 * damit große Konten nicht an Speicher- oder Einzelabfrage-Limits scheitern.
 */
async function fetchQueryPaginated(
  baseQuery: admin.firestore.Query,
  maxDocs = 5000
): Promise<admin.firestore.QueryDocumentSnapshot[]> {
  const results: admin.firestore.QueryDocumentSnapshot[] = [];
  let lastDoc: admin.firestore.QueryDocumentSnapshot | null = null;

  while (results.length < maxDocs) {
    const remaining = maxDocs - results.length;
    const pageSize = Math.min(FIRESTORE_BATCH_CHUNK_SIZE, remaining);
    let q = baseQuery.limit(pageSize);
    if (lastDoc) {
      q = q.startAfter(lastDoc);
    }
    const snap = await q.get();
    if (snap.empty) break;

    results.push(...snap.docs);
    if (snap.docs.length < pageSize) break;
    lastDoc = snap.docs[snap.docs.length - 1];
  }

  return results;
}

/**
 * Führt bei bestehender Garmin-Connect-Verknüpfung die offizielle API-Deregistrierung
 * durch und bereinigt alle zugehörigen Token- und Index-Dokumente vor der Kontolöschung.
 * Externe API-Fehler werden protokolliert, blockieren aber niemals die DSGVO-Löschung.
 *
 * @param db - Firestore-Instanz.
 * @param uid - Firebase-UID des zu löschenden Nutzers.
 * @param consumerCreds - Optionaler Test-Override für Consumer Key/Secret.
 */
export async function deregisterGarminUserIfConnected(
  db: admin.firestore.Firestore,
  uid: string,
  consumerCreds?: { key?: string; secret?: string }
): Promise<{ attemptedApiDeregister: boolean; deletedGarminIds: string[] }> {
  const userRef = db.collection("users").doc(uid);
  const privateIntegrationsRef = userRef.collection("private").doc("integrations");
  const statusRef = userRef.collection("integrationStatus").doc("garmin");
  const legacyIntegrationRef = userRef.collection("integrations").doc("garmin");

  const [privateSnap, statusSnap, legacySnap] = await Promise.all([
    privateIntegrationsRef.get(),
    statusRef.get(),
    legacyIntegrationRef.get(),
  ]);

  const privateGarmin = privateSnap.data()?.garmin;
  const legacyData = legacySnap.data();
  const statusData = statusSnap.data();

  const combinedCreds = privateGarmin || legacyData;

  const garminIds = new Set<string>();
  for (const candidate of [
    privateGarmin?.garminUserId,
    statusData?.garminUserId,
    legacyData?.garminUserId,
  ]) {
    if (typeof candidate === "string" && candidate.trim().length > 0) {
      garminIds.add(candidate.trim());
    }
  }

  let attemptedApiDeregister = false;
  if (hasValidGarminCredentials(combinedCreds)) {
    attemptedApiDeregister = true;
    try {
      const key = consumerCreds?.key ?? garminConsumerKey.value();
      const secret = consumerCreds?.secret ?? garminConsumerSecret.value();
      if (key && secret) {
        await callGarminDeregisterEndpoint(uid, combinedCreds, { key, secret });
      }
    } catch (garminErr) {
      // Externer Garmin-Fehler darf das Recht auf Löschung (Art. 17 DSGVO) nie blockieren
      console.warn(
        `Garmin deregistration warning for uid ${uid}:`,
        garminErr
      );
    }
  }

  // Alle gefundenen garminUsers-Mappings sowie Token-/Integrations-Dokumente löschen
  const cleanupOps: Array<Promise<unknown>> = [
    deleteQueryInBatches(db, db.collection("garminUsers").where("uid", "==", uid)),
    userRef.collection("private").doc("garminOAuthTemp").delete().catch(() => undefined),
    userRef.collection("private").doc("garminOAuth1").delete().catch(() => undefined),
  ];
  for (const gId of garminIds) {
    cleanupOps.push(db.collection("garminUsers").doc(gId).delete());
  }
  if (legacySnap.exists) {
    cleanupOps.push(legacyIntegrationRef.delete());
  }
  if (statusSnap.exists) {
    cleanupOps.push(statusRef.delete());
  }
  if (privateSnap.exists) {
    cleanupOps.push(
      privateIntegrationsRef.update({
        garmin: admin.firestore.FieldValue.delete(),
      })
    );
  }
  await Promise.allSettled(cleanupOps);

  return {
    attemptedApiDeregister,
    deletedGarminIds: Array.from(garminIds),
  };
}

/**
 * Führt die vollständige und DSGVO-konforme Löschung des Nutzerkontos durch (Art. 17 DSGVO).
 * Bereinigt rückstandslos:
 * 1. Aktive Garmin-Connect-Verknüpfung (offizielle Garmin-Deregistrierung im `try/catch`,
 *    `garminUsers`, `users/{uid}/integrations/garmin`, `integrationStatus/garmin` & Tokens).
 * 2. Alle `coachLinks` (als Athlet und als Coach) inkl. `authorizedCoachIds` & `coachId`
 *    auf ehemals verbundenen Athletenprofilen sowie `coachDashboard`-Einträge.
 * 3. Alle Einladungscodes (`invites`) des Coaches.
 * 4. Top-Level-Collections (`activities`, `plannedWorkouts`, `chats`, `garminUsers`).
 * 5. Das Nutzerdokument `users/{uid}` inkl. aller Subcollections (`db.recursiveDelete`).
 * 6. Alle Cloud-Storage-Dateien unter `users/{uid}/` (`rawActivities/`, `fit/`, `streams/`, `avatars/`).
 * 7. Den Firebase-Authentication-Account (`admin.auth().deleteUser(uid)`).
 *
 * @throws {HttpsError} unauthenticated - Wenn die Anfrage nicht authentifiziert ist.
 */
/**
 * Kern-Implementierung der DSGVO-Art.-17-Kontolöschung (exportiert für Emulator-E2E-Tests).
 * Löscht sämtliche Nutzerdaten in 400er-Chunks inkl. `webhookEvents`, `mail`,
 * E-Mail-basierter `coachInvites`, `contactRequests`, aller Subcollections und Storage-Dateien.
 */
export async function executeAccountDeletion(
  db: admin.firestore.Firestore,
  uid: string,
  options?: {
    userEmail?: string;
    skipAuthDelete?: boolean;
    skipStorageDelete?: boolean;
  }
): Promise<{ success: boolean; batchesCommitted: number }> {
  const userRef = db.collection("users").doc(uid);

  // Normalisierte E-Mail für E-Mail-basierte Collections (`mail`, `coachInvites`, `contactRequests`) ermitteln
  let normalizedEmail = (options?.userEmail || "").trim().toLowerCase();
  if (!normalizedEmail) {
    try {
      const uSnap = await userRef.get();
      const rawMail = uSnap.data()?.email;
      if (typeof rawMail === "string") {
        normalizedEmail = rawMail.trim().toLowerCase();
      }
    } catch (_) {
      // Optional
    }
  }
  if (!normalizedEmail && !options?.skipAuthDelete) {
    try {
      const authRecord = await admin.auth().getUser(uid);
      normalizedEmail = (authRecord.email || "").trim().toLowerCase();
    } catch (_) {
      // Optional
    }
  }

  // 0. Garmin Connect deregistrieren & Token-/Index-Dokumente bereinigen
  const garminCleanup = await deregisterGarminUserIfConnected(db, uid);

  // 1. Alle Coach-Athleten-Verknüpfungen bereinigen (400er-Chunks gegen 500-Ops-Limit bei großen Kadern)
  const [athleteLinksDocs, coachLinksDocs] = await Promise.all([
    fetchQueryPaginated(db.collection("coachLinks").where("athleteId", "==", uid), 10000),
    fetchQueryPaginated(db.collection("coachLinks").where("coachId", "==", uid), 10000),
  ]);

  const linkCleanupOps: Array<(batch: admin.firestore.WriteBatch) => void> = [];
  // Falls der Nutzer Athlet war, seinen Eintrag aus dem Dashboard der Coaches entfernen
  for (const linkDoc of athleteLinksDocs) {
    const coachId = linkDoc.data()?.coachId;
    if (typeof coachId === "string" && coachId.length > 0) {
      linkCleanupOps.push((b) =>
        b.delete(db.collection("coachDashboard").doc(coachId).collection("athletes").doc(uid))
      );
    }
    linkCleanupOps.push((b) => b.delete(linkDoc.ref));
  }

  // Falls der Nutzer Coach war, authorizedCoachIds & coachId bei seinen Athleten bereinigen
  for (const linkDoc of coachLinksDocs) {
    const athleteId = linkDoc.data()?.athleteId;
    if (typeof athleteId === "string" && athleteId.length > 0) {
      const athleteRef = db.collection("users").doc(athleteId);
      const athleteSnap = await athleteRef.get();
      if (athleteSnap.exists) {
        const updatePayload: Record<string, any> = {
          authorizedCoachIds: admin.firestore.FieldValue.arrayRemove(uid),
        };
        if (athleteSnap.data()?.coachId === uid) {
          updatePayload.coachId = admin.firestore.FieldValue.delete();
        }
        linkCleanupOps.push((b) => b.update(athleteRef, updatePayload));
      }
    }
    linkCleanupOps.push((b) => b.delete(linkDoc.ref));
  }
  const batchesCommitted = await commitBatchOpsInChunks(db, linkCleanupOps);

  // 2. Eigene Coach-Einladungen (UID- & E-Mail-basiert), Mail-Queue, Kontaktanfragen, Webhook-Events & Dashboard löschen
  const topLevelCleanupTasks: Array<Promise<unknown>> = [
    deleteQueryInBatches(db, db.collection("invites").where("coachId", "==", uid)),
    deleteQueryInBatches(db, db.collection("coachInvites").where("coachId", "==", uid)),
    deleteQueryInBatches(db, db.collection("coachInvites").where("athleteId", "==", uid)),
    deleteQueryInBatches(db, db.collection("webhookEvents").where("uid", "==", uid)),
    deleteQueryInBatches(db, db.collection("webhookEvents").where("userId", "==", uid)),
    db.recursiveDelete(db.collection("coachDashboard").doc(uid)),
  ];

  // Garmin-ID-bezogene Webhook-Events ebenfalls bereinigen
  for (const gId of garminCleanup.deletedGarminIds) {
    topLevelCleanupTasks.push(
      deleteQueryInBatches(db, db.collection("webhookEvents").where("garminUserId", "==", gId))
    );
  }

  // E-Mail-basierte Collections (`coachInvites`, `mail`, `contactRequests`, `betaWaitlist`)
  if (normalizedEmail) {
    topLevelCleanupTasks.push(
      deleteQueryInBatches(
        db,
        db.collection("coachInvites").where("athleteEmail", "==", normalizedEmail)
      ),
      deleteQueryInBatches(
        db,
        db.collection("mail").where("to", "array-contains", normalizedEmail)
      ),
      deleteQueryInBatches(
        db,
        db.collection("contactRequests").where("email", "==", normalizedEmail)
      ),
      deleteQueryInBatches(
        db,
        db.collection("betaWaitlist").where("email", "==", normalizedEmail)
      )
    );
  }
  await Promise.all(topLevelCleanupTasks);

  // Etwaige Einladungscode-Verwendungen (`invites.usedBy`) in 400er-Chunks bereinigen
  try {
    const redeemedInvites = await fetchQueryPaginated(
      db.collection("invites").where("usedBy", "array-contains", uid)
    );
    await commitBatchOpsInChunks(
      db,
      redeemedInvites.map((invDoc) => (b) =>
        b.update(invDoc.ref, { usedBy: admin.firestore.FieldValue.arrayRemove(uid) })
      )
    );
  } catch (_) {
    // Optionale Bereinigung blockiert niemals die Kontolöschung
  }

  // 3. Top-Level Aktivitäten (inkl. Kommentar-Subcollections), geplante Trainings, Trainings-Vorlagen, Chats & Feedback bereinigen
  const [userActivitiesDocs, athletePlannedDocs, coachPlannedDocs] = await Promise.all([
    fetchQueryPaginated(db.collection("activities").where("athleteId", "==", uid), 10000),
    fetchQueryPaginated(db.collection("plannedWorkouts").where("athleteId", "==", uid), 10000),
    fetchQueryPaginated(db.collection("plannedWorkouts").where("coachId", "==", uid), 10000),
  ]);
  for (const actDoc of userActivitiesDocs) {
    await db.recursiveDelete(actDoc.ref);
  }
  const plannedDeleteIds = new Set<string>();
  for (const pwDoc of [...athletePlannedDocs, ...coachPlannedDocs]) {
    if (!plannedDeleteIds.has(pwDoc.id)) {
      plannedDeleteIds.add(pwDoc.id);
      await db.recursiveDelete(pwDoc.ref);
    }
  }

  await Promise.all([
    deleteQueryInBatches(db, db.collection("workoutTemplates").where("ownerId", "==", uid)),
    deleteQueryInBatches(db, db.collection("garminUsers").where("uid", "==", uid)),
    deleteQueryInBatches(db, db.collection("betaFeedback").where("userId", "==", uid)),
    deleteQueryInBatches(db, db.collection("beta_feedback").where("userId", "==", uid)),
  ]);

  // Eigene Kommentare an fremden Einheiten (z. B. Coach-Kommentare) DSGVO-konform entfernen (Art. 17)
  try {
    await deleteQueryInBatches(
      db,
      db.collectionGroup("comments").where("authorId", "==", uid)
    );
  } catch (_) {
    // Optionale CollectionGroup-Bereinigung blockiert niemals die Kontolöschung
  }

  const [chatsAsAthlete, chatsAsCoach] = await Promise.all([
    fetchQueryPaginated(db.collection("chats").where("athleteId", "==", uid)),
    fetchQueryPaginated(db.collection("chats").where("coachId", "==", uid)),
  ]);
  const deletedChatIds: string[] = [];
  for (const chatDoc of [...chatsAsAthlete, ...chatsAsCoach]) {
    if (!deletedChatIds.includes(chatDoc.id)) {
      deletedChatIds.push(chatDoc.id);
      await db.recursiveDelete(chatDoc.ref);
    }
  }

  // 4. Nutzerdokument inklusive aller Subcollections rekursiv löschen
  await db.recursiveDelete(userRef);

  // 5. Sämtliche Storage-Dateien unter users/{uid}/, betaFeedback/{uid}/ & zugehörigen chats/{chatId}/ löschen
  if (!options?.skipStorageDelete) {
    try {
      const bucket = admin.storage().bucket();
      const prefixes = [
        `users/${uid}/`,
        `betaFeedback/${uid}/`,
        ...deletedChatIds.map((cId) => `chats/${cId}/`),
      ];
      await Promise.allSettled(
        prefixes.map((prefix) => bucket.deleteFiles({ prefix, force: true }))
      );
    } catch (storageErr) {
      // Protokollieren ohne die Auth-Löschung zu blockieren, falls Bucket-Ordner leer ist
      console.warn(`Storage cleanup warning for users/${uid}/:`, storageErr);
    }
  }

  // 6. Abschließend den Firebase-Auth-Account löschen
  if (!options?.skipAuthDelete) {
    await admin.auth().deleteUser(uid);
  }

  return { success: true, batchesCommitted };
}

export const deleteAccount = onCall(
  {
    secrets: [garminConsumerKey, garminConsumerSecret],
    memory: "512MiB",
    timeoutSeconds: 300,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "User must be logged in.");
    }
    const tokenEmail =
      typeof request.auth?.token.email === "string"
        ? request.auth.token.email
        : undefined;
    const res = await executeAccountDeletion(admin.firestore(), uid, {
      userEmail: tokenEmail,
    });
    return { success: res.success };
  }
);

/**
 * Bereinigt beliebige Export-Objekte rekursiv für die maschinenlesbare Ausgabe
 * gemäß Art. 20 DSGVO: entfernt vertrauliche Server-/OAuth-Secrets (z. B. Garmin
 * `oauthTokenSecret` / `accessTokenSecret` / `refreshToken`) und wandelt
 * Firestore-Timestamps in standardisierte ISO-8601-Zeitstempel um.
 */
export function sanitizeExportValue(value: unknown): unknown {
  const blockedKeys = new Set([
    "oauthtoken",
    "oauthtokensecret",
    "accesstoken",
    "accesstokensecret",
    "refreshtoken",
    "codeverifier",
    "code_verifier",
    "clientsecret",
    "tokensecret",
    "consumersecret",
    "garminsecrets",
    "passwordhash",
    "private",
  ]);

  if (value === null || value === undefined) {
    return value;
  }
  if (
    typeof (value as { toDate?: () => Date }).toDate === "function"
  ) {
    return (value as { toDate: () => Date }).toDate().toISOString();
  }
  if (Array.isArray(value)) {
    return value.map((item) => sanitizeExportValue(item));
  }
  if (typeof value === "object") {
    const cleanObj: Record<string, unknown> = {};
    for (const [key, entryVal] of Object.entries(value as Record<string, unknown>)) {
      if (blockedKeys.has(key.toLowerCase())) {
        continue;
      }
      cleanObj[key] = sanitizeExportValue(entryVal);
    }
    return cleanObj;
  }
  return value;
}

/**
 * Kern-Implementierung des vollständigen, paginierten Art.-20-Datenexports
 * (exportiert für Emulator-E2E-Tests). Umfasst sämtliche Nutzer-Collections inkl.
 * `races`, `aggregates`, `bests`, `thresholdProposals`, `devices` & `betaFeedback`
 * — garantiert ohne Server-/OAuth-Secrets.
 */
export async function executeAccountExport(
  db: admin.firestore.Firestore,
  uid: string
): Promise<Record<string, unknown>> {
  const userRef = db.collection("users").doc(uid);
  const [
    userDoc,
    dailyMetricsDocs,
    thresholdDocs,
    diagnosticsDocs,
    importJobsDocs,
    consentsDocs,
    notificationsDocs,
    racesDocs,
    aggregatesDocs,
    bestsDocs,
    thresholdProposalsDocs,
    devicesDocs,
    activitiesDocs,
    athleteLinksDocs,
    coachLinksDocs,
    workoutTemplatesDocs,
    athletePlannedDocs,
    coachPlannedDocs,
    athleteChatsDocs,
    coachChatsDocs,
    betaFeedbackDocs,
    legacyBetaFeedbackDocs,
  ] = await Promise.all([
    userRef.get(),
    fetchQueryPaginated(userRef.collection("dailyMetrics")),
    fetchQueryPaginated(userRef.collection("thresholdHistory")),
    fetchQueryPaginated(userRef.collection("diagnostics")),
    fetchQueryPaginated(userRef.collection("importJobs")),
    fetchQueryPaginated(userRef.collection("consents")),
    fetchQueryPaginated(userRef.collection("notifications"), 1000),
    fetchQueryPaginated(userRef.collection("races")),
    fetchQueryPaginated(userRef.collection("aggregates")),
    fetchQueryPaginated(userRef.collection("bests")),
    fetchQueryPaginated(userRef.collection("thresholdProposals")),
    fetchQueryPaginated(userRef.collection("devices")),
    fetchQueryPaginated(db.collection("activities").where("athleteId", "==", uid), 2000),
    fetchQueryPaginated(db.collection("coachLinks").where("athleteId", "==", uid)),
    fetchQueryPaginated(db.collection("coachLinks").where("coachId", "==", uid)),
    fetchQueryPaginated(db.collection("workoutTemplates").where("ownerId", "==", uid), 1000),
    fetchQueryPaginated(db.collection("plannedWorkouts").where("athleteId", "==", uid), 2000),
    fetchQueryPaginated(db.collection("plannedWorkouts").where("coachId", "==", uid), 2000),
    fetchQueryPaginated(db.collection("chats").where("athleteId", "==", uid), 200),
    fetchQueryPaginated(db.collection("chats").where("coachId", "==", uid), 200),
    fetchQueryPaginated(db.collection("betaFeedback").where("userId", "==", uid)),
    fetchQueryPaginated(db.collection("beta_feedback").where("userId", "==", uid)),
  ]);

  const toRecord = (docs: admin.firestore.QueryDocumentSnapshot[]) => {
    const out: Record<string, unknown> = {};
    for (const doc of docs) {
      out[doc.id] = sanitizeExportValue(doc.data());
    }
    return out;
  };
  const toList = (docs: admin.firestore.QueryDocumentSnapshot[]) =>
    docs.map((doc) => sanitizeExportValue({ id: doc.id, ...doc.data() }));

  const dailyMetrics = toRecord(dailyMetricsDocs);
  const thresholdHistory = toRecord(thresholdDocs);
  const diagnostics = toRecord(diagnosticsDocs);
  const importJobs = toRecord(importJobsDocs);
  const consents = toRecord(consentsDocs);
  const aggregates = toRecord(aggregatesDocs);
  const bests = toRecord(bestsDocs);

  const races = toList(racesDocs);
  const thresholdProposals = toList(thresholdProposalsDocs);
  const devices = toList(devicesDocs);
  const activities = toList(activitiesDocs);
  const coachLinks = toList([...athleteLinksDocs, ...coachLinksDocs]);
  const workoutTemplates = toList(workoutTemplatesDocs);
  const notifications = toList(notificationsDocs);
  const betaFeedback = toList([...betaFeedbackDocs, ...legacyBetaFeedbackDocs]);

  // Geplante Trainingseinheiten als Athlet oder Coach (dedupliziert nach ID)
  const plannedMap = new Map<string, unknown>();
  for (const doc of [...athletePlannedDocs, ...coachPlannedDocs]) {
    plannedMap.set(doc.id, sanitizeExportValue({ id: doc.id, ...doc.data() }));
  }
  const plannedWorkouts = Array.from(plannedMap.values());

  // 1:1-Chats inklusive Nachrichten des Nutzers parallel laden
  const chatMap = new Map<string, FirebaseFirestore.QueryDocumentSnapshot>();
  for (const chatDoc of [...athleteChatsDocs, ...coachChatsDocs]) {
    chatMap.set(chatDoc.id, chatDoc);
  }
  const chats = await Promise.all(
    Array.from(chatMap.values()).map(async (chatDoc) => {
      const messagesDocs = await fetchQueryPaginated(
        chatDoc.ref.collection("messages").orderBy("createdAt", "desc"),
        1000
      );
      return sanitizeExportValue({
        id: chatDoc.id,
        ...chatDoc.data(),
        messages: messagesDocs.map((m) => ({ id: m.id, ...m.data() })),
      });
    })
  );

  // Eigene Trainings-Kommentare (Phase 2.6, Art. 20 DSGVO)
  let comments: unknown[] = [];
  try {
    const commentsDocs = await fetchQueryPaginated(
      db.collectionGroup("comments").where("authorId", "==", uid),
      1000
    );
    comments = commentsDocs.map((doc) =>
      sanitizeExportValue({
        id: doc.id,
        path: doc.ref.path,
        ...doc.data(),
      })
    );
  } catch (_) {
    // Fallback, falls CollectionGroup-Abfrage in einer Testumgebung nicht indiziert ist
  }

  return {
    exportedAt: new Date().toISOString(),
    userData: sanitizeExportValue(userDoc.data() || {}),
    activities,
    plannedWorkouts,
    workoutTemplates,
    chats,
    comments,
    notifications,
    coachLinks,
    consents,
    dailyMetrics,
    thresholdHistory,
    diagnostics,
    importJobs,
    races,
    aggregates,
    bests,
    thresholdProposals,
    devices,
    betaFeedback,
  };
}

/**
 * Erstellt einen vollständigen maschinenlesbaren Datenexport des Nutzers
 * gemäß Art. 20 DSGVO ("Recht auf Datenübertragbarkeit").
 *
 * @throws {HttpsError} unauthenticated - Wenn die Anfrage nicht authentifiziert ist.
 */
export const exportAccount = onCall(
  { memory: "512MiB", timeoutSeconds: 120 },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "User must be logged in.");
    }
    return await executeAccountExport(admin.firestore(), uid);
  }
);

/**
 * Setzt den E-Mail-Verifizierungsstatus eines Beta-Nutzers über das Admin SDK
 * direkt auf `true`, damit Login und Onboarding ohne E-Mail-Loop funktionieren.
 *
 * @param uid - Die Firebase Auth UID des Testnutzers.
 */
export async function verifyBetaUserEmail(uid: string): Promise<void> {
  await admin.auth().updateUser(uid, {
    emailVerified: true,
  });
}


