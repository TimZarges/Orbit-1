/// Datei-Header: `test/features/home/v2_today_completed_section_test.dart`
/// Zweck: Widget-Tests für Commit 1 (v2.0.16):
/// 1. V2-Heute-Screen zeigt mehrere heutige Einheiten aus `activitiesProvider`
///    chronologisch (morgens -> abends) unter „Heute absolviert“.
/// 2. `homeDashboardProvider` liefert ohne Firebase/bei Fehler niemals Fake-Demo-Daten
///    (`Ironman 70.3 Kraichgau`).
/// Architektur-Einordnung: Automatisierter Widget-Test (`test/features/home/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/activities/screens/today_tab_screen.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/coach_link/providers/athlete_context_provider.dart';
import 'package:orbit/features/home/models/home_dashboard_data.dart';
import 'package:orbit/features/home/providers/home_dashboard_provider.dart';

void main() {
  group('Commit 1 — V2 Heute absolviert & kein Demo-Fallback', () {
    testWidgets(
      'V2-Heute-Screen rendert mehrere heutige Einheiten chronologisch morgens -> abends',
      (tester) async {
        final now = DateTime.now();
        final todayKey =
            '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

        final eveningRun = Activity(
          id: 'act_evening',
          athleteId: 'ath_1',
          sport: 'RUN',
          title: 'Abendlauf 10 km',
          startTimeUtc: DateTime(now.year, now.month, now.day, 18, 30).toUtc(),
          durationSec: 2700,
          distanceM: 10000,
          localDate: todayKey,
        );
        final morningSwim = Activity(
          id: 'act_morning',
          athleteId: 'ath_1',
          sport: 'SWIM',
          title: 'Frühschwimmen 2 km',
          startTimeUtc: DateTime(now.year, now.month, now.day, 7, 15).toUtc(),
          durationSec: 2400,
          distanceM: 2000,
          localDate: todayKey,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              releaseConfigProvider.overrideWithValue(
                const ReleaseScopeState(isV2Enabled: true),
              ),
              currentAthleteIdProvider.overrideWithValue('ath_1'),
              homeDashboardProvider('ath_1').overrideWith(
                (ref) async => HomeDashboardData(
                  todayLocalDate: todayKey,
                  isBrandNewUser: false,
                ),
              ),
              // Absichtlich umgekehrte Reihenfolge: abends vor morgens -> muss morgens oben rendern
              activitiesProvider.overrideWith(
                (ref) => Stream.value([eveningRun, morningSwim]),
              ),
            ],
            child: const MaterialApp(home: TodayTabScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('v2_today_completed_section')),
          findsOneWidget,
        );
        expect(find.text('Heute absolviert'), findsOneWidget);
        expect(find.text('Frühschwimmen 2 km'), findsOneWidget);
        expect(find.text('Abendlauf 10 km'), findsOneWidget);

        // Chronologie: Morgeneinheit muss über der Abendeinheit liegen
        final morningY = tester.getTopLeft(find.text('Frühschwimmen 2 km')).dy;
        final eveningY = tester.getTopLeft(find.text('Abendlauf 10 km')).dy;
        expect(morningY, lessThan(eveningY));
      },
    );

    test(
      'homeDashboardProvider liefert ohne Firebase/Auth keine Fake-Demo-Daten',
      () async {
        final container = ProviderContainer(
          overrides: [
            authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(
          homeDashboardProvider('ath_1'),
          (_, __) {},
        );
        addTearDown(sub.close);
        final data = await container.read(homeDashboardProvider('ath_1').future);
        expect(data.isDemo, isFalse);
        expect(data.raceGoal, isNull);
        expect(data.todayPlannedWorkout, isNull);
      },
    );
  });
}
