/// Einzelner Sekunden-Datenpunkt im Telemetrie-Stream.
class ActivityStreamPoint {
  final int timeSec;
  final double? hr;
  final double? power;
  final double? cadence;
  final double? speedMps;
  final double? altitudeM;
  final double? lat;
  final double? lng;
  final double? tempC;
  final double? coreTempC;
  final double distanceM;
  final double? wBalJoules;
  final double? wBalPercent;

  const ActivityStreamPoint({
    required this.timeSec,
    this.hr,
    this.power,
    this.cadence,
    this.speedMps,
    this.altitudeM,
    this.lat,
    this.lng,
    this.tempC,
    this.coreTempC,
    this.distanceM = 0.0,
    this.wBalJoules,
    this.wBalPercent,
  });

  factory ActivityStreamPoint.fromArrays({
    required int index,
    required List<dynamic> time,
    List<dynamic>? heartRate,
    List<dynamic>? power,
    List<dynamic>? cadence,
    List<dynamic>? speed,
    List<dynamic>? altitude,
    List<dynamic>? positionLat,
    List<dynamic>? positionLng,
    List<dynamic>? temperature,
    List<dynamic>? coreTemperature,
    double cumulativeDistance = 0.0,
  }) {
    final t = (time[index] as num?)?.toInt() ?? index;
    final h = heartRate != null && index < heartRate.length
        ? (heartRate[index] as num?)?.toDouble()
        : null;
    final p = power != null && index < power.length
        ? (power[index] as num?)?.toDouble()
        : null;
    final c = cadence != null && index < cadence.length
        ? (cadence[index] as num?)?.toDouble()
        : null;
    final s = speed != null && index < speed.length
        ? (speed[index] as num?)?.toDouble()
        : null;
    final a = altitude != null && index < altitude.length
        ? (altitude[index] as num?)?.toDouble()
        : null;
    final lat = positionLat != null && index < positionLat.length
        ? (positionLat[index] as num?)?.toDouble()
        : null;
    final lng = positionLng != null && index < positionLng.length
        ? (positionLng[index] as num?)?.toDouble()
        : null;
    final temp = temperature != null && index < temperature.length
        ? (temperature[index] as num?)?.toDouble()
        : null;
    final cTemp = coreTemperature != null && index < coreTemperature.length
        ? (coreTemperature[index] as num?)?.toDouble()
        : null;

    return ActivityStreamPoint(
      timeSec: t,
      hr: h,
      power: p,
      cadence: c,
      speedMps: s,
      altitudeM: a,
      lat: lat,
      lng: lng,
      tempC: temp,
      coreTempC: cTemp,
      distanceM: cumulativeDistance,
    );
  }
}

/// Vollständiger Zeitreihen-Stream einer absolvierten Aktivität (auf 1 Hz gesampelt).
class ActivityStream {
  final int version;
  final int sampleRateSec;
  final int lengthSec;
  final List<ActivityStreamPoint> points;

  const ActivityStream({
    this.version = 1,
    this.sampleRateSec = 1,
    required this.lengthSec,
    required this.points,
  });

  bool get hasHr => points.any((p) => p.hr != null && p.hr! > 0);
  bool get hasPower => points.any((p) => p.power != null && p.power! > 0);
  bool get hasCadence => points.any((p) => p.cadence != null && p.cadence! > 0);
  bool get hasSpeed => points.any((p) => p.speedMps != null && p.speedMps! > 0);
  bool get hasAltitude => points.any((p) => p.altitudeM != null);
  bool get hasGps => points.any((p) => p.lat != null && p.lng != null);
  bool get hasTemp => points.any((p) => p.tempC != null || p.coreTempC != null);
  bool get hasWBal => points.any((p) => p.wBalPercent != null);

  double get maxPower =>
      points.map((p) => p.power ?? 0.0).fold(0.0, (a, b) => a > b ? a : b);
  double get maxHr =>
      points.map((p) => p.hr ?? 0.0).fold(0.0, (a, b) => a > b ? a : b);
  double get maxSpeedMps =>
      points.map((p) => p.speedMps ?? 0.0).fold(0.0, (a, b) => a > b ? a : b);

  /// Normalisiert einen Koordinatenwert (inkl. automatischer Umrechnung roher
  /// Garmin-FIT-Semicircles `|v| > 180` in Dezimalgrad) und filtert ungültige Werte.
  static double? _normalizeCoord(dynamic raw, {required bool isLat}) {
    final val = (raw as num?)?.toDouble();
    if (val == null || !val.isFinite) return null;
    double deg = val;
    // Rohe Garmin-Semicircles erkennen (Dezimalgrad liegt immer in [-90..90] / [-180..180])
    if (deg.abs() > 180.0) {
      deg = deg * (180.0 / 2147483648.0);
    }
    final maxAbs = isLat ? 90.0 : 180.0;
    if (deg.abs() > maxAbs) return null;
    return deg;
  }

  /// Parst einen [ActivityStream] aus dem aktuellen ORBIT-Spaltenformat sowie
  /// aus älteren Legacy-Schemas (`samples[]`, `points[]`, `records[]`, `latlng`,
  /// `position_lat`/`position_long`, Semicircles oder verschachteltem `streams:{}`).
  factory ActivityStream.fromJsonMap(Map<String, dynamic> rawJson) {
    // Verschachtelte Wrapper (`{ "streams": { ... } }`) transparent entpacken
    final Map<String, dynamic> json = rawJson['streams'] is Map
        ? Map<String, dynamic>.from(rawJson['streams'] as Map)
        : rawJson;

    final version = (json['version'] as num?)?.toInt() ?? 1;
    final sampleRateSec = (json['sampleRateSec'] as num?)?.toInt() ?? 1;
    final length = (json['length'] as num?)?.toInt() ??
        (json['lengthSec'] as num?)?.toInt() ??
        0;

    // Legacy-Objekt-Listen (`samples[]`, `points[]`, `records[]`) wie bei Garmin activityDetails
    final rawObjectList = (json['samples'] ??
        json['points'] ??
        json['records']) as List<dynamic>?;
    if (rawObjectList != null &&
        rawObjectList.isNotEmpty &&
        rawObjectList.first is Map &&
        json['time'] == null &&
        json['heartRate'] == null) {
      return _fromLegacyObjectList(
        rawObjectList,
        version: version,
        sampleRateSec: sampleRateSec,
      );
    }

    final timeList = json['time'] as List<dynamic>? ?? const [];
    final hrList =
        (json['heartRate'] ?? json['heart_rate'] ?? json['hr']) as List<dynamic>?;
    final powerList = (json['power'] ?? json['watts']) as List<dynamic>?;
    final cadList = json['cadence'] as List<dynamic>?;
    final speedList =
        (json['speed'] ?? json['enhanced_speed']) as List<dynamic>?;
    final altList =
        (json['altitude'] ?? json['enhanced_altitude'] ?? json['elevation'])
            as List<dynamic>?;

    List<dynamic>? latList = (json['positionLat'] ??
        json['position_lat'] ??
        json['lat'] ??
        json['latitude'] ??
        json['latitudeInDegree']) as List<dynamic>?;
    List<dynamic>? lngList = (json['positionLng'] ??
        json['positionLong'] ??
        json['position_long'] ??
        json['lng'] ??
        json['lon'] ??
        json['longitude'] ??
        json['longitudeInDegree']) as List<dynamic>?;

    // Legacy `latlng: [[lat, lng], ...]`-Format unterstützen
    if ((latList == null || lngList == null) && json['latlng'] is List) {
      final pairs = json['latlng'] as List<dynamic>;
      latList = pairs
          .map((e) => (e is List && e.length >= 2) ? e[0] : null)
          .toList(growable: false);
      lngList = pairs
          .map((e) => (e is List && e.length >= 2) ? e[1] : null)
          .toList(growable: false);
    }

    final tempList = json['temperature'] as List<dynamic>?;
    final coreTempList = json['coreTemperature'] as List<dynamic>?;

    final maxSeriesLen = <int>[
      timeList.length,
      length,
      hrList?.length ?? 0,
      powerList?.length ?? 0,
      speedList?.length ?? 0,
      altList?.length ?? 0,
      latList?.length ?? 0,
      lngList?.length ?? 0,
    ].fold<int>(0, (a, b) => a > b ? a : b);
    final count = timeList.isNotEmpty ? timeList.length : maxSeriesLen;
    final effectiveTimeList = timeList.isNotEmpty
        ? timeList
        : List<int>.generate(count, (idx) => idx * sampleRateSec);
    final points = <ActivityStreamPoint>[];

    double cumulativeDist = 0.0;
    for (int i = 0; i < count; i++) {
      final s = (speedList != null && i < speedList.length)
          ? (speedList[i] as num?)?.toDouble()
          : null;
      if (s != null && s > 0) {
        cumulativeDist += s * sampleRateSec;
      }

      final rawLat = (latList != null && i < latList.length)
          ? _normalizeCoord(latList[i], isLat: true)
          : null;
      final rawLng = (lngList != null && i < lngList.length)
          ? _normalizeCoord(lngList[i], isLat: false)
          : null;
      // Null-Insel (0.0, 0.0) herausfiltern
      final hasValidCoords =
          rawLat != null && rawLng != null && (rawLat != 0.0 || rawLng != 0.0);

      points.add(
        ActivityStreamPoint(
          timeSec: (effectiveTimeList[i] as num?)?.toInt() ?? i,
          hr: hrList != null && i < hrList.length
              ? (hrList[i] as num?)?.toDouble()
              : null,
          power: powerList != null && i < powerList.length
              ? (powerList[i] as num?)?.toDouble()
              : null,
          cadence: cadList != null && i < cadList.length
              ? (cadList[i] as num?)?.toDouble()
              : null,
          speedMps: s,
          altitudeM: altList != null && i < altList.length
              ? (altList[i] as num?)?.toDouble()
              : null,
          lat: hasValidCoords ? rawLat : null,
          lng: hasValidCoords ? rawLng : null,
          tempC: tempList != null && i < tempList.length
              ? (tempList[i] as num?)?.toDouble()
              : null,
          coreTempC: coreTempList != null && i < coreTempList.length
              ? (coreTempList[i] as num?)?.toDouble()
              : null,
          distanceM: cumulativeDist,
        ),
      );
    }

    return ActivityStream(
      version: version,
      sampleRateSec: sampleRateSec,
      lengthSec: count * sampleRateSec,
      points: points,
    );
  }

  /// Konvertiert ein Legacy-Array von Sample-/Point-Objekten (z. B. Garmin `samples[]`).
  static ActivityStream _fromLegacyObjectList(
    List<dynamic> list, {
    required int version,
    required int sampleRateSec,
  }) {
    final points = <ActivityStreamPoint>[];
    int? firstTimestampSec;
    double cumulativeDist = 0.0;

    for (int i = 0; i < list.length; i++) {
      final raw = list[i];
      if (raw is! Map) continue;
      final m = Map<String, dynamic>.from(raw);

      int timeSec;
      final explicitOffset =
          (m['timerDurationInSeconds'] ?? m['timeSec'] ?? m['elapsedSec'])
              as num?;
      final absStart = (m['startTimeInSeconds'] ?? m['timestamp']) as num?;
      if (explicitOffset != null) {
        timeSec = explicitOffset.toInt();
      } else if (absStart != null) {
        firstTimestampSec ??= absStart.toInt();
        timeSec = (absStart.toInt() - firstTimestampSec).clamp(0, 172800);
      } else {
        timeSec = i * sampleRateSec;
      }

      final hr = (m['heartRate'] ?? m['hr'] ?? m['heart_rate']) as num?;
      final power = (m['powerInWatts'] ?? m['power'] ?? m['watts']) as num?;
      final cadence = (m['bikeCadenceInRPM'] ??
          m['stepsPerMinute'] ??
          m['cadence']) as num?;
      final speed = (m['speedMetersPerSecond'] ??
          m['speedMps'] ??
          m['speed'] ??
          m['enhancedSpeed']) as num?;
      final altitude = (m['elevationInMeters'] ??
          m['altitudeM'] ??
          m['altitude'] ??
          m['ele']) as num?;
      final lat = _normalizeCoord(
        m['latitudeInDegree'] ?? m['positionLat'] ?? m['position_lat'] ?? m['lat'] ?? m['latitude'],
        isLat: true,
      );
      final lng = _normalizeCoord(
        m['longitudeInDegree'] ??
            m['positionLng'] ??
            m['positionLong'] ??
            m['position_long'] ??
            m['lng'] ??
            m['lon'] ??
            m['longitude'],
        isLat: false,
      );
      final hasValidCoords =
          lat != null && lng != null && (lat != 0.0 || lng != 0.0);

      final speedD = speed?.toDouble();
      if (speedD != null && speedD > 0) {
        cumulativeDist += speedD * sampleRateSec;
      }
      final distM =
          (m['totalDistanceInMeters'] ?? m['distanceM'] ?? cumulativeDist)
              as num;

      points.add(
        ActivityStreamPoint(
          timeSec: timeSec,
          hr: hr?.toDouble(),
          power: power?.toDouble(),
          cadence: cadence?.toDouble(),
          speedMps: speedD,
          altitudeM: altitude?.toDouble(),
          lat: hasValidCoords ? lat : null,
          lng: hasValidCoords ? lng : null,
          tempC: (m['airTemperatureCelcius'] ?? m['tempC'] ?? m['temperature'])
              ?.toDouble(),
          distanceM: distM.toDouble(),
        ),
      );
    }

    final totalSec = points.isNotEmpty ? points.last.timeSec + 1 : 0;
    return ActivityStream(
      version: version,
      sampleRateSec: sampleRateSec,
      lengthSec: totalSec,
      points: points,
    );
  }
}
