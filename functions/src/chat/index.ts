/**
 * @file chat/index.ts
 * @description Firestore-Trigger für 1:1-Chats (`chats/{chatId}/messages` & `state`)
 * sowie Einheits-Kommentare (`activities/{id}/comments`, `plannedWorkouts/{id}/comments`).
 * Pflegt `lastMessage` und `unreadCount`, erstellt zweisprachige In-App-Mitteilungen
 * unter strikter Beachtung aktiver Coach-Links (`ACTIVE`) und versendet datensparsame Pushes.
 */

import { onDocumentCreated, onDocumentWritten } from "firebase-functions/v2/firestore";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import { createInAppNotification } from "../notifications";

/**
 * Trigger beim Erstellen einer neuen Chat-Nachricht (`chats/{chatId}/messages/{messageId}`).
 * 1. Aktualisiert `lastMessage` und `unreadCount` auf dem Chat-Dokument transaktional.
 * 2. Erzeugt eine In-App-Mitteilung (`CHAT_MESSAGE`) im Mitteilungscenter des Empfängers.
 * 3. Sendet eine datensparsame Push-Benachrichtigung an den Empfänger (unter Beachtung
 *    von Ruhezeiten und Einstellungen) und bereinigt ungültige FCM-Tokens.
 */
export const onMessageCreated = onDocumentCreated(
  "chats/{chatId}/messages/{messageId}",
  async (event) => {
    if (!event.data) return;
    const msgData = event.data.data();
    if (!msgData) return;

    const { chatId } = event.params;
    const db = admin.firestore();

    // 1. Chat-Dokument laden
    const chatRef = db.collection("chats").doc(chatId);
    const chatSnap = await chatRef.get();
    if (!chatSnap.exists) return;

    const chatData = chatSnap.data()!;
    const athleteId = chatData.athleteId as string;
    const coachId = chatData.coachId as string;
    const senderId = msgData.senderId as string;

    // Empfänger ermitteln
    const recipientId = senderId === athleteId ? coachId : athleteId;

    const rawText = typeof msgData.text === "string" ? msgData.text.trim() : "";
    const fallbackShareLabelDe =
      msgData.type === "WORKOUT_SHARE"
        ? "Geteilte geplante Einheit"
        : msgData.type === "ACTIVITY_SHARE"
          ? "Geteilte Trainingseinheit"
          : "Anhang";
    const fallbackShareLabelEn =
      msgData.type === "WORKOUT_SHARE"
        ? "Shared planned workout"
        : msgData.type === "ACTIVITY_SHARE"
          ? "Shared activity"
          : "Attachment";
    const previewText = rawText.length > 0 ? rawText : fallbackShareLabelDe;
    const previewTextEn = rawText.length > 0 ? rawText : fallbackShareLabelEn;

    const lastMsgSummary = {
      text: previewText,
      senderId,
      sentAt: msgData.createdAt ?? admin.firestore.FieldValue.serverTimestamp(),
      type: msgData.type ?? "TEXT",
    };

    // 2. Chat-Dokument aktualisieren
    await chatRef.set(
      {
        lastMessage: lastMsgSummary,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        unreadCount: {
          [recipientId]: admin.firestore.FieldValue.increment(1),
        },
      },
      { merge: true }
    );

    // DSGVO-Schutz: Falls der Chat oder die Verknüpfung widerrufen (`REVOKED`) wurde, keine Mitteilungen/Pushes senden
    if (
      chatData.status === "REVOKED" ||
      (athleteId && coachId && !(await isCoachLinkActive(db, athleteId, coachId)))
    ) {
      return;
    }

    // 3. In-App-Mitteilung (`CHAT_MESSAGE`) für Empfänger schreiben (Phase 2.6)
    try {
      const senderDoc = await db.collection("users").doc(senderId).get();
      const senderProfile = senderDoc.data()?.profile;
      const senderName =
        senderProfile?.displayName ||
        [senderProfile?.firstName, senderProfile?.lastName]
          .filter(Boolean)
          .join(" ")
          .trim() ||
        "ORBIT";
      await createInAppNotification({
        recipientId,
        type: "CHAT_MESSAGE",
        title: `Neue Nachricht von ${senderName}`,
        titleEn: `New message from ${senderName}`,
        body: previewText.slice(0, 160),
        bodyEn: previewTextEn.slice(0, 160),
        route: `/chat/${chatId}?athleteId=${athleteId}&name=${encodeURIComponent(senderName)}`,
        targetId: chatId,
        targetType: "CHAT",
      });
    } catch (_) {
      // In-App-Mitteilung blockiert niemals die Zustellung der Nachricht
    }

    // 4. Push-Benachrichtigung an Empfänger senden
    await sendChatPushNotification(recipientId, senderId, lastMsgSummary.text, chatId);
  }
);

/**
 * Prüft, ob zwischen Athlet und Trainer aktuell eine aktive Verknüpfung (`ACTIVE`) besteht.
 * Verhindert DSGVO-konform, dass getrennte (`REVOKED`) Coaches noch Mitteilungen erhalten.
 */
async function isCoachLinkActive(
  db: admin.firestore.Firestore,
  athleteId: string,
  coachId: string
): Promise<boolean> {
  const linkSnap = await db.collection("coachLinks").doc(`${athleteId}_${coachId}`).get();
  return linkSnap.exists && linkSnap.data()?.status === "ACTIVE";
}

/**
 * Firestore-Trigger bei Aktualisierung des Gelesen-Zustands (`chats/{chatId}/state/{uid}`).
 * Setzt den serverseitigen Ungelesen-Zähler (`unreadCount[uid]`) auf `0` zurück,
 * sobald ein Teilnehmer den 1:1-Chat öffnet und als gelesen markiert.
 */
export const onChatStateWritten = onDocumentWritten(
  "chats/{chatId}/state/{uid}",
  async (event) => {
    const after = event.data?.after;
    if (!after || !after.exists) return;

    const { chatId, uid } = event.params;
    const db = admin.firestore();
    const chatRef = db.collection("chats").doc(chatId);
    const chatSnap = await chatRef.get();
    if (!chatSnap.exists) return;

    const chatData = chatSnap.data()!;
    if (chatData.athleteId !== uid && chatData.coachId !== uid) return;

    await chatRef.set(
      {
        unreadCount: {
          [uid]: 0,
        },
      },
      { merge: true }
    );
  }
);

/**
 * Firestore-Trigger bei einem neuen Kommentar direkt an einer absolvierten Aktivität
 * (`activities/{activityId}/comments/{commentId}`).
 * Benachrichtigt die jeweils andere Partei (Coach oder Athlet) über das In-App-Mitteilungscenter,
 * sofern beim Coach-Empfänger eine aktive Verknüpfung (`ACTIVE`) vorliegt.
 */
export const onActivityCommentCreated = onDocumentCreated(
  "activities/{activityId}/comments/{commentId}",
  async (event) => {
    const commentData = event.data?.data();
    if (!commentData) return;

    const { activityId } = event.params;
    const authorId = commentData.authorId as string | undefined;
    const text = typeof commentData.text === "string" ? commentData.text.trim() : "";
    if (!authorId || !text) return;

    const db = admin.firestore();
    const actSnap = await db.collection("activities").doc(activityId).get();
    if (!actSnap.exists) return;

    const actData = actSnap.data()!;
    const athleteId = actData.athleteId as string | undefined;
    const coachId = actData.coachId as string | undefined;
    const actTitle = (actData.title as string | undefined) || "Trainingseinheit";
    if (!athleteId) return;

    // Empfänger ermitteln (Athlet -> aktiv verbundener Coach, Coach -> Athlet)
    let recipientId: string | undefined;
    if (authorId === athleteId) {
      recipientId = coachId;
      if (!recipientId) {
        const userSnap = await db.collection("users").doc(athleteId).get();
        recipientId = userSnap.data()?.coachId as string | undefined;
      }
      if (recipientId && !(await isCoachLinkActive(db, athleteId, recipientId))) {
        return; // DSGVO: Getrennte Coaches erhalten keine Kommentar-Mitteilungen
      }
    } else {
      recipientId = athleteId;
    }

    if (!recipientId || recipientId === authorId) return;

    const authorName =
      (commentData.authorName as string | undefined)?.trim() || "ORBIT";

    await createInAppNotification({
      recipientId,
      type: "ACTIVITY_COMMENT",
      title: `Kommentar zu „${actTitle}“`,
      titleEn: `Comment on "${actTitle}"`,
      body: `${authorName}: ${text.slice(0, 140)}`,
      bodyEn: `${authorName}: ${text.slice(0, 140)}`,
      route: `/activities/${activityId}`,
      targetId: activityId,
      targetType: "ACTIVITY",
    });
  }
);

/**
 * Firestore-Trigger bei einem neuen Kommentar an einer geplanten Einheit
 * (`plannedWorkouts/{workoutId}/comments/{commentId}`).
 * Benachrichtigt Coach bzw. Athlet im In-App-Mitteilungscenter (bei Coach nur mit `ACTIVE`-Link).
 */
export const onPlannedWorkoutCommentCreated = onDocumentCreated(
  "plannedWorkouts/{workoutId}/comments/{commentId}",
  async (event) => {
    const commentData = event.data?.data();
    if (!commentData) return;

    const { workoutId } = event.params;
    const authorId = commentData.authorId as string | undefined;
    const text = typeof commentData.text === "string" ? commentData.text.trim() : "";
    if (!authorId || !text) return;

    const db = admin.firestore();
    const workoutSnap = await db.collection("plannedWorkouts").doc(workoutId).get();
    if (!workoutSnap.exists) return;

    const wData = workoutSnap.data()!;
    const athleteId = wData.athleteId as string | undefined;
    const coachId = wData.coachId as string | undefined;
    const wTitle = (wData.title as string | undefined) || "Geplante Einheit";
    if (!athleteId) return;

    let recipientId: string | undefined;
    if (authorId === athleteId) {
      recipientId = coachId;
      if (!recipientId) {
        const userSnap = await db.collection("users").doc(athleteId).get();
        recipientId = userSnap.data()?.coachId as string | undefined;
      }
      if (recipientId && !(await isCoachLinkActive(db, athleteId, recipientId))) {
        return; // DSGVO: Getrennte Coaches erhalten keine Kommentar-Mitteilungen
      }
    } else {
      recipientId = athleteId;
    }

    if (!recipientId || recipientId === authorId) return;

    const authorName =
      (commentData.authorName as string | undefined)?.trim() || "ORBIT";

    await createInAppNotification({
      recipientId,
      type: "ACTIVITY_COMMENT",
      title: `Kommentar zu „${wTitle}“`,
      titleEn: `Comment on "${wTitle}"`,
      body: `${authorName}: ${text.slice(0, 140)}`,
      bodyEn: `${authorName}: ${text.slice(0, 140)}`,
      route: "/calendar",
      targetId: workoutId,
      targetType: "PLANNED_WORKOUT",
    });
  }
);

/**
 * Sendet Push-Benachrichtigung unter Einhaltung von Privatsphäre, Einstellungen und Ruhezeiten.
 */
export async function sendChatPushNotification(
  recipientId: string,
  senderId: string,
  previewText: string,
  chatId: string
): Promise<void> {
  const db = admin.firestore();

  // Empfänger-Einstellungen prüfen
  const recipientDoc = await db.collection("users").doc(recipientId).get();
  if (!recipientDoc.exists) return;
  const recipientData = recipientDoc.data()!;

  const notificationsSettings = recipientData.settings?.notifications ?? {};
  if (notificationsSettings.chat === false) {
    return; // Chat-Benachrichtigungen vom Nutzer deaktiviert
  }

  // Ruhezeiten prüfen (unterstützt V2 `start`/`end` & Legacy `from`/`to` in Nutzer-Zeitzone bzw. Europe/Berlin)
  const quietHours = recipientData.settings?.quietHours;
  const quietFrom = quietHours?.start ?? quietHours?.from;
  const quietTo = quietHours?.end ?? quietHours?.to;
  const userTz =
    typeof recipientData.profile?.timezone === "string" && recipientData.profile.timezone.trim().length > 0
      ? recipientData.profile.timezone.trim()
      : "Europe/Berlin";
  if (quietHours && quietHours.enabled !== false && isQuietTime(quietFrom, quietTo, new Date(), userTz)) {
    return; // Aktuell in Ruhezeit -> Push unterdrücken (Nachricht bleibt im Chat)
  }

  // Sender-Name für Titel ermitteln
  const senderDoc = await db.collection("users").doc(senderId).get();
  const senderName = senderDoc.data()?.profile?.displayName ?? "Dein Trainingspartner";

  // Geräte-Tokens des Empfängers laden
  const devicesSnap = await db.collection("users").doc(recipientId).collection("devices").get();
  if (devicesSnap.empty) return;

  const tokensWithDoc: { token: string; docId: string }[] = [];
  devicesSnap.forEach((doc) => {
    const t = doc.data().fcmToken as string;
    if (t) tokensWithDoc.push({ token: t, docId: doc.id });
  });

  if (tokensWithDoc.length === 0) return;

  // Datensparsamer Push: Text nur wenn explizit aktiviert
  const showPreview = notificationsSettings.preview === true;
  const bodyText = showPreview ? previewText : "Du hast eine neue Nachricht in ORBIT.";

  const messagePayload: admin.messaging.MulticastMessage = {
    tokens: tokensWithDoc.map((d) => d.token),
    notification: {
      title: `Neue Nachricht von ${senderName}`,
      body: bodyText,
    },
    data: {
      click_action: "FLUTTER_NOTIFICATION_CLICK",
      type: "CHAT",
      chatId,
    },
    android: {
      priority: "high",
      notification: {
        channelId: "chat_messages",
      },
    },
    apns: {
      payload: {
        aps: {
          sound: "default",
          badge: 1,
        },
      },
    },
  };

  try {
    const response = await admin.messaging().sendEachForMulticast(messagePayload);

    // Ungültige Tokens bereinigen
    const tokensToDelete: string[] = [];
    response.responses.forEach((resp, idx) => {
      if (!resp.success && resp.error) {
        const code = resp.error.code;
        if (
          code === "messaging/invalid-registration-token" ||
          code === "messaging/registration-token-not-registered"
        ) {
          tokensToDelete.push(tokensWithDoc[idx].docId);
        }
      }
    });

    for (const docId of tokensToDelete) {
      await db.collection("users").doc(recipientId).collection("devices").doc(docId).delete();
    }
  } catch (err) {
    // Fehler bei Push-Versand protokollieren (ohne PII)
  }
}

/**
 * Prüft, ob ein Zeitpunkt `now` innerhalb der definierten Ruhezeit (`fromStr`..`toStr`) liegt.
 * Nutzt optional eine IANA-Zeitzone (z. B. `"Europe/Berlin"`), damit Cloud-Functions-Instanzen
 * in UTC deutsche Ruhezeiten nicht um 1–2 Stunden verschieben; ohne `timeZone` wird die lokale
 * Zeit des übergebenen `Date`-Objekts genutzt (abwärtskompatibel für bestehende Unit-Tests).
 */
export function isQuietTime(
  fromStr?: string,
  toStr?: string,
  now = new Date(),
  timeZone?: string
): boolean {
  if (!fromStr || !toStr) return false;

  const [fromH, fromM] = fromStr.split(":").map(Number);
  const [toH, toM] = toStr.split(":").map(Number);
  if (Number.isNaN(fromH) || Number.isNaN(fromM) || Number.isNaN(toH) || Number.isNaN(toM)) {
    return false;
  }

  let hours = now.getHours();
  let minutes = now.getMinutes();

  if (timeZone) {
    try {
      const parts = new Intl.DateTimeFormat("en-GB", {
        timeZone,
        hour: "2-digit",
        minute: "2-digit",
        hour12: false,
      }).formatToParts(now);
      const hPart = Number(parts.find((p) => p.type === "hour")?.value);
      const mPart = Number(parts.find((p) => p.type === "minute")?.value);
      if (!Number.isNaN(hPart) && !Number.isNaN(mPart)) {
        hours = hPart === 24 ? 0 : hPart;
        minutes = mPart;
      }
    } catch (_) {
      // Fallback auf Date-Instanz bei ungültigem Zeitzonen-String
    }
  }

  const currentMinutes = hours * 60 + minutes;
  const fromMinutes = fromH * 60 + fromM;
  const toMinutes = toH * 60 + toM;

  if (fromMinutes <= toMinutes) {
    return currentMinutes >= fromMinutes && currentMinutes <= toMinutes;
  }
  // Geht über Mitternacht (z. B. 22:00 bis 07:00)
  return currentMinutes >= fromMinutes || currentMinutes <= toMinutes;
}

/**
 * Validiert eine Teilnehmer-UID gegen Pfadtrenner oder Traversal.
 */
function isSafeParticipantId(val: unknown): val is string {
  if (typeof val !== "string") return false;
  const t = val.trim();
  return t.length > 0 && t.length <= 128 && !t.includes("/") && !t.includes("..");
}

/**
 * Idempotente Callable-Function zur Heilung fehlender 1:1-Chat-Dokumente (`chats/{athleteId}_{coachId}`)
 * für bestehende V1-Bestands-Verknüpfungen (`coachLinks/{athleteId}_{coachId}.status === "ACTIVE"`).
 *
 * Warum: `firestore.rules` verbietet Clients jedes Schreiben auf `chats/{chatId}` (`allow write: if false`).
 * Bestehende V1-Links wurden vor dem V2-Trigger `onCoachLinkChanged` angelegt und besitzen daher oft
 * noch kein `chats`-Dokument. Diese Funktion legt es serverseitig sicher und ohne Überschreiben an.
 */
export const ensureActiveCoachChat = onCall(
  { region: "europe-west3", enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Authentication is required.");
    }

    const rawAthleteId = request.data?.athleteId;
    const rawCoachId = request.data?.coachId;
    if (!isSafeParticipantId(rawAthleteId) || !isSafeParticipantId(rawCoachId)) {
      throw new HttpsError("invalid-argument", "Valid athleteId and coachId are required.");
    }

    const athleteId = rawAthleteId.trim();
    const coachId = rawCoachId.trim();
    if (athleteId === coachId) {
      throw new HttpsError("invalid-argument", "athleteId and coachId must differ.");
    }
    if (uid !== athleteId && uid !== coachId) {
      throw new HttpsError(
        "permission-denied",
        "Only participants of the coach-athlete link may initialize this chat."
      );
    }

    const db = admin.firestore();
    const canonicalId = `${athleteId}_${coachId}`;
    const linkSnap = await db.collection("coachLinks").doc(canonicalId).get();
    const linkData = linkSnap.data();
    if (!linkSnap.exists || linkData?.status !== "ACTIVE") {
      throw new HttpsError(
        "failed-precondition",
        "An active coach-athlete link is required to open this chat."
      );
    }

    const chatRef = db.collection("chats").doc(canonicalId);
    const result = await db.runTransaction(async (tx) => {
      const chatSnap = await tx.get(chatRef);
      if (chatSnap.exists) {
        // Bestehenden Chat niemals überschreiben (idempotent)
        return {
          chatId: canonicalId,
          created: false,
          status: (chatSnap.data()?.status as string | undefined) || "ACTIVE",
        };
      }

      const athleteName =
        typeof linkData?.athleteName === "string" && linkData.athleteName.trim()
          ? linkData.athleteName.trim()
          : undefined;
      const coachName =
        typeof linkData?.coachName === "string" && linkData.coachName.trim()
          ? linkData.coachName.trim()
          : undefined;

      tx.create(chatRef, {
        athleteId,
        coachId,
        ...(athleteName ? { athleteName } : {}),
        ...(coachName ? { coachName } : {}),
        participants: [athleteId, coachId],
        status: "ACTIVE",
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });

      return {
        chatId: canonicalId,
        created: true,
        status: "ACTIVE",
      };
    });

    return result;
  }
);
