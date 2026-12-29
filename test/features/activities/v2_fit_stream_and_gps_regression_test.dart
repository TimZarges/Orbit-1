/// Datei-Header: `test/features/activities/v2_fit_stream_and_gps_regression_test.dart`
/// Zweck: Regression-Tests für den V2.0.2-P0-Fix bei importierten `.fit`-Dateien:
/// 1. GZIP-komprimierte 1-Hz-Streams (`.json.gz`) werden plattformunabhängig
///    via `archive` (`GZipDecoder`) ohne `dart:io` dekodiert — auch ohne Watt-Kanal.
/// 2. Im `V2ActivityDetailCockpitScreen` rendern sowohl 1-Hz-Charts (`V2OneHzChartsWidget`)
///    als auch GPS-Track (`V2GpxTrackCard`) zuverlässig, während `V2LapBlocksCard`
///    (abgedrückte Runden) 1:1 unverändert bleibt.
/// 3. Bei leerem Storage-Stream greift der `gpxPreviewPoints`-Fallback für die GPS-Spur.
library;

import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/features/activities/domain/stream_decoder.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';
import 'package:orbit/features/activities/widgets/v2_gpx_track_card.dart';
import 'package:orbit/features/activities/widgets/v2_lap_blocks_card.dart';
import 'package:orbit/features/activities/widgets/v2_one_hz_charts_widget.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

void main() {
  test(
    'StreamDecoder entpackt GZIP-.json.gz aus FIT-Import ohne dart:io auch bei fehlendem Power-Kanal',
    () async {
      // Realitätsnahe FIT-Stream-Payload (Lauf mit HF, Speed, Höhe, Kadenz & GPS, aber power = null)
      final fitPayload = <String, dynamic>{
        'version': 1,
        'sampleRateSec': 1,
        'length': 60,
        'time': List<int>.generate(60, (i) => i),
        'heartRate': List<int>.generate(60, (i) => 142 + (i % 15)),
        'power': List<int?>.filled(60, null),
        'cadence': List<int>.generate(60, (i) => 172 + (i % 4)),
        'speed': List<double>.generate(60, (i) => 3.4 + (i % 3) * 0.1),
        'altitude': List<double>.generate(60, (i) => 110.0 + i * 0.3),
        'positionLat': List<double>.generate(60, (i) => 50.9375 + i * 0.0001),
        'positionLng': List<double>.generate(60, (i) => 6.9603 + i * 0.00012),
      };

      final jsonBytes = utf8.encode(json.encode(fitPayload));
      final gzippedBytes = const GZipEncoder().encode(jsonBytes);

      // GZIP-Magic-Bytes prüfen (0x1F, 0x8B)
      expect(gzippedBytes[0], 0x1f);
      expect(gzippedBytes[1], 0x8b);

      final decoded = await StreamDecoder.decodeBytes(gzippedBytes);
      expect(decoded.points.length, 60);
      expect(decoded.hasHr, isTrue);
      expect(decoded.hasPower, isFalse);
      expect(decoded.hasSpeed, isTrue);
      expect(decoded.hasGps, isTrue);
      expect(decoded.points.first.lat, closeTo(50.9375, 1e-4));
      expect(decoded.points.first.lng, closeTo(6.9603, 1e-4));

      // Auch unkomprimierte JSON-Bytes (z. B. Browser Content-Encoding: gzip Auto-Decode) funktionieren
      final decodedRaw = await StreamDecoder.decodeBytes(jsonBytes);
      expect(decodedRaw.points.length, 60);
      expect(decodedRaw.hasGps, isTrue);
    },
  );

  testWidgets(
    'V2ActivityDetailCockpitScreen rendert 1-Hz-Charts, GPS-Track und unveränderte Laps für importierte FIT-Datei ohne Watt',
    (tester) async {
      final fitPayload = <String, dynamic>{
        'version': 1,
        'sampleRateSec': 1,
        'length': 120,
        'time': List<int>.generate(120, (i) => i),
        'heartRate': List<int>.generate(120, (i) => 145 + (i % 12)),
        'power': List<int?>.filled(120, null),
        'cadence': List<int>.generate(120, (i) => 174 + (i % 3)),
        'speed': List<double>.generate(120, (i) => 3.6),
        'altitude': List<double>.generate(120, (i) => 95.0 + i * 0.2),
        'positionLat': List<double>.generate(120, (i) => 50.9375 + i * 0.0001),
        'positionLng': List<double>.generate(120, (i) => 6.9603 + i * 0.0001),
      };
      final gzipped =
          const GZipEncoder().encode(utf8.encode(json.encode(fitPayload)));
      final stream = (await tester.runAsync(
        () => StreamDecoder.decodeBytes(gzipped),
      ))!;

      final activity = Activity(
        id: 'act_fit_run_1',
        athleteId: 'ath_1',
        startTimeUtc: DateTime.utc(2026, 12, 29, 8, 0),
        localDate: '2026-12-29',
        sport: 'RUN',
        title: 'Morgenlauf am Rhein',
        durationSec: 120,
        distanceM: 432,
        summary: ActivitySummary(avgHr: 151, maxHr: 162, avgCadence: 175),
        laps: [
          ActivityLapData.fromMap(const {
            'lapIndex': 1,
            'durationSec': 60,
            'distanceM': 216,
            'avgHr': 148,
            'avgSpeedMps': 3.6,
          }),
          ActivityLapData.fromMap(const {
            'lapIndex': 2,
            'durationSec': 60,
            'distanceM': 216,
            'avgHr': 154,
            'avgSpeedMps': 3.6,
          }),
        ],
        streamsPath: 'users/ath_1/streams/act_fit_run_1.json.gz',
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(settingsControllerProvider.notifier)
          .setExperienceLevel(ExperienceLevel.expert);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: V2ActivityDetailCockpitScreen(
              activity: activity,
              initialStream: stream,
              isCoachViewOverride: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1-Hz-Charts, GPS-Track UND unveränderte Runden-Blöcke sind sichtbar
      expect(find.byType(V2GpxTrackCard), findsOneWidget);
      expect(find.byType(V2OneHzChartsWidget), findsOneWidget);
      expect(find.byType(V2LapBlocksCard), findsOneWidget);
      // Kein Leerzustand-Fehlertext auf der GPX-Karte
      expect(find.textContaining('Keine GPS-Spur'), findsNothing);
    },
  );

  testWidgets(
    'V2GpxTrackCard nutzt gpxPreviewPoints-Fallback wenn Storage-Stream leer ist',
    (tester) async {
      final activity = Activity(
        id: 'act_preview_fallback',
        athleteId: 'ath_1',
        startTimeUtc: DateTime.utc(2026, 12, 29, 9, 0),
        localDate: '2026-12-29',
        sport: 'BIKE',
        title: 'Ausfahrt mit GPS-Vorschau',
        durationSec: 1800,
        distanceM: 15000,
        gpxPreviewPoints: const [
          GpxPreviewPoint(lat: 50.9375, lng: 6.9603),
          GpxPreviewPoint(lat: 50.9420, lng: 6.9680),
          GpxPreviewPoint(lat: 50.9480, lng: 6.9750),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: V2ActivityDetailCockpitScreen(
              activity: activity,
              initialStream: const ActivityStream(lengthSec: 0, points: []),
              isCoachViewOverride: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(V2GpxTrackCard), findsOneWidget);
      expect(find.textContaining('Keine GPS-Spur'), findsNothing);
    },
  );
}
