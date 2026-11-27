/// Datei-Header: `lib/features/activities/models/activity_data_quality.dart`
/// Zweck: Datenqualitäts-Modell für importierte Trainingsaktivitäten in ORBIT V2.0.0
/// (Phase 2.1): Trennung Bewegungszeit vs. Gesamtzeit, 1-Hz-Puls-Lücken-Analyse
/// (> 5 % Warnung), explizite Markierung „ohne Puls“ (niemals Belastung 0) sowie
/// eindeutige Quellen-Kennzeichnung (`DEVICE` vs. `CALCULATED`).
/// Architektur-Einordnung: Modellschicht (`lib/features/activities/models/`),
/// spiegelt das serverseitige Schema aus `functions/src/import/dataQuality.ts`.
library;

/// Eindeutiger Puls-Datenstatus einer Aktivität.
///
/// Was: Unterscheidet vollständige Pulsreihen, Reihen mit Puls-Lücken (> 5 %)
/// und Aktivitäten komplett ohne Herzfrequenzmessung.
/// Warum: Ermöglicht ehrliche Datenlücken-Hinweise im UI und verhindert, dass
/// Aktivitäten ohne Puls fälschlich als Belastung `0` gewertet werden.
enum ActivityHrStatus {
  /// Pulsreihe vorhanden und Lückenanteil <= 5 %.
  complete('COMPLETE'),

  /// Pulsreihe vorhanden, aber > 5 % fehlende 1-Hz-Werte.
  dropoutWarning('DROPOUT_WARNING'),

  /// Keine gültigen Pulswerte in der Einheit vorhanden („ohne Puls“).
  noHr('NO_HR');

  /// Kanonischer Persistenz-Schlüssel in Firestore.
  final String firestoreValue;

  /// Erstellt eine [ActivityHrStatus]-Ausprägung.
  const ActivityHrStatus(this.firestoreValue);

  /// Parst einen Firestore-String fehlertolerant in [ActivityHrStatus].
  ///
  /// [raw]: Rohwert aus Firestore.
  /// Rückgabewert: Passender [ActivityHrStatus] (Standard: [ActivityHrStatus.noHr]).
  static ActivityHrStatus fromFirestore(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'COMPLETE':
        return ActivityHrStatus.complete;
      case 'DROPOUT_WARNING':
        return ActivityHrStatus.dropoutWarning;
      case 'NO_HR':
      default:
        return ActivityHrStatus.noHr;
    }
  }
}

/// Datenqualitäts- und Quellen-Metadaten einer importierten Aktivität.
///
/// Was: Enthält Bewegungszeit (`movingTimeSec`), verstrichene Gesamtzeit
/// (`elapsedTimeSec`), Puls-Lücken-Statistik (`hrMissingPercent`,
/// `hasHrDropoutWarning`, `hrStatus`) sowie je Kennzahl die Quelle
/// (`'DEVICE'` vs. `'CALCULATED'`).
/// Warum: Schafft volle Transparenz im Athleten- und Coach-UI (`AGENTS.md` 8.3).
class ActivityDataQuality {
  /// Reine Bewegungszeit in Sekunden (FIT: `totalTimerTime`).
  final int movingTimeSec;

  /// Verstrichene Gesamtzeit inkl. Pausen in Sekunden (FIT: `totalElapsedTime`).
  final int elapsedTimeSec;

  /// Berechnete Pausenzeit in Sekunden (`max(0, elapsedTimeSec - movingTimeSec)`).
  final int pausedTimeSec;

  /// Anzahl aller betrachteten 1-Hz-Zeitpunkte.
  final int totalSamples;

  /// Anzahl gültiger 1-Hz-Pulswerte (> 0 bpm).
  final int validHrSamples;

  /// Anzahl fehlender oder ungültiger 1-Hz-Pulswerte.
  final int missingHrSamples;

  /// Prozentualer Anteil fehlender Pulswerte (0.0 bis 100.0).
  final double hrMissingPercent;

  /// `true`, wenn mindestens ein gültiger Pulswert vorliegt.
  final bool hasHeartRate;

  /// `true`, wenn Pulsdaten vorhanden sind, aber > 5 % der 1-Hz-Reihe fehlen.
  final bool hasHrDropoutWarning;

  /// Eindeutiger Puls-Status (`COMPLETE`, `DROPOUT_WARNING` oder `NO_HR`).
  final ActivityHrStatus hrStatus;

  /// Quellen-Zuordnung je Kennzahl (`'DEVICE'` oder `'CALCULATED'`).
  final Map<String, String> metricSources;

  /// Erstellt ein unveränderliches [ActivityDataQuality]-Objekt.
  const ActivityDataQuality({
    required this.movingTimeSec,
    required this.elapsedTimeSec,
    required this.pausedTimeSec,
    required this.totalSamples,
    required this.validHrSamples,
    required this.missingHrSamples,
    required this.hrMissingPercent,
    required this.hasHeartRate,
    required this.hasHrDropoutWarning,
    required this.hrStatus,
    this.metricSources = const {},
  });

  /// Gibt `true` zurück, wenn die Aktivität komplett ohne Puls aufgezeichnet wurde.
  bool get isWithoutHeartRate =>
      !hasHeartRate || hrStatus == ActivityHrStatus.noHr;

  /// Liefert die Quelle einer bestimmten Kennzahl (`'DEVICE'` oder `'CALCULATED'`).
  ///
  /// [metricKey]: Schlüssel wie `'avgHr'`, `'avgPowerW'` oder `'orbitLoad'`.
  /// Rückgabewert: Quellen-String oder `null`, falls nicht hinterlegt.
  String? sourceFor(String metricKey) => metricSources[metricKey];

  /// Erstellt [ActivityDataQuality] aus einer Firestore-Map (`activity.dataQuality`).
  ///
  /// [map]: Rohdaten-Map aus Firestore.
  /// Rückgabewert: Geparstes [ActivityDataQuality]-Objekt.
  factory ActivityDataQuality.fromMap(Map<String, dynamic> map) {
    final moving = (map['movingTimeSec'] as num?)?.toInt() ?? 0;
    final elapsed = (map['elapsedTimeSec'] as num?)?.toInt() ?? moving;
    final paused = (map['pausedTimeSec'] as num?)?.toInt() ??
        (elapsed > moving ? elapsed - moving : 0);

    final rawSources = map['metricSources'];
    final sources = <String, String>{};
    if (rawSources is Map) {
      rawSources.forEach((k, v) {
        if (v is String && v.isNotEmpty) {
          sources[k.toString()] = v.toUpperCase();
        }
      });
    }

    return ActivityDataQuality(
      movingTimeSec: moving,
      elapsedTimeSec: elapsed,
      pausedTimeSec: paused,
      totalSamples: (map['totalSamples'] as num?)?.toInt() ?? 0,
      validHrSamples: (map['validHrSamples'] as num?)?.toInt() ?? 0,
      missingHrSamples: (map['missingHrSamples'] as num?)?.toInt() ?? 0,
      hrMissingPercent: (map['hrMissingPercent'] as num?)?.toDouble() ?? 100.0,
      hasHeartRate: map['hasHeartRate'] as bool? ?? false,
      hasHrDropoutWarning: map['hasHrDropoutWarning'] as bool? ?? false,
      hrStatus: ActivityHrStatus.fromFirestore(map['hrStatus'] as String?),
      metricSources: sources,
    );
  }
}
