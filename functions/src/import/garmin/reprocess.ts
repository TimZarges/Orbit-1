/**
 * @file import/garmin/reprocess.ts
 * @description Idempotentes Nachverarbeiten (Reprocessing) bereits im Cloud Storage
 * archivierter `.fit`-Dateien (`users/{uid}/rawActivities/*.fit`), um durch frühere
 * `activityDetails`-Race-Conditions überschriebene `streams/{id}.json.gz` und
 * `gpxPreviewPoints` verlustfrei wiederherzustellen.
 *
 * Architektur-Einordnung: Garmin-Import-Wartungsmodul (`functions/src/import/garmin/`).
 * Erzeugt niemals Duplikate und lässt bereits vorhandene Runden (`laps`) unangetastet.
 */

import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";
import { FieldValue, Timestamp } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import * as zlib from "zlib";
import {
  buildGpxPreviewPoints,
  parseActivityBuffer,
} from "../activityParser";
import {
  isSafeAthleteStoragePath,
  isSafeDocumentId,
} from "../storagePathGuard";
import { stripUndefinedDeep } from "./webhook";

/** Maximale Anzahl Aktivitäten pro Reprocessing-Aufruf (Schutz vor Timeouts/DoS). */
const MAX_REPROCESS_ACTIVITIES = 50;

/** Maximales Rückblick-Fenster in Tagen für die automatische Auswahl. */
const MAX_REPROCESS_DAYS = 180;

/** Aktuelle Schema-Version für die serverseitige Idempotenz-Markierung nach dem Reprocessing. */
export const FIT_STREAM_REPROCESS_VERSION = 1;

/** Ergebnis-Zusammenfassung eines `.fit`-Stream-Reprocessing-Laufs. */
export interface ReprocessFitStreamsResult {
  processed: number;
  restoredStreams: number;
  restoredGps: number;
  skipped: number;
  errors: number;
  restoredActivityIds: string[];
}

/** Optionale Filter-Parameter für `reprocessFitStreamsForUser`. */
export interface ReprocessFitStreamsOptions {
  /** Optionale Liste konkreter Aktivitäts-IDs (max. 50). */
  activityIds?: string[];
  /** Zeitfenster in Tagen rückwirkend, falls `activityIds` leer ist (Standard: 30). */
  days?: number;
  /** Obergrenze für die Anzahl verarbeiteter Aktivitäten (Standard: 30, Max: 50). */
  maxActivities?: number;
  /**
   * Wenn `true` (Standard bei automatischer Selbstheilung), werden Aktivitäten mit
   * bereits gesetzter `fitStreamReprocessVersion >= 1` sofort übersprungen.
   * Verhindert Endlosschleifen bei Aktivitäten ohne echte GPS-/1-Hz-Sensoren.
   */
  onlyIfNeeded?: boolean;
}

/**
 * Prüft, ob ein gegebener Storage-Pfad auf eine `.fit`- oder `.fit.gz`-Datei verweist.
 *
 * @param filePath Zu prüfender Pfad
 * @returns `true`, falls `.fit` oder `.fit.gz`
 */
function isFitStoragePath(filePath: unknown): filePath is string {
  if (typeof filePath !== "string") return false;
  const lower = filePath.toLowerCase();
  return lower.endsWith(".fit") || lower.endsWith(".fit.gz");
}

/**
 * Sucht den verifizierten `.fit`-Rohdateipfad einer Aktivität im eigenen
 * Cloud-Storage-Bereich `users/{uid}/rawActivities/...`.
 *
 * Warum: Prüft zuerst `rawFilePath` am Firestore-Dokument und fällt auf die
 * Standard-Garmin-Ablage `users/{uid}/rawActivities/{activityId}.fit(.gz)` zurück,
 * falls ein früherer `activityDetails`-Webhook `rawFilePath` auf `.json` überschrieben hat.
 *
 * @param bucket Cloud-Storage-Bucket
 * @param uid Eigentümer-UID
 * @param activityId Aktivitäts-ID
 * @param existingRawPath Bisheriger `rawFilePath` aus Firestore
 * @returns Verifizierter existierender Storage-Pfad oder `null`
 */
async function resolveExistingFitStoragePath(
  bucket: ReturnType<admin.storage.Storage["bucket"]>,
  uid: string,
  activityId: string,
  existingRawPath: unknown
): Promise<string | null> {
  const candidates: string[] = [];

  if (isFitStoragePath(existingRawPath) && isSafeAthleteStoragePath(existingRawPath, uid)) {
    candidates.push(existingRawPath);
  }

  const defaultFitPath = `users/${uid}/rawActivities/${activityId}.fit`;
  if (!candidates.includes(defaultFitPath) && isSafeAthleteStoragePath(defaultFitPath, uid)) {
    candidates.push(defaultFitPath);
  }

  const defaultFitGzPath = `users/${uid}/rawActivities/${activityId}.fit.gz`;
  if (!candidates.includes(defaultFitGzPath) && isSafeAthleteStoragePath(defaultFitGzPath, uid)) {
    candidates.push(defaultFitGzPath);
  }

  for (const candidate of candidates) {
    try {
      const file = bucket.file(candidate);
      const [exists] = await file.exists();
      if (exists) {
        return candidate;
      }
    } catch {
      // Nächsten Kandidaten prüfen
    }
  }

  return null;
}

/**
 * Verarbeitet bestehende `.fit`-Dateien eines Athleten idempotent neu durch
 * `parseActivityBuffer`, um überschriebene `streams/{id}.json.gz` und
 * `gpxPreviewPoints` wiederherzustellen.
 *
 * Was: Lädt archivierte `.fit`-Dateien aus Cloud Storage, erzeugt die 1-Hz-Stream-Datei
 * neu und aktualisiert ausschließlich Stream-/GPS-Metadaten per `{ merge: true }`.
 * Warum: Behebt fehlende 1-Hz-Charts und GPS-Tracks bei bereits importierten Aktivitäten,
 * ohne Duplikate zu erzeugen oder bestehende `laps` zu verändern.
 *
 * @param uid Eigentümer-UID (strikt auf eigene Dokumente beschränkt)
 * @param options Optionale Eingrenzung über `activityIds`, `days` und `maxActivities`
 * @returns Strukturierte Statistik über wiederhergestellte Aktivitäten
 */
export async function reprocessFitStreamsForUser(
  uid: string,
  options: ReprocessFitStreamsOptions = {}
): Promise<ReprocessFitStreamsResult> {
  if (!isSafeDocumentId(uid)) {
    throw new HttpsError("invalid-argument", "Ungültige Nutzer-ID.");
  }

  const db = admin.firestore();
  const bucket = admin.storage().bucket();

  const limit = Math.min(
    MAX_REPROCESS_ACTIVITIES,
    Math.max(1, Math.floor(options.maxActivities ?? 30))
  );

  // 1. Ziel-Aktivitäten strikt im Eigentum von `uid` ermitteln
  const targetDocs: Array<{
    id: string;
    ref: FirebaseFirestore.DocumentReference;
    data: Record<string, any>;
  }> = [];

  if (Array.isArray(options.activityIds) && options.activityIds.length > 0) {
    const uniqueIds = Array.from(new Set(options.activityIds)).slice(0, limit);
    for (const rawId of uniqueIds) {
      if (!isSafeDocumentId(rawId)) continue;
      const docRef = db.collection("activities").doc(rawId);
      const snap = await docRef.get();
      if (!snap.exists) continue;
      const data = snap.data() || {};
      // Strikter Ownership-Schutz: fremde Aktivitäten niemals lesen oder ändern
      if (data.athleteId !== uid) continue;
      targetDocs.push({ id: snap.id, ref: docRef, data });
    }
  } else {
    const days = Math.min(MAX_REPROCESS_DAYS, Math.max(1, Math.floor(options.days ?? 30)));
    const cutoffTs = Timestamp.fromMillis(Date.now() - days * 86400 * 1000);
    const snap = await db
      .collection("activities")
      .where("athleteId", "==", uid)
      .where("startTimeUtc", ">=", cutoffTs)
      .orderBy("startTimeUtc", "desc")
      .limit(limit)
      .get();

    for (const doc of snap.docs) {
      targetDocs.push({ id: doc.id, ref: doc.ref, data: doc.data() || {} });
    }
  }

  const result: ReprocessFitStreamsResult = {
    processed: 0,
    restoredStreams: 0,
    restoredGps: 0,
    skipped: 0,
    errors: 0,
    restoredActivityIds: [],
  };

  // 2. Jede gefundene Aktivität idempotent neu parsen (nur Stream + GPS + rawFilePath)
  for (const item of targetDocs) {
    try {
      // Server-Idempotenz-Guard für automatische Selbstheilung:
      // Bereits geprüfte Aktivitäten niemals wiederholt aus Storage laden/parsen
      const currentReprocessVersion = Number(item.data.fitStreamReprocessVersion ?? 0);
      if (options.onlyIfNeeded && currentReprocessVersion >= FIT_STREAM_REPROCESS_VERSION) {
        result.skipped += 1;
        continue;
      }

      const fitPath = await resolveExistingFitStoragePath(
        bucket,
        uid,
        item.id,
        item.data.rawFilePath
      );

      if (!fitPath) {
        // Bei automatischer Heilung einmalig markieren, damit Aktivitäten ohne .fit-Rohdatei
        // beim nächsten Öffnen keinen erneuten Storage-Lookup auslösen
        if (options.onlyIfNeeded) {
          await item.ref.set(
            {
              fitStreamReprocessVersion: FIT_STREAM_REPROCESS_VERSION,
              fitStreamReprocessedAt: FieldValue.serverTimestamp(),
            },
            { merge: true }
          );
        }
        result.skipped += 1;
        continue;
      }

      const [fitBuffer] = await bucket.file(fitPath).download();
      const parsed = await parseActivityBuffer(fitBuffer, fitPath);

      const updatePayload: Record<string, any> = {
        rawFilePath: fitPath,
        dataQuality: parsed.dataQuality,
        fitStreamReprocessVersion: FIT_STREAM_REPROCESS_VERSION,
        fitStreamReprocessedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      };

      // 1-Hz-Streams als .json.gz in Cloud Storage wiederherstellen
      let restoredStreamForDoc = false;
      if (parsed.streams && parsed.streams.length > 0) {
        const streamsPath = `users/${uid}/streams/${item.id}.json.gz`;
        if (isSafeAthleteStoragePath(streamsPath, uid)) {
          const streamGz = zlib.gzipSync(Buffer.from(JSON.stringify(parsed.streams), "utf-8"));
          await bucket.file(streamsPath).save(streamGz, {
            contentType: "application/gzip",
            metadata: { contentEncoding: "gzip" },
          });
          updatePayload.streamsPath = streamsPath;
          restoredStreamForDoc = true;
          result.restoredStreams += 1;
        }
      }

      // Kompakte GPX-Vorschau (max. 48 Punkte) wiederherstellen
      const gpxPreviewPoints = buildGpxPreviewPoints(parsed.streams, 48);
      if (gpxPreviewPoints && gpxPreviewPoints.length >= 2) {
        updatePayload.gpxPreviewPoints = gpxPreviewPoints;
        result.restoredGps += 1;
      }

      // Bestehende Laps NIEMALS überschreiben; nur ergänzen, wenn das Dokument noch keine hat
      const hasExistingLaps = Array.isArray(item.data.laps) && item.data.laps.length > 0;
      if (!hasExistingLaps && Array.isArray(parsed.laps) && parsed.laps.length > 0) {
        updatePayload.laps = parsed.laps;
      }

      await item.ref.set(stripUndefinedDeep(updatePayload), { merge: true });
      result.processed += 1;
      if (restoredStreamForDoc || Boolean(gpxPreviewPoints)) {
        result.restoredActivityIds.push(item.id);
      }
    } catch (err) {
      result.errors += 1;
      logger.warn("reprocess_garmin_fit_activity_failed", {
        activityId: item.id,
        error: err instanceof Error ? err.message : String(err),
      });
    }
  }

  logger.info("reprocess_garmin_fit_streams_completed", {
    processed: result.processed,
    restoredStreams: result.restoredStreams,
    restoredGps: result.restoredGps,
    skipped: result.skipped,
    errors: result.errors,
  });

  return result;
}

/**
 * Cloud Function (Callable, `europe-west3`) zum sicheren, idempotenten Wiederherstellen
 * von 1-Hz-Streams und GPS-Vorschauen aus bereits im Cloud Storage liegenden `.fit`-Dateien
 * des angemeldeten Athleten.
 *
 * Warum: Stellt Aktivitäten wieder her, deren `streams/{id}.json.gz` zuvor durch eine
 * `activityDetails`-Race-Condition überschrieben wurden, ohne Duplikate anzulegen oder
 * bestehende Runden-Auswertungen (`laps`) zu verändern.
 */
export const reprocessGarminFitStreams = onCall(
  {
    region: "europe-west3",
    memory: "512MiB",
    timeoutSeconds: 120,
    enforceAppCheck: false,
  },
  async (request) => {
    const uid = request.auth?.uid;
    if (!uid) {
      throw new HttpsError("unauthenticated", "Anmeldung erforderlich.");
    }

    const rawData = (request.data || {}) as Record<string, unknown>;
    const activityIds = Array.isArray(rawData.activityIds)
      ? rawData.activityIds.filter((id): id is string => typeof id === "string")
      : undefined;
    const days = typeof rawData.days === "number" ? rawData.days : undefined;
    const maxActivities =
      typeof rawData.maxActivities === "number" ? rawData.maxActivities : undefined;
    const onlyIfNeeded = rawData.onlyIfNeeded === true;

    return reprocessFitStreamsForUser(uid, {
      activityIds,
      days,
      maxActivities,
      onlyIfNeeded,
    });
  }
);
