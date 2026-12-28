/**
 * @file deleteActivity.ts
 * @description DSGVO-konforme vollständige Löschung einer Aktivität (Art. 17 DSGVO) in `europe-west3`.
 *
 * Entfernt sowohl das Top-Level-Dokument `activities/{activityId}` inklusive sämtlicher
 * Subcollections (`comments`) als auch etwaige Legacy-Spiegelungen unter `users/{uid}/activities/{id}`
 * sowie alle zugehörigen Cloud-Storage-Dateien (`fit/`, `streams/`, `rawActivities/`).
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import {
  isSafeAthleteStoragePath,
  isSafeDocumentId,
} from "./storagePathGuard";

/**
 * Löscht eine Aktivität des authentifizierten Athleten rückstandslos aus Firestore und Cloud Storage.
 */
export const deleteActivity = onCall(
  { region: "europe-west3", enforceAppCheck: false },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "User must be authenticated.");
    }

    const { activityId, athleteId } = request.data || {};
    if (!isSafeDocumentId(activityId) || !isSafeDocumentId(athleteId)) {
      throw new HttpsError("invalid-argument", "Valid activityId and athleteId are required.");
    }

    if (uid !== athleteId) {
      throw new HttpsError("permission-denied", "Only the athlete can delete their activities.");
    }

    const db = admin.firestore();
    const bucket = admin.storage().bucket();

    const activityRef = db.collection("activities").doc(activityId);
    const doc = await activityRef.get();

    if (!doc.exists) {
      throw new HttpsError("not-found", "Activity not found.");
    }

    const docData = doc.data() || {};
    if (docData.athleteId !== athleteId) {
      throw new HttpsError("permission-denied", "Athlete ID mismatch.");
    }

    // 1. Aktivitätsdokument inkl. Kommentar-Subcollection rekursiv löschen
    if (typeof db.recursiveDelete === "function") {
      await db.recursiveDelete(activityRef);
    } else {
      await activityRef.delete();
    }

    // Legacy-Spiegelpfad unter users/{athleteId}/activities/{activityId} ebenfalls bereinigen
    await db
      .collection("users")
      .doc(athleteId)
      .collection("activities")
      .doc(activityId)
      .delete()
      .catch(() => undefined);

    // 2. Sämtliche zugehörigen Dateien in Cloud Storage entfernen (fit, streams & rawActivities)
    const storagePaths = new Set<string>([
      `users/${athleteId}/fit/${activityId}.fit`,
      `users/${athleteId}/streams/${activityId}.json.gz`,
      `users/${athleteId}/rawActivities/${activityId}.fit`,
      `users/${athleteId}/rawActivities/${activityId}.tcx`,
      `users/${athleteId}/rawActivities/${activityId}.gpx`,
      `users/${athleteId}/rawActivities/${activityId}.json`,
    ]);
    // Zusätzliche Pfade aus dem Dokument nur löschen, wenn sie strikt unter users/{athleteId}/ liegen (IDOR-Schutz)
    if (isSafeAthleteStoragePath(docData.rawFilePath, athleteId)) {
      storagePaths.add(String(docData.rawFilePath).trim());
    }
    if (isSafeAthleteStoragePath(docData.streamsPath, athleteId)) {
      storagePaths.add(String(docData.streamsPath).trim());
    }

    await Promise.allSettled(
      Array.from(storagePaths).map((filePath) => bucket.file(filePath).delete())
    );

    return { success: true };
  }
);
