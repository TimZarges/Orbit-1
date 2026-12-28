/**
 * Datei-Header: `functions/src/import/storagePathGuard.ts`
 * Zweck: Strikte Pfad-Validierung für Cloud-Storage-Dateipfade eines Athleten
 * gegen Cross-User-Storage-IDOR und Path-Traversal-Angriffe (`..`, URL-Encoding,
 * Backslashes, Null-Bytes oder fremde `users/{otherUid}/`-Präfixe).
 * Architektur-Einordnung: Import-/Sicherheits-Hilfsmodul (`functions/src/import/`),
 * gemeinsam genutzt von `downloadActivityFit`, `deleteActivity` und `processFitUpload`.
 */

/** Erlaubte Unterordner innerhalb von `users/{athleteId}/` für Trainingsdateien. */
const ALLOWED_ATHLETE_SUBFOLDERS = new Set([
  "rawActivities",
  "fit",
  "streams",
  "uploads",
]);

/** Strikte Validierung für sichere Dokument-/Aktivitäts-IDs ohne Pfadtrenner. */
const SAFE_ID_REGEX = /^[a-zA-Z0-9_-]{1,128}$/;

/**
 * Prüft, ob eine Dokument- oder Aktivitäts-ID frei von Pfadtrennern und Traversal ist.
 *
 * @param id Zu prüfende ID
 * @returns `true`, wenn die ID ausschließlich erlaubte Zeichen enthält
 */
export function isSafeDocumentId(id: unknown): id is string {
  return typeof id === "string" && SAFE_ID_REGEX.test(id);
}

/**
 * Prüft, ob ein Cloud-Storage-Pfad strikt im eigenen Trainingsdatei-Bereich
 * `users/{athleteId}/(rawActivities|fit|streams|uploads)/{filename}` liegt und
 * keinerlei Path-Traversal- oder Encoding-Tricks enthält.
 *
 * Warum: Verhindert Cross-User-IDOR beim Lesen (`downloadActivityFit`) und
 * Löschen (`deleteActivity`) über das privilegierte Firebase Admin SDK.
 *
 * @param rawPath Zu prüfender Storage-Pfad (z. B. aus `rawFilePath` oder `streamsPath`)
 * @param athleteId Erwartete Eigentümer-UID
 * @returns `true`, wenn der Pfad sicher ist; sonst `false`
 */
export function isSafeAthleteStoragePath(rawPath: unknown, athleteId: string): boolean {
  if (typeof rawPath !== "string" || !isSafeDocumentId(athleteId)) {
    return false;
  }

  const trimmed = rawPath.trim();
  if (trimmed.length === 0 || trimmed.length > 512) {
    return false;
  }

  // Rohe Zeichenprüfung: keine führenden Slashes, Backslashes, Null-Bytes oder Traversal
  const lower = trimmed.toLowerCase();
  if (
    trimmed.startsWith("/") ||
    trimmed.includes("\\") ||
    trimmed.includes("\0") ||
    trimmed.includes("..") ||
    lower.includes("%2e") ||
    lower.includes("%2f") ||
    lower.includes("%5c") ||
    lower.includes("%00")
  ) {
    return false;
  }

  // Doppelte Sicherheit: auch nach URL-Dekodierung auf Traversal prüfen
  let decoded = trimmed;
  try {
    decoded = decodeURIComponent(trimmed);
  } catch {
    return false;
  }
  if (
    decoded !== trimmed ||
    decoded.includes("..") ||
    decoded.includes("\\") ||
    decoded.includes("\0")
  ) {
    return false;
  }

  // Exaktes 4-Segment-Schema erzwingen: users/{athleteId}/{subfolder}/{filename}
  const segments = trimmed.split("/");
  if (segments.length !== 4) {
    return false;
  }
  const [root, uid, subfolder, fileName] = segments;
  if (
    root !== "users" ||
    uid !== athleteId ||
    !ALLOWED_ATHLETE_SUBFOLDERS.has(subfolder) ||
    fileName.length === 0 ||
    fileName.startsWith(".")
  ) {
    return false;
  }

  return true;
}

/**
 * Prüft vor dem Überschreiben eines `activities/{activityId}`-Dokuments im Storage-Trigger,
 * ob das Dokument bereits einem anderen Athleten gehört (Schutz vor Activity-ID-Hijacking).
 *
 * @param existingDocData Bestehende Dokumentdaten (falls Dokument existiert)
 * @param uploaderUid UID des hochladenden Nutzers aus dem Storage-Pfad
 * @returns `true`, wenn das Schreiben zulässig ist; `false` bei fremdem Eigentümer
 */
export function isActivityOwnershipValidForUpload(
  existingDocData: Record<string, unknown> | undefined,
  uploaderUid: string
): boolean {
  if (!existingDocData) {
    return true;
  }
  const existingAthleteId = existingDocData.athleteId;
  if (typeof existingAthleteId === "string" && existingAthleteId.trim().length > 0) {
    return existingAthleteId === uploaderUid;
  }
  return true;
}
