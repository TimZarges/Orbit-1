/// Datei-Header: `lib/features/activities/services/bulk_fit_upload_engine.dart`
/// Zweck: Kontrollierte, fehlertolerante Chunk-Stapelverarbeitung für 300+
/// Trainingsdateien (`.fit`, `.fit.gz`, `.tcx`, `.gpx`) in ORBIT V2.0.0 (Phase 2.3).
/// Architektur-Einordnung: Service-/Domänenschicht (`lib/features/activities/services/`),
/// mit parallelen Chunks (Standard 6 Dateien), Retry-Logik mit Backoff, deterministischer
/// Datei-Hash-Duplikaterkennung, Abbruch-Unterstützung und optionalem Firestore-Job-Tracking.
library;

import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:uuid/uuid.dart';
import '../models/bulk_import_models.dart';

/// Rückgabe eines einzelnen Server-Uploads (abstrahiert für Produktion & Unit-Tests).
class SingleFileUploadResponse {
  /// Zugeordnete Firestore-Aktivitäts-ID.
  final String activityId;

  /// `true`, wenn der Server ein Duplikat erkannt und sauber übersprungen hat.
  final bool isDuplicate;

  /// `true`, wenn die Phase-2.1-Prüfung > 5 % Puls-Lücken erkannt hat.
  final bool hasHrDropoutWarning;

  /// `true`, wenn die Aktivität komplett ohne Herzfrequenz (`NO_HR`) ist.
  final bool isWithoutHeartRate;

  /// Erstellt eine [SingleFileUploadResponse].
  const SingleFileUploadResponse({
    required this.activityId,
    required this.isDuplicate,
    this.hasHrDropoutWarning = false,
    this.isWithoutHeartRate = false,
  });
}

/// Signatur einer einzelnen Datei-Upload-Funktion (injizierbar für Unit-Tests).
typedef SingleFileUploader = Future<SingleFileUploadResponse> Function({
  required String fileName,
  required Uint8List bytes,
  required String fileHash,
  required String jobId,
});

/// Signatur zum optionalen Persistieren des Job-Status (z. B. in `users/{uid}/importJobs/{jobId}`).
typedef BulkJobStatusWriter = Future<void> Function(
  String jobId,
  BulkImportProgressState state,
);

/// Kontrollierte Stapelverarbeitungs-Engine für 300+ Trainingsdateien (`.fit`/`.fit.gz`).
///
/// Was:
/// - Filtert und validiert Rohbytes (Magic-Bytes `.FIT` / GZIP `0x1f 0x8b` / XML, max. 25 MB).
/// - Berechnet vor dem Upload einen deterministischen Inhalts-Fingerprint für sofortige
///   In-Batch-Duplikaterkennung; der Server prüft zusätzlich per SHA-256 & Aktivitäts-Hash.
/// - Verarbeitet Dateien in kontrollierten Chunks (`chunkSize` = 6, Bereich 5–10)
///   mit Retry-Logik und kooperativem [BulkUploadCancelToken].
/// Warum: Schützt Smartphone, Browser und Cloud Functions bei 300+ Dateien zuverlässig
/// vor Speicherengpässen und Timeouts (`AGENTS.md` Regel 10).
class BulkFitUploadEngine {
  /// Maximale Dateigröße pro Trainingsdatei (25 MB).
  static const int maxFileSizeBytes = 25 * 1024 * 1024;

  /// Standard-Chunk-Größe (6 Dateien parallel: stabil für Mobile, Web & Cloud Functions).
  static const int defaultChunkSize = 6;

  /// Maximale Wiederholungsversuche bei temporären Netzwerk-/Timeout-Fehlern.
  final int maxRetries;

  /// Basis-Wartezeit für exponentielles Retry-Backoff.
  final Duration retryBaseDelay;

  /// Anzahl parallel verarbeiteter Dateien je Chunk.
  final int chunkSize;

  /// Upload-Implementierung pro Einzeldatei.
  final SingleFileUploader _uploader;

  /// Optionaler Status-Writer für Firestore-Job-Tracking.
  final BulkJobStatusWriter? _jobStatusWriter;

  /// Erstellt eine [BulkFitUploadEngine].
  BulkFitUploadEngine({
    SingleFileUploader? uploader,
    BulkJobStatusWriter? jobStatusWriter,
    this.chunkSize = defaultChunkSize,
    this.maxRetries = 2,
    this.retryBaseDelay = const Duration(milliseconds: 250),
  })  : _uploader = uploader ?? _defaultCloudFunctionUploader,
        _jobStatusWriter = jobStatusWriter;

  /// Prüft, ob der Dateiname eine unterstützte Trainingsdatei-Endung trägt.
  static bool isSupportedFileName(String fileName) {
    final lower = fileName.trim().toLowerCase();
    return lower.endsWith('.fit') ||
        lower.endsWith('.fit.gz') ||
        lower.endsWith('.tcx') ||
        lower.endsWith('.tcx.gz') ||
        lower.endsWith('.gpx') ||
        lower.endsWith('.gpx.gz');
  }

  /// Berechnet einen schnellen, deterministischen 64-Bit-Inhalts-Fingerprint
  /// (FNV-1a + Dateilänge + Randbytes) für sofortige In-Batch-Duplikaterkennung.
  ///
  /// Hinweis: Der Server berechnet zusätzlich den vollen kryptografischen SHA-256-Hash.
  static String computeContentFingerprint(Uint8List bytes) {
    // 2× 32-Bit FNV-1a (JavaScript/Web-sicher ohne 64-Bit-Int-Überlauf im Web!)
    int h1 = 0x811c9dc5;
    int h2 = 0x9e3779b9;
    final len = bytes.length;
    for (int i = 0; i < len; i++) {
      final b = bytes[i];
      h1 ^= b;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (b + (i & 0xff)) & 0xff;
      h2 = (h2 * 0x01000193) & 0xffffffff;
    }
    final hex1 = h1.toRadixString(16).padLeft(8, '0');
    final hex2 = h2.toRadixString(16).padLeft(8, '0');
    return 'fp_${len}_${hex1}_$hex2';
  }

  /// Schnelle lokale Vorvalidierung der Magic-Bytes (entlastet das Backend bei korrupten Dateien).
  ///
  /// Rückgabewert: Lokalisierte Fehlermeldung oder `null`, falls die Datei plausibel ist.
  static String? validateMagicBytes(
    Uint8List bytes,
    String fileName, {
    bool isEn = false,
  }) {
    if (bytes.isEmpty) {
      return isEn ? 'File is empty (0 bytes).' : 'Datei ist leer (0 Bytes).';
    }
    if (bytes.length > maxFileSizeBytes) {
      return isEn
          ? 'File exceeds 25 MB limit.'
          : 'Datei überschreitet das Limit von 25 MB.';
    }

    final lower = fileName.toLowerCase();
    final isGzip = bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b;
    if (isGzip) return null;

    if (lower.endsWith('.fit') || lower.endsWith('.fit.gz')) {
      // FIT-Header prüfen (".FIT" typischerweise ab Byte 8)
      bool hasFitMagic = false;
      final scanLimit = bytes.length < 36 ? bytes.length - 4 : 32;
      for (int i = 0; i <= scanLimit; i++) {
        if (bytes[i] == 46 &&
            bytes[i + 1] == 70 &&
            bytes[i + 2] == 73 &&
            bytes[i + 3] == 84) {
          hasFitMagic = true;
          break;
        }
      }
      if (!hasFitMagic) {
        return isEn
            ? 'Invalid FIT header (missing .FIT signature).'
            : 'Ungültiger FIT-Header (keine .FIT-Signatur gefunden).';
      }
      return null;
    }

    // TCX / GPX XML-Prüfung
    final head = String.fromCharCodes(bytes.take(200));
    if (!head.contains('<')) {
      return isEn
          ? 'Invalid XML/TCX/GPX file.'
          : 'Ungültige XML-/TCX-/GPX-Datei.';
    }
    return null;
  }

  /// Erstellt einen Firestore-Status-Writer für `users/{uid}/importJobs/{jobId}`.
  static BulkJobStatusWriter firestoreJobWriter({
    required String uid,
    FirebaseFirestore? firestore,
  }) {
    final db = firestore ?? FirebaseFirestore.instance;
    return (jobId, state) async {
      await db
          .collection('users')
          .doc(uid)
          .collection('importJobs')
          .doc(jobId)
          .set(state.toFirestoreJobDoc(), SetOptions(merge: true));
    };
  }

  /// Standard-Uploader: Lädt die Binärdatei direkt geschützt in Cloud Storage
  /// (`users/{uid}/uploads/...`, kein 10-MB-Base64-Callable-Overhead) und ruft
  /// anschließend `importBulkActivityFile` mit `storagePath` auf (`europe-west3`).
  static Future<SingleFileUploadResponse> _defaultCloudFunctionUploader({
    required String fileName,
    required Uint8List bytes,
    required String fileHash,
    required String jobId,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw StateError('Nicht angemeldet: Bulk-Upload erfordert aktive Nutzer-UID.');
    }

    // Dateinamen bereinigen, um Pfadtrenner/Sonderzeichen im Storage-Pfad auszuschließen
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final shortHash = fileHash.length >= 16 ? fileHash.substring(0, 16) : fileHash;
    final storagePath = 'users/$uid/uploads/bulk_${shortHash}_$safeName';

    // Direkter binärer Storage-Upload mit Metadaten, damit der parallele `processFitUpload`-Trigger
    // diese Datei nicht doppelt verarbeitet (`source: BULK_UPLOAD`).
    final storageRef = FirebaseStorage.instance.ref(storagePath);
    await storageRef.putData(
      bytes,
      SettableMetadata(
        contentType: 'application/octet-stream',
        customMetadata: const <String, String>{
          'archivedByBackend': 'true',
          'source': 'BULK_UPLOAD',
        },
      ),
    );

    final callable = FirebaseFunctions.instanceFor(region: 'europe-west3')
        .httpsCallable('importBulkActivityFile');
    final result = await callable.call(<String, dynamic>{
      'fileName': fileName,
      'storagePath': storagePath,
      'fileHash': fileHash,
      'jobId': jobId,
    });
    final map = Map<String, dynamic>.from(result.data as Map);
    final dq = map['dataQuality'] is Map
        ? Map<String, dynamic>.from(map['dataQuality'] as Map)
        : null;
    final hrStatus = (dq?['hrStatus'] as String? ?? '').toUpperCase();
    return SingleFileUploadResponse(
      activityId: (map['activityId'] as String?) ?? '',
      isDuplicate: map['isDuplicate'] == true,
      hasHrDropoutWarning: dq?['hasHrDropoutWarning'] == true,
      isWithoutHeartRate:
          dq != null && (dq['hasHeartRate'] == false || hrStatus == 'NO_HR'),
    );
  }

  /// Verarbeitet eine beliebig große Dateiliste (300+ Dateien) in kontrollierten Chunks.
  ///
  /// [files]: Liste der ausgewählten Dateien.
  /// [cancelToken]: Optionales Abbruch-Token.
  /// [onProgress]: Live-Callback nach jedem abgeschlossenen Chunk für die UI.
  /// [isEn]: Sprache für Fehlermeldungen.
  /// Rückgabewert: Abschließender [BulkImportProgressState].
  Future<BulkImportProgressState> runBatch({
    required List<BulkImportFileInput> files,
    BulkUploadCancelToken? cancelToken,
    void Function(BulkImportProgressState state)? onProgress,
    bool isEn = false,
  }) async {
    final jobId = 'bulk_${const Uuid().v4().substring(0, 12)}';
    final safeChunkSize = chunkSize.clamp(1, 10);
    final seenHashes = <String>{};
    final outcomes = <BulkImportFileOutcome>[];

    var currentState = BulkImportProgressState(
      jobId: jobId,
      isRunning: true,
      totalFiles: files.length,
    );
    onProgress?.call(currentState);
    await _safeWriteJobStatus(jobId, currentState);

    for (int offset = 0; offset < files.length; offset += safeChunkSize) {
      if (cancelToken?.isCancelled == true) {
        currentState = currentState.copyWith(
          isRunning: false,
          isCancelled: true,
        );
        onProgress?.call(currentState);
        await _safeWriteJobStatus(jobId, currentState);
        return currentState;
      }

      final end = (offset + safeChunkSize < files.length)
          ? offset + safeChunkSize
          : files.length;
      final chunk = files.sublist(offset, end);

      // Parallele Verarbeitung genau eines kontrollierten Chunks (z. B. 6 Dateien)
      final chunkOutcomes = await Future.wait(
        chunk.map(
          (file) => _processOneFile(
            file: file,
            jobId: jobId,
            seenHashes: seenHashes,
            cancelToken: cancelToken,
            isEn: isEn,
          ),
        ),
      );

      int importedDelta = 0;
      int duplicateDelta = 0;
      int failedDelta = 0;
      int dropoutDelta = 0;
      int noHrDelta = 0;

      for (final outcome in chunkOutcomes) {
        outcomes.add(outcome);
        switch (outcome.status) {
          case BulkImportFileStatus.imported:
            importedDelta++;
            if (outcome.hasHrDropoutWarning) dropoutDelta++;
            if (outcome.isWithoutHeartRate) noHrDelta++;
            break;
          case BulkImportFileStatus.duplicate:
            duplicateDelta++;
            break;
          case BulkImportFileStatus.failed:
            failedDelta++;
            break;
        }
      }

      currentState = currentState.copyWith(
        processedFiles: outcomes.length,
        importedCount: currentState.importedCount + importedDelta,
        duplicateCount: currentState.duplicateCount + duplicateDelta,
        failedCount: currentState.failedCount + failedDelta,
        hrDropoutWarningCount:
            currentState.hrDropoutWarningCount + dropoutDelta,
        noHrCount: currentState.noHrCount + noHrDelta,
        outcomes: List<BulkImportFileOutcome>.unmodifiable(outcomes),
      );
      onProgress?.call(currentState);
      await _safeWriteJobStatus(jobId, currentState);
    }

    final finalState = currentState.copyWith(
      isRunning: false,
      isCancelled: cancelToken?.isCancelled == true,
    );
    onProgress?.call(finalState);
    await _safeWriteJobStatus(jobId, finalState);
    return finalState;
  }

  /// Verarbeitet eine einzelne Datei inkl. Vorprüfung, In-Batch-Duplikatschutz und Retry.
  Future<BulkImportFileOutcome> _processOneFile({
    required BulkImportFileInput file,
    required String jobId,
    required Set<String> seenHashes,
    required BulkUploadCancelToken? cancelToken,
    required bool isEn,
  }) async {
    if (!isSupportedFileName(file.fileName)) {
      return BulkImportFileOutcome(
        fileName: file.fileName,
        status: BulkImportFileStatus.failed,
        errorMessage: isEn
            ? 'Unsupported file format.'
            : 'Nicht unterstütztes Dateiformat.',
      );
    }

    Uint8List bytes;
    try {
      bytes = await file.readBytes();
    } catch (e) {
      return BulkImportFileOutcome(
        fileName: file.fileName,
        status: BulkImportFileStatus.failed,
        errorMessage:
            isEn ? 'Could not read file: $e' : 'Datei nicht lesbar: $e',
      );
    }

    final validationErr = validateMagicBytes(bytes, file.fileName, isEn: isEn);
    if (validationErr != null) {
      return BulkImportFileOutcome(
        fileName: file.fileName,
        status: BulkImportFileStatus.failed,
        errorMessage: validationErr,
      );
    }

    // In-Batch-Duplikat-Schutz über Inhalts-Fingerprint (synchron reservieren für parallele Chunks,
    // bei Abbruch/Fehlschlag wieder freigeben, damit eine Kopie nicht blockiert wird)
    final fingerprint = computeContentFingerprint(bytes);
    if (!seenHashes.add(fingerprint)) {
      return BulkImportFileOutcome(
        fileName: file.fileName,
        status: BulkImportFileStatus.duplicate,
      );
    }

    // Upload mit kontrollierter Retry-Logik bei temporären Aussetzern
    Object? lastError;
    for (int attempt = 0; attempt <= maxRetries; attempt++) {
      if (cancelToken?.isCancelled == true) {
        seenHashes.remove(fingerprint);
        return BulkImportFileOutcome(
          fileName: file.fileName,
          status: BulkImportFileStatus.failed,
          errorMessage: isEn ? 'Cancelled' : 'Abgebrochen',
        );
      }

      try {
        final response = await _uploader(
          fileName: file.fileName,
          bytes: bytes,
          fileHash: fingerprint,
          jobId: jobId,
        );
        return BulkImportFileOutcome(
          fileName: file.fileName,
          status: response.isDuplicate
              ? BulkImportFileStatus.duplicate
              : BulkImportFileStatus.imported,
          activityId: response.activityId,
          hasHrDropoutWarning: response.hasHrDropoutWarning,
          isWithoutHeartRate: response.isWithoutHeartRate,
        );
      } catch (err) {
        lastError = err;
        final isPermanentInvalid =
            err is FirebaseFunctionsException && err.code == 'invalid-argument';
        if (isPermanentInvalid || attempt == maxRetries) {
          break;
        }
        // Exponentielles Backoff vor dem nächsten Versuch
        if (retryBaseDelay > Duration.zero) {
          await Future<void>.delayed(retryBaseDelay * (attempt + 1));
        }
      }
    }

    seenHashes.remove(fingerprint);
    return BulkImportFileOutcome(
      fileName: file.fileName,
      status: BulkImportFileStatus.failed,
      errorMessage: lastError?.toString() ??
          (isEn ? 'Upload failed.' : 'Upload fehlgeschlagen.'),
    );
  }

  /// Schreibt den Job-Status fehlertolerant, damit ein Status-Write nie den Batch abbricht.
  Future<void> _safeWriteJobStatus(
    String jobId,
    BulkImportProgressState state,
  ) async {
    final writer = _jobStatusWriter;
    if (writer == null) return;
    try {
      await writer(jobId, state);
    } catch (_) {
      // Status-Persistenz darf die eigentliche Stapelverarbeitung nicht abbrechen
    }
  }
}
