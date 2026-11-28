/**
 * @file calendar/index.ts
 * @description Firestore-Trigger für geplante Trainingseinheiten (`plannedWorkouts/{workoutId}`).
 * Denormalisiert `coachId` ausschließlich bei aktivem Coach-Link (`ACTIVE` + `permissions.calendar`)
 * und erstellt zweisprachige In-App- & Push-Mitteilungen (`WORKOUT_PLANNED`) im Format `dd.mm.yy`.
 */

import { onDocumentWritten } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";
import { createInAppNotification, sendWorkoutUpdatePush } from "../notifications";

/**
 * Formatiert ein ISO-Datum (`yyyy-MM-dd`) ins verbindliche ORBIT-Format `dd.mm.yy`.
 */
function formatIsoDateDdMmYy(rawDate?: string): string | undefined {
  if (!rawDate || typeof rawDate !== "string") return undefined;
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(rawDate.trim());
  if (!m) return rawDate;
  return `${m[3]}.${m[2]}.${m[1].slice(2)}`;
}

/**
 * Firestore-Trigger für geplante Einheiten (`plannedWorkouts/{workoutId}`).
 * 1. Pflegt das denormalisierte `coachId`-Feld für Trainer-Abfragen, sofern
 *    eine aktive Kalender-Freigabe (`permissions.calendar == true`) vorliegt.
 * 2. Sendet eine Push-Benachrichtigung an den Athleten, wenn ein Coach
 *    eine Einheit neu plant oder modifiziert.
 */
export const onPlannedWorkoutWritten = onDocumentWritten("plannedWorkouts/{workoutId}", async (event) => {
  const after = event.data?.after;
  if (!after || !after.exists) return; // Gelöscht -> nichts zu tun

  const data = after.data();
  if (!data) return;

  const athleteId = data.athleteId;
  if (!athleteId) return;

  const db = admin.firestore();

  // 1. Zugeordneten Coach des Athleten laden
  const userDoc = await db.collection("users").doc(athleteId).get();
  const coachId = userDoc.data()?.coachId;

  // Wenn coachId noch nicht gesetzt ist und ein AKTIVER Link mit Kalender-Freigabe besteht, coachId denormalisieren
  if (!data.coachId && coachId) {
    const linkDoc = await db.collection("coachLinks").doc(`${athleteId}_${coachId}`).get();
    if (linkDoc.exists && linkDoc.data()?.status === "ACTIVE") {
      const permissions = linkDoc.data()?.permissions;
      if (permissions?.calendar === true) {
        await after.ref.update({
          coachId: coachId,
        });
      }
    }
  }

  // 2. Push-Benachrichtigung an den Athleten, wenn die Einheit vom Coach stammt
  const authorId = data.authorId || data.createdBy;
  const isCreatedByCoach = (authorId && authorId !== athleteId) || (coachId && authorId === coachId);
  const beforeData = event.data?.before?.exists ? event.data.before.data() : null;

  // Nur pushen, wenn neu erstellt oder relevante Daten geändert wurden
  if (isCreatedByCoach && (!beforeData || beforeData.title !== data.title || beforeData.localDate !== data.localDate)) {
    let coachName: string | undefined;
    if (coachId) {
      const coachUserDoc = await db.collection("users").doc(coachId).get();
      const cData = coachUserDoc.data();
      const cProfile = cData?.profile;
      const combined = [cProfile?.firstName, cProfile?.lastName]
        .filter((v) => typeof v === "string" && v.trim().length > 0)
        .join(" ")
        .trim();
      coachName =
        (typeof cProfile?.displayName === "string" && cProfile.displayName.trim()) ||
        combined ||
        (typeof cData?.displayName === "string" && cData.displayName.trim()) ||
        (typeof cData?.name === "string" && cData.name.trim()) ||
        undefined;
    }

    const formattedDateDe = formatIsoDateDdMmYy(data.localDate) || "demnächst";
    const formattedDateEn = formatIsoDateDdMmYy(data.localDate) || "soon";

    await createInAppNotification({
      recipientId: athleteId,
      type: "WORKOUT_PLANNED",
      title: "Neues Training eingeplant",
      titleEn: "New workout scheduled",
      body: `${coachName ? coachName : "Dein Coach"} hat „${data.title || "Trainingseinheit"}“ für ${formattedDateDe} eingeplant.`,
      bodyEn: `${coachName ? coachName : "Your coach"} scheduled "${data.title || "Workout"}" for ${formattedDateEn}.`,
      route: "/calendar",
      targetId: event.params.workoutId,
      targetType: "PLANNED_WORKOUT",
    });

    await sendWorkoutUpdatePush({
      recipientId: athleteId,
      workoutId: event.params.workoutId,
      title: data.title || "Trainingseinheit",
      date: formattedDateDe,
      coachName,
    });
  }
});
