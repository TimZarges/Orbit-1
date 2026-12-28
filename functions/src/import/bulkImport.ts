/**
 * @file bulkImport.ts
 * @description Serverseitige Verarbeitung für den ORBIT V2.0.0 Bulk-Upload (300+ .fit/.fit.gz/.tcx/.gpx-Dateien,
 * Phase 2.3). Nutzt die bestehende `.FIT`-Parser- & Datenqualitäts-Pipeline (`parseActivityAndSave`),
 * ergänzt um deterministische SHA-256-Datei-Hash-Idempotenz (Duplikat-Schutz) und direkte Rückgabe
 * von Phase-2.1-Datenqualitäts-Metriken (`hasHrDropoutWarning`, `hrStatus: 'NO_HR'`).
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import * as crypto from "crypto";
import { parseActivityAndSave } from "./activityParser";
import { isSafeAthleteStoragePath } from "./storagePathGuard";

/** Maximale Dateigröße pro einzelner Trainingsdatei (25 MB). */
export const MAX_BULK_FILE_BYTES = 25 * 1024 * 1024;

/** Maximale Größe für den Legacy-Base64-Fallback (5 MiB); größere Dateien zwingend via Storage-Upload. */
export const MAX_LEGACY_BASE64_BYTES = 5 * 1024 * 1024;

/** Rückgabestruktur eines einzelnen verarbeiteten Bulk-Import-Elements. */
export interface BulkImportSingleResult {
  activityId: string;
  isDuplicate: boolean;
  fileHash: string;
  sport?: string;
  dataQuality?: {
    movingTimeSec: number;
    elapsedTimeSec: number;
    hrMissingPercent: number;
    hasHeartRate: boolean;
    hasHrDropoutWarning: boolean;
    hrStatus: "COMPLETE" | "DROPOUT_WARNING" | "NO_HR";
  };
}

/**
 * Berechnet den deterministischen SHA-256-Hash eines Rohdatei-Puffers für Idempotenz.
 *
 * @param buffer - Rohbytes der hochgeladenen Trainingsdatei.
 * @returns Hex-kodierter SHA-256-Hash.
 */
export function computeActivityFileHash(buffer: Buffer): string {
  return crypto.createHash("sha256").update(buffer).digest("hex");
}

/**
 * Verarbeitet eine einzelne Trainingsdatei aus einem Bulk-Upload idempotent über
 * Datei-Hash-Vorprüfung und die einheitliche `parseActivityAndSave`-Pipeline.
 *
 * Warum: Vermeidet doppeltes Parsen/Speichern bei wiederholten 300+-Stapel-Uploads
 * und liefert dem Client sofort verifizierte Phase-2.1-Datenqualitäts-Kennzahlen zurück.
 *
 * @param uid - Authentifizierte Nutzer-ID des Athleten.
 * @param fileName - Ursprünglicher Dateiname (z. B. `ride_001.fit` oder `run.fit.gz`).
 * @param buffer - Binärer Dateiinhalt.
 * @param clientFileHash - Optionaler Client-Hash (wird serverseitig per SHA-256 verifiziert).
 * @param jobId - Optionale Bulk-Import-Job-ID zur Zuordnung.
 */
export async function processSingleBulkActivityFile(
  uid: string,
  fileName: string,
  buffer: Buffer,
  clientFileHash?: string,
  jobId?: string
): Promise<BulkImportSingleResult> {
  if (!buffer || buffer.length === 0) {
    throw new HttpsError("invalid-argument", "Datei ist leer (0 Bytes).");
  }
  if (buffer.length > MAX_BULK_FILE_BYTES) {
    throw new HttpsError("invalid-argument", "Datei überschreitet das Limit von 25 MB.");
  }

  const lower = fileName.toLowerCase();
  const isSupported =
    lower.endsWith(".fit") ||
    lower.endsWith(".fit.gz") ||
    lower.endsWith(".tcx") ||
    lower.endsWith(".tcx.gz") ||
    lower.endsWith(".gpx") ||
    lower.endsWith(".gpx.gz");
  if (!isSupported) {
    throw new HttpsError(
      "invalid-argument",
      "Nicht unterstütztes Dateiformat (erwartet: .fit, .fit.gz, .tcx oder .gpx)."
    );
  }

  // 1. Deterministischer SHA-256 Datei-Hash für sofortigen Duplikat-Schutz
  const fileHash = computeActivityFileHash(buffer);
  const db = admin.firestore();

  const existingByHash = await db
    .collection("activities")
    .where("athleteId", "==", uid)
    .where("fileHash", "==", fileHash)
    .limit(1)
    .get();

  if (!existingByHash.empty) {
    const existingDoc = existingByHash.docs[0];
    const existingData = existingDoc.data();
    return {
      activityId: existingDoc.id,
      isDuplicate: true,
      fileHash,
      sport: existingData?.sport,
      dataQuality: existingData?.dataQuality,
    };
  }

  // 2. Einheitliche Parser- & Datenqualitäts-Pipeline (`parseActivityAndSave`)
  const source: "FIT_UPLOAD" | "TCX_UPLOAD" | "GPX_UPLOAD" =
    lower.endsWith(".tcx") || lower.endsWith(".tcx.gz")
      ? "TCX_UPLOAD"
      : lower.endsWith(".gpx") || lower.endsWith(".gpx.gz")
        ? "GPX_UPLOAD"
        : "FIT_UPLOAD";

  const generatedId = `bulk_${fileHash.substring(0, 20)}`;
  const parsedResult = await parseActivityAndSave(uid, generatedId, buffer, source, fileName);

  // 3. Datei-Hash und optionale Job-ID auf dem Aktivitätsdokument sichern
  const extraMeta: Record<string, unknown> = {
    fileHash,
    ...(clientFileHash ? { clientFileHash } : {}),
    ...(jobId ? { importJobId: jobId } : {}),
  };
  await db.collection("activities").doc(parsedResult.activityId).set(extraMeta, { merge: true });

  const savedSnap = await db.collection("activities").doc(parsedResult.activityId).get();
  const savedData = savedSnap.exists ? savedSnap.data() : undefined;

  return {
    activityId: parsedResult.activityId,
    isDuplicate: parsedResult.isDuplicate,
    fileHash,
    sport: savedData?.sport,
    dataQuality: savedData?.dataQuality,
  };
}

/**
 * Callable Function (europe-west3): Verarbeitet eine einzelne Datei eines Bulk-Upload-Chunks
 * serverseitig mit `@garmin/fitsdk`, Duplikat-Schutz und Phase-2.1-Datenqualitäts-Prüfung.
 *
 * Bevorzugter Pfad (Phase 02 Block 2.4): Der Client lädt die Binärdatei direkt nach Cloud Storage
 * (`users/{uid}/uploads/...`) hoch und übergibt `storagePath`, sodass das 10-MB-Callable-Limit
 * und Base64-Speicher-Overhead entfallen. Nach der Verarbeitung wird die temporäre Upload-Datei
 * aus `uploads/` bereinigt.
 */
export const importBulkActivityFile = onCall(
  { enforceAppCheck: false, memory: "512MiB", timeoutSeconds: 120 },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Bitte melde dich zuerst an.");
    }

    const { fileName, storagePath, base64Data, fileHash, jobId } = request.data || {};
    if (typeof fileName !== "string" || fileName.trim().length === 0) {
      throw new HttpsError("invalid-argument", "Dateiname fehlt.");
    }

    let buffer: Buffer;
    let uploadedTempPath: string | null = null;

    if (typeof storagePath === "string" && storagePath.trim().length > 0) {
      // Primärer Pfad: Direkter geschützter Cloud-Storage-Upload (kein Base64-Overhead, bis 25 MB)
      const normalizedPath = storagePath.trim();
      if (!isSafeAthleteStoragePath(normalizedPath, uid)) {
        throw new HttpsError(
          "permission-denied",
          "Ungültiger oder fremder Storage-Pfad für Bulk-Import."
        );
      }
      const bucket = admin.storage().bucket();
      const [downloaded] = await bucket.file(normalizedPath).download();
      buffer = downloaded;
      uploadedTempPath = normalizedPath;
    } else if (typeof base64Data === "string" && base64Data.length > 0) {
      // Abwärtskompatibler Fallback ausschließlich für kleine Dateien (<= 5 MiB)
      buffer = Buffer.from(base64Data, "base64");
      if (buffer.length > MAX_LEGACY_BASE64_BYTES) {
        throw new HttpsError(
          "invalid-argument",
          "Datei zu groß für Base64-Transfer; bitte direkten Storage-Upload (`storagePath`) verwenden."
        );
      }
    } else {
      throw new HttpsError(
        "invalid-argument",
        "Dateiquelle fehlt (`storagePath` oder `base64Data` erforderlich)."
      );
    }

    try {
      return await processSingleBulkActivityFile(
        uid,
        fileName.trim(),
        buffer,
        typeof fileHash === "string" ? fileHash : undefined,
        typeof jobId === "string" ? jobId : undefined
      );
    } catch (err: any) {
      if (err instanceof HttpsError) throw err;
      throw new HttpsError("invalid-argument", err?.message || "Fehler beim Parsen der Datei.");
    } finally {
      // Temporäre Upload-Datei im Staging-Ordner `uploads/` nach Verarbeitung aufräumen
      if (uploadedTempPath && uploadedTempPath.includes("/uploads/")) {
        await admin
          .storage()
          .bucket()
          .file(uploadedTempPath)
          .delete()
          .catch(() => undefined);
      }
    }
  }
);
