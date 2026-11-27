/// Datei-Header: `lib/features/activities/models/bulk_import_models.dart`
/// Zweck: Datenmodelle und Abbruch-Token für den ORBIT V2.0.0 Bulk-Upload
/// (300+ `.fit`/`.fit.gz`/`.tcx`/`.gpx`-Dateien, Phase 2.3) mit Fortschritts-,
/// Duplikat-, Fehler- und Datenqualitäts-Zählern (Puls-Lücken > 5 %, `NO_HR`).
/// Architektur-Einordnung: Modellschicht (`lib/features/activities/models/`),
/// rein funktional und plattformunabhängig (Android & Web).
library;

import 'dart:typed_data';

/// Lazy-Eingabedatei für speicherschonende Stapelverarbeitung von 300+ Dateien.
///
/// Warum: Lädt die Rohbytes einer Datei erst unmittelbar beim Verarbeiten des
/// jeweiligen Chunks (`readBytes()`), sodass weder Smartphone noch Browser
/// 300+ `.fit`-Dateien gleichzeitig im Arbeitsspeicher halten müssen.
class BulkImportFileInput {
  /// Original-Dateiname inkl. Endung (z. B. `2026-05-16.fit` oder `run.fit.gz`).
  final String fileName;

  /// Optionale Dateigröße in Bytes (falls vom Picker vorab bekannt).
  final int? sizeBytes;

  /// Asynchroner Byte-Reader (wird erst im aktiven Chunk aufgerufen).
  final Future<Uint8List> Function() readBytes;

  /// Erstellt eine [BulkImportFileInput]-Instanz.
  const BulkImportFileInput({
    required this.fileName,
    required this.readBytes,
    this.sizeBytes,
  });
}

/// Ergebnisstatus einer einzelnen Datei im Bulk-Upload.
enum BulkImportFileStatus {
  /// Neu geparst und erfolgreich gespeichert.
  imported,

  /// Bereits vorhanden (Datei-Hash oder Aktivitäts-Hash identisch) — sauber übersprungen.
  duplicate,

  /// Ungültig, korrupt, zu groß (> 25 MB) oder nach Retries fehlgeschlagen.
  failed,
}

/// Einzelergebnis nach Verarbeitung einer Datei im Bulk-Upload.
class BulkImportFileOutcome {
  /// Dateiname der verarbeiteten Datei.
  final String fileName;

  /// Klassifizierter Status (`imported`, `duplicate`, `failed`).
  final BulkImportFileStatus status;

  /// Optionale Firestore-Aktivitäts-ID bei Erfolg oder Duplikat.
  final String? activityId;

  /// Optionale verständliche Fehlermeldung bei `failed`.
  final String? errorMessage;

  /// `true`, wenn die Phase-2.1-Prüfung > 5 % Puls-Lücken gemeldet hat.
  final bool hasHrDropoutWarning;

  /// `true`, wenn die Einheit komplett ohne Herzfrequenz (`NO_HR`) war.
  final bool isWithoutHeartRate;

  /// Erstellt ein unveränderliches [BulkImportFileOutcome].
  const BulkImportFileOutcome({
    required this.fileName,
    required this.status,
    this.activityId,
    this.errorMessage,
    this.hasHrDropoutWarning = false,
    this.isWithoutHeartRate = false,
  });
}

/// Kooperatives Abbruch-Token für laufende 300+-Bulk-Upload-Stapel.
class BulkUploadCancelToken {
  bool _cancelled = false;

  /// Gibt `true` zurück, sobald der Nutzer den Abbruch angefordert hat.
  bool get isCancelled => _cancelled;

  /// Signalisiert den sofortigen sauberen Abbruch nach dem laufenden Schritt.
  void cancel() {
    _cancelled = true;
  }
}

/// Vollständiger Fortschritts- und Ergebniszustand eines Bulk-Upload-Laufs.
class BulkImportProgressState {
  /// Eindeutige Job-ID (entspricht `users/{uid}/importJobs/{jobId}`).
  final String? jobId;

  /// `true`, solange Chunks aktiv verarbeitet werden.
  final bool isRunning;

  /// `true`, wenn der Vorgang vom Nutzer abgebrochen wurde.
  final bool isCancelled;

  /// Gesamtzahl ausgewählter Dateien im Stapel.
  final int totalFiles;

  /// Anzahl bereits abgeschlossener Dateien (`imported + duplicate + failed`).
  final int processedFiles;

  /// Anzahl neu importierter Aktivitäten.
  final int importedCount;

  /// Anzahl sauber übersprungener Duplikate.
  final int duplicateCount;

  /// Anzahl fehlgeschlagener/korrupter Dateien.
  final int failedCount;

  /// Anzahl importierter Aktivitäten mit Puls-Lücken > 5 % (Phase 2.1).
  final int hrDropoutWarningCount;

  /// Anzahl importierter Aktivitäten komplett ohne Puls (`NO_HR`, Phase 2.1).
  final int noHrCount;

  /// Liste aller Einzelergebnisse (für Fehlerdetails in der Zusammenfassung).
  final List<BulkImportFileOutcome> outcomes;

  /// Optionale globale Fehlermeldung.
  final String? errorMessage;

  /// Erstellt einen unveränderlichen [BulkImportProgressState].
  const BulkImportProgressState({
    this.jobId,
    this.isRunning = false,
    this.isCancelled = false,
    this.totalFiles = 0,
    this.processedFiles = 0,
    this.importedCount = 0,
    this.duplicateCount = 0,
    this.failedCount = 0,
    this.hrDropoutWarningCount = 0,
    this.noHrCount = 0,
    this.outcomes = const [],
    this.errorMessage,
  });

  /// Fortschritt zwischen `0.0` und `1.0`.
  double get progress =>
      totalFiles > 0 ? (processedFiles / totalFiles).clamp(0.0, 1.0) : 0.0;

  /// `true`, wenn mindestens ein Lauf gestartet und abgeschlossen/abgebrochen wurde.
  bool get hasResult => !isRunning && totalFiles > 0;

  /// Gibt ausschließlich die fehlgeschlagenen Dateien für die Fehlerliste zurück.
  List<BulkImportFileOutcome> get failedOutcomes => outcomes
      .where((o) => o.status == BulkImportFileStatus.failed)
      .toList(growable: false);

  /// Erzeugt eine formatierte Statuszeile in DE oder EN (z. B.
  /// `142 / 310 verarbeitet · 12 Duplikate übersprungen · 2 fehlerhaft`).
  String summaryLine({required bool isEn}) {
    if (isEn) {
      return '$processedFiles / $totalFiles processed · '
          '$duplicateCount duplicates skipped · $failedCount failed';
    }
    return '$processedFiles / $totalFiles verarbeitet · '
        '$duplicateCount Duplikate übersprungen · $failedCount fehlerhaft';
  }

  /// Erzeugt eine Firestore-kompatible Status-Map für `users/{uid}/importJobs/{jobId}`.
  Map<String, dynamic> toFirestoreJobDoc() {
    final String stateStr;
    if (isRunning) {
      stateStr = 'RUNNING';
    } else if (isCancelled) {
      stateStr = 'CANCELLED';
    } else if (errorMessage != null && importedCount == 0 && duplicateCount == 0) {
      stateStr = 'FAILED';
    } else {
      stateStr = 'COMPLETED';
    }
    return <String, dynamic>{
      'state': stateStr,
      'totalFiles': totalFiles,
      'processedFiles': processedFiles,
      'importedCount': importedCount,
      'duplicateCount': duplicateCount,
      'failedCount': failedCount,
      'hrDropoutWarningCount': hrDropoutWarningCount,
      'noHrCount': noHrCount,
    };
  }

  /// Erzeugt eine aktualisierte Kopie des Fortschrittszustands.
  BulkImportProgressState copyWith({
    String? jobId,
    bool? isRunning,
    bool? isCancelled,
    int? totalFiles,
    int? processedFiles,
    int? importedCount,
    int? duplicateCount,
    int? failedCount,
    int? hrDropoutWarningCount,
    int? noHrCount,
    List<BulkImportFileOutcome>? outcomes,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BulkImportProgressState(
      jobId: jobId ?? this.jobId,
      isRunning: isRunning ?? this.isRunning,
      isCancelled: isCancelled ?? this.isCancelled,
      totalFiles: totalFiles ?? this.totalFiles,
      processedFiles: processedFiles ?? this.processedFiles,
      importedCount: importedCount ?? this.importedCount,
      duplicateCount: duplicateCount ?? this.duplicateCount,
      failedCount: failedCount ?? this.failedCount,
      hrDropoutWarningCount:
          hrDropoutWarningCount ?? this.hrDropoutWarningCount,
      noHrCount: noHrCount ?? this.noHrCount,
      outcomes: outcomes ?? this.outcomes,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
