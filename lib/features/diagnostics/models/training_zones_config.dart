/// Datei-Header: `lib/features/diagnostics/models/training_zones_config.dart`
/// Zweck: Datenmodelle für die V2.0.0 Leistungsdiagnostik & Zonenberechnung
/// (Phase 2.2): Herzfrequenzzonen (Z1–Z5, LTHR vs. %HFmax + 10s-Max-Plausibilität),
/// Lauf-Tempozonen (VDOT / Schwelle inkl. 18-Monate-Prüfung), Rad-Leistungszonen
/// (Coggan Z1–Z7), 3-Zonen-Modell (LIT/MIT/HIT) sowie manuelle Feinjustierung.
/// Architektur-Einordnung: Modellschicht (`lib/features/diagnostics/models/`),
/// abwärtskompatibel zu `users/{uid}.thresholds` und `users/{uid}/diagnostics/zones`.
library;

/// Eindeutige Quellen-Kennzeichnung für berechnete Herzfrequenzzonen.
///
/// Was: Trennt gemessene Schwellenwerte strikt von abgeleiteten %HFmax-Werten.
/// Warum: Sportwissenschaftliche Ehrlichkeit gemäß `AGENTS.md` Abschnitt 8.3.
enum HrZoneAnchorSource {
  /// Bevorzugter Anker 1: Gemessener Schwellenpuls (LTHR).
  measuredThreshold('MEASURED_THRESHOLD'),

  /// Fallback Anker 2: Abgeleitet aus hinterlegtem Profil-Maximalpuls.
  derivedMaxHrProfile('DERIVED_MAX_HR_PROFILE'),

  /// Fallback Anker 2: Abgeleitet aus gemessenem 10-Sekunden-Trainingsmaximum (Untergrenze).
  derivedMaxHr10sLowerBound('DERIVED_MAX_HR_10S_LOWER_BOUND'),

  /// Keine ausreichende Basis vorhanden (weder LTHR noch HFmax).
  unavailable('UNAVAILABLE');

  /// Kanonischer Firestore-Schlüssel.
  final String firestoreValue;

  /// Erstellt eine [HrZoneAnchorSource]-Ausprägung.
  const HrZoneAnchorSource(this.firestoreValue);

  /// Lokalisierte Quellen-Bezeichnung für das UI (DE & EN).
  String label({required bool isEn}) {
    switch (this) {
      case HrZoneAnchorSource.measuredThreshold:
        return isEn ? 'Measured (Threshold)' : 'Gemessen (Schwelle)';
      case HrZoneAnchorSource.derivedMaxHrProfile:
        return isEn ? 'Derived (% HRmax)' : 'Abgeleitet (% HFmax)';
      case HrZoneAnchorSource.derivedMaxHr10sLowerBound:
        return isEn
            ? 'Derived (% HRmax · 10s lower bound)'
            : 'Abgeleitet (% HFmax · Untergrenze 10s-Daten)';
      case HrZoneAnchorSource.unavailable:
        return isEn ? 'No HR anchor available' : 'Kein Puls-Anker hinterlegt';
    }
  }

  /// Parst einen Firestore-String fehlertolerant in [HrZoneAnchorSource].
  static HrZoneAnchorSource fromFirestore(String? raw) {
    switch ((raw ?? '').trim().toUpperCase()) {
      case 'MEASURED_THRESHOLD':
        return HrZoneAnchorSource.measuredThreshold;
      case 'DERIVED_MAX_HR_PROFILE':
        return HrZoneAnchorSource.derivedMaxHrProfile;
      case 'DERIVED_MAX_HR_10S_LOWER_BOUND':
        return HrZoneAnchorSource.derivedMaxHr10sLowerBound;
      default:
        return HrZoneAnchorSource.unavailable;
    }
  }
}

/// Plausibilitätsstatus beim Abgleich von Profil-HFmax und gemessenem 10s-Maximum.
enum MaxHrPlausibilityStatus {
  /// Profil-HFmax und 10s-Trainingsmaximum sind plausibel konsistent.
  plausible,

  /// Gemessenes 10s-Maximum liegt über dem hinterlegten Profil-HFmax.
  measuredHigherThanProfile,

  /// Gemessenes 10s-Maximum liegt >= 5 % unter dem hinterlegten Profil-HFmax.
  significantlyBelowProfile,

  /// Mindestens einer der beiden Vergleichswerte fehlt.
  insufficientData,
}

/// Ergebnis des Plausibilitätsabgleichs zwischen Profil-HFmax und 10s-Maximum.
class MaxHrPlausibilityReport {
  /// Klassifizierter Plausibilitätsstatus.
  final MaxHrPlausibilityStatus status;

  /// Im Profil hinterlegter Maximalpuls (bpm).
  final int? profileMaxHrBpm;

  /// Aus 1-Hz-Trainingsdaten gemessenes 10-Sekunden-Maximum (bpm).
  final int? measured10sMaxHrBpm;

  /// Differenz (`measured10sMaxHrBpm - profileMaxHrBpm`) in bpm.
  final int? diffBpm;

  /// Prozentuale Differenz relativ zu `profileMaxHrBpm`.
  final double? diffPercent;

  /// Erstellt einen unveränderlichen [MaxHrPlausibilityReport].
  const MaxHrPlausibilityReport({
    required this.status,
    this.profileMaxHrBpm,
    this.measured10sMaxHrBpm,
    this.diffBpm,
    this.diffPercent,
  });
}

/// Quelle der berechneten Lauf-Tempozonen.
enum RunPaceZoneSource {
  /// Berechnet nach Jack Daniels VDOT aus aktueller Bestleistung (<= 18 Monate).
  vdotCurrent('VDOT_CURRENT'),

  /// Berechnet nach VDOT aus veralteter Bestleistung (> 18 Monate, mit Warnung).
  vdotOutdatedWarning('VDOT_OUTDATED_WARNING'),

  /// Abgeleitet aus hinterlegtem Schwellentempo (min/km).
  thresholdPace('THRESHOLD_PACE'),

  /// Keine Bestleistung und kein Schwellentempo vorhanden.
  unavailable('UNAVAILABLE');

  /// Kanonischer Firestore-Schlüssel.
  final String firestoreValue;

  /// Erstellt eine [RunPaceZoneSource]-Ausprägung.
  const RunPaceZoneSource(this.firestoreValue);

  /// Lokalisierte Quellen-Bezeichnung für das UI (DE & EN).
  String label({required bool isEn}) {
    switch (this) {
      case RunPaceZoneSource.vdotCurrent:
        return isEn ? 'VDOT (Recent PR ≤ 18 mo)' : 'VDOT (Aktuelle PR ≤ 18 Mon.)';
      case RunPaceZoneSource.vdotOutdatedWarning:
        return isEn
            ? 'VDOT (PR older than 18 months)'
            : 'VDOT (Bestleistung > 18 Monate alt)';
      case RunPaceZoneSource.thresholdPace:
        return isEn ? 'Threshold Pace' : 'Schwellentempo';
      case RunPaceZoneSource.unavailable:
        return isEn
            ? 'No run pace basis available'
            : 'Keine Tempo-Basis hinterlegt';
    }
  }
}

/// Einzelner berechneter oder manuell feinjustierter Zonenbereich.
class CalculatedZoneBand {
  /// Zonennummer (`1..7`).
  final int zone;

  /// Kurzcode (`Z1`..`Z7` bzw. `E`, `M`, `T`, `I`, `R`).
  final String code;

  /// Deutscher Zonenname.
  final String labelDe;

  /// Englischer Zonenname.
  final String labelEn;

  /// Untere Prozentgrenze (z. B. 85).
  final int minPercent;

  /// Optionale obere Prozentgrenze (`null` = nach oben offen).
  final int? maxPercent;

  /// Unterer Zielwert (bei Pace: schnelleres Ende in s/km).
  final int minValue;

  /// Optionaler oberer Zielwert (bei Pace: langsameres Ende in s/km; `null` = offen).
  final int? maxValue;

  /// Physikalische Einheit (`'bpm'`, `'W'` oder `'secPerKm'`).
  final String unit;

  /// Erstellt ein unveränderliches [CalculatedZoneBand].
  const CalculatedZoneBand({
    required this.zone,
    required this.code,
    required this.labelDe,
    required this.labelEn,
    required this.minPercent,
    required this.maxPercent,
    required this.minValue,
    required this.maxValue,
    required this.unit,
  });

  /// Liefert den lokalisierten Namen der Zone.
  String label({required bool isEn}) => isEn ? labelEn : labelDe;

  /// Erzeugt eine Kopie mit selektiv angepassten Grenzen (für manuelle Justierung).
  CalculatedZoneBand copyWith({
    int? minValue,
    int? maxValue,
    bool clearMaxValue = false,
  }) {
    return CalculatedZoneBand(
      zone: zone,
      code: code,
      labelDe: labelDe,
      labelEn: labelEn,
      minPercent: minPercent,
      maxPercent: maxPercent,
      minValue: minValue ?? this.minValue,
      maxValue: clearMaxValue ? null : (maxValue ?? this.maxValue),
      unit: unit,
    );
  }

  /// Wandelt das Zonenband in eine Firestore-Map um.
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'zone': zone,
      'code': code,
      'labelDe': labelDe,
      'labelEn': labelEn,
      'minPercent': minPercent,
      'maxPercent': maxPercent,
      'minValue': minValue,
      'maxValue': maxValue,
      'unit': unit,
    };
  }

  /// Liest ein [CalculatedZoneBand] fehlertolerant aus Firestore.
  factory CalculatedZoneBand.fromMap(Map<String, dynamic> map) {
    return CalculatedZoneBand(
      zone: (map['zone'] as num?)?.toInt() ?? 1,
      code: (map['code'] as String?) ?? 'Z1',
      labelDe: (map['labelDe'] as String?) ?? '',
      labelEn: (map['labelEn'] as String?) ?? '',
      minPercent: (map['minPercent'] as num?)?.toInt() ?? 0,
      maxPercent: (map['maxPercent'] as num?)?.toInt(),
      minValue: (map['minValue'] as num?)?.toInt() ?? 0,
      maxValue: (map['maxValue'] as num?)?.toInt(),
      unit: (map['unit'] as String?) ?? 'bpm',
    );
  }
}

/// Ergebnis der Herzfrequenzzonen-Berechnung (Z1–Z5).
class HeartRateZonesResult {
  /// Verwendeter Anker (Schwelle vs. %HFmax vs. nicht verfügbar).
  final HrZoneAnchorSource anchorSource;

  /// Ankerwert in bpm (LTHR oder HFmax).
  final int? anchorValueBpm;

  /// Optionales Messdatum der LTHR.
  final DateTime? lthrMeasuredAt;

  /// Plausibilitätsabgleich Profil-HFmax vs. 10s-Maximum.
  final MaxHrPlausibilityReport plausibility;

  /// Berechnete oder angepasste Zonen Z1–Z5.
  final List<CalculatedZoneBand> zones;

  /// Erstellt ein [HeartRateZonesResult].
  const HeartRateZonesResult({
    required this.anchorSource,
    this.anchorValueBpm,
    this.lthrMeasuredAt,
    required this.plausibility,
    required this.zones,
  });
}

/// Ergebnis der Lauf-Tempozonen-Berechnung (5 Daniels-/Schwellen-Bereiche).
class RunPaceZonesResult {
  /// Verwendete Berechnungsgrundlage (VDOT aktuell, VDOT veraltet, Schwelle).
  final RunPaceZoneSource source;

  /// Berechneter VDOT-Index (falls aus Bestleistung abgeleitet).
  final double? vdot;

  /// Verwendete PR-Distanz (z. B. `'10km'`).
  final String? bestDistanceKey;

  /// Datum der verwendeten Bestleistung.
  final DateTime? bestAchievedAt;

  /// Alter der Bestleistung in Tagen.
  final int? bestAgeDays;

  /// `true`, wenn die zugrundeliegende Bestleistung älter als 18 Monate ist.
  final bool isBestOutdated;

  /// Verwendetes Schwellentempo in s/km.
  final int? thresholdPaceSecPerKm;

  /// Berechnete oder angepasste Tempozonen (Locker bis Wiederholung).
  final List<CalculatedZoneBand> zones;

  /// Erstellt ein [RunPaceZonesResult].
  const RunPaceZonesResult({
    required this.source,
    this.vdot,
    this.bestDistanceKey,
    this.bestAchievedAt,
    this.bestAgeDays,
    required this.isBestOutdated,
    this.thresholdPaceSecPerKm,
    required this.zones,
  });
}

/// Ergebnis der Rad-Leistungszonen-Berechnung (Coggan Z1–Z7).
class PowerZonesResult {
  /// `true`, wenn eine gültige FTP vorhanden ist.
  final bool available;

  /// Zugrundeliegende FTP in Watt.
  final int? ftpWatts;

  /// Optionales Messdatum der FTP.
  final DateTime? ftpMeasuredAt;

  /// Berechnete oder angepasste Zonen Z1–Z7.
  final List<CalculatedZoneBand> zones;

  /// Erstellt ein [PowerZonesResult].
  const PowerZonesResult({
    required this.available,
    this.ftpWatts,
    this.ftpMeasuredAt,
    required this.zones,
  });
}

/// Einzelner Bereich des polarisierten 3-Zonen-Modells (LIT / MIT / HIT).
class ThreeZoneBand {
  /// Kanonischer Code (`'LIT'`, `'MIT'` oder `'HIT'`).
  final String code;

  /// Deutsche Bezeichnung.
  final String labelDe;

  /// Englische Bezeichnung.
  final String labelEn;

  /// Herzfrequenzbereich (min–max bpm), sofern verfügbar.
  final ({int min, int? max})? hrRangeBpm;

  /// Leistungsbereich (min–max Watt), sofern verfügbar.
  final ({int min, int? max})? powerRangeW;

  /// Lauf-Tempobereich (langsam–schnell in s/km), sofern verfügbar.
  final ({int? slowSec, int? fastSec})? runPaceRangeSecPerKm;

  /// Erstellt ein [ThreeZoneBand].
  const ThreeZoneBand({
    required this.code,
    required this.labelDe,
    required this.labelEn,
    this.hrRangeBpm,
    this.powerRangeW,
    this.runPaceRangeSecPerKm,
  });

  /// Lokalisierte Bezeichnung (DE/EN).
  String label({required bool isEn}) => isEn ? labelEn : labelDe;

  /// Serialisiert den Bereich für Firestore.
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'code': code,
      'labelDe': labelDe,
      'labelEn': labelEn,
      if (hrRangeBpm != null)
        'hrRangeBpm': {'min': hrRangeBpm!.min, 'max': hrRangeBpm!.max},
      if (powerRangeW != null)
        'powerRangeW': {'min': powerRangeW!.min, 'max': powerRangeW!.max},
      if (runPaceRangeSecPerKm != null)
        'runPaceRangeSecPerKm': {
          'slowSec': runPaceRangeSecPerKm!.slowSec,
          'fastSec': runPaceRangeSecPerKm!.fastSec,
        },
    };
  }
}

/// Gesamter Zustand der Leistungsdiagnostik & Zonen eines Athleten.
class AthleteZonesSnapshot {
  /// Berechnete oder manuell angepasste Herzfrequenzzonen.
  final HeartRateZonesResult hrZones;

  /// Berechnete oder manuell angepasste Lauf-Tempozonen.
  final RunPaceZonesResult runPaceZones;

  /// Berechnete oder manuell angepasste Rad-Leistungszonen.
  final PowerZonesResult powerZones;

  /// Abgeleitetes 3-Zonen-Modell (LIT / MIT / HIT).
  final List<ThreeZoneBand> threeZoneModel;

  /// Markiert, ob Zonen manuell feinjustiert wurden.
  final bool isManuallyAdjusted;

  /// Änderungsdatum der letzten manuellen Anpassung.
  final DateTime? manuallyAdjustedAt;

  /// Rolle des letzten Bearbeiters (`'ATHLETE'` oder `'TRAINER'`).
  final String? updatedByRole;

  /// Erstellt einen unveränderlichen [AthleteZonesSnapshot].
  const AthleteZonesSnapshot({
    required this.hrZones,
    required this.runPaceZones,
    required this.powerZones,
    required this.threeZoneModel,
    this.isManuallyAdjusted = false,
    this.manuallyAdjustedAt,
    this.updatedByRole,
  });
}
