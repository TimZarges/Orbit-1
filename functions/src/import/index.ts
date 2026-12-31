import { onObjectFinalized } from "firebase-functions/v2/storage";
import * as admin from "firebase-admin";
import * as logger from "firebase-functions/logger";
import { parseActivityAndSave } from "./activityParser";
import {
  isActivityOwnershipValidForUpload,
  isSafeDocumentId,
} from "./storagePathGuard";

export * from "./activityParser";
export * from "./bulkImport";
export * from "./deleteActivity";
export * from "./garmin";

/**
 * Storage-Trigger für Aktivitäts-Dateiuploads (.fit, .tcx, .gpx, inkl. .gz).
 * Reagiert auf Uploads in users/{uid}/fit/... und users/{uid}/uploads/...
 */
export const processFitUpload = onObjectFinalized(
  {
    bucket: process.env.STORAGE_BUCKET || "orbit-app-mvp.firebasestorage.app",
    memory: "512MiB",
    timeoutSeconds: 120,
  },
  async (event) => {
    const filePath = event.data.name;
    if (!filePath) return;

    // Interne ausgelagerte Garmin-Webhook-Payloads (`system/webhookPayloads/*.json.gz`) sofort lautlos überspringen
    if (filePath.startsWith("system/webhookPayloads/")) {
      return;
    }

    // Unterstützt users/{uid}/fit/{activityId}.ext, users/{uid}/rawActivities/{activityId}.ext oder users/{uid}/uploads/{activityId}.ext
    // Erweiterungen: .fit, .tcx, .gpx (auch komprimiert als .gz)
    const match = filePath.match(/^users\/([^\/]+)\/(?:fit|uploads|rawActivities)\/([^\/]+)\.(fit|tcx|gpx)(?:\.gz)?$/i);
    if (!match) {
      logger.info(`Ignored file (no supported activity extension): ${filePath}`);
      return;
    }

    const uid = match[1];
    const activityId = match[2];
    const extension = match[3].toLowerCase();

    // Sicherheits-Check: UID und Aktivitäts-ID müssen frei von Pfadtrennern/Traversal sein
    if (!isSafeDocumentId(uid) || !isSafeDocumentId(activityId)) {
      logger.warn(`Blocked unsafe uid/activityId in storage trigger: ${filePath}`);
      return;
    }

    // Verhindere Endlosschleifen & Überschreiben, wenn parseActivityAndSave oder handleGarminActivityFile die Datei selbst archiviert hat
    if (
      event.data.metadata?.archivedByBackend === "true" ||
      event.data.metadata?.source === "GARMIN_ACTIVITY_FILE" ||
      event.data.metadata?.source === "BULK_UPLOAD" ||
      activityId.startsWith("garmin_")
    ) {
      logger.info(`Skipping backend-archived or Garmin activity file in storage trigger: ${filePath}`);
      return;
    }

    let source: "FIT_UPLOAD" | "TCX_UPLOAD" | "GPX_UPLOAD" = "FIT_UPLOAD";
    if (extension === "tcx") source = "TCX_UPLOAD";
    else if (extension === "gpx") source = "GPX_UPLOAD";

    const db = admin.firestore();
    const activityRef = db.collection("activities").doc(activityId);

    try {
      // Ownership-Check: Verhindert Activity-ID-Hijacking, falls das Dokument bereits einem anderen Athleten gehört
      const existingSnap = await activityRef.get();
      if (
        existingSnap.exists &&
        !isActivityOwnershipValidForUpload(existingSnap.data(), uid)
      ) {
        logger.warn(
          `Blocked activity hijacking attempt: uid=${uid} tried to overwrite activityId=${activityId}`
        );
        return;
      }

      await activityRef.set({
        athleteId: uid,
        processing: { state: "PROCESSING" },
      }, { merge: true });

      const bucket = admin.storage().bucket(event.data.bucket);
      const file = bucket.file(filePath);
      const [buffer] = await file.download();

      const result = await parseActivityAndSave(uid, activityId, buffer, source, filePath);
      if (result.isDuplicate && result.activityId !== activityId && !existingSnap.exists) {
        // Temporäres PROCESSING-Platzhalterdokument entfernen, damit kein verwaistes Duplikat entsteht
        await activityRef.delete().catch(() => undefined);
      }
      logger.info(`Successfully processed ${source} file ${filePath} -> Activity ID ${result.activityId} (duplicate: ${result.isDuplicate})`);
    } catch (error: any) {
      logger.error(`Error processing activity file ${filePath}:`, error);
      await activityRef.set({
        processing: {
          state: "FAILED",
          errorCode: error.message || String(error),
        },
      }, { merge: true });
    }
  }
);

// Hinweis: Kein doppelter Alias `processActivityUpload`, damit jeder Storage-Upload exakt einmal verarbeitet wird.
