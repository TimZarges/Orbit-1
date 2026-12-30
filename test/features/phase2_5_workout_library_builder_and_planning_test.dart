/// Datei-Header: `test/features/phase2_5_workout_library_builder_and_planning_test.dart`
/// Zweck: Automatisierte Unit- und Widget-Tests für ORBIT V2.0.0 Phase 2.5
/// (Trainings-Datenbank, Workout-Builder inkl. Ernährung & Z1–Z7 Profilgrafik,
/// Coach-Planungsdialog pro Athlet, Athleten-Empfang auf Heute & Kalender sowie
/// strikte V1-Kapselung).
/// Architektur-Einordnung: Test-Suite (`test/features/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/config/release_config.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/features/activities/providers/activities_provider.dart';
import 'package:orbit/features/activities/screens/today_tab_screen.dart';
import 'package:orbit/features/auth/providers/user_provider.dart';
import 'package:orbit/features/calendar/models/planned_workout.dart';
import 'package:orbit/features/calendar/providers/calendar_provider.dart';
import 'package:orbit/features/calendar/repositories/planned_workout_repository.dart';
import 'package:orbit/features/calendar/widgets/workout_card.dart';
import 'package:orbit/features/calendar/widgets/workout_detail_sheet.dart';
import 'package:orbit/features/coach_link/providers/athlete_context_provider.dart';
import 'package:orbit/features/home/models/home_dashboard_data.dart';
import 'package:orbit/features/home/providers/home_dashboard_provider.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/models/workout_nutrition.dart';
import 'package:orbit/features/workout_builder/models/workout_template.dart';
import 'package:orbit/features/workout_builder/screens/workout_builder_screen.dart';
import 'package:orbit/features/workout_builder/screens/workout_template_library_screen.dart';
import 'package:orbit/features/workout_builder/widgets/today_workout_preview_card.dart';
import 'package:orbit/features/workout_builder/widgets/v2_schedule_workout_dialog.dart';
import 'package:orbit/features/workout_builder/widgets/workout_profile_chart.dart';

/// Deterministischer Settings-Controller für DE/EN Widget-Tests.
class _FixedSettingsController extends SettingsController {
  final AppSettings _fixed;

  _FixedSettingsController(this._fixed);

  @override
  AppSettings build() => _fixed;
}

/// Fake-Repository für [PlannedWorkoutRepository] zur Aufzeichnung von Aktionen.
class _RecordingPlannedWorkoutRepo implements PlannedWorkoutRepository {
  String? lastCompletedWorkoutId;
  String? lastSkippedWorkoutId;

  @override
  Future<String> create(PlannedWorkout workout) async => 'pw_created_1';

  @override
  Future<void> update(PlannedWorkout workout) async {}

  @override
  Future<void> reorderWithinDay(List<PlannedWorkout> orderedWorkouts) async {}

  @override
  Future<void> delete(String workoutId) async {}

  @override
  Future<void> markSkipped(String workoutId) async {
    lastSkippedWorkoutId = workoutId;
  }

  @override
  Future<void> markPlanned(String workoutId) async {}

  @override
  Future<void> markCompleted(
    String workoutId, {
    String? completedActivityId,
  }) async {
    lastCompletedWorkoutId = workoutId;
  }

  @override
  Future<void> linkActivity({
    required String workoutId,
    required String activityId,
    String matchStatus = 'AUTO',
  }) async {}

  @override
  Future<void> unlinkActivity({
    required String workoutId,
    required String activityId,
  }) async {}

  @override
  Future<void> reschedule({
    required String workoutId,
    required String newLocalDate,
  }) async {}

  @override
  Stream<List<PlannedWorkout>> watchWorkoutsForAthlete({
    required String athleteId,
    required String startDate,
    required String endDate,
  }) =>
      Stream.value(const []);
}

/// Beispielstruktur mit Warmup, 4×4 min Z4/Z1 und Cooldown.
WorkoutStructure _sampleBikeStructure() {
  return const WorkoutStructure(
    sport: 'BIKE',
    blocks: [
      StepBlock(
        role: WorkoutRole.warmup,
        target: WorkoutTarget.duration(600),
        intensity: ZoneIntensity.single(2),
      ),
      RepeatBlock(
        count: 4,
        blocks: [
          StepBlock(
            role: WorkoutRole.work,
            target: WorkoutTarget.duration(240),
            intensity: ZoneIntensity.single(4),
          ),
          StepBlock(
            role: WorkoutRole.rest,
            target: WorkoutTarget.duration(180),
            intensity: ZoneIntensity.single(1),
          ),
        ],
      ),
      StepBlock(
        role: WorkoutRole.cooldown,
        target: WorkoutTarget.duration(600),
        intensity: ZoneIntensity.single(1),
      ),
    ],
  );
}

void main() {
  group('Phase 2.5 — Modelle: WorkoutNutrition, WorkoutTemplate, PlannedWorkout',
      () {
    test('WorkoutNutrition serialisiert, parst und formatiert korrekt', () {
      const nutrition = WorkoutNutrition(
        carbsGramsPerHour: 80,
        fluidsMlPerHour: 750,
        notes: '1 Gel alle 25 min + Elektrolyte',
      );

      expect(nutrition.hasContent, isTrue);
      expect(
        nutrition.formattedSummary(isEn: false),
        contains('80 g/h KH'),
      );
      expect(
        nutrition.formattedSummary(isEn: false),
        contains('750 ml/h'),
      );
      expect(
        nutrition.formattedSummary(isEn: true),
        contains('80 g/h carbs'),
      );

      final map = nutrition.toMap();
      final roundtrip = WorkoutNutrition.fromDynamic(map);
      expect(roundtrip, isNotNull);
      expect(roundtrip!.carbsGramsPerHour, 80);
      expect(roundtrip.fluidsMlPerHour, 750);
      expect(roundtrip.notes, '1 Gel alle 25 min + Elektrolyte');

      // Leeres Objekt liefert null beim Parsen
      expect(WorkoutNutrition.fromDynamic(const <String, dynamic>{}), isNull);
    });

    test('WorkoutTemplate berechnet Dauer aus Blöcken und hält Nutrition', () {
      final structure = _sampleBikeStructure();
      // 600 + 4*(240+180) + 600 = 2880 s (48 min)
      expect(WorkoutTemplate.estimateBlocksDurationSec(structure.blocks), 2880);

      final tpl = WorkoutTemplate(
        id: 'tpl_1',
        ownerId: 'coach_1',
        sport: 'BIKE',
        title: '4x4 Schwellenintervalle',
        description: 'Gleichmäßige Kadenz 90 rpm',
        structure: structure,
        nutrition: const WorkoutNutrition(
          carbsGramsPerHour: 70,
          fluidsMlPerHour: 650,
          notes: 'Iso-Mix',
        ),
        createdAt: DateTime(2026, 11, 27),
        updatedAt: DateTime(2026, 11, 27),
      );

      expect(tpl.effectiveDurationSec, 2880);
      final map = tpl.toFirestore();
      expect(map['estimatedDurationSec'], 2880);
      expect(map['nutrition'], isA<Map<String, dynamic>>());
    });

    test('PlannedWorkout serialisiert nutrition und completedActivityId sauber',
        () {
      const planned = PlannedWorkout(
        id: 'pw_1',
        athleteId: 'ath_1',
        coachId: 'coach_1',
        createdBy: 'coach_1',
        localDate: '2026-11-27',
        sport: 'TRIATHLON',
        title: 'Koppeltraining Rad + Lauf',
        description: 'Wechsel zügig durchführen',
        plannedDurationSec: 5400,
        plannedLoad: 85,
        status: 'COMPLETED',
        completedActivityId: 'act_42',
        nutrition: WorkoutNutrition(
          carbsGramsPerHour: 90,
          fluidsMlPerHour: 800,
          notes: 'Gel direkt nach dem Wechsel',
        ),
      );

      final map = planned.toMap();
      expect(map['completedActivityId'], 'act_42');
      expect(map['activityId'], 'act_42');
      expect(map['nutrition'], isA<Map<String, dynamic>>());

      final parsed = PlannedWorkout.fromMap('pw_1', map);
      expect(parsed.linkedActivityId, 'act_42');
      expect(parsed.nutrition?.carbsGramsPerHour, 90);
      expect(parsed.nutrition?.fluidsMlPerHour, 800);
    });
  });

  group('Phase 2.5 — WorkoutProfileChart & Design-System (Light & Dark)', () {
    testWidgets('rendert RepaintBoundary in Light und Dark Mode ohne Fehler',
        (tester) async {
      final structure = _sampleBikeStructure();

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          home: Scaffold(
            body: WorkoutProfileChart(structure: structure, height: 140),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(RepaintBoundary), findsWidgets);
      expect(find.byType(CustomPaint), findsWidgets);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: WorkoutProfileChart(structure: structure, height: 140),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutProfileChart), findsOneWidget);
    });
  });

  group('Phase 2.5 — Coach Trainings-Datenbank (WorkoutTemplateLibraryScreen)',
      () {
    final sampleTemplates = [
      WorkoutTemplate(
        id: 'tpl_bike',
        ownerId: 'coach_1',
        sport: 'BIKE',
        title: '4×4 min Schwelle (Z4)',
        description: 'Klassisches Intervalltraining',
        structure: _sampleBikeStructure(),
        nutrition: const WorkoutNutrition(
          carbsGramsPerHour: 75,
          fluidsMlPerHour: 700,
          notes: '1 Flasche Iso',
        ),
        isFavorite: true,
        estimatedDurationSec: 2880,
        createdAt: DateTime(2026, 11, 20),
        updatedAt: DateTime(2026, 11, 20),
      ),
      WorkoutTemplate(
        id: 'tpl_tri',
        ownerId: 'coach_1',
        sport: 'TRIATHLON',
        title: 'Koppel-Block Wettkampftempo',
        description: 'Rad Z3 + Lauf Z3',
        structure: _sampleBikeStructure(),
        estimatedDurationSec: 4200,
        createdAt: DateTime(2026, 11, 21),
        updatedAt: DateTime(2026, 11, 21),
      ),
    ];

    testWidgets(
        'zeigt Vorlagen, filtert nach Sportart & Suche und triggert Duplizieren/Einplanen',
        (tester) async {
      WorkoutTemplate? duplicated;
      WorkoutTemplate? scheduled;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.light(),
            home: WorkoutTemplateLibraryScreen(
              templatesOverride: sampleTemplates,
              onDuplicateOverride: (tpl) async => duplicated = tpl,
              onScheduleOverride: (tpl) async => scheduled = tpl,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Titel, Vorlagen und Ernährungs-Badge sichtbar
      expect(find.text('Trainings-Datenbank'), findsOneWidget);
      expect(find.text('4×4 min Schwelle (Z4)'), findsOneWidget);
      expect(find.text('Koppel-Block Wettkampftempo'), findsOneWidget);
      expect(find.textContaining('75 g/h KH'), findsOneWidget);

      // Light-Mode-Verifikation: Primär-FAB nutzt Logo-Navy (kein Volt!)
      final newFab = tester.widget<FloatingActionButton>(
        find.byKey(const Key('library_new_workout_fab')),
      );
      expect(newFab.backgroundColor, equals(AppColors.navy));

      // Sportfilter Triathlon
      await tester.tap(find.byKey(const Key('library_filter_TRIATHLON')));
      await tester.pumpAndSettle();
      expect(find.text('Koppel-Block Wettkampftempo'), findsOneWidget);
      expect(find.text('4×4 min Schwelle (Z4)'), findsNothing);

      // Zurück auf Alle + Suche
      await tester.tap(find.byKey(const Key('library_filter_ALL')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('library_search_field')),
        'Schwelle',
      );
      await tester.pumpAndSettle();
      expect(find.text('4×4 min Schwelle (Z4)'), findsOneWidget);
      expect(find.text('Koppel-Block Wettkampftempo'), findsNothing);

      // Duplizieren & Einplanen testen
      await tester.tap(find.byKey(const Key('library_duplicate_tpl_bike')));
      await tester.pumpAndSettle();
      expect(duplicated?.id, 'tpl_bike');

      await tester.tap(find.byKey(const Key('library_schedule_tpl_bike')));
      await tester.pumpAndSettle();
      expect(scheduled?.id, 'tpl_bike');
    });

    testWidgets('nutzt im Dark Mode Logo-Volt (#CDFB17) als Primärakzent',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'en'),
              ),
            ),
          ],
          child: MaterialApp(
            theme: ThemeData.dark(),
            home: WorkoutTemplateLibraryScreen(
              templatesOverride: sampleTemplates,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Workout Library'), findsOneWidget);
      final newFab = tester.widget<FloatingActionButton>(
        find.byKey(const Key('library_new_workout_fab')),
      );
      expect(newFab.backgroundColor, equals(AppColors.volt));
    });
  });

  group('Phase 2.5 — WorkoutBuilderScreen (Ernährung & Triathlon)', () {
    testWidgets('zeigt Titel, Triathlon-Sportart, Z1–Z7 Grafik und Ernährungsfeld',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: const MaterialApp(
            home: WorkoutBuilderScreen(sport: 'BIKE'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('builder_title_field')), findsOneWidget);
      expect(find.byKey(const Key('builder_sport_TRIATHLON')), findsOneWidget);
      expect(find.byType(WorkoutProfileChart), findsOneWidget);

      // Reiter „Verpflegung & Infos“ im festen rechten Inspektor öffnen
      await tester.tap(find.byKey(const Key('inspector_tab_details')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('builder_nutrition_carbs_field')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('builder_nutrition_fluids_field')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('builder_nutrition_notes_field')),
        findsOneWidget,
      );
    });
  });

  group('Phase 2.5 — V2ScheduleWorkoutDialog (Einplanung pro Athlet)', () {
    testWidgets('plant eigenständige Kopie inkl. Ernährung für gewählten Athleten',
        (tester) async {
      PlannedWorkout? created;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  V2ScheduleWorkoutDialog.show(
                    context,
                    title: 'Schwellen-Intervalle',
                    sport: 'BIKE',
                    description: 'Konstante Trittfrequenz',
                    structure: _sampleBikeStructure(),
                    nutrition: const WorkoutNutrition(
                      carbsGramsPerHour: 80,
                      fluidsMlPerHour: 700,
                      notes: '1 Gel vor Start',
                    ),
                    plannedDurationSec: 2880,
                    plannedLoad: 72,
                    initialLocalDate: '2026-11-28',
                    languageCode: 'de',
                    athletesOverride: const [
                      SchedulableAthleteOption(
                        athleteId: 'ath_01',
                        displayName: 'Athlet Test',
                      ),
                    ],
                    onCreateOverride: (workout) async {
                      created = workout;
                      return 'pw_new_99';
                    },
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Datum im Format dd.mm.yy & Ernährung sichtbar
      expect(find.textContaining('28.11.26'), findsOneWidget);
      expect(find.textContaining('80 g/h KH'), findsOneWidget);

      final confirmBtn = find.byKey(const Key('v2_schedule_confirm_button'));
      await tester.ensureVisible(confirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      expect(created, isNotNull);
      expect(created!.athleteId, 'ath_01');
      expect(created!.localDate, '2026-11-28');
      expect(created!.nutrition?.carbsGramsPerHour, 80);
      expect(created!.structure, isNotNull);
    });
  });

  group('Phase 2.5 — Athleten-Empfang (Heute, Kalender, Detail & V1-Schutz)', () {
    final plannedToday = PlannedWorkout(
      id: 'pw_today',
      athleteId: 'ath_01',
      coachId: 'coach_01',
      createdBy: 'coach_01',
      localDate: '2026-11-27',
      sport: 'BIKE',
      title: '4×4 min Schwellen-Intervalle',
      description: 'Nach Warmup sauber in Z4 bleiben.',
      plannedDurationSec: 2880,
      plannedLoad: 74,
      status: 'PLANNED',
      structure: _sampleBikeStructure().toJson(),
      nutrition: const WorkoutNutrition(
        carbsGramsPerHour: 75,
        fluidsMlPerHour: 700,
        notes: 'Iso + 1 Gel nach Intervall 2',
      ),
    );

    testWidgets('TodayWorkoutPreviewCard & WorkoutCard zeigen Ernährung an',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TodayWorkoutPreviewCard(
                    workout: plannedToday,
                    ftpWatts: 300,
                  ),
                  const SizedBox(height: 12),
                  WorkoutCard(workout: plannedToday),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('4×4 min Schwellen-Intervalle'), findsNWidgets(2));
      expect(find.textContaining('75 g/h KH'), findsWidgets);
    });

    testWidgets(
        'WorkoutDetailSheet zeigt dd.mm.yy, Coach-Notizen, Ernährung & Als-erledigt-Button',
        (tester) async {
      final repo = _RecordingPlannedWorkoutRepo();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            plannedWorkoutRepositoryProvider.overrideWithValue(repo),
            userDocumentProvider.overrideWith(
              (ref) => Stream.value({'metrics': {'ftpWatts': 300}}),
            ),
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: WorkoutDetailSheet(workout: plannedToday),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('27.11.26'), findsOneWidget);
      expect(find.text('Nach Warmup sauber in Z4 bleiben.'), findsOneWidget);
      expect(find.byKey(const Key('workout_detail_nutrition_card')),
          findsOneWidget,);
      expect(find.textContaining('Iso + 1 Gel nach Intervall 2'),
          findsOneWidget,);

      final completeBtn = find.byKey(const Key('workout_action_mark_completed'));
      expect(completeBtn, findsOneWidget);
      await tester.ensureVisible(completeBtn);
      await tester.pumpAndSettle();
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();

      expect(repo.lastCompletedWorkoutId, 'pw_today');
    });

    testWidgets(
        'V1-Kapselung: TodayTabScreen blendet geplante Einheiten in V1 aus und zeigt sie in V2 an',
        (tester) async {
      final dashData = HomeDashboardData(
        todayLocalDate: '2026-11-27',
        todayPlannedWorkout: plannedToday,
      );

      // 1) Striktes V1 (isV2Enabled == false): KEINE geplante Einheit auf Heute!
      ReleaseConfig.overrideForTesting(v2: false, v3: false);
      addTearDown(ReleaseConfig.resetTestingOverrides);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('v1_scope'),
          overrides: [
            currentAthleteIdProvider.overrideWithValue('ath_01'),
            homeDashboardProvider('ath_01')
                .overrideWith((ref) => Future.value(dashData)),
            activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: const MaterialApp(home: TodayTabScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('v2_today_planned_section_title')),
          findsNothing,);
      expect(find.text('4×4 min Schwellen-Intervalle'), findsNothing);

      // 2) V2 aktiviert (isV2Enabled == true): Heute-geplant-Karte sichtbar!
      ReleaseConfig.overrideForTesting(v2: true, v3: false);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('v2_scope'),
          overrides: [
            currentAthleteIdProvider.overrideWithValue('ath_01'),
            homeDashboardProvider('ath_01')
                .overrideWith((ref) => Future.value(dashData)),
            activitiesProvider.overrideWith((ref) => Stream.value(const [])),
            settingsControllerProvider.overrideWith(
              () => _FixedSettingsController(
                const AppSettings(languageCode: 'de'),
              ),
            ),
          ],
          child: const MaterialApp(home: TodayTabScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('v2_today_planned_section_title')),
          findsOneWidget,);
      expect(find.text('4×4 min Schwellen-Intervalle'), findsOneWidget);
    });
  });
}
