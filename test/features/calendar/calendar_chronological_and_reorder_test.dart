/// Datei-Header: `test/features/calendar/calendar_chronological_and_reorder_test.dart`
/// Zweck: Verifiziert:
/// 1. Absolvierte Einheiten am selben Tag werden streng chronologisch aufsteigend
///    (morgens oben -> abends unten) sortiert und im Kalender-UI gerendert.
/// 2. Geplante Einheiten am selben Tag werden nach `sortOrder` (Fallback `createdAt`)
///    sortiert.
/// 3. Fehlende `L01`–`R41`-Codes werden aus Dokument-ID / Titel-Präfix abgeleitet
///    und über `OrbitWorkoutCodeBadge` kontrastreich in `WorkoutCard` gerendert.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/calendar/models/planned_workout.dart';
import 'package:orbit/features/calendar/providers/calendar_provider.dart';
import 'package:orbit/features/calendar/screens/calendar_screen.dart';
import 'package:orbit/features/calendar/widgets/workout_card.dart';
import 'package:orbit/features/workout_builder/models/workout_template.dart';
import 'package:orbit/features/workout_builder/providers/workout_templates_provider.dart';

Activity _makeActivity({
  required String id,
  required String title,
  required int hour,
  required int minute,
}) {
  return Activity(
    id: id,
    athleteId: 'ath_test',
    startTimeUtc: DateTime.utc(2026, 6, 15, hour, minute),
    localDate: '2026-06-15',
    sport: 'RUN',
    title: title,
    durationSec: 2700,
    distanceM: 9000,
  );
}

void main() {
  test(
    'CalendarScreen.sortActivitiesForDay sortiert 07:00 -> 12:30 -> 18:45 streng chronologisch aufsteigend',
    () {
      final evening = _makeActivity(
        id: 'act_evening',
        title: 'Abend-Lauf 18:45',
        hour: 18,
        minute: 45,
      );
      final morning = _makeActivity(
        id: 'act_morning',
        title: 'Morgen-Lauf 07:00',
        hour: 7,
        minute: 0,
      );
      final noon = _makeActivity(
        id: 'act_noon',
        title: 'Mittags-Lauf 12:30',
        hour: 12,
        minute: 30,
      );

      final sorted = CalendarScreen.sortActivitiesForDay(
        [evening, morning, noon],
        '2026-06-15',
      );
      expect(
        sorted.map((a) => a.id).toList(),
        equals(['act_morning', 'act_noon', 'act_evening']),
      );
    },
  );

  testWidgets(
    'Kalender rendert 3 unsortierte absolvierte Einheiten am selben Tag von morgens (oben) nach abends (unten)',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final evening = _makeActivity(
        id: 'act_evening',
        title: 'Abend-Lauf 18:45',
        hour: 18,
        minute: 45,
      );
      final morning = _makeActivity(
        id: 'act_morning',
        title: 'Morgen-Lauf 07:00',
        hour: 7,
        minute: 0,
      );
      final noon = _makeActivity(
        id: 'act_noon',
        title: 'Mittags-Lauf 12:30',
        hour: 12,
        minute: 30,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            releaseConfigProvider.overrideWithValue(
              const ReleaseScopeState(
                isV2Enabled: true,
                isV3Enabled: false,
              ),
            ),
            selectedCalendarDateProvider.overrideWith(
              (ref) => DateTime(2026, 6, 15),
            ),
            calendarViewModeProvider.overrideWith(
              (ref) => CalendarViewMode.week,
            ),
            activitiesProvider.overrideWith(
              (ref) => Stream.value([evening, morning, noon]),
            ),
            athleteCurrentWeekWorkoutsProvider('ath_test').overrideWith(
              (ref) => Stream.value(const <PlannedWorkout>[]),
            ),
            workoutTemplatesProvider.overrideWith(
              (ref) => Stream.value(const <WorkoutTemplate>[]),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CalendarScreen(athleteId: 'ath_test'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final morningFinder = find.text('Morgen-Lauf 07:00');
      final noonFinder = find.text('Mittags-Lauf 12:30');
      final eveningFinder = find.text('Abend-Lauf 18:45');

      expect(morningFinder, findsOneWidget);
      expect(noonFinder, findsOneWidget);
      expect(eveningFinder, findsOneWidget);

      final yMorning = tester.getTopLeft(morningFinder).dy;
      final yNoon = tester.getTopLeft(noonFinder).dy;
      final yEvening = tester.getTopLeft(eveningFinder).dy;

      expect(yMorning, lessThan(yNoon));
      expect(yNoon, lessThan(yEvening));
    },
  );

  test(
    'PlannedWorkout.compareWithinDay sortiert nach sortOrder mit Fallback auf createdAt und löst L01-R41 Codes auf',
    () {
      final wSecond = PlannedWorkout(
        id: 'w_b',
        athleteId: 'ath_1',
        createdBy: 'coach_1',
        localDate: '2026-06-15',
        sport: 'BIKE',
        title: 'Grundlage locker',
        plannedDurationSec: 3600,
        templateId: 'pdf_r_03',
        sortOrder: 1,
        createdAt: DateTime.utc(2026, 6, 1, 8, 0),
      );
      final wFirst = PlannedWorkout(
        id: 'w_a',
        athleteId: 'ath_1',
        createdBy: 'coach_1',
        localDate: '2026-06-15',
        sport: 'RUN',
        title: 'L 11 Tempo',
        plannedDurationSec: 2700,
        sortOrder: 0,
        createdAt: DateTime.utc(2026, 6, 1, 9, 0),
      );

      final sorted = CalendarScreen.sortPlannedWorkoutsForDay(
        [wSecond, wFirst],
        '2026-06-15',
      );
      expect(sorted.map((w) => w.id).toList(), equals(['w_a', 'w_b']));
      expect(wSecond.effectiveTemplateCode, equals('R03'));
      expect(wFirst.effectiveTemplateCode, equals('L11'));
      expect(wFirst.cleanTitle, equals('Tempo'));
    },
  );

  testWidgets(
    'WorkoutCard zeigt kontrastreiches Code-Badge + Radfahren und Hoch/Runter-Pfeile',
    (tester) async {
      var movedUp = false;
      var movedDown = false;
      const workout = PlannedWorkout(
        id: 'w_card_1',
        athleteId: 'ath_1',
        createdBy: 'coach_1',
        localDate: '2026-06-15',
        sport: 'BIKE',
        title: 'Grundlagenfahrt',
        plannedDurationSec: 5400,
        templateId: 'pdf_r_14',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: WorkoutCard(
              workout: workout,
              onMoveUp: () => movedUp = true,
              onMoveDown: () => movedDown = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('R14'), findsOneWidget);
      expect(find.text('Radfahren'), findsOneWidget);
      expect(find.text('Grundlagenfahrt'), findsOneWidget);

      await tester.tap(find.byKey(const Key('workout_move_up_w_card_1')));
      await tester.tap(find.byKey(const Key('workout_move_down_w_card_1')));
      expect(movedUp, isTrue);
      expect(movedDown, isTrue);
    },
  );
}
