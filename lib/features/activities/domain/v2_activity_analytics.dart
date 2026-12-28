/// Datei-Header: `lib/features/activities/domain/v2_activity_analytics.dart`
/// Zweck: Client-Spiegel der kanonischen Phase-2.4-Berechnungen (`functions/src/metrics/trimpGapPr.ts`)
/// für das ORBIT V2.0.0 Trainingsdetail- & 1-Hz-Analyse-Cockpit:
/// - Exponentieller Banister-TRIMP (`TRIMPexp`) auf realen 1-Hz-HF-Daten (ungekappter Score, `NO_HR` -> `null`)
/// - Grade-Adjusted Pace (`GAP`) nach Minetti et al. (2002) (ohne Höhen-Stream -> `null`)
/// - Automatische PR-Erkennung per gleitendem Distanzfenster (verstrichene Zeit / Elapsed Time)
/// - 1-Hz-Herzfrequenz-Zonenverteilung (`Z1–Z5`) & „Keine Blackbox“-Rechenweg-Erklärungen (DE & EN).
/// Architektur-Einordnung: Domain-Schicht (`lib/features/activities/domain/`).
library;

import 'dart:math' as math;
import '../models/activity_stream.dart';

/// Geschlechts-Parameter für den Banister-Exponenten `k`.
enum TrimpGender {
  /// Männlich (`k = 1.92`).
  male,

  /// Weiblich (`k = 1.67`).
  female,

  /// Neutral / nicht angegeben (`k = 1.80`).
  other,
}

/// Datenquellen-Kennzeichnung für „Keine Blackbox“.
enum MetricOrigin {
  /// Wert direkt aus dem Aufzeichnungsgerät übernommen (z. B. Garmin FIT-Session).
  device,

  /// Wert transparent durch ORBIT aus den 1-Hz-Rohdaten berechnet.
  orbitCalculated,
}

/// Status der 1-Hz-Herzfrequenz-Abdeckung für TRIMPexp.
enum TrimpHrStatus {
  /// Vollständige oder nahezu vollständige Herzfrequenzdaten (<= 5 % Lücken).
  complete,

  /// Pulsdaten vorhanden, aber > 5 % Aussetzer im 1-Hz-Stream.
  dropoutWarning,

  /// Keine gültigen Herzfrequenzdaten vorhanden — es wird keine Belastung berechnet.
  noHr,
}

/// Ergebnis der 1-Hz-TRIMPexp-Berechnung nach Banister (1991).
class V2TrimpExpResult {
  /// Summierter Roh-TRIMP aus dem 1-Hz-Stream (`null` bei `NO_HR`).
  final double? rawTrimp;

  /// Persönlicher Anker (95. Perzentil historischer Tages-TRIMP-Werte, mind. 40).
  final double personalAnchor;

  /// Auf den Anker skalierte Belastung (`(rawTrimp / anchor) * 100`), bewusst NICHT bei 100 gedeckelt.
  final double? normalizedLoad;

  /// Verwendeter Banister-Exponent (`1.92` / `1.67` / `1.80`).
  final double exponentK;

  /// Anzahl gültiger 1-Hz-HF-Sekunden (> 0 bpm).
  final int validHrSamples;

  /// Gesamtanzahl der 1-Hz-Samples.
  final int totalSamples;

  /// Prozentualer Anteil fehlender HF-Samples (0..100).
  final double hrMissingPercent;

  /// `true` bei mehr als 5 % Puls-Lücken im Stream.
  final bool hasHrDropoutWarning;

  /// Klassifikation der Herzfrequenz-Qualität.
  final TrimpHrStatus hrStatus;

  /// Ruhe-Herzfrequenz als Eingangsgröße.
  final double restingHrBpm;

  /// Maximale Herzfrequenz als Eingangsgröße.
  final double maxHrBpm;

  /// Erstellt ein [V2TrimpExpResult].
  const V2TrimpExpResult({
    required this.rawTrimp,
    required this.personalAnchor,
    required this.normalizedLoad,
    required this.exponentK,
    required this.validHrSamples,
    required this.totalSamples,
    required this.hrMissingPercent,
    required this.hasHrDropoutWarning,
    required this.hrStatus,
    required this.restingHrBpm,
    required this.maxHrBpm,
  });
}

/// Ergebnis der Grade-Adjusted-Pace-Berechnung nach Minetti et al. (2002).
class V2GapMinettiResult {
  /// Mittlere GAP in Sekunden pro Kilometer (s/km).
  final double avgGapSecPerKm;

  /// Mittlere äquivalente Flachlauf-Geschwindigkeit (m/s).
  final double avgGapSpeedMps;

  /// Mittlere unkorrigierte Pace über dieselben gültigen 1-Hz-Punkte (s/km).
  final double avgRawPaceSecPerKm;

  /// Mittlere Steigung in Prozent.
  final double avgGradePercent;

  /// Anzahl gültiger 1-Hz-Laufsekunden.
  final int validSamples;

  /// 1-Hz-Zeitreihe der GAP (s/km) je Sample (`null` bei Stillstand/Fehlwert).
  final List<double?> gapPaceSeriesSecPerKm;

  /// Erstellt ein [V2GapMinettiResult].
  const V2GapMinettiResult({
    required this.avgGapSecPerKm,
    required this.avgGapSpeedMps,
    required this.avgRawPaceSecPerKm,
    required this.avgGradePercent,
    required this.validSamples,
    required this.gapPaceSeriesSecPerKm,
  });
}

/// Distanz-Spezifikation für automatische gleitende PR-Erkennung.
class V2PrDistanceSpec {
  /// Stabiler Schlüssel (z. B. `5km`, `halfMarathon`).
  final String key;

  /// Deutsche Bezeichnung.
  final String labelDe;

  /// Englische Bezeichnung.
  final String labelEn;

  /// Zieldistanz in Metern.
  final double distanceM;

  /// Erstellt eine [V2PrDistanceSpec].
  const V2PrDistanceSpec({
    required this.key,
    required this.labelDe,
    required this.labelEn,
    required this.distanceM,
  });
}

/// Automatisch erkannte Bestzeit im gleitenden Distanzfenster.
class V2SlidingWindowPr {
  /// Distanzschlüssel.
  final String key;

  /// Deutsche Bezeichnung.
  final String labelDe;

  /// Englische Bezeichnung.
  final String labelEn;

  /// Zieldistanz in Metern.
  final double distanceM;

  /// Verstrichene Zeit (Elapsed Time) innerhalb des Distanzfensters in Sekunden.
  final double elapsedTimeSec;

  /// Start-Sekunde des Fensters.
  final int startSec;

  /// End-Sekunde des Fensters.
  final int endSec;

  /// Durchschnittliche Pace des Best-Abschnitts (s/km).
  final double paceSecPerKm;

  /// Optional hinterlegte Geräte-Bestzeit (Sekunden) zum ehrlichen Vergleich.
  final double? deviceRecordSec;

  /// Differenz zur Geräte-Bestzeit (`elapsed - device`; negativ = schneller).
  final double? deltaVsDeviceSec;

  /// `true`, wenn der berechnete Abschnitt schneller als der Geräte-PR ist.
  final bool isFasterThanDevice;

  /// Erstellt eine erkannte Bestzeit [V2SlidingWindowPr].
  const V2SlidingWindowPr({
    required this.key,
    required this.labelDe,
    required this.labelEn,
    required this.distanceM,
    required this.elapsedTimeSec,
    required this.startSec,
    required this.endSec,
    required this.paceSecPerKm,
    this.deviceRecordSec,
    this.deltaVsDeviceSec,
    this.isFasterThanDevice = false,
  });
}

/// Zeitanteil einer einzelnen Herzfrequenz-Zone (Z1–Z5) aus realen 1-Hz-Daten.
class V2ZoneTimeBucket {
  /// Zonennummer `1` bis `5`.
  final int zone;

  /// Zonenname (z. B. `Z1 Erholung` / `Z2 Grundlage`).
  final String label;

  /// Verbrachte Sekunden in dieser Zone.
  final int seconds;

  /// Prozentualer Anteil (0..100).
  final double percent;

  /// Untere HF-Grenze (bpm).
  final int minBpm;

  /// Obere HF-Grenze (bpm).
  final int maxBpm;

  /// Erstellt einen [V2ZoneTimeBucket].
  const V2ZoneTimeBucket({
    required this.zone,
    required this.label,
    required this.seconds,
    required this.percent,
    required this.minBpm,
    required this.maxBpm,
  });
}

/// Strukturierte „Keine Blackbox“-Erklärung für aufklappbare Inline-Rechenwege.
class V2MetricCalculationBreakdown {
  /// Stabiler Schlüssel zur Steuerung des Inline-Aufklappzustands.
  final String metricKey;

  /// Angezeigter Titel der Kennzahl.
  final String title;

  /// Prominenter Anzeigewert (z. B. `114`, `4:08 /km`, `ohne Puls`).
  final String displayValue;

  /// Optionale kompakte Unterzeile (z. B. `Anker 62 · Roh 70,7`).
  final String? subtitle;

  /// Datenquelle (`Gerät` vs. `ORBIT berechnet`).
  final MetricOrigin origin;

  /// Mathematische Formel in kompakter Darstellung.
  final String formula;

  /// Konkrete Eingabewerte dieser Einheit (`Label -> Wert`).
  final Map<String, String> inputs;

  /// Ein kurzer, laienverständlicher Klartext-Satz (DE oder EN).
  final String plainExplanation;

  /// Erstellt eine [V2MetricCalculationBreakdown].
  const V2MetricCalculationBreakdown({
    required this.metricKey,
    required this.title,
    required this.displayValue,
    this.subtitle,
    required this.origin,
    required this.formula,
    required this.inputs,
    required this.plainExplanation,
  });
}

/// Zentrale Analytics-Engine für Phase 2.4 (exakter Spiegel zu `functions/src/metrics/trimpGapPr.ts`).
class V2ActivityAnalytics {
  /// Privater Konstruktor zur Verhinderung direkter Instanziierung.
  const V2ActivityAnalytics._();

  /// Standard-Distanzen für die automatische PR-Erkennung im gleitenden Distanzfenster.
  static const List<V2PrDistanceSpec> standardPrDistances = [
    V2PrDistanceSpec(
      key: '400m',
      labelDe: '400 m',
      labelEn: '400 m',
      distanceM: 400,
    ),
    V2PrDistanceSpec(
      key: '1km',
      labelDe: '1 km',
      labelEn: '1 km',
      distanceM: 1000,
    ),
    V2PrDistanceSpec(
      key: '5km',
      labelDe: '5 km',
      labelEn: '5 km',
      distanceM: 5000,
    ),
    V2PrDistanceSpec(
      key: '10km',
      labelDe: '10 km',
      labelEn: '10 km',
      distanceM: 10000,
    ),
    V2PrDistanceSpec(
      key: '10mi',
      labelDe: '10 Meilen',
      labelEn: '10 Miles',
      distanceM: 16093.44,
    ),
    V2PrDistanceSpec(
      key: 'halfMarathon',
      labelDe: 'Halbmarathon',
      labelEn: 'Half Marathon',
      distanceM: 21097.5,
    ),
    V2PrDistanceSpec(
      key: 'marathon',
      labelDe: 'Marathon',
      labelEn: 'Marathon',
      distanceM: 42195,
    ),
  ];

  /// Berechnet das 95. Perzentil historischer Tages-TRIMP-Werte mit Mindestanker `40`.
  static double calculatePersonalTrimpAnchor(
    List<double> historicalDailyTrimps, {
    double minAnchor = 40.0,
  }) {
    final valid = historicalDailyTrimps
        .where((v) => v.isFinite && v > 0)
        .toList()
      ..sort();

    if (valid.isEmpty) {
      return minAnchor;
    }

    final pos = 0.95 * (valid.length - 1);
    final lowerIdx = pos.floor();
    final upperIdx = pos.ceil();
    final fraction = pos - lowerIdx;
    final p95 = lowerIdx == upperIdx
        ? valid[lowerIdx]
        : valid[lowerIdx] + fraction * (valid[upperIdx] - valid[lowerIdx]);

    return double.parse(math.max(minAnchor, p95).toStringAsFixed(2));
  }

  /// Berechnet `TRIMPexp` nach Banister (1991) über alle realen 1-Hz-Herzfrequenz-Samples.
  ///
  /// Formel je 1-Hz-Sekunde:
  /// `HRr = clamp((HR - HR_rest) / (HR_max - HR_rest), 0, 1)`
  /// `ΔTRIMP = (Δt / 60) * HRr * 0.64 * exp(k * HRr)`
  /// Normierter Score: `(TRIMP_raw / max(40, P95)) * 100` (bewusst NICHT bei 100 gedeckelt).
  /// Bei fehlendem Puls (`NO_HR`) werden `rawTrimp` und `normalizedLoad` strikt als `null` geliefert.
  static V2TrimpExpResult calculateTrimpExpFrom1Hz({
    required List<double?> heartRateStream,
    required double restingHrBpm,
    required double maxHrBpm,
    TrimpGender gender = TrimpGender.other,
    int sampleRateSec = 1,
    List<double> historicalDailyTrimps = const [],
    double? personalAnchorOverride,
  }) {
    final exponentK = switch (gender) {
      TrimpGender.male => 1.92,
      TrimpGender.female => 1.67,
      TrimpGender.other => 1.80,
    };

    final personalAnchor = (personalAnchorOverride != null &&
            personalAnchorOverride.isFinite &&
            personalAnchorOverride > 0)
        ? double.parse(
            math.max(40.0, personalAnchorOverride).toStringAsFixed(2),
          )
        : calculatePersonalTrimpAnchor(historicalDailyTrimps);

    final totalSamples = heartRateStream.length;
    var validHrSamples = 0;
    var rawTrimpSum = 0.0;

    final hrSpan = math.max(1.0, maxHrBpm - restingHrBpm);
    final dtMin = math.max(0.1, sampleRateSec.toDouble()) / 60.0;

    // 1-Hz-Integration: jede gültige Sekunde exponentiell gewichten
    for (final hr in heartRateStream) {
      if (hr != null && hr.isFinite && hr > 0) {
        validHrSamples++;
        final hrr = ((hr - restingHrBpm) / hrSpan).clamp(0.0, 1.0);
        rawTrimpSum += dtMin * hrr * 0.64 * math.exp(exponentK * hrr);
      }
    }

    // Ohne Pulsdaten niemals eine 0-Belastung erfinden
    if (totalSamples == 0 || validHrSamples == 0) {
      return V2TrimpExpResult(
        rawTrimp: null,
        personalAnchor: personalAnchor,
        normalizedLoad: null,
        exponentK: exponentK,
        validHrSamples: 0,
        totalSamples: totalSamples,
        hrMissingPercent: 100.0,
        hasHrDropoutWarning: false,
        hrStatus: TrimpHrStatus.noHr,
        restingHrBpm: restingHrBpm,
        maxHrBpm: maxHrBpm,
      );
    }

    final missingSamples = totalSamples - validHrSamples;
    final hrMissingPercent = double.parse(
      ((missingSamples / totalSamples) * 100.0).toStringAsFixed(1),
    );
    final hasDropout = hrMissingPercent > 5.0;
    final rawTrimp = double.parse(rawTrimpSum.toStringAsFixed(2));
    // Ungekappt: harte Einheiten > 100 werden ehrlich abgebildet
    final normalizedLoad = double.parse(
      ((rawTrimp / personalAnchor) * 100.0).toStringAsFixed(1),
    );

    return V2TrimpExpResult(
      rawTrimp: rawTrimp,
      personalAnchor: personalAnchor,
      normalizedLoad: normalizedLoad,
      exponentK: exponentK,
      validHrSamples: validHrSamples,
      totalSamples: totalSamples,
      hrMissingPercent: hrMissingPercent,
      hasHrDropoutWarning: hasDropout,
      hrStatus:
          hasDropout ? TrimpHrStatus.dropoutWarning : TrimpHrStatus.complete,
      restingHrBpm: restingHrBpm,
      maxHrBpm: maxHrBpm,
    );
  }

  /// Berechnet den Energieaufwand des Laufens nach Minetti et al. (2002) in J/(kg·m).
  ///
  /// Formel: `C(i) = 155.4 i^5 - 30.4 i^4 - 43.3 i^3 + 46.3 i^2 + 19.5 i + 3.6`
  /// für Steigungen `i` im validierten Bereich `[-0.45, +0.45]`.
  static double calculateMinettiEnergyCost(double grade) {
    final i = grade.clamp(-0.45, 0.45);
    final i2 = i * i;
    final i3 = i2 * i;
    final i4 = i3 * i;
    final i5 = i4 * i;
    final cost =
        155.4 * i5 - 30.4 * i4 - 43.3 * i3 + 46.3 * i2 + 19.5 * i + 3.6;
    return math.max(1.5, cost);
  }

  /// Berechnet `GAP` (Grade-Adjusted Pace) nach Minetti et al. (2002) aus 1-Hz-Höhe & Geschwindigkeit.
  ///
  /// Gibt strikt `null` zurück, wenn der Höhen-Stream fehlt (< 2 gültige Höhenwerte)
  /// oder keine gültigen Laufgeschwindigkeiten vorhanden sind (niemals normale Pace einsetzen!).
  static V2GapMinettiResult? calculateGapMinetti2002({
    required List<double?> speedStreamMps,
    required List<double?> altitudeStreamM,
    int sampleRateSec = 1,
    int smoothingHalfWindowSec = 5,
  }) {
    final n = math.min(speedStreamMps.length, altitudeStreamM.length);
    if (n < 2) return null;

    var validAltCount = 0;
    for (var idx = 0; idx < n; idx++) {
      final a = altitudeStreamM[idx];
      if (a != null && a.isFinite) validAltCount++;
    }
    if (validAltCount < 2) return null;

    // Kumulative Distanzreihe für die Steigungsberechnung (Δh / Δd)
    final cumDist = List<double>.filled(n, 0.0);
    for (var idx = 1; idx < n; idx++) {
      final s = speedStreamMps[idx];
      final step = (s != null && s.isFinite && s > 0) ? s * sampleRateSec : 0.0;
      cumDist[idx] = cumDist[idx - 1] + step;
    }

    const flatCost = 3.6;
    final gapSeries = List<double?>.filled(n, null);
    var rawSpeedSum = 0.0;
    var gapSpeedSum = 0.0;
    var gradeSum = 0.0;
    var validSamples = 0;

    for (var idx = 0; idx < n; idx++) {
      final speed = speedStreamMps[idx];
      final altNow = altitudeStreamM[idx];
      if (speed == null ||
          !speed.isFinite ||
          speed < 0.8 ||
          altNow == null ||
          !altNow.isFinite) {
        continue;
      }

      final startIdx = math.max(0, idx - smoothingHalfWindowSec);
      final endIdx = math.min(n - 1, idx + smoothingHalfWindowSec);
      final altStart = altitudeStreamM[startIdx];
      final altEnd = altitudeStreamM[endIdx];
      final deltaDist = cumDist[endIdx] - cumDist[startIdx];

      var grade = 0.0;
      if (altStart != null &&
          altStart.isFinite &&
          altEnd != null &&
          altEnd.isFinite &&
          deltaDist >= 5.0) {
        grade = (altEnd - altStart) / deltaDist;
      }

      final energyCost = calculateMinettiEnergyCost(grade);
      final gapSpeed = speed * (energyCost / flatCost);

      if (gapSpeed > 0.5) {
        gapSeries[idx] = double.parse((1000.0 / gapSpeed).toStringAsFixed(1));
        rawSpeedSum += speed;
        gapSpeedSum += gapSpeed;
        gradeSum += grade;
        validSamples++;
      }
    }

    if (validSamples == 0 || gapSpeedSum <= 0 || rawSpeedSum <= 0) {
      return null;
    }

    final avgGapSpeedMps = gapSpeedSum / validSamples;
    final avgRawSpeedMps = rawSpeedSum / validSamples;

    return V2GapMinettiResult(
      avgGapSecPerKm:
          double.parse((1000.0 / avgGapSpeedMps).toStringAsFixed(1)),
      avgGapSpeedMps: double.parse(avgGapSpeedMps.toStringAsFixed(3)),
      avgRawPaceSecPerKm:
          double.parse((1000.0 / avgRawSpeedMps).toStringAsFixed(1)),
      avgGradePercent:
          double.parse(((gradeSum / validSamples) * 100.0).toStringAsFixed(2)),
      validSamples: validSamples,
      gapPaceSeriesSecPerKm: gapSeries,
    );
  }

  /// Erkennt Bestleistungen im gleitenden Distanzfenster auf einem [ActivityStream]
  /// anhand der **verstrichenen Zeit (Elapsed Time)** im Fenster.
  static List<V2SlidingWindowPr> detectSlidingWindowPrs({
    required List<ActivityStreamPoint> points,
    Map<String, double> deviceRecordsSec = const {},
    List<V2PrDistanceSpec> distances = standardPrDistances,
  }) {
    final n = points.length;
    if (n < 2) return const [];

    // Kumulative Distanzreihe absichern (falls `distanceM` im Stream nicht monoton ansteigt)
    final dist = List<double>.filled(n, 0.0);
    final hasCumDist = points.last.distanceM > points.first.distanceM;
    if (hasCumDist) {
      for (var i = 0; i < n; i++) {
        dist[i] = points[i].distanceM;
      }
    } else {
      for (var i = 1; i < n; i++) {
        final dt = math.max(0, points[i].timeSec - points[i - 1].timeSec);
        final spd = points[i].speedMps ?? 0.0;
        dist[i] = dist[i - 1] + (spd > 0 ? spd * dt : 0.0);
      }
    }

    final totalDist = dist.last - dist.first;
    final results = <V2SlidingWindowPr>[];

    for (final spec in distances) {
      if (totalDist < spec.distanceM) continue;

      var bestElapsed = double.infinity;
      var bestStartSec = 0;
      var bestEndSec = 0;
      var right = 0;

      for (var left = 0; left < n - 1; left++) {
        final targetDist = dist[left] + spec.distanceM;
        while (right < n && dist[right] < targetDist) {
          right++;
        }
        if (right >= n) break;

        var endTime = points[right].timeSec.toDouble();
        if (right > left && dist[right] > dist[right - 1]) {
          final segDist = dist[right] - dist[right - 1];
          final needed = targetDist - dist[right - 1];
          final ratio = (needed / segDist).clamp(0.0, 1.0);
          endTime = points[right - 1].timeSec +
              ratio * (points[right].timeSec - points[right - 1].timeSec);
        }

        final elapsed = endTime - points[left].timeSec;
        if (elapsed > 0 && elapsed < bestElapsed) {
          bestElapsed = elapsed;
          bestStartSec = points[left].timeSec;
          bestEndSec = endTime.round();
        }
      }

      if (bestElapsed.isFinite && bestElapsed > 0) {
        final rounded = double.parse(bestElapsed.toStringAsFixed(1));
        final pace =
            double.parse(((rounded / spec.distanceM) * 1000.0).toStringAsFixed(1));
        final deviceSec = deviceRecordsSec[spec.key];
        final hasDevice = deviceSec != null && deviceSec.isFinite && deviceSec > 0;

        results.add(
          V2SlidingWindowPr(
            key: spec.key,
            labelDe: spec.labelDe,
            labelEn: spec.labelEn,
            distanceM: spec.distanceM,
            elapsedTimeSec: rounded,
            startSec: bestStartSec,
            endSec: bestEndSec,
            paceSecPerKm: pace,
            deviceRecordSec: hasDevice ? deviceSec : null,
            deltaVsDeviceSec: hasDevice
                ? double.parse((rounded - deviceSec).toStringAsFixed(1))
                : null,
            isFasterThanDevice: hasDevice && rounded < deviceSec,
          ),
        );
      }
    }

    return results;
  }

  /// Berechnet die echte 1-Hz-Herzfrequenz-Zonenverteilung (`Z1–Z5`) anhand von `maxHrBpm`
  /// (oder `lthrBpm`, falls hinterlegt). Gibt eine leere Liste zurück, wenn kein Puls vorliegt.
  static List<V2ZoneTimeBucket> calculateHrZonesFrom1Hz({
    required List<double?> heartRateStream,
    required double maxHrBpm,
    double? lthrBpm,
    bool isEn = false,
  }) {
    final validHrs =
        heartRateStream.whereType<double>().where((h) => h.isFinite && h > 0).toList();
    if (validHrs.isEmpty) return const [];

    // Kanonische ORBIT-HF-Zonengrenzen (100 % Parität zu `functions/src/metrics/zones.ts`):
    // - LTHR: Z1 <85%, Z2 85–89%, Z3 90–94%, Z4 95–99%, Z5 ≥100%
    // - %HFmax: Z1 <60%, Z2 60–69%, Z3 70–79%, Z4 80–89%, Z5 ≥90%
    final double z1Max;
    final double z2Max;
    final double z3Max;
    final double z4Max;
    if (lthrBpm != null && lthrBpm > 80) {
      z1Max = (lthrBpm * 0.85).roundToDouble();
      z2Max = (lthrBpm * 0.90).roundToDouble();
      z3Max = (lthrBpm * 0.95).roundToDouble();
      z4Max = lthrBpm.roundToDouble();
    } else {
      z1Max = (maxHrBpm * 0.60).roundToDouble();
      z2Max = (maxHrBpm * 0.70).roundToDouble();
      z3Max = (maxHrBpm * 0.80).roundToDouble();
      z4Max = (maxHrBpm * 0.90).roundToDouble();
    }

    final counts = [0, 0, 0, 0, 0];
    for (final hr in validHrs) {
      if (hr < z1Max) {
        counts[0]++;
      } else if (hr < z2Max) {
        counts[1]++;
      } else if (hr < z3Max) {
        counts[2]++;
      } else if (hr < z4Max) {
        counts[3]++;
      } else {
        counts[4]++;
      }
    }

    final total = validHrs.length;
    final names = isEn
        ? ['Z1 Recovery', 'Z2 Endurance', 'Z3 Tempo', 'Z4 Threshold', 'Z5 VO₂max']
        : ['Z1 Erholung', 'Z2 Grundlage', 'Z3 Tempo', 'Z4 Schwelle', 'Z5 VO₂max'];
    final bounds = <(int, int)>[
      (0, z1Max.round()),
      (z1Max.round(), z2Max.round()),
      (z2Max.round(), z3Max.round()),
      (z3Max.round(), z4Max.round()),
      (z4Max.round(), maxHrBpm.round()),
    ];

    return List.generate(5, (i) {
      final pct = double.parse(((counts[i] / total) * 100.0).toStringAsFixed(1));
      return V2ZoneTimeBucket(
        zone: i + 1,
        label: names[i],
        seconds: counts[i],
        percent: pct,
        minBpm: bounds[i].$1,
        maxBpm: bounds[i].$2,
      );
    });
  }

  /// Formatiert eine Pace (Sekunden pro Kilometer) als `m:ss /km`.
  static String formatPace(double? secPerKm) {
    if (secPerKm == null || !secPerKm.isFinite || secPerKm <= 0) {
      return '–';
    }
    final total = secPerKm.round();
    final min = total ~/ 60;
    final sec = total % 60;
    return '$min:${sec.toString().padLeft(2, '0')} /km';
  }

  /// Formatiert eine Dauer (Sekunden) als `h:mm:ss` oder `mm:ss`.
  static String formatDuration(double seconds) {
    if (!seconds.isFinite || seconds <= 0) return '0:00';
    final total = seconds.round();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
}
