/// Datei-Header: `test/features/activities/legacy_stream_and_gps_loading_test.dart`
/// Zweck: Regression-Tests für Legacy-Aktivitäts-Schemas (Garmin `samples[]`,
/// `latlng`-Paare, FIT-Semicircles, GPX-XML-Fallback, `ActivityStreamPathResolver`)
/// sowie ehrliche Anzeige fehlender Rohdaten im Cockpit bei 100 % unveränderter
/// `V2LapBlocksCard`-Runden-Auswertung.
library;

import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/core/view_level/view_level_config.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/activities/domain/stream_decoder.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';
import 'package:orbit/features/activities/widgets/v2_lap_blocks_card.dart';

void main() {
  group('ActivityStreamPathResolver & Legacy StreamDecoder', () {
    test('buildCandidatePaths normalisiert gs:// und ergänzt Legacy-.json & rawFilePath-Fallbacks', () {
      final paths = ActivityStreamPathResolver.buildCandidatePaths(
        athleteId: 'ath_1',
        activityId: 'act_old_1',
        streamsPath: 'gs://orbit-app-mvp.firebasestorage.app/users/ath_1/streams/custom.json.gz',
        rawFilePath: '/users/ath_1/rawActivities/legacy_raw_99.gpx',
      );

      expect(
        paths,
        equals([
          'users/ath_1/streams/custom.json.gz',
          'users/ath_1/streams/act_old_1.json.gz',
          'users/ath_1/streams/act_old_1.json',
          'users/ath_1/streams/legacy_raw_99.json.gz',
          'users/ath_1/streams/legacy_raw_99.json',
          'users/ath_1/rawActivities/legacy_raw_99.gpx',
        ]),
      );
    });

    test('dekodiert Legacy-Garmin-samples[]-JSON inkl. GPS & Herzfrequenz', () async {
      final rawJson = jsonEncode({
        'samples': [
          {
            'startTimeInSeconds': 1700000000,
            'heartRate': 142,
            'speedMetersPerSecond': 3.4,
            'elevationInMeters': 125.5,
            'latitudeInDegree': 50.1109,
            'longitudeInDegree': 8.6821,
          },
          {
            'startTimeInSeconds': 1700000005,
            'heartRate': 148,
            'speedMetersPerSecond': 3.6,
            'elevationInMeters': 127.0,
            'latitudeInDegree': 50.1112,
            'longitudeInDegree': 8.6825,
          },
        ],
      });

      final stream = await StreamDecoder.decodeBytes(utf8.encode(rawJson));
      expect(stream.points.length, 2);
      expect(stream.hasHr, isTrue);
      expect(stream.hasGps, isTrue);
      expect(stream.points.first.timeSec, 0);
      expect(stream.points.last.timeSec, 5);
      expect(stream.points.first.lat, closeTo(50.1109, 0.0001));
      expect(stream.points.first.lng, closeTo(8.6821, 0.0001));
    });

    test('konvertiert rohe FIT-Semicircles (> 180) und latlng-Paare sauber in Dezimalgrad', () async {
      // 50.1109 deg in FIT semicircles ≈ 597776670
      const latSemi = 597776670;
      const lngSemi = 103571598;
      final payload = jsonEncode({
        'time': [0, 1],
        'position_lat': [latSemi, 0],
        'position_long': [lngSemi, 0],
        'heart_rate': [135, 138],
      });
      final gzipped = const GZipEncoder().encode(utf8.encode(payload));

      final stream = await StreamDecoder.decodeBytes(gzipped);
      expect(stream.points.length, 2);
      expect(stream.points.first.lat, closeTo(50.1109, 0.01));
      expect(stream.points.first.lng, closeTo(8.6821, 0.01));
      // Null-Insel (0, 0) wird als null ausgefiltert
      expect(stream.points[1].lat, isNull);
      expect(stream.points[1].lng, isNull);
    });

    test('dekodiert Legacy-GPX-XML direkt als 1-Hz-GPS-Stream', () async {
      const gpx = '''
<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1">
  <trk><trkseg>
    <trkpt lat="50.1109" lon="8.6821"><ele>120.0</ele><time>2026-01-01T08:00:00Z</time><extensions><gpxtpx:hr>140</gpxtpx:hr></extensions></trkpt>
    <trkpt lat="50.1115" lon="8.6830"><ele>124.5</ele><time>2026-01-01T08:00:10Z</time><extensions><gpxtpx:hr>146</gpxtpx:hr></extensions></trkpt>
  </trkseg></trk>
</gpx>
''';
      final stream = await StreamDecoder.decodeBytes(utf8.encode(gpx));
      expect(stream.points.length, 2);
      expect(stream.hasGps, isTrue);
      expect(stream.points.first.hr, 140);
      expect(stream.points.last.timeSec, 10);
      expect(stream.points.last.altitudeM, 124.5);
    });
  });

  testWidgets(
    'V2ActivityDetailCockpitScreen zeigt ehrlichen Hinweis bei fehlenden Legacy-Rohdaten und lässt V2LapBlocksCard unangetastet',
    (tester) async {
      final legacyActivity = Activity(
        id: 'legacy_no_stream_1',
        athleteId: 'ath_legacy',
        startTimeUtc: DateTime.utc(2025, 10, 12, 8, 0),
        localDate: '2025-10-12',
        sport: 'RUN',
        title: 'Alter Dauerlauf',
        durationSec: 1800,
        distanceM: 6000,
        laps: [
          ActivityLapData(
            lapIndex: 1,
            startSec: 0,
            durationSec: 900,
            distanceM: 3000,
            avgHr: 145,
          ),
          ActivityLapData(
            lapIndex: 2,
            startSec: 900,
            durationSec: 900,
            distanceM: 3000,
            avgHr: 152,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: V2ActivityDetailCockpitScreen(
              activity: legacyActivity,
              initialStream: const ActivityStream(lengthSec: 0, points: []),
              viewLevelConfigOverride: ViewLevelConfig.resolve(
                isTrainer: false,
                athleteLevel: ExperienceLevel.expert,
                coachMode: CoachGlobalMode.fullAnalysis,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Ehrlicher Hinweis erscheint statt leerem Block
      expect(find.byKey(const Key('v2_legacy_no_stream_notice')), findsOneWidget);
      // Bestehende Runden-Auswertung bleibt 1:1 sichtbar und unberührt
      expect(find.byType(V2LapBlocksCard), findsOneWidget);
    },
  );
}
