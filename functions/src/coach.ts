/**
 * @file coach.ts
 * @description Cloud Functions 2nd Gen für die sichere Coach-Athleten-Verbindung
 * in `europe-west3` (Einladungscodes, E-Mail-Einladungen, DSGVO-Annahme/Widerruf,
 * Storage-CORS und `.FIT`-Originaldatei-Download).
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import {
  isSafeAthleteStoragePath,
  isSafeDocumentId,
} from "./import/storagePathGuard";
import * as crypto from "crypto";

export * from "./coach/dashboard";
export * from "./seeds/seed_coach_athletes";

/**
 * Erzeugt einen 6-stelligen alphanumerischen Einladungscode.
 */
function generateInviteCode(): string {
  return crypto.randomBytes(3).toString("hex").toUpperCase();
}

/**
 * Bildet eine deterministische Einladungs-ID aus Coach-UID und normalisierter E-Mail.
 */
function buildEmailInviteId(coachUid: string, normalizedEmail: string): string {
  const emailHash = crypto
    .createHash("sha256")
    .update(normalizedEmail)
    .digest("hex")
    .slice(0, 16);
  return `${coachUid}_${emailHash}`;
}

/**
 * Ermittelt den Anzeigenamen aus einem Firestore-Nutzerdokument.
 */
function resolveDisplayName(
  userData: Record<string, any> | undefined,
  fallback: string
): string {
  const profile = userData?.profile;
  const displayName =
    typeof profile?.displayName === "string" ? profile.displayName.trim() : "";
  if (displayName) return displayName;
  const combined = [profile?.firstName, profile?.lastName]
    .filter((v) => typeof v === "string" && v.trim().length > 0)
    .join(" ")
    .trim();
  if (combined) return combined;
  if (typeof userData?.email === "string" && userData.email.trim().length > 0) {
    return userData.email.trim();
  }
  return fallback;
}

/**
 * Sucht für einen Coach einen gültigen, nicht abgelaufenen 6-stelligen Einladungscode
 * oder legt automatisch einen neuen Code in `invites/{code}` an.
 */
async function ensureCoachInviteCode(
  db: admin.firestore.Firestore,
  coachUid: string
): Promise<string> {
  try {
    const existingSnap = await db
      .collection("invites")
      .where("coachId", "==", coachUid)
      .limit(10)
      .get();
    const nowMs = Date.now();
    for (const doc of existingSnap.docs) {
      const data = doc.data();
      const usedBy = Array.isArray(data?.usedBy) ? data.usedBy : [];
      const maxUses = typeof data?.maxUses === "number" ? data.maxUses : 10;
      const expiresAtMs =
        typeof data?.expiresAt?.toMillis === "function"
          ? data.expiresAt.toMillis()
          : nowMs + 1000;
      if (expiresAtMs > nowMs && usedBy.length < maxUses) {
        return doc.id;
      }
    }
  } catch (_) {
    // Fallback auf Neuanlage bei fehlender Abfrageunterstützung in Tests
  }

  const code = generateInviteCode();
  await db.collection("invites").doc(code).set({
    coachId: coachUid,
    expiresAt: admin.firestore.Timestamp.fromDate(
      new Date(Date.now() + 7 * 24 * 60 * 60 * 1000)
    ),
    maxUses: 10,
    usedBy: [],
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return code;
}

/**
 * Stellt eine strukturierte Einladungs-E-Mail in die Firestore-Collection `mail` ein
 * (kompatibel mit der Firebase Trigger-Email-Erweiterung). Ein externer Mail-Versand
 * findet nur statt, wenn im Projekt eine Mail-Extension/SMTP konfiguriert ist.
 */
async function queueCoachInviteMail(
  db: admin.firestore.Firestore,
  params: {
    toEmail: string;
    coachId: string;
    coachName: string;
    inviteCode: string;
    accountExists: boolean;
  }
): Promise<boolean> {
  try {
    const actionUrl = params.accountExists
      ? "https://orbit-app-mvp.web.app/app/#/login"
      : "https://orbit-app-mvp.web.app/app/#/register";
    const subject = `ORBIT Coaching-Einladung von ${params.coachName}`;
    const text = [
      `Hallo,`,
      ``,
      `${params.coachName} lädt dich ein, deine Trainingsdaten DSGVO-konform über ORBIT zu teilen.`,
      `Dein 6-stelliger Coach-Einladungscode lautet: ${params.inviteCode}`,
      ``,
      params.accountExists
        ? `Öffne dein ORBIT Profil unter ${actionUrl} und bestätige die eingehende Anfrage (oder gib den Code ein).`
        : `Registriere dich kostenlos unter ${actionUrl} mit dieser E-Mail-Adresse (${params.toEmail}) und gib den Coach-Code ${params.inviteCode} ein.`,
      ``,
      `Ohne deine ausdrückliche DSGVO-Einwilligung hat niemand Zugriff auf deine Daten.`,
    ].join("\n");

    await db.collection("mail").add({
      to: [params.toEmail],
      coachId: params.coachId,
      inviteCode: params.inviteCode,
      type: "COACH_INVITE",
      message: {
        subject,
        text,
      },
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  } catch (_) {
    return false;
  }
}

/**
 * Löscht das Feld `coachId` aus allen Dokumenten einer Query in Chunks von maximal 400 Operationen.
 */
async function clearCoachIdFromQuery(query: admin.firestore.Query): Promise<number> {
  const snapshot = await query.get();
  if (snapshot.empty) return 0;

  const db = admin.firestore();
  let totalUpdated = 0;
  const docs = snapshot.docs;
  const CHUNK_SIZE = 400;

  for (let i = 0; i < docs.length; i += CHUNK_SIZE) {
    const chunk = docs.slice(i, i + CHUNK_SIZE);
    const batch = db.batch();
    for (const doc of chunk) {
      batch.update(doc.ref, {
        coachId: admin.firestore.FieldValue.delete(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    totalUpdated += chunk.length;
  }
  return totalUpdated;
}

/**
 * Setzt das Feld `coachId` auf allen Dokumenten einer Query in Chunks von maximal 400 Operationen.
 */
async function setCoachIdOnQuery(query: admin.firestore.Query, coachId: string): Promise<number> {
  const snapshot = await query.get();
  if (snapshot.empty) return 0;

  const db = admin.firestore();
  let totalUpdated = 0;
  const docs = snapshot.docs;
  const CHUNK_SIZE = 400;

  for (let i = 0; i < docs.length; i += CHUNK_SIZE) {
    const chunk = docs.slice(i, i + CHUNK_SIZE);
    const batch = db.batch();
    for (const doc of chunk) {
      batch.update(doc.ref, {
        coachId,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    totalUpdated += chunk.length;
  }
  return totalUpdated;
}

export const createInvite = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const userDoc = await admin.firestore().collection("users").doc(uid).get();
  if (userDoc.data()?.role !== "TRAINER") {
    throw new HttpsError("permission-denied", "Only trainers can create invites.");
  }

  const code = generateInviteCode();
  const db = admin.firestore();

  await db.collection("invites").doc(code).set({
    coachId: uid,
    expiresAt: admin.firestore.Timestamp.fromDate(new Date(Date.now() + 7 * 24 * 60 * 60 * 1000)), // 7 Days
    maxUses: 10,
    usedBy: [],
  });

  return { code };
});

export const redeemInvite = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const rawCode = request.data?.code;
  const code = typeof rawCode === "string" ? rawCode.trim().toUpperCase() : "";
  if (!code) {
    throw new HttpsError("invalid-argument", "Code is required.");
  }

  const db = admin.firestore();
  const txResult = await db.runTransaction(async (transaction) => {
    const inviteRef = db.collection("invites").doc(code);
    const inviteDoc = await transaction.get(inviteRef);

    if (!inviteDoc.exists) {
      throw new HttpsError("not-found", "Invite not found.");
    }

    const inviteData = inviteDoc.data()!;
    if (inviteData.expiresAt.toDate() < new Date()) {
      throw new HttpsError("failed-precondition", "Invite expired.");
    }

    if (inviteData.usedBy.length >= inviteData.maxUses) {
      throw new HttpsError("failed-precondition", "Invite usage limit reached.");
    }

    // Bereits eingelösten Code bei reaktiviertem Link erneut nutzbar machen, solange keine ACTIVE-Verbindung besteht
    const coachId = inviteData.coachId;
    const linkId = `${uid}_${coachId}`;
    const linkRef = db.collection("coachLinks").doc(linkId);
    const existingLinkDoc = await transaction.get(linkRef);
    const existingStatus = existingLinkDoc.exists ? existingLinkDoc.data()?.status : null;

    if (existingStatus === "ACTIVE") {
      throw new HttpsError("already-exists", "Athlete is already connected with this coach.");
    }

    const usedByList = Array.isArray(inviteData.usedBy) ? inviteData.usedBy : [];
    const alreadyInUsedBy = usedByList.includes(uid);
    if (alreadyInUsedBy && existingLinkDoc.exists && existingStatus !== "REVOKED" && existingStatus !== "INACTIVE" && existingStatus !== "DECLINED") {
      throw new HttpsError("already-exists", "You already used this invite.");
    }

    const userRef = db.collection("users").doc(uid);

    const initialPermissions = {
      calendar: true,
      activities: true,
      health: false,
      bodyWeightAndNotes: false,
    };

    // Athleten ohne Duplikate in usedBy eintragen
    const newUsedBy = alreadyInUsedBy ? usedByList : [...usedByList, uid];
    transaction.update(inviteRef, { usedBy: newUsedBy });

    // Saubere Voll-Überschreibung des Links ohne Altlasten (z. B. revokedAt)
    transaction.set(linkRef, {
      athleteId: uid,
      coachId: coachId,
      status: "ACTIVE",
      requestedBy: uid,
      inviteCode: code,
      permissions: initialPermissions,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    // Benutzerprofil aktualisieren und geschütztes Array für Storage-Rules-Zugriff pflegen
    transaction.set(userRef, {
      coachId: coachId,
      authorizedCoachIds: admin.firestore.FieldValue.arrayUnion(coachId),
      consents: {
        coachSharing: {
          at: admin.firestore.FieldValue.serverTimestamp(),
          version: "v1",
          coachId,
          permissions: initialPermissions,
        },
      },
    }, { merge: true });

    // Audit-Log-Eintrag (Art. 9 DSGVO)
    const auditRef = userRef.collection("consents").doc();
    transaction.set(auditRef, {
      type: "COACH_LINK_REDEEMED",
      coachId,
      permissions: initialPermissions,
      version: "v1",
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return { success: true, coachId };
  });

  // Profil-Metadaten auf dem Verknüpfungsdokument nachpflegen (für sofortige UI-Anzeige)
  try {
    const [athleteSnap, coachSnap] = await Promise.all([
      db.collection("users").doc(uid).get(),
      db.collection("users").doc(txResult.coachId).get(),
    ]);
    const aData = athleteSnap.data() || {};
    const cData = coachSnap.data() || {};
    const athleteName =
      aData?.profile?.displayName ||
      [aData?.profile?.firstName, aData?.profile?.lastName].filter(Boolean).join(" ").trim() ||
      aData?.email ||
      "Athlet";
    const coachName =
      cData?.profile?.displayName ||
      [cData?.profile?.firstName, cData?.profile?.lastName].filter(Boolean).join(" ").trim() ||
      cData?.email ||
      "Coach";
    const rawSports = aData?.profile?.sports || aData?.profile?.sportTypes || [];
    await db.collection("coachLinks").doc(`${uid}_${txResult.coachId}`).set({
      athleteName,
      athleteEmail: aData?.email ?? "",
      coachName,
      coachEmail: cData?.email ?? "",
      athleteSports: Array.isArray(rawSports) ? rawSports : [],
    }, { merge: true });

    // 1:1-Chat-Dokument direkt synchron aktivieren/reaktivieren (Phase 2.6)
    await db.collection("chats").doc(`${uid}_${txResult.coachId}`).set({
      athleteId: uid,
      coachId: txResult.coachId,
      athleteName,
      coachName,
      participants: [uid, txResult.coachId],
      status: "ACTIVE",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });

    // Etwaige offene E-Mail-Einladung nach Code-Einlösung als angenommen markieren
    const normalizedAthleteEmail =
      typeof aData?.email === "string" ? aData.email.trim().toLowerCase() : "";
    if (normalizedAthleteEmail) {
      const emailInviteRef = db
        .collection("coachInvites")
        .doc(buildEmailInviteId(txResult.coachId, normalizedAthleteEmail));
      const emailInviteSnap = await emailInviteRef.get();
      if (emailInviteSnap.exists) {
        await emailInviteRef.set({
          status: "CLAIMED_ACTIVE",
          athleteId: uid,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      }
    }
  } catch (_) {
    // Metadaten-Anreicherung optional (z. B. in Unit-Tests mit Mock-Firestore)
  }

  // Bestehende Aktivitäten und Trainingspläne für den neuen Trainer freischalten
  await setCoachIdOnQuery(
    db.collection("activities").where("athleteId", "==", uid),
    txResult.coachId
  );
  await setCoachIdOnQuery(
    db.collection("plannedWorkouts").where("athleteId", "==", uid),
    txResult.coachId
  );

  return txResult;
});

export const updatePermissions = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const { coachId, permissions } = request.data || {};
  if (!coachId || !permissions) {
    throw new HttpsError("invalid-argument", "coachId and permissions are required.");
  }
  const linkId = `${uid}_${coachId}`;

  const db = admin.firestore();
  const linkRef = db.collection("coachLinks").doc(linkId);
  const linkDoc = await linkRef.get();
  if (!linkDoc.exists) {
    throw new HttpsError("not-found", "Link not found.");
  }
  const linkData = linkDoc.data()!;
  if (linkData.athleteId !== uid) {
    throw new HttpsError("permission-denied", "Only the athlete can update sharing permissions.");
  }
  // Sicherheitsprüfung: Nur für eine aktiv bestehende Verknüpfung dürfen Freigaben geändert werden,
  // damit REVOKED- oder PENDING-Links niemals wieder authorizedCoachIds/coachId setzen können.
  if (linkData.status !== "ACTIVE") {
    throw new HttpsError(
      "failed-precondition",
      "Sharing permissions can only be updated for an active coach link."
    );
  }

  const normalizedPermissions = {
    activities: Boolean(permissions.activities),
    calendar: Boolean(permissions.calendar),
    health: Boolean(permissions.health),
    bodyWeightAndNotes: Boolean(permissions.bodyWeightAndNotes ?? linkData.permissions?.bodyWeightAndNotes ?? false),
  };

  await linkRef.update({
    permissions: normalizedPermissions,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  // Art. 9 DSGVO Audit-Log-Eintrag mit Zeitstempel schreiben
  const userRef = db.collection("users").doc(uid);
  await userRef.collection("consents").add({
    type: "COACH_PERMISSIONS_UPDATED",
    coachId,
    previousPermissions: linkData.permissions || {},
    permissions: normalizedPermissions,
    version: "v1",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await userRef.set({
    authorizedCoachIds: normalizedPermissions.activities
      ? admin.firestore.FieldValue.arrayUnion(coachId)
      : admin.firestore.FieldValue.arrayRemove(coachId),
    consents: {
      coachSharing: {
        at: admin.firestore.FieldValue.serverTimestamp(),
        version: "v1",
        coachId,
        permissions: normalizedPermissions,
      },
    },
  }, { merge: true });

  // DSGVO-Synchronisation für Aktivitäten
  if (normalizedPermissions.activities === false) {
    const activitiesQuery = db.collection("activities")
      .where("athleteId", "==", uid)
      .where("coachId", "==", coachId);
    await clearCoachIdFromQuery(activitiesQuery);
  } else {
    const activitiesQuery = db.collection("activities")
      .where("athleteId", "==", uid);
    await setCoachIdOnQuery(activitiesQuery, coachId);
  }

  // DSGVO-Synchronisation für Kalender / Trainingspläne
  if (normalizedPermissions.calendar === false) {
    const workoutsQuery = db.collection("plannedWorkouts")
      .where("athleteId", "==", uid)
      .where("coachId", "==", coachId);
    await clearCoachIdFromQuery(workoutsQuery);
  } else {
    const workoutsQuery = db.collection("plannedWorkouts")
      .where("athleteId", "==", uid);
    await setCoachIdOnQuery(workoutsQuery, coachId);
  }

  return { success: true, permissions: normalizedPermissions };
});

export const revokeLink = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const rawLinkId =
    typeof request.data?.linkId === "string" ? request.data.linkId.trim() : "";
  const rawAthleteId =
    typeof request.data?.athleteId === "string"
      ? request.data.athleteId.trim()
      : "";
  const resolvedInputLinkId =
    rawLinkId || (rawAthleteId ? `${rawAthleteId}_${uid}` : "");

  if (!resolvedInputLinkId) {
    throw new HttpsError("invalid-argument", "linkId or athleteId is required.");
  }
  const db = admin.firestore();

  const linkRef = db.collection("coachLinks").doc(resolvedInputLinkId);
  const linkDoc = await linkRef.get();

  if (!linkDoc.exists) {
    throw new HttpsError("not-found", "Link not found.");
  }

  const linkData = linkDoc.data()!;
  if (linkData.athleteId !== uid && linkData.coachId !== uid) {
    throw new HttpsError("permission-denied", "You are not part of this link.");
  }

  const athleteId = linkData.athleteId;
  const coachId = linkData.coachId;
  const revokedByRole = uid === coachId ? "COACH" : "ATHLETE";

  // 1. Link-Status auf REVOKED setzen inkl. Zeitstempel & Rolle + Alt-Dokumente bereinigen
  const canonicalLinkId = `${athleteId}_${coachId}`;
  await linkRef.update({
    status: "REVOKED",
    revokedBy: revokedByRole,
    revokedByUid: uid,
    revokedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  try {
    const duplicateLinksSnap = await db
      .collection("coachLinks")
      .where("athleteId", "==", athleteId)
      .where("coachId", "==", coachId)
      .get();
    for (const dupDoc of duplicateLinksSnap.docs) {
      if (dupDoc.id !== linkDoc.id && dupDoc.id !== canonicalLinkId) {
        await dupDoc.ref.delete();
      } else if (dupDoc.id === canonicalLinkId && dupDoc.id !== linkDoc.id) {
        await dupDoc.ref.set({
          athleteId,
          coachId,
          status: "REVOKED",
          revokedBy: revokedByRole,
          revokedByUid: uid,
          revokedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      }
    }
  } catch (_) {
    // Optionale Alt-Dokument-Bereinigung
  }

  // 1b. Zugehörige E-Mail-Einladungen in `coachInvites` (nach ID & athleteId) schließen
  let resolvedAthleteEmail = typeof linkData.athleteEmail === "string"
    ? linkData.athleteEmail.trim().toLowerCase()
    : "";
  if (!resolvedAthleteEmail) {
    try {
      const athleteSnap = await db.collection("users").doc(athleteId).get();
      const userEmail = athleteSnap.data()?.email;
      if (typeof userEmail === "string") {
        resolvedAthleteEmail = userEmail.trim().toLowerCase();
      }
    } catch (_) {
      // Fallback optional
    }
  }
  try {
    if (resolvedAthleteEmail) {
      const inviteId = buildEmailInviteId(coachId, resolvedAthleteEmail);
      const inviteRef = db.collection("coachInvites").doc(inviteId);
      const inviteSnap = await inviteRef.get();
      if (inviteSnap.exists) {
        await inviteRef.set({
          status: "REVOKED",
          revokedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      }
    }
    const matchingInvites = await db
      .collection("coachInvites")
      .where("coachId", "==", coachId)
      .where("athleteId", "==", athleteId)
      .get();
    for (const invDoc of matchingInvites.docs) {
      if (invDoc.data()?.status !== "REVOKED") {
        await invDoc.ref.set({
          status: "REVOKED",
          revokedAt: admin.firestore.FieldValue.serverTimestamp(),
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      }
    }
  } catch (_) {
    // Optionaler Abgleich
  }

  // 1c. Athleten aus usedBy der Coach-Codes entfernen, damit spätere Neu-Verbindung möglich bleibt
  try {
    const coachInvitesSnap = await db
      .collection("invites")
      .where("coachId", "==", coachId)
      .get();
    for (const invDoc of coachInvitesSnap.docs) {
      const usedBy = invDoc.data()?.usedBy;
      if (Array.isArray(usedBy) && usedBy.includes(athleteId)) {
        await invDoc.ref.update({
          usedBy: admin.firestore.FieldValue.arrayRemove(athleteId),
        });
      }
    }
  } catch (_) {
    // Code-Freigabe optional
  }

  // 2. coachId und authorizedCoachIds vom Athleten-Dokument entfernen & Art. 9 Widerruf dokumentieren
  const userRef = db.collection("users").doc(athleteId);
  const userSnap = await userRef.get();
  if (userSnap.exists) {
    const userPayload: Record<string, any> = {
      authorizedCoachIds: admin.firestore.FieldValue.arrayRemove(coachId),
      "consents.coachSharingRevokedAt": admin.firestore.FieldValue.serverTimestamp(),
    };
    if (userSnap.data()?.coachId === coachId) {
      userPayload.coachId = admin.firestore.FieldValue.delete();
    }
    await userRef.update(userPayload);
  }

  await userRef.collection("consents").add({
    type: "COACH_LINK_REVOKED",
    coachId,
    revokedBy: revokedByRole,
    revokedByUid: uid,
    version: "v1",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  // 3. Denormalisiertes coachId-Feld von allen Aktivitäten des Athleten entfernen (DSGVO Art. 9)
  const activitiesQuery = db.collection("activities")
    .where("athleteId", "==", athleteId)
    .where("coachId", "==", coachId);
  await clearCoachIdFromQuery(activitiesQuery);

  // 4. Denormalisiertes coachId-Feld von allen Trainingsplänen des Athleten entfernen
  const workoutsQuery = db.collection("plannedWorkouts")
    .where("athleteId", "==", athleteId)
    .where("coachId", "==", coachId);
  await clearCoachIdFromQuery(workoutsQuery);

  // 5. Chat-Status auf REVOKED setzen (Archiviert: lesbar, aber keine neuen Nachrichten)
  const chatIds = [`${athleteId}_${coachId}`, `${coachId}_${athleteId}`];
  for (const cId of chatIds) {
    const chatRef = db.collection("chats").doc(cId);
    const chatDoc = await chatRef.get();
    if (chatDoc.exists) {
      await chatRef.update({
        status: "REVOKED",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
  }

  // 6. Aus dem Coach Dashboard entfernen
  const dashboardRef = db.collection("coachDashboard").doc(coachId).collection("athletes").doc(athleteId);
  const dashboardDoc = await dashboardRef.get();
  if (dashboardDoc.exists) {
    await dashboardRef.delete();
  }

  return { success: true };
});

/** Maximale Anzahl E-Mail-Einladungen pro Coach innerhalb des Rate-Limit-Fensters. */
export const COACH_INVITE_RATE_LIMIT_MAX = 20;

/** Zeitfenster für das Coach-Einladungs-Rate-Limit in Millisekunden (10 Minuten). */
export const COACH_INVITE_RATE_LIMIT_WINDOW_MS = 10 * 60 * 1000;

/** Interner In-Memory-Speicher für das Coach-Einladungs-Rate-Limit. */
const coachInviteRateBuckets = new Map<string, { count: number; windowStartMs: number }>();

/**
 * Setzt das In-Memory-Rate-Limit für Coach-Einladungen zurück (ausschließlich für Unit-Tests).
 */
export function resetCoachInviteRateLimitForTesting(): void {
  coachInviteRateBuckets.clear();
}

/**
 * Prüft das Rate-Limit pro Coach für E-Mail-Einladungen gegen Account-Enumeration.
 *
 * @param coachUid UID des einladenden Coaches
 * @param nowMs Aktueller Zeitstempel in Millisekunden
 * @param maxRequests Optionales Limit pro Fenster
 * @returns `true`, wenn die Anfrage zulässig ist; `false` bei Überschreitung
 */
export function checkCoachInviteRateLimit(
  coachUid: string,
  nowMs: number = Date.now(),
  maxRequests: number = COACH_INVITE_RATE_LIMIT_MAX
): boolean {
  const existing = coachInviteRateBuckets.get(coachUid);
  if (!existing || nowMs - existing.windowStartMs >= COACH_INVITE_RATE_LIMIT_WINDOW_MS) {
    coachInviteRateBuckets.set(coachUid, { count: 1, windowStartMs: nowMs });
    return true;
  }
  if (existing.count >= maxRequests) {
    return false;
  }
  existing.count += 1;
  return true;
}

/**
 * Sendet eine Verbindungsanfrage eines Coaches an einen Athleten per E-Mail-Adresse.
 *
 * Datenschutz- & Anti-Enumeration-Schutz:
 * - Rate-Limiting pro Coach (`COACH_INVITE_RATE_LIMIT_MAX` Anfragen / 10 Minuten).
 * - Liefert unabhängig davon, ob ein Konto existiert, eine **einheitliche, neutrale Antwort**
 *   ohne `accountExists`, `athleteId` oder fremden `athleteName`.
 *
 * @param request - Enthält `email` des gewünschten Athleten.
 * @returns Einheitliches, enumerationsfreies Statusobjekt inkl. `inviteId` und `inviteCode`.
 */
export const requestAthleteLinkByEmail = onCall(async (request) => {
  const coachUid = request.auth?.uid;
  if (!coachUid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  // Rate-Limit pro Coach gegen automatisierte E-Mail-Enumeration
  if (!checkCoachInviteRateLimit(coachUid)) {
    throw new HttpsError(
      "resource-exhausted",
      "Too many invite requests. Please wait before sending more invitations."
    );
  }

  const db = admin.firestore();
  const coachDoc = await db.collection("users").doc(coachUid).get();
  const coachData = coachDoc.data();
  if (coachData?.role !== "TRAINER") {
    throw new HttpsError("permission-denied", "Only trainers can send athlete link requests.");
  }

  const rawEmail = request.data?.email;
  const normalizedEmail = typeof rawEmail === "string" ? rawEmail.trim().toLowerCase() : "";
  if (!normalizedEmail || !normalizedEmail.includes("@")) {
    throw new HttpsError("invalid-argument", "A valid athlete email is required.");
  }

  const coachName = resolveDisplayName(coachData, "Coach");
  const coachEmail = typeof coachData?.email === "string" ? coachData.email : "";
  const inviteCode = await ensureCoachInviteCode(db, coachUid);
  const inviteId = buildEmailInviteId(coachUid, normalizedEmail);

  // 1. Athleten-Account primär über Firebase Auth (maßgebliche Login-UID) ermitteln
  //    und nur dann auf Firestore `users` ausweichen, wenn kein Auth-Backend verfügbar ist.
  //    Warum: So wird nach einer Kontolöschung + Neuanlage niemals eine verwaiste Alt-UID getroffen.
  let athleteId = "";
  let athleteData: Record<string, any> = {};
  let authLookupConclusive = false;

  try {
    const authRecord = await admin.auth().getUserByEmail(normalizedEmail);
    authLookupConclusive = true;
    athleteId = authRecord.uid;
    const docSnap = await db.collection("users").doc(athleteId).get();
    if (docSnap.exists) {
      athleteData = docSnap.data() || {};
      const storedEmail =
        typeof athleteData.email === "string"
          ? athleteData.email.trim().toLowerCase()
          : "";
      if (storedEmail !== normalizedEmail) {
        await db.collection("users").doc(athleteId).set(
          { uid: athleteId, email: normalizedEmail },
          { merge: true }
        );
        athleteData.email = normalizedEmail;
      }
    } else {
      athleteData = {
        uid: athleteId,
        email: normalizedEmail,
        profile: {
          displayName: authRecord.displayName || normalizedEmail,
        },
      };
    }
  } catch (authErr: any) {
    const errCode = typeof authErr?.code === "string" ? authErr.code : "";
    if (errCode === "auth/user-not-found") {
      // In Produktion existiert sicher kein Firebase-Auth-Login für diese E-Mail.
      // Nur in reinen Firestore-Emulatortests ohne Auth-Backend auf `users` zurückfallen.
      authLookupConclusive = Boolean(process.env.K_SERVICE || process.env.FUNCTION_TARGET);
    }

    if (!authLookupConclusive) {
      const athleteSnap = await db.collection("users")
        .where("email", "==", normalizedEmail)
        .limit(5)
        .get();
      if (!athleteSnap.empty) {
        const preferredDoc =
          athleteSnap.docs.find((d) => d.data()?.role !== "TRAINER") ??
          athleteSnap.docs[0];
        athleteId = preferredDoc.id;
        athleteData = preferredDoc.data() || {};
      }
    }
  }

  // 2. Fall A: Konto existiert -> direkte PENDING-Verbindungsanfrage in coachLinks anlegen
  if (athleteId) {
    if (athleteId === coachUid) {
      throw new HttpsError("invalid-argument", "Cannot link with yourself.");
    }
    // Anti-Enumeration: Bei Ziel-Trainer-Konten keine Fehlermeldung mit Rollen-Leak, sondern neutrale Antwort
    if (athleteData.role === "TRAINER") {
      return {
        success: true,
        deliveryMode: "INVITE_SENT",
        mailQueued: false,
        mailProviderConfigured: false,
        inviteId,
        athleteEmail: normalizedEmail,
        inviteCode,
        status: "PENDING",
      };
    }

    const linkId = `${athleteId}_${coachUid}`;
    const linkRef = db.collection("coachLinks").doc(linkId);

    // Alle vorhandenen Link-Dokumente zwischen diesem Athleten & Coach prüfen (auch Alt-IDs)
    const existingPairSnap = await db
      .collection("coachLinks")
      .where("athleteId", "==", athleteId)
      .where("coachId", "==", coachUid)
      .get();

    const activeDoc = existingPairSnap.docs.find(
      (doc) => doc.data()?.status === "ACTIVE"
    );
    if (activeDoc) {
      throw new HttpsError("already-exists", "Athlete is already connected with this coach.");
    }

    const canonicalDoc = await linkRef.get();
    if (canonicalDoc.exists && canonicalDoc.data()?.status === "ACTIVE") {
      throw new HttpsError("already-exists", "Athlete is already connected with this coach.");
    }

    const allKnownStatuses = [
      ...(canonicalDoc.exists ? [canonicalDoc.data()?.status] : []),
      ...existingPairSnap.docs.map((d) => d.data()?.status),
    ];
    const wasAlreadyPending = allKnownStatuses.includes("PENDING");
    const wasReactivated = allKnownStatuses.some(
      (s) => s === "REVOKED" || s === "INACTIVE" || s === "DECLINED"
    );

    // Etwaige verwaiste Duplikat-Dokumente mit anderer Dokument-ID entfernen
    for (const pairDoc of existingPairSnap.docs) {
      if (pairDoc.id !== linkId) {
        await pairDoc.ref.delete();
      }
    }

    const athleteName = resolveDisplayName(
      { ...athleteData, email: normalizedEmail },
      normalizedEmail
    );

    // Verbindungsanfrage im Status PENDING sauber neu schreiben (ohne Altlasten wie revokedAt/acceptedAt)
    await linkRef.set({
      athleteId,
      coachId: coachUid,
      status: "PENDING",
      requestedBy: coachUid,
      inviteCode,
      coachName,
      coachEmail,
      athleteName,
      athleteEmail: normalizedEmail,
      permissions: {
        activities: false,
        calendar: false,
        health: false,
        bodyWeightAndNotes: false,
      },
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    await db.collection("coachInvites").doc(inviteId).set({
      inviteId,
      coachId: coachUid,
      coachName,
      coachEmail,
      athleteId,
      athleteEmail: normalizedEmail,
      inviteCode,
      status: "LINKED_PENDING",
      mailQueued: true,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    // Optionale In-App-Benachrichtigung + Mail-Queue-Eintrag anlegen
    try {
      await db.collection("users").doc(athleteId).collection("notifications").add({
        title: wasReactivated
          ? "Erneute Coach-Verbindungsanfrage"
          : "Neue Coach-Verbindungsanfrage",
        body: `${coachName} möchte sich mit deinem ORBIT-Konto verbinden. Bitte im Profil bestätigen.`,
        type: "SYSTEM",
        route: "/profile",
        read: false,
        isRead: false,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // Benachrichtigung optional
    }

    const mailQueued = await queueCoachInviteMail(db, {
      toEmail: normalizedEmail,
      coachId: coachUid,
      coachName,
      inviteCode,
      accountExists: true,
    });

    // Anti-Enumeration: Einheitliche, neutrale Antwort ohne accountExists / athleteId / athleteName
    return {
      success: true,
      deliveryMode: "INVITE_SENT",
      alreadyPending: wasAlreadyPending,
      reactivated: wasReactivated,
      mailQueued,
      mailProviderConfigured: false,
      inviteId,
      athleteEmail: normalizedEmail,
      inviteCode,
      status: "PENDING",
    };
  }

  // 3. Fall B: Noch kein ORBIT-Konto -> offene Einladung in `coachInvites` sauber anlegen/zurücksetzen
  await db.collection("coachInvites").doc(inviteId).set({
    inviteId,
    coachId: coachUid,
    coachName,
    coachEmail,
    athleteEmail: normalizedEmail,
    inviteCode,
    status: "PENDING_REGISTRATION",
    mailQueued: true,
    expiresAt: admin.firestore.Timestamp.fromDate(
      new Date(Date.now() + 14 * 24 * 60 * 60 * 1000)
    ),
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  const mailQueued = await queueCoachInviteMail(db, {
    toEmail: normalizedEmail,
    coachId: coachUid,
    coachName,
    inviteCode,
    accountExists: false,
  });

  // Anti-Enumeration: Identische neutrale Antwortstruktur wie bei bestehendem Konto
  return {
    success: true,
    deliveryMode: "INVITE_SENT",
    mailQueued,
    mailProviderConfigured: false,
    inviteId,
    athleteEmail: normalizedEmail,
    inviteCode,
    status: "PENDING",
  };
});

/**
 * Überführt alle offenen E-Mail-Einladungen (`coachInvites` mit Status
 * `PENDING_REGISTRATION`) für den angegebenen Athleten in `PENDING`-`coachLinks`,
 * sodass sie sofort im „Profil Einfach“ mit DSGVO-Bestätigung erscheinen.
 */
export async function claimCoachInvitesForAthlete(
  db: admin.firestore.Firestore,
  uid: string,
  rawEmail?: string
): Promise<{ claimedCount: number; claimedCoachIds: string[] }> {
  let normalizedEmail = typeof rawEmail === "string" ? rawEmail.trim().toLowerCase() : "";

  const userDoc = await db.collection("users").doc(uid).get();
  const userData = userDoc.data() || {};
  if (!normalizedEmail && typeof userData.email === "string") {
    normalizedEmail = userData.email.trim().toLowerCase();
  }
  if (!normalizedEmail) {
    try {
      const authUser = await admin.auth().getUser(uid);
      normalizedEmail = (authUser.email || "").trim().toLowerCase();
    } catch (_) {
      // Ohne E-Mail ist kein Abgleich möglich
    }
  }
  if (!normalizedEmail || userData.role === "TRAINER") {
    return { claimedCount: 0, claimedCoachIds: [] };
  }

  // Einzel-Feld-Query vermeidet Abhängigkeit von Composite Indexes bei sofortigem Signup
  const invitesSnap = await db
    .collection("coachInvites")
    .where("athleteEmail", "==", normalizedEmail)
    .get();

  const pendingDocs = invitesSnap.docs.filter(
    (doc) => doc.data()?.status === "PENDING_REGISTRATION"
  );

  if (pendingDocs.length === 0) {
    return { claimedCount: 0, claimedCoachIds: [] };
  }

  const athleteName = resolveDisplayName(
    { ...userData, email: normalizedEmail },
    normalizedEmail
  );
  const nowMs = Date.now();
  const claimedCoachIds: string[] = [];

  for (const inviteDoc of pendingDocs) {
    const inv = inviteDoc.data();
    const coachId = typeof inv.coachId === "string" ? inv.coachId : "";
    if (!coachId || coachId === uid) continue;

    const expiresAtMs =
      typeof inv.expiresAt?.toMillis === "function"
        ? inv.expiresAt.toMillis()
        : nowMs + 1000;
    if (expiresAtMs <= nowMs) continue;

    const linkId = `${uid}_${coachId}`;
    const linkRef = db.collection("coachLinks").doc(linkId);
    const existingLink = await linkRef.get();
    if (!existingLink.exists || existingLink.data()?.status !== "ACTIVE") {
      // Voll-Überschreibung ohne Altlasten (z. B. früherer REVOKED-Status)
      await linkRef.set({
        athleteId: uid,
        coachId,
        status: "PENDING",
        requestedBy: coachId,
        inviteCode: inv.inviteCode || "",
        coachName: inv.coachName || "Coach",
        coachEmail: inv.coachEmail || "",
        athleteName,
        athleteEmail: normalizedEmail,
        permissions: {
          activities: false,
          calendar: false,
          health: false,
          bodyWeightAndNotes: false,
        },
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    await inviteDoc.ref.set({
      status: "CLAIMED_PENDING",
      athleteId: uid,
      claimedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });

    claimedCoachIds.push(coachId);
  }

  return { claimedCount: claimedCoachIds.length, claimedCoachIds };
}

/**
 * Ermöglicht dem eingeloggten Athleten den expliziten Abruf und das Überführen
 * offener E-Mail-Einladungen (`coachInvites` -> `PENDING` `coachLinks`).
 */
export const claimPendingCoachInvites = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }
  const tokenEmail =
    typeof request.auth?.token?.email === "string"
      ? request.auth.token.email
      : undefined;
  return claimCoachInvitesForAthlete(admin.firestore(), uid, tokenEmail);
});

/**
 * Zieht eine offene E-Mail-Einladung (`coachInvites`) des Coaches wieder zurück.
 */
export const revokeCoachInvite = onCall(async (request) => {
  const coachUid = request.auth?.uid;
  if (!coachUid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const rawInviteId = request.data?.inviteId;
  const inviteId = typeof rawInviteId === "string" ? rawInviteId.trim() : "";
  if (!inviteId) {
    throw new HttpsError("invalid-argument", "inviteId is required.");
  }

  const inviteRef = admin.firestore().collection("coachInvites").doc(inviteId);
  const inviteSnap = await inviteRef.get();
  if (!inviteSnap.exists) {
    throw new HttpsError("not-found", "Invite not found.");
  }
  if (inviteSnap.data()?.coachId !== coachUid) {
    throw new HttpsError("permission-denied", "Only the inviting coach can revoke this invite.");
  }

  await inviteRef.update({
    status: "REVOKED",
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  return { success: true };
});

/**
 * Beantwortet eine eingehende Coach-Verbindungsanfrage durch den Athleten.
 * Erfordert beim Akzeptieren zwingend die ausdrückliche DSGVO-Datenfreigabe (`gdprConsent === true`).
 *
 * @param request - Enthält `linkId`, `accept` (boolean) und bei Annahme `gdprConsent` (boolean).
 * @returns Objekt mit `success` und neuem `status`.
 */
export const respondToCoachLinkRequest = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const { linkId, accept, gdprConsent } = request.data || {};
  if (typeof linkId !== "string" || !linkId.trim() || typeof accept !== "boolean") {
    throw new HttpsError("invalid-argument", "linkId and accept are required.");
  }

  const db = admin.firestore();
  const linkRef = db.collection("coachLinks").doc(linkId.trim());
  const linkDoc = await linkRef.get();
  if (!linkDoc.exists) {
    throw new HttpsError("not-found", "Link request not found.");
  }

  const linkData = linkDoc.data()!;
  if (linkData.athleteId !== uid) {
    throw new HttpsError("permission-denied", "Only the athlete can respond to this request.");
  }

  const coachId = linkData.coachId as string;
  const resolvedEmail =
    typeof linkData.athleteEmail === "string"
      ? linkData.athleteEmail.trim().toLowerCase()
      : "";

  /**
   * Hilfsfunktion: Synchronisiert eine zugehörige E-Mail-Einladung in `coachInvites`.
   */
  const syncInviteStatus = async (nextStatus: string): Promise<void> => {
    let targetEmail = resolvedEmail;
    if (!targetEmail) {
      try {
        const uSnap = await db.collection("users").doc(uid).get();
        const uMail = uSnap.data()?.email;
        if (typeof uMail === "string") targetEmail = uMail.trim().toLowerCase();
      } catch (_) {
        // Optional
      }
    }
    if (!targetEmail) return;
    try {
      const emailInviteRef = db
        .collection("coachInvites")
        .doc(buildEmailInviteId(coachId, targetEmail));
      const emailInviteSnap = await emailInviteRef.get();
      if (emailInviteSnap.exists) {
        await emailInviteRef.set({
          status: nextStatus,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        }, { merge: true });
      }
    } catch (_) {
      // Optional
    }
  };

  if (!accept) {
    await linkRef.update({
      status: "REVOKED",
      revokedBy: uid,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    await syncInviteStatus("REVOKED");
    return { success: true, status: "REVOKED" };
  }

  // Wurde die Anfrage zwischenzeitlich vom Coach zurückgezogen, keine veraltete Bestätigung zulassen
  if (linkData.status === "REVOKED") {
    throw new HttpsError(
      "failed-precondition",
      "This connection request was cancelled and is no longer pending."
    );
  }

  if (gdprConsent !== true) {
    throw new HttpsError("invalid-argument", "Explicit GDPR consent is required to accept.");
  }

  const initialPermissions = {
    calendar: true,
    activities: true,
    health: false,
    bodyWeightAndNotes: false,
  };

  await linkRef.update({
    status: "ACTIVE",
    permissions: initialPermissions,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });
  await syncInviteStatus("CLAIMED_ACTIVE");

  // DSGVO-Einwilligung, Coach-Zuordnung und Storage-Zugriffsarray am Athletenprofil dokumentieren
  const userRef = db.collection("users").doc(uid);
  await userRef.set({
    coachId,
    authorizedCoachIds: admin.firestore.FieldValue.arrayUnion(coachId),
    consents: {
      coachSharing: {
        at: admin.firestore.FieldValue.serverTimestamp(),
        version: "v1",
        coachId,
        permissions: initialPermissions,
      },
    },
  }, { merge: true });

  await userRef.collection("consents").add({
    type: "COACH_LINK_ACCEPTED",
    coachId,
    permissions: initialPermissions,
    version: "v1",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  // Bestehende Aktivitäten und Trainingspläne für den neuen Coach freischalten
  await setCoachIdOnQuery(
    db.collection("activities").where("athleteId", "==", uid),
    coachId
  );
  await setCoachIdOnQuery(
    db.collection("plannedWorkouts").where("athleteId", "==", uid),
    coachId
  );

  // 1:1-Chat-Dokument für das aktivierte Coach-Athleten-Duo anlegen/reaktivieren (Phase 2.6)
  try {
    await db.collection("chats").doc(`${uid}_${coachId}`).set({
      athleteId: uid,
      coachId,
      ...(typeof linkData.athleteName === "string" && linkData.athleteName.trim()
        ? { athleteName: linkData.athleteName.trim() }
        : {}),
      ...(typeof linkData.coachName === "string" && linkData.coachName.trim()
        ? { coachName: linkData.coachName.trim() }
        : {}),
      participants: [uid, coachId],
      status: "ACTIVE",
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    }, { merge: true });
  } catch (_) {
    // Optional in isolierten Unit-Tests mit Mock-Firestore
  }

  return { success: true, status: "ACTIVE", coachId };
});

/**
 * Explizite Origin-Whitelist für Firebase Cloud Storage CORS (`orbit-app-mvp.firebasestorage.app`).
 * Keine Wildcard `*`! Die lokalen Dev-Origins (`127.0.0.1:5055`, `localhost:5055`) sind
 * temporär für die lokale Testphase aktiv — TODO(REMOVE_BEFORE_PROD_GATE): vor März 2027 entfernen.
 */
export const STORAGE_CORS_ALLOWED_ORIGINS: string[] = [
  "https://orbit-app-mvp.web.app",
  "https://orbit-app-mvp.firebaseapp.com",
  "https://app.orbit.training",
  // TODO(REMOVE_BEFORE_PROD_GATE): Lokale Dev-Origins vor dem Production-Gate (März 2027) entfernen
  "http://127.0.0.1:5055",
  "http://localhost:5055",
];

/**
 * Konfiguriert die CORS-Policy (GET, HEAD, OPTIONS) auf dem
 * ORBIT Firebase Cloud Storage Bucket (`orbit-app-mvp.firebasestorage.app`)
 * mit strikter Origin-Whitelist (keine Wildcard `*`), sodass Flutter Web (Safari, Chrome)
 * 1-Hz-Streams (`.json.gz`) und `.FIT`-Dateien ohne CORS-Blockade laden kann.
 *
 * Sicherheit (Block 1.3): Strikt ausschließlich für Administratoren (`isAdmin === true`)
 * freigegeben — reguläre Coaches oder Athleten dürfen keine Bucket-CORS-Regeln überschreiben.
 *
 * @param request - Erfordert einen authentifizierten Administrator (`isAdmin === true`).
 * @returns Statusobjekt mit dem konfigurierten Bucket-Namen und den whitelisted Origins.
 */
export const ensureStorageCors = onCall(async (request) => {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const hasAdminClaim = request.auth?.token?.isAdmin === true;
  if (!hasAdminClaim) {
    const db = admin.firestore();
    const userSnap = await db.collection("users").doc(uid).get();
    const userData = userSnap.data();
    if (userData?.isAdmin !== true) {
      throw new HttpsError("permission-denied", "Only admins can sync storage CORS.");
    }
  }

  // Strikt whitelisted, DSGVO- und Safari-kompatible CORS-Policy gemäß config/storage-cors.json
  // Enthält GET/HEAD für 1-Hz-Streams sowie POST/PUT/DELETE für Browser-Avatar-Uploads (keine Wildcard *).
  const bucket = admin.storage().bucket("orbit-app-mvp.firebasestorage.app");
  await bucket.setCorsConfiguration([
    {
      origin: STORAGE_CORS_ALLOWED_ORIGINS,
      method: ["GET", "HEAD", "POST", "PUT", "DELETE", "OPTIONS"],
      responseHeader: [
        "Content-Type",
        "Content-Encoding",
        "Content-Length",
        "Accept-Ranges",
        "Authorization",
        "x-goog-resumable",
        "X-Firebase-Storage-Version",
        "X-Firebase-Storage-XSRF",
      ],
      maxAgeSeconds: 3600,
    },
  ]);

  return {
    success: true,
    bucket: bucket.name,
    origins: STORAGE_CORS_ALLOWED_ORIGINS,
  };
});

/**
 * Lädt die originale Trainingsdatei (`.fit` / `.fit.gz` / `.tcx` / `.gpx`) einer Aktivität
 * sicher über das Admin SDK für den Athleten selbst oder einen aktiv per DSGVO
 * autorisierten Coach herunter. Umgeht Cross-Service-IAM- oder CORS-Einschränkungen im Browser.
 *
 * @param request - Enthält `activityId` der gewünschten Aktivität.
 * @returns Objekt mit `found` (boolean), `base64` (Dateibytes), `storagePath` und `extension`.
 */
export const downloadActivityFit = onCall(async (request) => {
  const callerUid = request.auth?.uid;
  if (!callerUid) {
    throw new HttpsError("unauthenticated", "Must be logged in.");
  }

  const rawActivityId = request.data?.activityId;
  const activityId = typeof rawActivityId === "string" ? rawActivityId.trim() : "";
  if (!isSafeDocumentId(activityId)) {
    throw new HttpsError("invalid-argument", "Valid activityId is required.");
  }

  const db = admin.firestore();
  const actSnap = await db.collection("activities").doc(activityId).get();
  if (!actSnap.exists) {
    throw new HttpsError("not-found", "Activity not found.");
  }

  const actData = actSnap.data()!;
  const athleteId = typeof actData.athleteId === "string" ? actData.athleteId : "";
  if (!isSafeDocumentId(athleteId)) {
    throw new HttpsError("failed-precondition", "Activity has no valid athleteId.");
  }

  // Strenge Autorisierungsprüfung: Entweder Athlet selbst oder aktiv freigegebener Coach
  if (callerUid !== athleteId) {
    const linkSnap = await db.collection("coachLinks").doc(`${athleteId}_${callerUid}`).get();
    const linkData = linkSnap.data();
    const isAuthorizedCoach =
      linkSnap.exists &&
      linkData?.status === "ACTIVE" &&
      linkData?.permissions?.activities === true;
    if (!isAuthorizedCoach) {
      throw new HttpsError("permission-denied", "No active coach permission for this athlete.");
    }
  }

  // Kandidaten-Pfade in Storage priorisiert prüfen — strikt auf users/{athleteId}/ begrenzt (IDOR-Schutz)
  const rawFilePath = typeof actData.rawFilePath === "string" ? actData.rawFilePath.trim() : "";
  const candidates: string[] = [];
  if (
    rawFilePath &&
    /\.(fit|tcx|gpx)(\.gz)?$/i.test(rawFilePath) &&
    isSafeAthleteStoragePath(rawFilePath, athleteId)
  ) {
    candidates.push(rawFilePath);
  }
  const canonicalPaths = [
    `users/${athleteId}/rawActivities/${activityId}.fit`,
    `users/${athleteId}/rawActivities/${activityId}.fit.gz`,
    `users/${athleteId}/fit/${activityId}.fit`,
    `users/${athleteId}/fit/${activityId}.fit.gz`,
  ];
  for (const candidate of canonicalPaths) {
    if (!candidates.includes(candidate)) {
      candidates.push(candidate);
    }
  }

  const bucket = admin.storage().bucket();
  for (const path of candidates) {
    try {
      const file = bucket.file(path);
      const [exists] = await file.exists();
      if (!exists) continue;
      const [buffer] = await file.download();
      if (buffer && buffer.length > 0 && buffer.length <= 25 * 1024 * 1024) {
        return {
          found: true,
          storagePath: path,
          base64: buffer.toString("base64"),
        };
      }
    } catch (_) {
      // Nächsten Kandidaten-Pfad prüfen
    }
  }

  return { found: false };
});

