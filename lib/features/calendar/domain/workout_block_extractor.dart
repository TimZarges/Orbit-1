/// Datei-Header: `lib/features/calendar/domain/workout_block_extractor.dart`
/// Zweck: Extrahiert und berechnet strukturierte Trainingsblöcke (Zeit- UND Distanzblöcke,
/// verschachtelte Serien bis Tiefe 3, `% FTP`, `% vVO2max`, `% HRmax`, Kadenz & Notizen)
/// aus [PlannedWorkout]-Dokumenten für Kalender-Karten und Detailansichten.
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../workout_builder/domain/workout_calculator.dart';
import '../../workout_builder/domain/workout_parser.dart';
import '../models/planned_workout.dart';

/// Repräsentiert einen einzelnen visualisierbaren Trainingsblock für Profile und Detailansichten.
class ExtractedWorkoutStep {
  /// Index des Blocks (1-basiert).
  final int stepIndex;

  /// Fachliche Bezeichnung des Blocks (z. B. `"Aufwärmen"`, `"Intervall 1/4"`, `"Erholung 1/4"`).
  final String label;

  /// Dauer in Sekunden (bei Distanzblöcken die sportartgerecht geschätzte Dauer für Chart-Breiten).
  final int durationSec;

  /// Optionale Distanzvorgabe in Metern (z. B. `200`, `400`, `1000`, `4000`).
  final int? distanceM;

  /// Trainingszone (`1` bis `7`).
  final int zone;

  /// Kontinuierliche relative Intensität in Prozent (z. B. `65` für GA1, `100` für Schwelle, `150`–`200` für Sprints).
  final double intensityPct;

  /// Semantische Akzentfarbe der Zone.
  final Color color;

  /// Prozentbereich des Schwellenwerts (z. B. `"88–94 % FTP"` oder `"85–90 % vVO2max"`).
  final String intensityPercentLabel;

  /// Konkreter Zielwert in Watt (für Radsport, z. B. `"250–265 W"`).
  final String? targetWattsLabel;

  /// Konkreter Zielwert als Pace (für Laufsport, z. B. `"4:05–4:15 min/km"`).
  final String? targetPaceLabel;

  /// Konkreter Zielwert als Herzfrequenz (physiologisch stets `<= 100 % HFmax`).
  final String? targetHrLabel;

  /// Optionale Tritt- oder Schrittfrequenzvorgabe (z. B. `"90–100 rpm"`).
  final String? cadenceLabel;

  /// Optionale Trainingsanweisung / Notiz des Schritts.
  final String? note;

  /// Erstellt einen [ExtractedWorkoutStep].
  const ExtractedWorkoutStep({
    required this.stepIndex,
    required this.label,
    required this.durationSec,
    this.distanceM,
    required this.zone,
    this.intensityPct = 75.0,
    required this.color,
    required this.intensityPercentLabel,
    this.targetWattsLabel,
    this.targetPaceLabel,
    this.targetHrLabel,
    this.cadenceLabel,
    this.note,
  });

  /// Formatierte Zielvorgabe: Zeigt bei Distanzblöcken exakt Meter/Kilometer (z. B. `"400 m"`, `"1.6 km"`),
  /// bei Zeitblöcken Minuten/Sekunden (`"04:00 min"` oder `"30 s"`).
  String get formattedDuration {
    if (distanceM != null && distanceM! > 0) {
      final m = distanceM!;
      if (m >= 1000 && m % 100 == 0) {
        final km = m / 1000.0;
        return km % 1 == 0 ? '${km.toInt()} km' : '${km.toStringAsFixed(1)} km';
      }
      return '$m m';
    }
    if (durationSec < 60) {
      return '$durationSec s';
    }
    final m = durationSec ~/ 60;
    final s = durationSec % 60;
    final mStr = m.toString().padLeft(2, '0');
    final sStr = s.toString().padLeft(2, '0');
    return '$mStr:$sStr min';
  }
}

/// Extrahiert strukturierte Workout-Blöcke aus [PlannedWorkout]-Dokumenten.
class WorkoutBlockExtractor {
  const WorkoutBlockExtractor._();

  /// Extrahiert die vollständige Liste sequenzieller Trainingsblöcke inkl. Schwellenwert-Umrechnung.
  static List<ExtractedWorkoutStep> extractSteps(
    PlannedWorkout workout, {
    AthleteThresholds thresholds = AthleteThresholds.empty,
    int? maxHr,
  }) {
    final sport = workout.sport.toUpperCase();

    // 1. Auswertung vorhandener Firestore-Struktur (rekursiv inkl. Distanzblöcke & Serien)
    if (workout.structure != null &&
        workout.structure!.containsKey('blocks') &&
        (workout.structure!['blocks'] as List).isNotEmpty) {
      final steps = _fromStructure(workout.structure!, sport, thresholds, maxHr);
      if (steps.isNotEmpty) return steps;
    }

    // 2. Syntax-Parsing aus der Beschreibung falls vorhanden
    if (workout.description != null && workout.description!.trim().isNotEmpty) {
      try {
        final parser = WorkoutParser(sport: sport);
        final parseRes = parser.parse(workout.description!.trim());
        if (parseRes.isSuccess && parseRes.structure != null) {
          final steps = _fromStructure(
            parseRes.structure!.toJson(),
            sport,
            thresholds,
            maxHr,
          );
          if (steps.isNotEmpty) return steps;
        }
      } catch (_) {}
    }

    // 3. Intelligente Erkennung von Wiederholungsmustern im Titel (z. B. "4x4min", "5x1000m")
    final repeatSteps = _inferFromTitle(
      workout.title,
      sport,
      workout.plannedDurationSec,
      thresholds,
      maxHr,
    );
    if (repeatSteps != null && repeatSteps.isNotEmpty) {
      return repeatSteps;
    }

    // 4. Fallback auf dreiteiliges Standard-Profil
    return _buildDefaultThreePart(
      sport,
      workout.plannedDurationSec,
      thresholds,
      maxHr,
    );
  }

  /// Entfaltet eine rohe Firestore-Struktur rekursiv (inkl. verschachtelter `REPEAT`-Blöcke bis Tiefe 3).
  static List<ExtractedWorkoutStep> _fromStructure(
    Map<String, dynamic> raw,
    String sport,
    AthleteThresholds thresholds,
    int? maxHr,
  ) {
    final rawBlocks = raw['blocks'] as List<dynamic>? ?? [];
    final steps = <ExtractedWorkoutStep>[];
    var stepCounter = 1;

    void expandBlocks(
      List<dynamic> blockList, {
      int? repeatIndex,
      int? repeatTotal,
    }) {
      for (final b in blockList) {
        if (b is! Map<String, dynamic>) continue;
        final type = b['type']?.toString().toUpperCase();

        if (type == 'REPEAT') {
          final count = ((b['count'] as num?)?.toInt() ?? 2).clamp(1, 99);
          final inner = b['blocks'] as List<dynamic>? ?? [];
          for (var i = 0; i < count; i++) {
            expandBlocks(
              inner,
              repeatIndex: i + 1,
              repeatTotal: count,
            );
          }
          continue;
        }

        // STEP-Block: Dauer ODER Distanz extrahieren
        int? distM = (b['distanceM'] as num?)?.toInt();
        int? durSec = (b['durationSec'] as num?)?.toInt();
        if (b['target'] is Map<String, dynamic>) {
          final targetMap = b['target'] as Map<String, dynamic>;
          durSec = (targetMap['durationSec'] as num?)?.toInt() ?? durSec;
          distM = (targetMap['distanceM'] as num?)?.toInt() ?? distM;
        }

        // Intensität auflösen
        int zone = (b['zone'] as num?)?.toInt() ?? 2;
        double intensityPct = _zoneDefaultPct(zone);
        String? customPctLabel;
        int? pctFtpLow;
        int? pctFtpHigh;
        int? pctVvo2Low;
        int? pctVvo2High;
        int? pctHrMaxLow;
        int? pctHrMaxHigh;
        int? explicitPaceSecPerKm;

        if (b['intensity'] is Map<String, dynamic>) {
          final iMap = b['intensity'] as Map<String, dynamic>;
          final kind = iMap['kind']?.toString().toUpperCase();
          final low = (iMap['low'] as num?)?.toInt();
          final high = (iMap['high'] as num?)?.toInt() ?? low;

          if (kind == 'ZONE' && low != null) {
            zone = low.clamp(1, 7);
            intensityPct = _zoneDefaultPct(zone);
            customPctLabel =
                (high != null && high != low) ? 'Z$low–Z$high' : null;
          } else if (kind == 'PCT_FTP' && low != null) {
            final hi = high ?? low;
            pctFtpLow = low;
            pctFtpHigh = hi;
            final avg = (low + hi) / 2.0;
            intensityPct = avg;
            zone = _pctFtpToZone(avg);
            customPctLabel =
                low == hi ? '$low % FTP' : '$low–$hi % FTP';
          } else if (kind == 'PCT_VVO2MAX' && low != null) {
            final hi = high ?? low;
            pctVvo2Low = low;
            pctVvo2High = hi;
            final avg = (low + hi) / 2.0;
            intensityPct = avg;
            zone = _pctVvo2ToZone(avg);
            customPctLabel =
                low == hi ? '$low % vVO2max' : '$low–$hi % vVO2max';
          } else if (kind == 'PCT_HRMAX' && low != null) {
            final hi = (high ?? low).clamp(low, 100);
            pctHrMaxLow = low;
            pctHrMaxHigh = hi;
            final avg = (low + hi) / 2.0;
            intensityPct = (avg / 88.0) * 100.0;
            zone = _pctHrMaxToZone(avg);
            customPctLabel =
                low == hi ? '$low % HFmax' : '$low–$hi % HFmax';
          } else if (kind == 'PCT_LTHR' && low != null) {
            final hi = high ?? low;
            final avg = (low + hi) / 2.0;
            intensityPct = avg;
            zone = avg < 68
                ? 1
                : avg <= 83
                    ? 2
                    : avg <= 94
                        ? 3
                        : avg <= 105
                            ? 4
                            : 5;
            customPctLabel =
                low == hi ? '$low % LTHR' : '$low–$hi % LTHR';
          } else if (kind == 'PACE') {
            explicitPaceSecPerKm = (iMap['secPerKm'] as num?)?.toInt();
            zone = 4;
            intensityPct = 95.0;
          } else if (kind == 'CSS_OFFSET') {
            final off = (iMap['offsetSecPer100m'] as num?)?.toInt() ?? 0;
            zone = off > 5
                ? 2
                : off > 0
                    ? 3
                    : off == 0
                        ? 4
                        : 5;
            intensityPct = (100.0 - off * 3.0).clamp(55.0, 130.0);
            customPctLabel = off == 0
                ? 'CSS'
                : (off > 0 ? 'CSS +$off"' : 'CSS $off"');
          } else if (kind == 'FREE') {
            zone = 1;
            intensityPct = 55.0;
            customPctLabel = 'Frei';
          }
        }

        // Geschätzte Dauer berechnen, falls nur Distanz angegeben wurde (für Chart-Breiten)
        final effectiveDur = (durSec != null && durSec > 0)
            ? durSec
            : _estimateDurationFromDistance(
                distanceM: distM ?? 400,
                sport: sport,
                thresholds: thresholds,
                pctVvo2Avg: pctVvo2Low != null
                    ? (pctVvo2Low + (pctVvo2High ?? pctVvo2Low)) / 2.0
                    : null,
                explicitPaceSecPerKm: explicitPaceSecPerKm,
              );

        // Kadenz & Notiz auslesen
        String? cadenceLabel;
        if (b['cadence'] is Map<String, dynamic>) {
          final cMap = b['cadence'] as Map<String, dynamic>;
          final cLow = (cMap['low'] as num?)?.toInt();
          final cHigh = (cMap['high'] as num?)?.toInt();
          final unit = sport == 'RUN' ? 'spm' : 'rpm';
          if (cLow != null && cHigh != null) {
            cadenceLabel =
                cLow == cHigh ? '$cLow $unit' : '$cLow–$cHigh $unit';
          }
        }
        final note = (b['note'] as String?)?.trim();

        final role = b['role']?.toString().toLowerCase() ?? 'work';
        final isRest = role == 'rest';
        String label;
        if (repeatIndex != null && repeatTotal != null) {
          label = isRest
              ? 'Erholung $repeatIndex/$repeatTotal'
              : 'Intervall $repeatIndex/$repeatTotal';
        } else if (role == 'warmup') {
          label = 'Aufwärmen';
        } else if (role == 'cooldown') {
          label = 'Ausrollen / Auslaufen';
        } else if (isRest) {
          label = 'Erholung';
        } else if (role == 'main') {
          label = 'Hauptteil';
        } else {
          label = 'Belastung';
        }

        steps.add(
          _buildStep(
            stepIndex: stepCounter++,
            label: label,
            sport: sport,
            durationSec: effectiveDur,
            distanceM: (distM != null && distM > 0) ? distM : null,
            zone: zone,
            intensityPct: intensityPct,
            thresholds: thresholds,
            maxHr: maxHr,
            customPctLabel: customPctLabel,
            pctFtpLow: pctFtpLow,
            pctFtpHigh: pctFtpHigh,
            pctVvo2Low: pctVvo2Low,
            pctVvo2High: pctVvo2High,
            pctHrMaxLow: pctHrMaxLow,
            pctHrMaxHigh: pctHrMaxHigh,
            explicitPaceSecPerKm: explicitPaceSecPerKm,
            cadenceLabel: cadenceLabel,
            note: (note != null && note.isNotEmpty) ? note : null,
          ),
        );
      }
    }

    expandBlocks(rawBlocks);
    return steps;
  }

  static int _estimateDurationFromDistance({
    required int distanceM,
    required String sport,
    required AthleteThresholds thresholds,
    double? pctVvo2Avg,
    int? explicitPaceSecPerKm,
  }) {
    if (sport == 'SWIM') {
      final css = thresholds.cssSecPer100m ?? 105;
      return ((distanceM / 100.0) * css).round().clamp(10, 14400);
    }
    if (explicitPaceSecPerKm != null && explicitPaceSecPerKm > 0) {
      return ((distanceM / 1000.0) * explicitPaceSecPerKm)
          .round()
          .clamp(5, 14400);
    }
    if (sport == 'RUN') {
      final tPace = thresholds.runThresholdPaceSecPerKm ?? 270;
      final scale = pctVvo2Avg != null
          ? (88.0 / pctVvo2Avg.clamp(45.0, 140.0)).clamp(0.65, 1.55)
          : 1.05;
      return ((distanceM / 1000.0) * tPace * scale).round().clamp(5, 14400);
    }
    return ((distanceM / 1000.0) * 120).round().clamp(5, 14400);
  }

  static double _zoneDefaultPct(int zone) {
    switch (zone) {
      case 1:
        return 50.0;
      case 2:
        return 68.0;
      case 3:
        return 83.0;
      case 4:
        return 98.0;
      case 5:
        return 112.0;
      case 6:
        return 135.0;
      case 7:
        return 180.0;
      default:
        return 70.0;
    }
  }

  static int _pctFtpToZone(double pct) {
    if (pct < 55) return 1;
    if (pct <= 75) return 2;
    if (pct <= 90) return 3;
    if (pct <= 105) return 4;
    if (pct <= 120) return 5;
    if (pct <= 150) return 6;
    return 7;
  }

  static int _pctVvo2ToZone(double pct) {
    if (pct <= 60) return 2;
    if (pct <= 78) return 3;
    if (pct <= 90) return 4;
    if (pct <= 102) return 5;
    if (pct <= 115) return 6;
    return 7;
  }

  static int _pctHrMaxToZone(double pct) {
    if (pct < 65) return 1;
    if (pct <= 75) return 2;
    if (pct <= 84) return 3;
    if (pct <= 92) return 4;
    return 5;
  }

  /// Erkennt Wiederholungsmuster im Titel wie `"4x4min"`, `"5x1000m"`, `"6x3min"`.
  static List<ExtractedWorkoutStep>? _inferFromTitle(
    String title,
    String sport,
    int totalPlannedSec,
    AthleteThresholds thresholds,
    int? maxHr,
  ) {
    final clean = title.toLowerCase();
    final match =
        RegExp(r'(\d+)\s*[x*]\s*(\d+)\s*(min|m|s|sek)?').firstMatch(clean);
    if (match == null) return null;

    final count = int.tryParse(match.group(1) ?? '');
    final amount = int.tryParse(match.group(2) ?? '');
    if (count == null || amount == null || count < 2 || count > 30) return null;

    final unit = match.group(3) ?? 'min';
    int intervalSec = 240;
    int? intervalDistM;
    if (unit.startsWith('s')) {
      intervalSec = amount;
    } else if (unit == 'm' && amount >= 50) {
      intervalDistM = amount;
      final paceSec = thresholds.runThresholdPaceSecPerKm ?? 270;
      intervalSec = ((amount / 1000.0) * paceSec).round().clamp(10, 3600);
    } else {
      intervalSec = amount * 60;
    }

    final restSec = intervalSec >= 180 ? 120 : (intervalSec ~/ 2).clamp(30, 90);
    const warmupSec = 600;
    const cooldownSec = 600;

    final steps = <ExtractedWorkoutStep>[];
    var counter = 1;

    steps.add(
      _buildStep(
        stepIndex: counter++,
        label: 'Aufwärmen',
        sport: sport,
        durationSec: warmupSec,
        zone: 2,
        intensityPct: 65.0,
        thresholds: thresholds,
        maxHr: maxHr,
      ),
    );

    for (var i = 0; i < count; i++) {
      steps.add(
        _buildStep(
          stepIndex: counter++,
          label: 'Intervall ${i + 1}/$count',
          sport: sport,
          durationSec: intervalSec,
          distanceM: intervalDistM,
          zone: 5,
          intensityPct: 110.0,
          thresholds: thresholds,
          maxHr: maxHr,
        ),
      );
      steps.add(
        _buildStep(
          stepIndex: counter++,
          label: 'Erholung ${i + 1}/$count',
          sport: sport,
          durationSec: restSec,
          zone: 1,
          intensityPct: 55.0,
          thresholds: thresholds,
          maxHr: maxHr,
        ),
      );
    }

    steps.add(
      _buildStep(
        stepIndex: counter++,
        label: 'Ausrollen / Auslaufen',
        sport: sport,
        durationSec: cooldownSec,
        zone: 1,
        intensityPct: 55.0,
        thresholds: thresholds,
        maxHr: maxHr,
      ),
    );

    return steps;
  }

  /// Dreiteiliges Standardprofil (Warmup, Hauptteil, Cooldown).
  static List<ExtractedWorkoutStep> _buildDefaultThreePart(
    String sport,
    int totalPlannedSec,
    AthleteThresholds thresholds,
    int? maxHr,
  ) {
    final dur = totalPlannedSec > 0 ? totalPlannedSec : 3600;
    final warmup = (dur * 0.15).round().clamp(300, 900);
    final cooldown = (dur * 0.15).round().clamp(300, 900);
    final main = (dur - warmup - cooldown).clamp(300, 24 * 3600);

    return [
      _buildStep(
        stepIndex: 1,
        label: 'Aufwärmen',
        sport: sport,
        durationSec: warmup,
        zone: 2,
        intensityPct: 65.0,
        thresholds: thresholds,
        maxHr: maxHr,
      ),
      _buildStep(
        stepIndex: 2,
        label: 'Grundlagenausdauer (GA1)',
        sport: sport,
        durationSec: main,
        zone: 2,
        intensityPct: 70.0,
        thresholds: thresholds,
        maxHr: maxHr,
      ),
      _buildStep(
        stepIndex: 3,
        label: 'Ausrollen / Nachbereitung',
        sport: sport,
        durationSec: cooldown,
        zone: 1,
        intensityPct: 55.0,
        thresholds: thresholds,
        maxHr: maxHr,
      ),
    ];
  }

  /// Erzeugt einen einzelnen visualisierbaren Block mit sportwissenschaftlich validen Zielwerten.
  static ExtractedWorkoutStep _buildStep({
    required int stepIndex,
    required String label,
    required String sport,
    required int durationSec,
    int? distanceM,
    required int zone,
    double intensityPct = 75.0,
    required AthleteThresholds thresholds,
    int? maxHr,
    String? customPctLabel,
    int? pctFtpLow,
    int? pctFtpHigh,
    int? pctVvo2Low,
    int? pctVvo2High,
    int? pctHrMaxLow,
    int? pctHrMaxHigh,
    int? explicitPaceSecPerKm,
    String? cadenceLabel,
    String? note,
  }) {
    final color = AppColors.zoneColor(zone);
    final percentLabel = customPctLabel ?? _defaultZonePercentLabel(zone);
    String? wattsLabel;
    String? paceLabel;
    String? hrLabel;

    // 1. Wattwerte (Rad)
    if ((sport == 'BIKE' || sport == 'TRIATHLON') &&
        thresholds.ftp != null &&
        thresholds.ftp! > 0) {
      final ftp = thresholds.ftp!;
      if (pctFtpLow != null) {
        final hi = pctFtpHigh ?? pctFtpLow;
        final wLow = (ftp * pctFtpLow / 100.0).round();
        final wHigh = (ftp * hi / 100.0).round();
        wattsLabel = wLow == wHigh ? '$wLow W' : '$wLow–$wHigh W';
      } else {
        switch (zone) {
          case 1:
            wattsLabel = '< ${(ftp * 0.55).round()} W';
          case 2:
            wattsLabel = '${(ftp * 0.55).round()}–${(ftp * 0.75).round()} W';
          case 3:
            wattsLabel = '${(ftp * 0.76).round()}–${(ftp * 0.90).round()} W';
          case 4:
            wattsLabel = '${(ftp * 0.91).round()}–${(ftp * 1.05).round()} W';
          case 5:
            wattsLabel = '${(ftp * 1.06).round()}–${(ftp * 1.20).round()} W';
          default:
            wattsLabel = '> ${(ftp * 1.20).round()} W';
        }
      }
    }

    // 2. Pace (Lauf)
    if ((sport == 'RUN' || sport == 'TRIATHLON') &&
        thresholds.runThresholdPaceSecPerKm != null &&
        thresholds.runThresholdPaceSecPerKm! > 0) {
      final tPace = thresholds.runThresholdPaceSecPerKm!;
      if (explicitPaceSecPerKm != null && explicitPaceSecPerKm > 0) {
        paceLabel = '${_formatPace(explicitPaceSecPerKm)} min/km';
      } else if (pctVvo2Low != null) {
        final hi = pctVvo2High ?? pctVvo2Low;
        // Schwellenpace entspricht ~88 % vVO2max -> schnellere Pace bei höherem % vVO2max
        final fastPace = (tPace * (88.0 / hi)).round();
        final slowPace = (tPace * (88.0 / pctVvo2Low)).round();
        paceLabel = fastPace == slowPace
            ? '${_formatPace(fastPace)} min/km'
            : '${_formatPace(fastPace)}–${_formatPace(slowPace)} min/km';
      } else {
        int fastPace;
        int slowPace;
        switch (zone) {
          case 1:
            fastPace = (tPace * 1.25).round();
            slowPace = (tPace * 1.40).round();
          case 2:
            fastPace = (tPace * 1.15).round();
            slowPace = (tPace * 1.24).round();
          case 3:
            fastPace = (tPace * 1.05).round();
            slowPace = (tPace * 1.14).round();
          case 4:
            fastPace = (tPace * 0.98).round();
            slowPace = (tPace * 1.04).round();
          default:
            fastPace = (tPace * 0.88).round();
            slowPace = (tPace * 0.97).round();
        }
        paceLabel = '${_formatPace(fastPace)}–${_formatPace(slowPace)} min/km';
      }
    }

    // 3. Herzfrequenz (sportwissenschaftlich korrekt: LTHR-Anker bevorzugt, HFmax NIEMALS > 100 %!)
    if (pctHrMaxLow != null && maxHr != null && maxHr > 100) {
      final hi = (pctHrMaxHigh ?? pctHrMaxLow).clamp(pctHrMaxLow, 100);
      final bpmLow = (maxHr * pctHrMaxLow / 100.0).round();
      final bpmHigh = (maxHr * hi / 100.0).round();
      hrLabel = bpmLow == bpmHigh ? '$bpmLow bpm' : '$bpmLow–$bpmHigh bpm';
    } else if (thresholds.lthr != null && thresholds.lthr! > 100) {
      // Kanonische ORBIT-LTHR-Zonen (`functions/src/metrics/zones.ts`): <85, 85–89, 90–94, 95–99, ≥100 %
      final lthr = thresholds.lthr!;
      final capMax = (maxHr != null && maxHr > lthr) ? maxHr : (lthr * 1.12).round();
      final z2Min = (lthr * 0.85).round();
      final z3Min = (lthr * 0.90).round();
      final z4Min = (lthr * 0.95).round();
      switch (zone) {
        case 1:
          hrLabel = '< $z2Min bpm';
        case 2:
          hrLabel = '$z2Min–${z3Min - 1} bpm';
        case 3:
          hrLabel = '$z3Min–${z4Min - 1} bpm';
        case 4:
          hrLabel = '$z4Min–${lthr - 1} bpm';
        default:
          hrLabel = '$lthr–$capMax bpm';
      }
    } else if (maxHr != null && maxHr > 100) {
      // Kanonische ORBIT-%HFmax-Zonen (`functions/src/metrics/zones.ts`): 50–59, 60–69, 70–79, 80–89, 90–100 %
      final z2Min = (maxHr * 0.60).round();
      final z3Min = (maxHr * 0.70).round();
      final z4Min = (maxHr * 0.80).round();
      final z5Min = (maxHr * 0.90).round();
      switch (zone) {
        case 1:
          hrLabel = '< $z2Min bpm';
        case 2:
          hrLabel = '$z2Min–${z3Min - 1} bpm';
        case 3:
          hrLabel = '$z3Min–${z4Min - 1} bpm';
        case 4:
          hrLabel = '$z4Min–${z5Min - 1} bpm';
        default:
          hrLabel = '$z5Min–$maxHr bpm';
      }
    }

    return ExtractedWorkoutStep(
      stepIndex: stepIndex,
      label: label,
      durationSec: durationSec,
      distanceM: distanceM,
      zone: zone,
      intensityPct: intensityPct,
      color: color,
      intensityPercentLabel: percentLabel,
      targetWattsLabel: wattsLabel,
      targetPaceLabel: paceLabel,
      targetHrLabel: hrLabel,
      cadenceLabel: cadenceLabel,
      note: note,
    );
  }

  static String _defaultZonePercentLabel(int zone) {
    switch (zone) {
      case 1:
        return '< 55 %';
      case 2:
        return '55–75 %';
      case 3:
        return '76–90 %';
      case 4:
        return '91–105 %';
      case 5:
        return '106–120 %';
      default:
        return '> 120 %';
    }
  }

  static String _formatPace(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
