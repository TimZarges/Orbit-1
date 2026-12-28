/// Datei-Header: `lib/features/diagnostics/domain/zone_calculator.dart`
/// Zweck: Deterministische Zonen-Berechnungslogik für die ORBIT V2.0.0
/// Leistungsdiagnostik (Phase 2.2), deckungsgleich mit den serverseitigen
/// Formeln in `functions/src/metrics/zones.ts`.
/// Architektur-Einordnung: Domänenschicht (`lib/features/diagnostics/domain/`),
/// rein funktional ohne UI- oder Firebase-Abhängigkeiten für 100 % Testbarkeit.
library;

import 'dart:math' as math;
import '../../profile/models/advanced_profile_data.dart';
import '../models/training_zones_config.dart';

/// Sportwissenschaftlicher Zonenrechner für Herzfrequenz, Lauf-Tempo, Rad-Watt
/// sowie das polarisierte 3-Zonen-Modell (LIT / MIT / HIT).
///
/// Warum: Spiegelt die serverseitigen Formeln (`functions/src/metrics/zones.ts`)
/// für verzögerungsfreie Live-Vorschau und manuelle Anpassung im Athleten- &
/// Coach-UI (`AGENTS.md` Regel 10 & `.agents/rules/metrics.md`).
class OrbitZoneCalculator {
  /// Privater Konstruktor zur Verhinderung direkter Instanziierung.
  const OrbitZoneCalculator._();

  /// Maximales Alter einer Bestleistung in Tagen für aktuelle VDOT-Zonen (18 Monate).
  static const int vdotMaxBestAgeDays = 548;

  /// Distanz-Mapping in Metern für unterstützte PR-Distanzen.
  static const Map<PrDistance, double> _prDistanceMeters = {
    PrDistance.d400m: 400.0,
    PrDistance.d1km: 1000.0,
    PrDistance.d5km: 5000.0,
    PrDistance.d10km: 10000.0,
    PrDistance.d10mi: 16093.44,
    PrDistance.halfMarathon: 21097.5,
    PrDistance.marathon: 42195.0,
  };

  /// Vergleicht Profil-HFmax mit dem real gemessenen 10-Sekunden-Maximum.
  ///
  /// Formel:
  ///   `diffBpm = measured10sMaxHrBpm - profileMaxHrBpm`
  ///   `diffPercent = (diffBpm / profileMaxHrBpm) * 100`
  static MaxHrPlausibilityReport evaluateMaxHrPlausibility({
    int? profileMaxHrBpm,
    int? measured10sMaxHrBpm,
  }) {
    final hasProfile = profileMaxHrBpm != null && profileMaxHrBpm > 0;
    final hasMeasured = measured10sMaxHrBpm != null && measured10sMaxHrBpm > 0;

    if (!hasProfile || !hasMeasured) {
      return MaxHrPlausibilityReport(
        status: MaxHrPlausibilityStatus.insufficientData,
        profileMaxHrBpm: hasProfile ? profileMaxHrBpm : null,
        measured10sMaxHrBpm: hasMeasured ? measured10sMaxHrBpm : null,
      );
    }

    final diffBpm = measured10sMaxHrBpm - profileMaxHrBpm;
    final diffPercent =
        double.parse(((diffBpm / profileMaxHrBpm) * 100.0).toStringAsFixed(1));

    final MaxHrPlausibilityStatus status;
    if (diffBpm > 0) {
      // Gemessenes 10s-Maximum übertrifft den Profilwert
      status = MaxHrPlausibilityStatus.measuredHigherThanProfile;
    } else if (diffPercent.abs() >= 5.0) {
      // Gemessenes 10s-Maximum liegt >= 5 % unter dem Profilwert
      status = MaxHrPlausibilityStatus.significantlyBelowProfile;
    } else {
      status = MaxHrPlausibilityStatus.plausible;
    }

    return MaxHrPlausibilityReport(
      status: status,
      profileMaxHrBpm: profileMaxHrBpm,
      measured10sMaxHrBpm: measured10sMaxHrBpm,
      diffBpm: diffBpm,
      diffPercent: diffPercent,
    );
  }

  /// Berechnet Herzfrequenzzonen Z1–Z5:
  /// - **Anker 1 (bevorzugt, wenn LTHR vorhanden):**
  ///   `Z1 < 85 %`, `Z2 85–89 %`, `Z3 90–94 %`, `Z4 95–99 %`, `Z5 ≥ 100 %` der LTHR.
  /// - **Anker 2 (Fallback ohne LTHR):**
  ///   `Z1 50–59 %`, `Z2 60–69 %`, `Z3 70–79 %`, `Z4 80–89 %`, `Z5 ≥ 90 %` HFmax
  ///   (niemals blindes `220 − Alter`).
  static HeartRateZonesResult calculateHeartRateZones({
    int? lthrBpm,
    DateTime? lthrMeasuredAt,
    int? profileMaxHrBpm,
    int? measured10sMaxHrBpm,
    MaxHrSource maxHrSource = MaxHrSource.profile,
  }) {
    final plausibility = evaluateMaxHrPlausibility(
      profileMaxHrBpm: profileMaxHrBpm,
      measured10sMaxHrBpm: measured10sMaxHrBpm,
    );

    // Anker 1: Schwellenpuls (LTHR) bevorzugt
    if (lthrBpm != null && lthrBpm > 0) {
      final z2Min = (lthrBpm * 0.85).round();
      final z3Min = (lthrBpm * 0.90).round();
      final z4Min = (lthrBpm * 0.95).round();
      final z5Min = lthrBpm;
      final int? ceiling = (profileMaxHrBpm != null && profileMaxHrBpm > lthrBpm)
          ? profileMaxHrBpm
          : (measured10sMaxHrBpm != null && measured10sMaxHrBpm > lthrBpm)
              ? measured10sMaxHrBpm
              : null;

      return HeartRateZonesResult(
        anchorSource: HrZoneAnchorSource.measuredThreshold,
        anchorValueBpm: lthrBpm,
        lthrMeasuredAt: lthrMeasuredAt,
        plausibility: plausibility,
        zones: [
          CalculatedZoneBand(
            zone: 1,
            code: 'Z1',
            labelDe: 'Erholung',
            labelEn: 'Recovery',
            minPercent: 0,
            maxPercent: 84,
            minValue: 0,
            maxValue: z2Min - 1,
            unit: 'bpm',
          ),
          CalculatedZoneBand(
            zone: 2,
            code: 'Z2',
            labelDe: 'Grundlage',
            labelEn: 'Endurance',
            minPercent: 85,
            maxPercent: 89,
            minValue: z2Min,
            maxValue: z3Min - 1,
            unit: 'bpm',
          ),
          CalculatedZoneBand(
            zone: 3,
            code: 'Z3',
            labelDe: 'Tempo',
            labelEn: 'Tempo',
            minPercent: 90,
            maxPercent: 94,
            minValue: z3Min,
            maxValue: z4Min - 1,
            unit: 'bpm',
          ),
          CalculatedZoneBand(
            zone: 4,
            code: 'Z4',
            labelDe: 'Schwelle',
            labelEn: 'Threshold',
            minPercent: 95,
            maxPercent: 99,
            minValue: z4Min,
            maxValue: z5Min - 1,
            unit: 'bpm',
          ),
          CalculatedZoneBand(
            zone: 5,
            code: 'Z5',
            labelDe: 'VO₂max / Maximal',
            labelEn: 'VO₂max / Peak',
            minPercent: 100,
            maxPercent: null,
            minValue: z5Min,
            maxValue: ceiling,
            unit: 'bpm',
          ),
        ],
      );
    }

    // Anker 2: Fallback über % HFmax (Profil oder gemessenes 10s-Maximum)
    final hasProfileMax = profileMaxHrBpm != null && profileMaxHrBpm > 0;
    final has10sMax = measured10sMaxHrBpm != null && measured10sMaxHrBpm > 0;

    int? effectiveMaxHr;
    HrZoneAnchorSource source = HrZoneAnchorSource.unavailable;

    if (maxHrSource == MaxHrSource.measured10s && has10sMax) {
      effectiveMaxHr = measured10sMaxHrBpm;
      source = HrZoneAnchorSource.derivedMaxHr10sLowerBound;
    } else if (hasProfileMax) {
      effectiveMaxHr = profileMaxHrBpm;
      source = HrZoneAnchorSource.derivedMaxHrProfile;
    } else if (has10sMax) {
      effectiveMaxHr = measured10sMaxHrBpm;
      source = HrZoneAnchorSource.derivedMaxHr10sLowerBound;
    }

    if (effectiveMaxHr == null) {
      return HeartRateZonesResult(
        anchorSource: HrZoneAnchorSource.unavailable,
        plausibility: plausibility,
        zones: const [],
      );
    }

    final z1Min = (effectiveMaxHr * 0.50).round();
    final z2Min = (effectiveMaxHr * 0.60).round();
    final z3Min = (effectiveMaxHr * 0.70).round();
    final z4Min = (effectiveMaxHr * 0.80).round();
    final z5Min = (effectiveMaxHr * 0.90).round();

    return HeartRateZonesResult(
      anchorSource: source,
      anchorValueBpm: effectiveMaxHr,
      plausibility: plausibility,
      zones: [
        CalculatedZoneBand(
          zone: 1,
          code: 'Z1',
          labelDe: 'Erholung',
          labelEn: 'Recovery',
          minPercent: 50,
          maxPercent: 59,
          minValue: z1Min,
          maxValue: z2Min - 1,
          unit: 'bpm',
        ),
        CalculatedZoneBand(
          zone: 2,
          code: 'Z2',
          labelDe: 'Grundlage',
          labelEn: 'Endurance',
          minPercent: 60,
          maxPercent: 69,
          minValue: z2Min,
          maxValue: z3Min - 1,
          unit: 'bpm',
        ),
        CalculatedZoneBand(
          zone: 3,
          code: 'Z3',
          labelDe: 'Tempo',
          labelEn: 'Tempo',
          minPercent: 70,
          maxPercent: 79,
          minValue: z3Min,
          maxValue: z4Min - 1,
          unit: 'bpm',
        ),
        CalculatedZoneBand(
          zone: 4,
          code: 'Z4',
          labelDe: 'Schwelle',
          labelEn: 'Threshold',
          minPercent: 80,
          maxPercent: 89,
          minValue: z4Min,
          maxValue: z5Min - 1,
          unit: 'bpm',
        ),
        CalculatedZoneBand(
          zone: 5,
          code: 'Z5',
          labelDe: 'VO₂max / Maximal',
          labelEn: 'VO₂max / Peak',
          minPercent: 90,
          maxPercent: 100,
          minValue: z5Min,
          maxValue: effectiveMaxHr,
          unit: 'bpm',
        ),
      ],
    );
  }

  /// Berechnet den Jack-Daniels-VDOT-Wert aus Distanz (m) und Bestzeit (Sekunden).
  ///
  /// Formel (Daniels & Gilbert 1979):
  ///   `t = timeSec / 60`, `v = distanceM / t`
  ///   `VO2(v) = -4.60 + 0.182258 * v + 0.000104 * v^2`
  ///   `%VO2max(t) = 0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)`
  ///   `VDOT = VO2(v) / %VO2max(t)`
  static double calculateRunVdot(double distanceM, int timeSec) {
    if (distanceM <= 0 || timeSec <= 0) return 0.0;
    final tMin = timeSec / 60.0;
    final vMPerMin = distanceM / tMin;
    final vo2 = -4.6 + 0.182258 * vMPerMin + 0.000104 * vMPerMin * vMPerMin;
    final pctMax = 0.8 +
        0.1894393 * math.exp(-0.012778 * tMin) +
        0.2989558 * math.exp(-0.1932605 * tMin);
    if (pctMax <= 0 || vo2 <= 0) return 0.0;
    return double.parse((vo2 / pctMax).toStringAsFixed(1));
  }

  /// Rechnet einen VDOT-Anteil (`fraction`) über quadratische Umkehrung in s/km um.
  static int paceSecPerKmFromVdotFraction(double vdot, double fraction) {
    final targetVo2 = vdot * fraction;
    const a = 0.000104;
    const b = 0.182258;
    final c = -(4.6 + targetVo2);
    final disc = b * b - 4 * a * c;
    if (disc <= 0) return 0;
    final vMPerMin = (-b + math.sqrt(disc)) / (2 * a);
    if (vMPerMin <= 0) return 0;
    return (60000 / vMPerMin).round();
  }

  /// Berechnet die 5 lückenlosen Lauf-Tempobereiche (Locker, Marathon, Schwelle, Intervall,
  /// Wiederholung) aus der stärksten aktuellen aeroben PR (<= 18 Monate, >= 5 km, VDOT)
  /// oder aus dem Schwellentempo (100 % Parität zu `functions/src/metrics/zones.ts`).
  static RunPaceZonesResult calculateRunPaceZones({
    required Map<PrDistance, PersonalBestEntry> personalBests,
    int? thresholdPaceSecPerKm,
    DateTime? referenceDate,
  }) {
    final ref = referenceDate ?? DateTime.now();
    // Ausschließlich aerobe Distanzen >= 5 km für belastbare Daniels-VDOT-Ableitung
    const aerobicDistances = [
      PrDistance.d5km,
      PrDistance.d10km,
      PrDistance.d10mi,
      PrDistance.halfMarathon,
      PrDistance.marathon,
    ];

    PersonalBestEntry? freshEntry;
    double freshVdot = 0;
    int? freshAgeDays;
    PersonalBestEntry? outdatedEntry;
    double outdatedVdot = 0;
    int? outdatedAgeDays;

    for (final dist in aerobicDistances) {
      final entry = personalBests[dist];
      if (entry == null || entry.timeSec <= 0) continue;
      final distM = _prDistanceMeters[dist];
      if (distM == null || distM <= 0) continue;
      final vdot = calculateRunVdot(distM, entry.timeSec);
      if (vdot <= 0) continue;

      int? ageDays;
      if (entry.achievedAt != null) {
        ageDays = math.max(0, ref.difference(entry.achievedAt!).inDays);
      }
      final isOutdated = ageDays != null && ageDays > vdotMaxBestAgeDays;
      if (!isOutdated) {
        if (freshEntry == null || vdot > freshVdot) {
          freshEntry = entry;
          freshVdot = vdot;
          freshAgeDays = ageDays;
        }
      } else if (outdatedEntry == null || vdot > outdatedVdot) {
        outdatedEntry = entry;
        outdatedVdot = vdot;
        outdatedAgeDays = ageDays;
      }
    }

    List<CalculatedZoneBand> buildFromVdot(double vdot) {
      return [
        CalculatedZoneBand(
          zone: 1,
          code: 'E',
          labelDe: 'Locker',
          labelEn: 'Easy',
          minPercent: 59,
          maxPercent: 74,
          minValue: paceSecPerKmFromVdotFraction(vdot, 0.74),
          maxValue: paceSecPerKmFromVdotFraction(vdot, 0.59),
          unit: 'secPerKm',
        ),
        CalculatedZoneBand(
          zone: 2,
          code: 'M',
          labelDe: 'Marathon',
          labelEn: 'Marathon',
          minPercent: 74,
          maxPercent: 84,
          minValue: paceSecPerKmFromVdotFraction(vdot, 0.84),
          maxValue: paceSecPerKmFromVdotFraction(vdot, 0.74),
          unit: 'secPerKm',
        ),
        CalculatedZoneBand(
          zone: 3,
          code: 'T',
          labelDe: 'Schwelle',
          labelEn: 'Threshold',
          minPercent: 84,
          maxPercent: 94,
          minValue: paceSecPerKmFromVdotFraction(vdot, 0.94),
          maxValue: paceSecPerKmFromVdotFraction(vdot, 0.84),
          unit: 'secPerKm',
        ),
        CalculatedZoneBand(
          zone: 4,
          code: 'I',
          labelDe: 'Intervall',
          labelEn: 'Interval',
          minPercent: 94,
          maxPercent: 100,
          minValue: paceSecPerKmFromVdotFraction(vdot, 1.0),
          maxValue: paceSecPerKmFromVdotFraction(vdot, 0.94),
          unit: 'secPerKm',
        ),
        CalculatedZoneBand(
          zone: 5,
          code: 'R',
          labelDe: 'Wiederholung',
          labelEn: 'Repetition',
          minPercent: 100,
          maxPercent: 112,
          minValue: paceSecPerKmFromVdotFraction(vdot, 1.12),
          maxValue: paceSecPerKmFromVdotFraction(vdot, 1.0),
          unit: 'secPerKm',
        ),
      ];
    }

    // 1. Aktuelle aerobe PR (<= 18 Monate) -> VDOT-Berechnung
    if (freshEntry != null) {
      return RunPaceZonesResult(
        source: RunPaceZoneSource.vdotCurrent,
        vdot: freshVdot,
        bestDistanceKey: freshEntry.distance.key,
        bestAchievedAt: freshEntry.achievedAt,
        bestAgeDays: freshAgeDays,
        isBestOutdated: false,
        thresholdPaceSecPerKm: thresholdPaceSecPerKm,
        zones: buildFromVdot(freshVdot),
      );
    }

    // 2. Schwellentempo als Fallback (inkl. Warnung falls nur veraltete PR existiert)
    if (thresholdPaceSecPerKm != null && thresholdPaceSecPerKm > 0) {
      int paceAtRatio(double ratio) => (thresholdPaceSecPerKm / ratio).round();
      return RunPaceZonesResult(
        source: RunPaceZoneSource.thresholdPace,
        bestDistanceKey: outdatedEntry?.distance.key,
        bestAchievedAt: outdatedEntry?.achievedAt,
        bestAgeDays: outdatedAgeDays,
        isBestOutdated: outdatedEntry != null,
        thresholdPaceSecPerKm: thresholdPaceSecPerKm,
        zones: [
          CalculatedZoneBand(
            zone: 1,
            code: 'E',
            labelDe: 'Locker',
            labelEn: 'Easy',
            minPercent: 72,
            maxPercent: 84,
            minValue: paceAtRatio(0.84),
            maxValue: paceAtRatio(0.72),
            unit: 'secPerKm',
          ),
          CalculatedZoneBand(
            zone: 2,
            code: 'M',
            labelDe: 'Marathon',
            labelEn: 'Marathon',
            minPercent: 84,
            maxPercent: 94,
            minValue: paceAtRatio(0.94),
            maxValue: paceAtRatio(0.84),
            unit: 'secPerKm',
          ),
          CalculatedZoneBand(
            zone: 3,
            code: 'T',
            labelDe: 'Schwelle',
            labelEn: 'Threshold',
            minPercent: 94,
            maxPercent: 102,
            minValue: paceAtRatio(1.02),
            maxValue: paceAtRatio(0.94),
            unit: 'secPerKm',
          ),
          CalculatedZoneBand(
            zone: 4,
            code: 'I',
            labelDe: 'Intervall',
            labelEn: 'Interval',
            minPercent: 102,
            maxPercent: 112,
            minValue: paceAtRatio(1.12),
            maxValue: paceAtRatio(1.02),
            unit: 'secPerKm',
          ),
          CalculatedZoneBand(
            zone: 5,
            code: 'R',
            labelDe: 'Wiederholung',
            labelEn: 'Repetition',
            minPercent: 112,
            maxPercent: 122,
            minValue: paceAtRatio(1.22),
            maxValue: paceAtRatio(1.12),
            unit: 'secPerKm',
          ),
        ],
      );
    }

    // 3. Nur veraltete PR (> 18 Monate) vorhanden -> VDOT mit deutlichem Hinweis
    if (outdatedEntry != null) {
      final distM = _prDistanceMeters[outdatedEntry.distance] ?? 5000.0;
      final vdot = calculateRunVdot(distM, outdatedEntry.timeSec);
      return RunPaceZonesResult(
        source: RunPaceZoneSource.vdotOutdatedWarning,
        vdot: vdot,
        bestDistanceKey: outdatedEntry.distance.key,
        bestAchievedAt: outdatedEntry.achievedAt,
        bestAgeDays: outdatedAgeDays,
        isBestOutdated: true,
        zones: buildFromVdot(vdot),
      );
    }

    return const RunPaceZonesResult(
      source: RunPaceZoneSource.unavailable,
      isBestOutdated: false,
      zones: [],
    );
  }

  /// Berechnet die 7 Rad-Leistungszonen nach Coggan (Z1–Z7) aus der FTP in Watt.
  ///
  /// Formel (Coggan):
  ///   Z1 < 55 %, Z2 56–75 %, Z3 76–90 %, Z4 91–105 %,
  ///   Z5 106–120 %, Z6 121–150 %, Z7 > 150 % FTP.
  static PowerZonesResult calculatePowerZonesCoggan({
    int? ftpWatts,
    DateTime? ftpMeasuredAt,
  }) {
    if (ftpWatts == null || ftpWatts <= 0) {
      return const PowerZonesResult(available: false, zones: []);
    }

    final z1Max = (ftpWatts * 0.55).round();
    final z2Max = (ftpWatts * 0.75).round();
    final z3Max = (ftpWatts * 0.90).round();
    final z4Max = (ftpWatts * 1.05).round();
    final z5Max = (ftpWatts * 1.20).round();
    final z6Max = (ftpWatts * 1.50).round();

    return PowerZonesResult(
      available: true,
      ftpWatts: ftpWatts,
      ftpMeasuredAt: ftpMeasuredAt,
      zones: [
        CalculatedZoneBand(
          zone: 1,
          code: 'Z1',
          labelDe: 'Aktive Erholung',
          labelEn: 'Active Recovery',
          minPercent: 0,
          maxPercent: 55,
          minValue: 0,
          maxValue: z1Max,
          unit: 'W',
        ),
        CalculatedZoneBand(
          zone: 2,
          code: 'Z2',
          labelDe: 'Grundlage',
          labelEn: 'Endurance',
          minPercent: 56,
          maxPercent: 75,
          minValue: z1Max + 1,
          maxValue: z2Max,
          unit: 'W',
        ),
        CalculatedZoneBand(
          zone: 3,
          code: 'Z3',
          labelDe: 'Tempo',
          labelEn: 'Tempo',
          minPercent: 76,
          maxPercent: 90,
          minValue: z2Max + 1,
          maxValue: z3Max,
          unit: 'W',
        ),
        CalculatedZoneBand(
          zone: 4,
          code: 'Z4',
          labelDe: 'Schwelle',
          labelEn: 'Lactate Threshold',
          minPercent: 91,
          maxPercent: 105,
          minValue: z3Max + 1,
          maxValue: z4Max,
          unit: 'W',
        ),
        CalculatedZoneBand(
          zone: 5,
          code: 'Z5',
          labelDe: 'VO₂max',
          labelEn: 'VO₂max',
          minPercent: 106,
          maxPercent: 120,
          minValue: z4Max + 1,
          maxValue: z5Max,
          unit: 'W',
        ),
        CalculatedZoneBand(
          zone: 6,
          code: 'Z6',
          labelDe: 'Anaerobe Kapazität',
          labelEn: 'Anaerobic Capacity',
          minPercent: 121,
          maxPercent: 150,
          minValue: z5Max + 1,
          maxValue: z6Max,
          unit: 'W',
        ),
        CalculatedZoneBand(
          zone: 7,
          code: 'Z7',
          labelDe: 'Neuromuskulär',
          labelEn: 'Neuromuscular',
          minPercent: 151,
          maxPercent: null,
          minValue: z6Max + 1,
          maxValue: null,
          unit: 'W',
        ),
      ],
    );
  }

  /// Leitet automatisch das 3-Zonen-Modell (LIT / MIT / HIT nach Seiler) ab.
  ///
  /// - **LIT** (unter LT1): HF Z1–Z2 | Laufen Locker | Rad Z1–Z2
  /// - **MIT** (LT1–LT2): HF Z3–Z4 | Laufen Marathon–Schwelle | Rad Z3–Z4
  /// - **HIT** (über LT2): HF Z5 | Laufen Intervall–Wiederholung | Rad Z5–Z7
  static List<ThreeZoneBand> deriveThreeZoneModel({
    required List<CalculatedZoneBand> hrZones,
    required List<CalculatedZoneBand> runPaceZones,
    required List<CalculatedZoneBand> powerZones,
  }) {
    final hasHr = hrZones.length >= 5;
    final hasRun = runPaceZones.length >= 5;
    final hasPwr = powerZones.length >= 7;

    return [
      ThreeZoneBand(
        code: 'LIT',
        labelDe: 'LIT · Niedrige Intensität (unter LT1)',
        labelEn: 'LIT · Low Intensity (below LT1)',
        hrRangeBpm:
            hasHr ? (min: hrZones[0].minValue, max: hrZones[1].maxValue) : null,
        powerRangeW: hasPwr
            ? (min: powerZones[0].minValue, max: powerZones[1].maxValue)
            : null,
        runPaceRangeSecPerKm: hasRun
            ? (
                slowSec: runPaceZones[0].maxValue,
                fastSec: runPaceZones[0].minValue,
              )
            : null,
      ),
      ThreeZoneBand(
        code: 'MIT',
        labelDe: 'MIT · Mittlere Intensität (LT1–LT2)',
        labelEn: 'MIT · Moderate Intensity (LT1–LT2)',
        hrRangeBpm:
            hasHr ? (min: hrZones[2].minValue, max: hrZones[3].maxValue) : null,
        powerRangeW: hasPwr
            ? (min: powerZones[2].minValue, max: powerZones[3].maxValue)
            : null,
        runPaceRangeSecPerKm: hasRun
            ? (
                slowSec: runPaceZones[1].maxValue,
                fastSec: runPaceZones[2].minValue,
              )
            : null,
      ),
      ThreeZoneBand(
        code: 'HIT',
        labelDe: 'HIT · Hohe Intensität (über LT2)',
        labelEn: 'HIT · High Intensity (above LT2)',
        hrRangeBpm:
            hasHr ? (min: hrZones[4].minValue, max: hrZones[4].maxValue) : null,
        powerRangeW: hasPwr
            ? (min: powerZones[4].minValue, max: powerZones[6].maxValue)
            : null,
        runPaceRangeSecPerKm: hasRun
            ? (
                slowSec: runPaceZones[3].maxValue,
                fastSec: runPaceZones[4].minValue,
              )
            : null,
      ),
    ];
  }
}
