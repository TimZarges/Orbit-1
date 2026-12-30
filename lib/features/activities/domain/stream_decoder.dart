import 'dart:convert';
import 'dart:math';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import '../models/activity_stream.dart';

/// Hilfsklasse zum Dekodieren, Entpacken und Bereitstellen von Telemetrie-Streams.
class StreamDecoder {
  /// Dekodiert ein komprimiertes GZIP- oder rohes JSON-Bytearray in einem Hintergrund-Isolate.
  static Future<ActivityStream> decodeBytes(List<int> bytes) async {
    return compute(_decodeBytesIsolate, bytes);
  }

  /// Erzeugt einen realistischen synthetischen Telemetrie-Stream für Tests, Benchmarks und Demo-Modus.
  ///
  /// [durationSec] Dauer der Aktivität (z. B. 7200 für 2h oder 36000 für 10h)
  /// [sport] 'BIKE', 'RUN' oder 'SWIM'
  static ActivityStream generateSyntheticStream({
    int durationSec = 7200,
    String sport = 'BIKE',
    bool hasPower = true,
    bool hasHr = true,
    bool hasGps = true,
  }) {
    final points = <ActivityStreamPoint>[];
    final random = Random(1337);

    // Start-Koordinaten (Frankfurt / Feldberg)
    double lat = 50.1109;
    double lng = 8.6821;
    double alt = 120.0;
    double cumulativeDist = 0.0;

    final double basePower = sport == 'BIKE' ? 220.0 : 0.0;
    const double baseHr = 135.0;
    final double baseCadence = sport == 'BIKE' ? 88.0 : 172.0;
    final double baseSpeed =
        sport == 'BIKE' ? 8.5 : 3.3; // m/s (ca. 30 km/h Rad, 5:00/km Lauf)

    for (int t = 0; t < durationSec; t++) {
      // Welliges Höhenprofil (Perioden von ca. 15-20 min)
      final hillFactor = sin((t / 900.0) * pi);
      alt = 120.0 +
          (hillFactor * 250.0).clamp(-50.0, 600.0) +
          (random.nextDouble() * 2 - 1);

      // Leistung steigt am Berg
      double currentPower = 0.0;
      if (hasPower && sport == 'BIKE') {
        currentPower =
            (basePower + (hillFactor * 70.0) + (random.nextDouble() * 40 - 20))
                .clamp(0.0, 850.0);
        // Gelegentliche Antritte / Sprints
        if (t % 600 < 15) {
          currentPower += 250.0;
        }
      }

      // Herzfrequenz folgt der Leistung mit leichter Verzögerung
      double currentHr = 0.0;
      if (hasHr) {
        currentHr =
            (baseHr + (hillFactor * 25.0) + (random.nextDouble() * 6 - 3))
                .clamp(85.0, 192.0);
      }

      // Geschwindigkeit (am Berg langsamer, bergab schneller)
      final double currentSpeed =
          (baseSpeed - (hillFactor * 2.5) + (random.nextDouble() * 0.4 - 0.2))
              .clamp(1.5, 18.0);
      cumulativeDist += currentSpeed;

      // Trittfrequenz
      final double currentCadence =
          (baseCadence + (random.nextDouble() * 6 - 3)).clamp(60.0, 115.0);

      // GPS Drift (Rundkurs)
      if (hasGps) {
        final angle = (t / durationSec) * 2 * pi;
        lat = 50.1109 + sin(angle) * 0.08 + (random.nextDouble() * 0.0001);
        lng = 8.6821 + cos(angle) * 0.12 + (random.nextDouble() * 0.0001);
      }

      points.add(
        ActivityStreamPoint(
          timeSec: t,
          power: hasPower ? currentPower : null,
          hr: hasHr ? currentHr : null,
          cadence: currentCadence,
          speedMps: currentSpeed,
          altitudeM: alt,
          lat: hasGps ? lat : null,
          lng: hasGps ? lng : null,
          tempC: 18.5 + (sin(t / 3600.0) * 3.0),
          distanceM: cumulativeDist,
        ),
      );
    }

    return ActivityStream(
      version: 1,
      sampleRateSec: 1,
      lengthSec: durationSec,
      points: points,
    );
  }
}

/// Hilfsklasse zur Normalisierung und geordneten Ermittlung aller möglichen
/// Cloud-Storage-Pfade für aktuelle und ältere (Legacy-)Aktivitäts-Streams.
class ActivityStreamPathResolver {
  const ActivityStreamPathResolver._();

  /// Normalisiert einen Storage-Pfad (entfernt `gs://<bucket>/` sowie führende `/`).
  static String? normalizeStoragePath(String? rawPath) {
    if (rawPath == null) return null;
    var path = rawPath.trim();
    if (path.isEmpty) return null;
    if (path.startsWith('gs://')) {
      final slashIdx = path.indexOf('/', 5);
      if (slashIdx <= 0 || slashIdx + 1 >= path.length) return null;
      path = path.substring(slashIdx + 1);
    }
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    return path.isEmpty ? null : path;
  }

  /// Liefert die geordnete, deduplizierte Kandidaten-Liste von Storage-Pfaden
  /// für eine Aktivität (aktuelles `.json.gz`, Legacy-`.json`, ggf. Legacy-ID
  /// aus `rawFilePath` sowie `.json`/`.gpx`-Rohdateien als Fallback).
  static List<String> buildCandidatePaths({
    required String athleteId,
    required String activityId,
    String? streamsPath,
    String? rawFilePath,
  }) {
    final candidates = <String>[];
    void addUnique(String? p) {
      final norm = normalizeStoragePath(p);
      if (norm != null && !candidates.contains(norm)) {
        candidates.add(norm);
      }
    }

    // 1. Explizit im Dokument hinterlegter Stream-Pfad
    addUnique(streamsPath);

    // 2. Kanonischer 1-Hz-Stream-Pfad (.json.gz) und unkomprimierter Legacy-Pfad (.json)
    if (athleteId.isNotEmpty && activityId.isNotEmpty) {
      addUnique('users/$athleteId/streams/$activityId.json.gz');
      addUnique('users/$athleteId/streams/$activityId.json');
    }

    // 3. Falls `rawFilePath` eine abweichende Datei-ID nutzt oder selbst JSON/GPX ist
    final normRaw = normalizeStoragePath(rawFilePath);
    if (normRaw != null) {
      final baseName = normRaw.split('/').last;
      final legacyId = baseName
          .replaceAll(RegExp(r'\.(fit|tcx|gpx|json)(\.gz)?$', caseSensitive: false), '');
      if (athleteId.isNotEmpty &&
          legacyId.isNotEmpty &&
          legacyId != activityId) {
        addUnique('users/$athleteId/streams/$legacyId.json.gz');
        addUnique('users/$athleteId/streams/$legacyId.json');
      }
      final lowerRaw = normRaw.toLowerCase();
      if (lowerRaw.endsWith('.json') ||
          lowerRaw.endsWith('.json.gz') ||
          lowerRaw.endsWith('.gpx') ||
          lowerRaw.endsWith('.gpx.gz')) {
        addUnique(normRaw);
      }
    }

    return candidates;
  }
}

/// Plattformunabhängige Dekodierung von GZIP-komprimierten oder rohen
/// JSON-/GPX-Telemetrie-Streams (Web, Android, iOS & Desktop ohne `dart:io`).
ActivityStream _decodeBytesIsolate(List<int> bytes) {
  try {
    List<int> uncompressed = bytes;
    // Bis zu 2× GZIP-Magic-Bytes prüfen (0x1F, 0x8B) für einfach oder doppelt
    // komprimierte Dateien, rein in Dart ohne `dart:io`.
    for (int pass = 0; pass < 2; pass++) {
      if (uncompressed.length >= 2 &&
          uncompressed[0] == 0x1f &&
          uncompressed[1] == 0x8b) {
        uncompressed = const GZipDecoder().decodeBytes(uncompressed);
      } else {
        break;
      }
    }

    // Optionales UTF-8 BOM entfernen
    if (uncompressed.length >= 3 &&
        uncompressed[0] == 0xef &&
        uncompressed[1] == 0xbb &&
        uncompressed[2] == 0xbf) {
      uncompressed = uncompressed.sublist(3);
    }

    final text = utf8.decode(uncompressed, allowMalformed: true).trimLeft();
    if (text.isEmpty) {
      return const ActivityStream(lengthSec: 0, points: []);
    }

    // Legacy-GPX-Fallback (z. B. ältere `.gpx`-Rohdateien ohne erzeugtes `.json.gz`)
    if (text.startsWith('<') && text.contains('<trkpt')) {
      return _decodeLegacyGpxXml(text);
    }

    final decoded = json.decode(text);
    if (decoded is Map<String, dynamic>) {
      return ActivityStream.fromJsonMap(decoded);
    }
    if (decoded is List) {
      return ActivityStream.fromJsonMap({'samples': decoded});
    }
    return const ActivityStream(lengthSec: 0, points: []);
  } catch (e) {
    debugPrint('[StreamDecoder] Fehler beim Dekodieren des 1-Hz-Streams: $e');
    return const ActivityStream(lengthSec: 0, points: []);
  }
}

/// Parst `<trkpt lat="..." lon="...">`-Elemente aus einer Legacy-GPX-Datei in einen [ActivityStream].
ActivityStream _decodeLegacyGpxXml(String xml) {
  final trkptRegex = RegExp(
    r'<trkpt\b[^>]*?lat="([^"]+)"[^>]*?lon="([^"]+)"[^>]*>([\s\S]*?)</trkpt>',
    caseSensitive: false,
  );
  final eleRegex = RegExp(r'<ele>([^<]+)</ele>', caseSensitive: false);
  final hrRegex = RegExp(r'<(?:\w+:)?hr>([^<]+)</(?:\w+:)?hr>', caseSensitive: false);
  final cadRegex = RegExp(r'<(?:\w+:)?cad>([^<]+)</(?:\w+:)?cad>', caseSensitive: false);
  final timeRegex = RegExp(r'<time>([^<]+)</time>', caseSensitive: false);

  final points = <ActivityStreamPoint>[];
  DateTime? firstTime;
  int idx = 0;

  for (final match in trkptRegex.allMatches(xml)) {
    final lat = double.tryParse(match.group(1) ?? '');
    final lng = double.tryParse(match.group(2) ?? '');
    if (lat == null || lng == null || (lat == 0.0 && lng == 0.0)) continue;
    final body = match.group(3) ?? '';

    final ele = double.tryParse(eleRegex.firstMatch(body)?.group(1)?.trim() ?? '');
    final hr = double.tryParse(hrRegex.firstMatch(body)?.group(1)?.trim() ?? '');
    final cad = double.tryParse(cadRegex.firstMatch(body)?.group(1)?.trim() ?? '');
    final timeStr = timeRegex.firstMatch(body)?.group(1)?.trim();
    final parsedTime = timeStr != null ? DateTime.tryParse(timeStr) : null;

    int timeSec = idx;
    if (parsedTime != null) {
      firstTime ??= parsedTime;
      timeSec = parsedTime.difference(firstTime).inSeconds.clamp(0, 172800);
    }

    points.add(
      ActivityStreamPoint(
        timeSec: timeSec,
        lat: lat,
        lng: lng,
        altitudeM: ele,
        hr: hr,
        cadence: cad,
      ),
    );
    idx++;
  }

  final totalSec = points.isNotEmpty ? points.last.timeSec + 1 : 0;
  return ActivityStream(
    version: 1,
    sampleRateSec: 1,
    lengthSec: totalSec,
    points: points,
  );
}
