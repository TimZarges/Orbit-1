/// Datei-Header: `test/features/workout_builder/v2_schedule_copy_on_schedule_test.dart`
/// Zweck: Beweist Copy-on-Schedule in `V2ScheduleWorkoutDialog`:
/// Intervall-Wiederholungen, Dauer, Titel und Notiz lassen sich für genau diese
/// geplante Instanz anpassen, während die zugrunde liegende Vorlage (`WorkoutTemplate`)
/// 1:1 unverändert bleibt.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/calendar/models/planned_workout.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/models/workout_template.dart';
import 'package:orbit/features/workout_builder/widgets/v2_schedule_workout_dialog.dart';

void main() {
  testWidgets(
    'Copy-on-Schedule ändert Wiederholungen, Dauer & Titel nur an der Instanz; Original-Template bleibt unverändert',
    (tester) async {
      const originalStructure = WorkoutStructure(
        sport: 'BIKE',
        blocks: [
          StepBlock(
            role: WorkoutRole.warmup,
            target: WorkoutTarget.duration(600),
            intensity: PctFtpIntensity(low: 60, high: 70),
          ),
          RepeatBlock(
            count: 4,
            blocks: [
              StepBlock(
                role: WorkoutRole.work,
                target: WorkoutTarget.duration(240),
                intensity: PctFtpIntensity(low: 105, high: 115),
              ),
              StepBlock(
                role: WorkoutRole.rest,
                target: WorkoutTarget.duration(120),
                intensity: PctFtpIntensity(low: 55, high: 65),
              ),
            ],
          ),
          StepBlock(
            role: WorkoutRole.cooldown,
            target: WorkoutTarget.duration(600),
            intensity: PctFtpIntensity(low: 55, high: 65),
          ),
        ],
      );

      const originalTemplate = WorkoutTemplate(
        id: 'tmpl_vo2_4x4',
        ownerId: 'coach_1',
        sport: 'BIKE',
        title: 'VO2max Intervalle',
        structure: originalStructure,
        estimatedDurationSec: 2640, // 44 min
      );
      final originalJsonSnapshot = originalTemplate.structure.toJson().toString();

      PlannedWorkout? scheduledInstance;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: V2ScheduleWorkoutDialog(
              title: originalTemplate.title,
              sport: originalTemplate.sport,
              structure: originalTemplate.structure,
              plannedDurationSec: originalTemplate.effectiveDurationSec,
              templateId: originalTemplate.id,
              languageCode: 'de',
              athletesOverride: const [
                SchedulableAthleteOption(
                  athleteId: 'ath_1',
                  displayName: 'Test Athlet',
                ),
              ],
              onCreateOverride: (planned) async {
                scheduledInstance = planned;
                return 'planned_new_1';
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Intervall-Wiederholungen von 4× auf 6× erhöhen
      expect(find.byKey(const Key('v2_schedule_repeat_value_1')), findsOneWidget);
      expect(find.text('4×'), findsOneWidget);
      await tester.tap(find.byKey(const Key('v2_schedule_repeat_plus_1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('v2_schedule_repeat_plus_1')));
      await tester.pump();
      expect(find.text('6×'), findsOneWidget);

      // 2. Titel und Notiz für diese Instanz anpassen
      await tester.enterText(
        find.byKey(const Key('v2_schedule_title_field')),
        'VO2max 6x4 (Wettkampf-Aufbau)',
      );
      await tester.enterText(
        find.byKey(const Key('v2_schedule_note_field')),
        'Bitte gut aufwärmen',
      );

      // 3. Einplanen bestätigen
      final confirmBtn = find.byKey(const Key('v2_schedule_confirm_button'));
      await tester.ensureVisible(confirmBtn);
      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();

      // Geplante Instanz enthält alle Overrides + templateId-Referenz
      expect(scheduledInstance, isNotNull);
      expect(scheduledInstance!.templateId, 'tmpl_vo2_4x4');
      expect(scheduledInstance!.title, 'VO2max 6x4 (Wettkampf-Aufbau)');
      expect(scheduledInstance!.description, 'Bitte gut aufwärmen');
      // 10 min + 6*(4+2) min + 10 min = 56 min = 3360 s
      expect(scheduledInstance!.plannedDurationSec, 3360);
      final savedStructure =
          WorkoutStructure.fromJson(scheduledInstance!.structure!);
      expect((savedStructure.blocks[1] as RepeatBlock).count, 6);

      // Zwingende Regel: Original-Template ist 1:1 unverändert!
      expect(originalTemplate.title, 'VO2max Intervalle');
      expect(originalTemplate.estimatedDurationSec, 2640);
      expect((originalTemplate.structure.blocks[1] as RepeatBlock).count, 4);
      expect(
        originalTemplate.structure.toJson().toString(),
        originalJsonSnapshot,
      );
    },
  );
}
