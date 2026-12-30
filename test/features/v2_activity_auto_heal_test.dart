/// Datei-Header: `test/features/v2_activity_auto_heal_test.dart`
/// Zweck: Widget-Tests für die stille, automatische `.fit`-Stream-Selbstheilung in
/// `V2ActivityDetailCockpitScreen` (ohne UI-Button, mit Session-Idempotenz-Guard und
/// unveränderter Runden-Darstellung in `V2LapBlocksCard`).
/// Architektur-Einordnung: Automatisierte Widget-Test-Suite (`test/features/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/core/view_level/view_level_config.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/models/activity_stream.dart';
import 'package:orbit/features/activities/screens/v2_activity_detail_cockpit_screen.dart';
import 'package:orbit/features/activities/widgets/v2_gpx_track_card.dart';
import 'package:orbit/features/activities/widgets/v2_lap_blocks_card.dart';
import 'package:orbit/features/activities/widgets/v2_one_hz_charts_widget.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Statischer Settings-Controller für deterministische Widget-Tests ohne SharedPreferences.
class _FixedSettingsController extends SettingsController {
  @override
  AppSettings build() => const AppSettings(languageCode: 'de');
}

/// Erzeugt eine realistische Garmin-Test-Aktivität mit Laps und `.fit`-Rohdateipfad.
Activity _buildGarminActivity({required String id}) {
  return Activity(
    id: id,
    athleteId: 'athlete_test_1',
    startTimeUtc: DateTime.utc(2026, 12, 23, 8, 30),
    localDate: '2026-12-23',
    sport: 'RUN',
    title: 'Tempodauerlauf',
    durationSec: 1800,
    distanceM: 6000,
    rawFilePath: 'users/athlete_test_1/rawActivities/$id.fit',
    summary: ActivitySummary(avgHr: 152, maxHr: 171),
    laps: [
      ActivityLapData(
        lapIndex: 1,
        startSec: 0,
        durationSec: 600,
        distanceM: 2000,
        avgHr: 150,
      ),
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    V2ActivityDetailCockpitScreen.resetAutoHealGuardForTesting();
  });

  testWidgets(
    'löst bei fehlendem 1-Hz-Stream automatisch 1x Heilung aus, rendert GPS & Charts und schützt vor Endlosschleifen',
    (tester) async {
      var healCallCount = 0;
      const restoredStream = ActivityStream(
        lengthSec: 3,
        points: [
          ActivityStreamPoint(
            timeSec: 0,
            hr: 148,
            speedMps: 3.3,
            altitudeM: 110,
            lat: 50.1109,
            lng: 8.6821,
          ),
          ActivityStreamPoint(
            timeSec: 1,
            hr: 152,
            speedMps: 3.4,
            altitudeM: 111,
            lat: 50.1114,
            lng: 8.6826,
          ),
          ActivityStreamPoint(
            timeSec: 2,
            hr: 155,
            speedMps: 3.5,
            altitudeM: 112,
            lat: 50.1119,
            lng: 8.6831,
          ),
        ],
      );

      final expertConfig = ViewLevelConfig.resolve(
        isTrainer: false,
        athleteLevel: ExperienceLevel.expert,
        coachMode: CoachGlobalMode.fullAnalysis,
      );
      final activity = _buildGarminActivity(id: 'garmin_heal_once');

      // 1. Erstes Öffnen: initialer Stream fehlt -> Auto-Heal liefert wiederhergestellten Stream
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(),
            ),
          ],
          child: MaterialApp(
            home: V2ActivityDetailCockpitScreen(
              activity: activity,
              isCoachViewOverride: false,
              viewLevelConfigOverride: expertConfig,
              onLoadStreamOverride: () async => null,
              onAutoHealStreamOverride: (actId) async {
                healCallCount += 1;
                expect(actId, 'garmin_heal_once');
                return restoredStream;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(healCallCount, 1);
      expect(find.byType(V2GpxTrackCard), findsOneWidget);
      expect(find.byType(V2OneHzChartsWidget), findsOneWidget);
      expect(find.byType(V2LapBlocksCard), findsOneWidget);
      expect(find.byKey(const Key('v2_legacy_no_stream_notice')), findsNothing);

      // 2. Zweites Öffnen derselben Aktivität (z. B. ohne Sensoren): Guard verhindert 2. Call
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(),
            ),
          ],
          child: MaterialApp(
            home: V2ActivityDetailCockpitScreen(
              key: const ValueKey('second_open'),
              activity: activity,
              isCoachViewOverride: false,
              viewLevelConfigOverride: expertConfig,
              onLoadStreamOverride: () async => null,
              onAutoHealStreamOverride: (_) async {
                healCallCount += 1;
                return null;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(healCallCount, 1);
    },
  );
}
