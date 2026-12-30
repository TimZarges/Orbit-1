import 'package:cloud_firestore/cloud_firestore.dart';
import 'activity_data_quality.dart';

/// Kompakter GPS-Vorschaupunkt (`lat`/`lng`) für freigestellte GPX-Spuren auf
/// Aktivitäts-Kacheln (Heute, Kalender, Chat & Auswahl-Listen).
class GpxPreviewPoint {
  /// Geografische Breite in Dezimalgrad.
  final double lat;

  /// Geografische Länge in Dezimalgrad.
  final double lng;

  /// Erstellt einen [GpxPreviewPoint].
  const GpxPreviewPoint({required this.lat, required this.lng});

  /// Parst einen Punkt flexibel aus Map (`{'lat': ..., 'lng': ...}`) oder 2er-Liste (`[lat, lng]`).
  static GpxPreviewPoint? tryFromDynamic(dynamic raw) {
    if (raw is Map) {
      final lat = (raw['lat'] as num?)?.toDouble();
      final lng = (raw['lng'] as num?)?.toDouble();
      if (lat != null && lng != null && lat.isFinite && lng.isFinite) {
        return GpxPreviewPoint(lat: lat, lng: lng);
      }
    } else if (raw is List && raw.length >= 2) {
      final lat = (raw[0] as num?)?.toDouble();
      final lng = (raw[1] as num?)?.toDouble();
      if (lat != null && lng != null && lat.isFinite && lng.isFinite) {
        return GpxPreviewPoint(lat: lat, lng: lng);
      }
    }
    return null;
  }

  /// Parst eine Liste von Vorschaupunkten aus Firestore (null bei weniger als 2 gültigen Punkten).
  static List<GpxPreviewPoint>? parseList(dynamic raw) {
    if (raw is! List || raw.length < 2) return null;
    final parsed = <GpxPreviewPoint>[];
    for (final item in raw) {
      final pt = tryFromDynamic(item);
      if (pt != null) parsed.add(pt);
    }
    return parsed.length >= 2 ? parsed : null;
  }

  /// Reduziert eine beliebige Punktliste gleichmäßig auf maximal [maxPoints] Punkte
  /// (erhält stets Start- und Zielpunkt für eine kompakte, originalgetreue Silhouette).
  static List<GpxPreviewPoint> downsample(
    List<GpxPreviewPoint> source, {
    int maxPoints = 48,
  }) {
    if (source.length <= maxPoints) return source;
    final result = <GpxPreviewPoint>[];
    final step = (source.length - 1) / (maxPoints - 1);
    for (int i = 0; i < maxPoints; i++) {
      final idx = (i * step).round().clamp(0, source.length - 1);
      result.add(source[idx]);
    }
    return result;
  }

  /// Konvertiert den Punkt in ein Firestore-kompatibles Map-Objekt (keine verschachtelten Arrays).
  Map<String, double> toMap() => {
        'lat': double.parse(lat.toStringAsFixed(5)),
        'lng': double.parse(lng.toStringAsFixed(5)),
      };
}

class ActivitySegment {
  final String sport;
  final double durationSec;
  final double distanceM;

  ActivitySegment({
    required this.sport,
    required this.durationSec,
    required this.distanceM,
  });

  factory ActivitySegment.fromMap(Map<String, dynamic> map) {
    return ActivitySegment(
      sport: map['sport'] as String? ?? 'OTHER',
      durationSec: (map['durationSec'] as num?)?.toDouble() ?? 0.0,
      distanceM: (map['distanceM'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class ActivitySummary {
  final double? avgHr;
  final double? maxHr;
  final double? avgPowerW;
  final double? maxPowerW;
  final double? avgCadence;
  final double? elevationGainM;
  final double? avgPaceSecPerKm;
  final double? calories;

  ActivitySummary({
    this.avgHr,
    this.maxHr,
    this.avgPowerW,
    this.maxPowerW,
    this.avgCadence,
    this.elevationGainM,
    this.avgPaceSecPerKm,
    this.calories,
  });

  factory ActivitySummary.fromMap(Map<String, dynamic> map) {
    return ActivitySummary(
      avgHr: (map['avgHr'] as num?)?.toDouble(),
      maxHr: (map['maxHr'] as num?)?.toDouble(),
      avgPowerW: (map['avgPowerW'] as num?)?.toDouble(),
      maxPowerW: (map['maxPowerW'] as num?)?.toDouble(),
      avgCadence: (map['avgCadence'] as num?)?.toDouble(),
      elevationGainM: (map['elevationGainM'] as num?)?.toDouble(),
      avgPaceSecPerKm: (map['avgPaceSecPerKm'] as num?)?.toDouble(),
      calories: (map['calories'] as num? ??
              map['kcal'] as num? ??
              map['energyKcal'] as num?)
          ?.toDouble(),
    );
  }
}

class ActivityMetrics {
  final double? tss;
  final double? np;
  final double? iff;
  final double? vi;
  final double? ef;
  final double? aerobicDecouplingPercent;
  final String? decouplingClassification;
  final double? brickPaceDropSecPerKm;
  final double? cpWatts;
  final double? wPrimeKj;
  final String? quality;

  /// Rohwert des exponentiellen Banister-TRIMP (`TRIMPexp`) auf 1-Hz-HF-Daten.
  final double? trimpRaw;

  /// Auf den persönlichen 95.-Perzentil-Anker skalierte Belastung (nicht bei 100 gedeckelt).
  final double? trimpNormalized;

  /// Verwendeter persönlicher TRIMP-Anker (mindestens 40).
  final double? trimpAnchor;

  /// Steigungskorrigierte Lauf-Pace nach Minetti 2002 (s/km); `null` ohne Höhen-Stream.
  final double? gapSecPerKm;

  /// Status der Herzfrequenzdaten (`COMPLETE`, `DROPOUT_WARNING`, `NO_HR`).
  final String? hrStatus;

  ActivityMetrics({
    this.tss,
    this.np,
    this.iff,
    this.vi,
    this.ef,
    this.aerobicDecouplingPercent,
    this.decouplingClassification,
    this.brickPaceDropSecPerKm,
    this.cpWatts,
    this.wPrimeKj,
    this.quality,
    this.trimpRaw,
    this.trimpNormalized,
    this.trimpAnchor,
    this.gapSecPerKm,
    this.hrStatus,
  });

  factory ActivityMetrics.fromMap(Map<String, dynamic> map) {
    return ActivityMetrics(
      tss: (map['tss'] as num?)?.toDouble(),
      np: (map['np'] as num?)?.toDouble() ??
          (map['normalizedPowerW'] as num?)?.toDouble(),
      iff: (map['intensityFactor'] as num?)?.toDouble() ??
          (map['if'] as num?)?.toDouble(),
      vi: (map['vi'] as num?)?.toDouble() ??
          (map['variabilityIndex'] as num?)?.toDouble(),
      ef: (map['ef'] as num?)?.toDouble() ??
          (map['efficiencyFactor'] as num?)?.toDouble(),
      aerobicDecouplingPercent:
          (map['aerobicDecouplingPercent'] as num?)?.toDouble(),
      decouplingClassification: map['decouplingClassification'] as String?,
      brickPaceDropSecPerKm: (map['brickPaceDropSecPerKm'] as num?)?.toDouble(),
      cpWatts: (map['cpWatts'] as num?)?.toDouble(),
      wPrimeKj: (map['wPrimeKj'] as num?)?.toDouble(),
      quality: map['quality'] as String?,
      trimpRaw: (map['trimpRaw'] as num?)?.toDouble(),
      trimpNormalized: (map['trimpNormalized'] as num?)?.toDouble(),
      trimpAnchor: (map['trimpAnchor'] as num?)?.toDouble(),
      gapSecPerKm: (map['gapSecPerKm'] as num?)?.toDouble(),
      hrStatus: map['hrStatus'] as String?,
    );
  }
}

/// Subjektive Belastungswahrnehmung im 2D-RPE-Quadranten (V2.0.0 Phase 2.4).
///
/// Was: Speichert die vom Athleten erfasste Anstrengung (`effort`, 1..10) und das
/// Körpergefühl (`feeling`, 1..10) direkt an einer absolvierten Aktivität.
/// Warum: Ermöglicht Athlet und verbundenem Coach den Abgleich zwischen objektiver
/// 1-Hz-Belastung (`TRIMPexp`) und subjektivem Empfinden.
class ActivityRpe2d {
  /// Subjektive Anstrengung auf einer Skala von 1 (sehr locker) bis 10 (maximal).
  final int effort;

  /// Subjektives Körpergefühl auf einer Skala von 1 (erschöpft) bis 10 (stark/frisch).
  final int feeling;

  /// Zeitpunkt der letzten Aktualisierung (optional).
  final DateTime? updatedAt;

  /// Erstellt eine 2D-RPE-Bewertung.
  const ActivityRpe2d({
    required this.effort,
    required this.feeling,
    this.updatedAt,
  });

  /// Parst das Firestore-Map-Feld `rpe2d`.
  factory ActivityRpe2d.fromMap(Map<String, dynamic> map) {
    final rawUpdated = map['updatedAt'];
    DateTime? parsedUpdated;
    if (rawUpdated is Timestamp) {
      parsedUpdated = rawUpdated.toDate();
    } else if (rawUpdated is String) {
      parsedUpdated = DateTime.tryParse(rawUpdated);
    }

    return ActivityRpe2d(
      effort: ((map['effort'] as num?)?.round() ?? 5).clamp(1, 10),
      feeling: ((map['feeling'] as num?)?.round() ?? 5).clamp(1, 10),
      updatedAt: parsedUpdated,
    );
  }

  /// Konvertiert die 2D-RPE-Bewertung in ein Firestore-kompatibles Map-Objekt.
  Map<String, dynamic> toMap() {
    return {
      'effort': effort.clamp(1, 10),
      'feeling': feeling.clamp(1, 10),
      'updatedAt': Timestamp.fromDate(updatedAt ?? DateTime.now()),
    };
  }
}

class ActivityLapData {
  final int lapIndex;
  final int startSec;
  final int durationSec;
  final double distanceM;
  final double? avgWatts;
  final double? npWatts;
  final double? avgHr;
  final double? avgCadence;
  final double? avgSpeedMps;
  final double? avgPaceSecPerKm;
  final double? efficiencyFactor;
  final bool isAutoInterval;

  ActivityLapData({
    required this.lapIndex,
    this.startSec = 0,
    required this.durationSec,
    this.distanceM = 0.0,
    this.avgWatts,
    this.npWatts,
    this.avgHr,
    this.avgCadence,
    this.avgSpeedMps,
    this.avgPaceSecPerKm,
    this.efficiencyFactor,
    this.isAutoInterval = false,
  });

  factory ActivityLapData.fromMap(
    Map<String, dynamic> map, {
    int index = 1,
    bool isAuto = false,
  }) {
    final dur = (map['durationSec'] as num?)?.toInt() ?? 0;
    final dist = (map['distanceM'] as num?)?.toDouble() ?? 0.0;
    final w = (map['avgWatts'] as num?)?.toDouble() ??
        (map['avgPowerW'] as num?)?.toDouble() ??
        (map['avgValue'] as num?)?.toDouble();
    final np = (map['npWatts'] as num?)?.toDouble() ??
        (map['normalizedPowerW'] as num?)?.toDouble() ??
        (map['npValue'] as num?)?.toDouble();
    final hr = (map['avgHr'] as num?)?.toDouble() ??
        (map['avgHeartRate'] as num?)?.toDouble();
    final cad = (map['avgCadence'] as num?)?.toDouble();
    final spd = (map['avgSpeedMps'] as num?)?.toDouble();
    final pace = (map['avgPaceSecPerKm'] as num?)?.toDouble() ??
        (spd != null && spd > 0 ? 1000.0 / spd : null);
    final ef = (map['efficiencyFactor'] as num?)?.toDouble() ??
        (w != null && hr != null && hr > 0 ? w / hr : null);

    return ActivityLapData(
      lapIndex: (map['lapIndex'] as num?)?.toInt() ??
          (map['index'] as num?)?.toInt() ??
          index,
      startSec: (map['startSec'] as num?)?.toInt() ?? 0,
      durationSec: dur,
      distanceM: dist,
      avgWatts: w,
      npWatts: np,
      avgHr: hr,
      avgCadence: cad,
      avgSpeedMps: spd,
      avgPaceSecPerKm: pace,
      efficiencyFactor: ef,
      isAutoInterval: isAuto || (map['isAutoInterval'] as bool? ?? false),
    );
  }
}

class ActivityProcessing {
  final String state;
  final String? errorCode;

  ActivityProcessing({required this.state, this.errorCode});

  factory ActivityProcessing.fromMap(Map<String, dynamic> map) {
    return ActivityProcessing(
      state: map['state'] as String? ?? 'FAILED',
      errorCode: map['errorCode'] as String?,
    );
  }
}

/// Repräsentiert eine importierte oder aufgezeichnete Trainingseinheit.
///
/// Enthält alle Basis- und Zusammenfassungswerte, Laps/Intervalle, wissenschaftliche
/// Berechnungen (NP, IF, TSS, W'bal, Decoupling) sowie den Storage-Pfad zur archivierten
/// Originaldatei ([rawFilePath]).
class Activity {
  final String id;
  final String athleteId;
  final DateTime startTimeUtc;
  final String localDate;
  final String sport;
  final String title;
  final double durationSec;

  /// Reine Bewegungszeit in Sekunden (FIT: `totalTimerTime`).
  final double? movingTimeSec;

  /// Verstrichene Gesamtzeit inkl. Pausen in Sekunden (FIT: `totalElapsedTime`).
  final double? elapsedTimeSec;
  final double distanceM;
  final ActivitySummary? summary;

  /// Datenqualitäts- und Quellenbewertung (V2.0.0 Phase 2.1).
  final ActivityDataQuality? dataQuality;
  final ActivityMetrics? metrics;
  final List<ActivityLapData>? laps;
  final List<ActivityLapData>? autoIntervals;
  final ActivityProcessing? processing;
  final List<dynamic>? segments;
  final String? plannedWorkoutId;
  final String? matchStatus;

  /// Optionaler Cloud-Storage-Pfad zur unveränderten Originaldatei (z. B. .fit, .tcx).
  final String? rawFilePath;

  /// Optionaler Cloud-Storage-Pfad zum 1-Hz-Telemetrie-Stream (`users/{uid}/streams/{id}.json.gz`).
  final String? streamsPath;

  /// Optionale 2D-RPE-Bewertung des Athleten (Anstrengung vs. Gefühl, Phase 2.4).
  final ActivityRpe2d? rpe2d;

  /// Optionale, auf max. ~48 Punkte reduzierte GPS-Spur für COROS-artige Kachel-Vorschauen.
  final List<GpxPreviewPoint>? gpxPreviewPoints;

  /// Liefert `true`, wenn diese Aktivität eine gültige GPX-Spur (>= 2 Punkte) besitzt.
  bool get hasGpxTrack => (gpxPreviewPoints?.length ?? 0) >= 2;

  Activity({
    required this.id,
    required this.athleteId,
    required this.startTimeUtc,
    required this.localDate,
    required this.sport,
    required this.title,
    required this.durationSec,
    this.movingTimeSec,
    this.elapsedTimeSec,
    required this.distanceM,
    this.summary,
    this.dataQuality,
    this.metrics,
    this.laps,
    this.autoIntervals,
    this.processing,
    this.segments,
    this.plannedWorkoutId,
    this.matchStatus,
    this.rawFilePath,
    this.streamsPath,
    this.rpe2d,
    this.gpxPreviewPoints,
  });

  factory Activity.fromFirestore(DocumentSnapshot doc) =>
      Activity.fromDocument(doc);

  factory Activity.fromDocument(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    ActivityMetrics? metrics;
    if (data['metrics'] != null) {
      metrics =
          ActivityMetrics.fromMap(data['metrics'] as Map<String, dynamic>);
    }

    List<ActivityLapData>? laps;
    if (data['laps'] is List) {
      final list = data['laps'] as List<dynamic>;
      laps = list.asMap().entries.map((e) {
        return ActivityLapData.fromMap(
          e.value as Map<String, dynamic>,
          index: e.key + 1,
          isAuto: false,
        );
      }).toList();
    }

    List<ActivityLapData>? autoIntervals;
    if (data['autoIntervals'] is List) {
      final list = data['autoIntervals'] as List<dynamic>;
      autoIntervals = list.asMap().entries.map((e) {
        return ActivityLapData.fromMap(
          e.value as Map<String, dynamic>,
          index: e.key + 1,
          isAuto: true,
        );
      }).toList();
    }

    // Startzeit sicher aus Firestore-Timestamp oder ISO-8601-String parsen
    final rawStartTime = data['startTimeUtc'];
    final DateTime parsedStartTime;
    if (rawStartTime is Timestamp) {
      parsedStartTime = rawStartTime.toDate();
    } else if (rawStartTime is String) {
      parsedStartTime = DateTime.tryParse(rawStartTime) ?? DateTime.now();
    } else {
      parsedStartTime = DateTime.now();
    }

    return Activity(
      id: doc.id,
      athleteId: data['athleteId'] as String? ?? '',
      startTimeUtc: parsedStartTime,
      localDate: data['localDate'] as String? ?? '',
      sport: data['sport'] as String? ?? 'OTHER',
      title: data['title'] as String? ?? 'Activity',
      durationSec: (data['durationSec'] as num?)?.toDouble() ?? 0,
      movingTimeSec: (data['movingTimeSec'] as num?)?.toDouble(),
      elapsedTimeSec: (data['elapsedTimeSec'] as num?)?.toDouble(),
      distanceM: (data['distanceM'] as num?)?.toDouble() ?? 0,
      summary: data['summary'] != null
          ? ActivitySummary.fromMap(data['summary'] as Map<String, dynamic>)
          : null,
      dataQuality: data['dataQuality'] is Map
          ? ActivityDataQuality.fromMap(
              Map<String, dynamic>.from(data['dataQuality'] as Map),
            )
          : null,
      metrics: metrics,
      laps: laps,
      autoIntervals: autoIntervals,
      processing: data['processing'] != null
          ? ActivityProcessing.fromMap(
              data['processing'] as Map<String, dynamic>,
            )
          : null,
      segments: (data['segments'] as List<dynamic>?)
          ?.map((e) => ActivitySegment.fromMap(e as Map<String, dynamic>))
          .toList(),
      plannedWorkoutId: data['plannedWorkoutId'] as String?,
      matchStatus: data['matchStatus'] as String?,
      rawFilePath:
          (data['rawFilePath'] as String?) ?? (data['storagePath'] as String?),
      streamsPath: (data['streamsPath'] as String?) ??
          (data['streamPath'] as String?) ??
          (data['streamsUrl'] as String?) ??
          (data['gpxPath'] as String?),
      rpe2d: data['rpe2d'] is Map
          ? ActivityRpe2d.fromMap(
              Map<String, dynamic>.from(data['rpe2d'] as Map),
            )
          : null,
      gpxPreviewPoints: GpxPreviewPoint.parseList(data['gpxPreviewPoints']),
    );
  }
}
