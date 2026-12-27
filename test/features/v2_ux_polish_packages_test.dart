/// Datei-Header: `test/features/v2_ux_polish_packages_test.dart`
/// Zweck: Automatisierte Unit- und Widget-Tests für die ORBIT V2.0.0 UX-Pakete 1–8:
/// - Paket 2: Beliebig viele Aufenthaltsorte (`AwayLocationEntry`) mit Zeitraum & lokaler Ausstattung
/// - Paket 3: `TermInfoIcon` (`ⓘ`) mit DE/EN-Alltagserklärungen im Bottom Sheet
/// - Paket 5: `V2LapBlocksCard` (proportionale, gemittelte Rundenblöcke + Tipp-Details)
/// - Paket 7: Workout Builder leerer Start bei „Neu“ vs. Vorlagen-Bearbeitung
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/widgets/term_info_icon.dart';
import 'package:orbit/features/activities/models/activity.dart';
import 'package:orbit/features/activities/widgets/v2_lap_blocks_card.dart';
import 'package:orbit/features/profile/models/athlete_training_context.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';
import 'package:orbit/features/workout_builder/controllers/workout_builder_controller.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';

void main() {
  group('Paket 2: Mehrere Aufenthaltsorte (AwayLocationEntry)', () {
    test('unterstützt beliebig viele Aufenthaltsorte inkl. Zeitraum & lokaler Ausstattung', () {
      const ctx = AthleteTrainingContext(
        weeklyAvailability: {},
        homeLocation: TrainingLocationInfo(city: 'München'),
        facilities: [TrainingFacility.indoorTrainer, TrainingFacility.pool25m],
        awayLocations: [
          AwayLocationEntry(
            id: 'away_1',
            city: 'Mallorca Trainingslager',
            fromDateIso: '2026-12-01',
            toDateIso: '2026-12-07',
            facilities: [TrainingFacility.roadBike, TrainingFacility.hillsMountains],
            note: 'Bergetappen',
          ),
          AwayLocationEntry(
            id: 'away_2',
            city: 'Berlin Dienstreise',
            fromDateIso: '2026-12-15',
            toDateIso: '2026-12-17',
            facilities: [TrainingFacility.gymStrength, TrainingFacility.treadmill],
          ),
        ],
      );

      // Am 03.12. greift Mallorca mit lokalen Trainingsmöglichkeiten
      final dayMallorca = DateTime(2026, 12, 3);
      final active1 = ctx.activeAwayLocationOnDay(dayMallorca);
      expect(active1, isNotNull);
      expect(active1!.city, 'Mallorca Trainingslager');
      expect(active1.formattedDateRange(), '01.12.26–07.12.26');
      expect(
        ctx.effectiveFacilitiesForDay(dayMallorca),
        containsAll([TrainingFacility.roadBike, TrainingFacility.hillsMountains]),
      );

      // Am 16.12. greift Berlin
      final dayBerlin = DateTime(2026, 12, 16);
      final active2 = ctx.activeAwayLocationOnDay(dayBerlin);
      expect(active2, isNotNull);
      expect(active2!.city, 'Berlin Dienstreise');

      // Am 10.12. ist der Athlet zuhause -> Standard-Ausstattung
      final dayHome = DateTime(2026, 12, 10);
      expect(ctx.activeAwayLocationOnDay(dayHome), isNull);
      expect(
        ctx.effectiveFacilitiesForDay(dayHome),
        containsAll([TrainingFacility.indoorTrainer, TrainingFacility.pool25m]),
      );

      // Roundtrip über Firestore-Map bewahrt alle Einträge
      final restored = AthleteTrainingContext.fromMap(ctx.toMap());
      expect(restored.awayLocations.length, 2);
      expect(restored.awayLocations[0].city, 'Mallorca Trainingslager');
      expect(restored.awayLocations[1].city, 'Berlin Dienstreise');
    });
  });

  group('Paket 3: TermInfoIcon (ⓘ) Erklärungs-Sheet', () {
    testWidgets('öffnet verständliche deutsche Erklärung für TRIMPexp', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsControllerProvider.overrideWith(() {
              final ctrl = SettingsController();
              return ctrl;
            }),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: Center(
                child: TermInfoIcon(term: OrbitTermKey.trimpExp),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('term_info_icon_trimpExp')));
      await tester.pumpAndSettle();

      expect(find.text('TRIMPexp (Herzfrequenz-Belastung)'), findsOneWidget);
      expect(find.textContaining('Herz-Kreislauf-System'), findsOneWidget);
    });
  });

  group('Paket 5: V2LapBlocksCard (Abgedrückte Runden als proportionale Blöcke)', () {
    testWidgets('rendert Blöcke und wechselt per Tipp die Runden-Details', (tester) async {
      final laps = [
        ActivityLapData(
          lapIndex: 0,
          startSec: 0,
          durationSec: 600,
          distanceM: 4800,
          avgHr: 132,
          avgWatts: 180,
          avgCadence: 88,
          avgSpeedMps: 8.0,
        ),
        ActivityLapData(
          lapIndex: 1,
          startSec: 600,
          durationSec: 600,
          distanceM: 6100,
          avgHr: 172,
          avgWatts: 295,
          avgCadence: 92,
          avgSpeedMps: 10.17,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: V2LapBlocksCard(
                laps: laps,
                sport: 'BIKE',
                maxHrBpm: 192,
                languageCode: 'de',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('v2_lap_blocks_card')), findsOneWidget);
      expect(find.byKey(const Key('v2_lap_block_0')), findsOneWidget);
      expect(find.byKey(const Key('v2_lap_block_1')), findsOneWidget);
      expect(find.text('180 W'), findsOneWidget);

      // Auf Block 2 tippen -> gemittelte Werte von Runde 2 anzeigen
      await tester.tap(find.byKey(const Key('v2_lap_block_1')));
      await tester.pumpAndSettle();

      expect(find.text('295 W'), findsOneWidget);
      expect(find.text('172 bpm'), findsOneWidget);
    });
  });

  group('Paket 7: WorkoutBuilderNotifier leerer Start vs. Vorlage', () {
    test('startet bei neuem Workout komplett leer und ungültig bis erster Block folgt', () {
      final notifier = WorkoutBuilderNotifier(initialSport: 'BIKE');
      expect(notifier.state.structure?.blocks, isEmpty);
      expect(notifier.state.text, isEmpty);
      expect(notifier.state.isValid, isFalse);

      notifier.addBlock(
        const StepBlock(
          role: WorkoutRole.warmup,
          target: WorkoutTarget.duration(600),
          intensity: ZoneIntensity.single(1),
        ),
      );
      expect(notifier.state.structure?.blocks.length, 1);
      expect(notifier.state.isValid, isTrue);
    });
  });
}
