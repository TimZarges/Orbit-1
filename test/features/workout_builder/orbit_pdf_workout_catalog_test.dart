/// Datei-Header: `test/features/workout_builder/orbit_pdf_workout_catalog_test.dart`
/// Zweck: Vollständige Qualitäts-, Sportwissenschafts- und UI-Verifikation aller
/// **52 offiziellen Trainingsvorlagen** aus [OrbitPdfWorkoutCatalog]
/// (**30 Rad-Einheiten `R 01`–`R 41`** + **22 Lauf-Einheiten `L 01`–`L 32`**):
/// - Schema-v1-Validität (`structure.isValid == true`) und verlustfreier JSON-Roundtrip
/// - In-Memory-Suche nach `"R14"`, `"R 14"`, `"L27"`, `"FatMax"` und `"Bergsprints"`
/// - Korrekte Distanz-Extraktion (`"200 m"` statt `"03:00 min"`) und physiologische
///   Herzfrequenz-Deckelung (`targetHrLabel <= maxHr`) im [WorkoutBlockExtractor]
/// - Überlauffreies Rendering von [WorkoutProfileChart] im Light & Dark Mode
///   einschließlich `R 40` und `L 32` auf kompakten 240 px Breite.
/// Architektur-Einordnung: Automatisierte Testsuite (`test/features/workout_builder/`).
library;

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/calendar/domain/workout_block_extractor.dart';
import 'package:orbit/features/calendar/models/planned_workout.dart';
import 'package:orbit/features/workout_builder/data/orbit_pdf_workout_catalog.dart';
import 'package:orbit/features/workout_builder/domain/workout_calculator.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/models/workout_template.dart';
import 'package:orbit/features/workout_builder/repositories/workout_template_repository.dart';
import 'package:orbit/features/workout_builder/widgets/workout_profile_chart.dart';

/// Extrahiert alle ganzzahligen bpm-Werte aus einem formatierten Herzfrequenz-Label (z. B. `"145–185 bpm"`).
List<int> _parseBpmNumbers(String hrLabel) {
  return RegExp(r'\d+')
      .allMatches(hrLabel)
      .map((m) => int.parse(m.group(0)!))
      .toList();
}

void main() {
  group('ORBIT 52er PDF-Workout-Katalog (30 Rad R 01–R 41 + 22 Lauf L 01–L 32)', () {
    late List<WorkoutTemplate> allTemplates;
    late List<WorkoutTemplate> bikeTemplates;
    late List<WorkoutTemplate> runTemplates;

    setUpAll(() {
      allTemplates = OrbitPdfWorkoutCatalog.getAllTemplates();
      bikeTemplates = OrbitPdfWorkoutCatalog.getCyclingTemplates();
      runTemplates = OrbitPdfWorkoutCatalog.getRunningTemplates();
    });

    test('enthält exakt 52 eindeutige Vorlagen (30 Rad R 01–R 41 + 22 Lauf L 01–L 32) mit gültiger Struktur', () {
      expect(bikeTemplates.length, 30);
      expect(runTemplates.length, 22);
      expect(allTemplates.length, 52);

      // Prüfe Rand-Codes und Eindeutigkeit von IDs & Codes
      expect(bikeTemplates.first.code, 'R 01');
      expect(bikeTemplates.last.code, 'R 41');
      expect(runTemplates.first.code, 'L 01');
      expect(runTemplates.last.code, 'L 32');

      final seenIds = <String>{};
      final seenCodes = <String>{};

      for (final template in allTemplates) {
        expect(template.id, isNotEmpty);
        expect(
          seenIds.add(template.id),
          isTrue,
          reason: 'Doppelte Template-ID: ${template.id}',
        );
        expect(template.code, isNotNull);
        expect(
          seenCodes.add(template.code!),
          isTrue,
          reason: 'Doppelter Kurzcode: ${template.code}',
        );
        expect(template.isSystemTemplate, isTrue);
        expect(template.ownerId, OrbitPdfWorkoutCatalog.catalogOwnerId);
        expect(template.title.trim(), isNotEmpty);
        expect(
          RegExp(r'^[RL]\s?\d{1,2}$').hasMatch(template.title.trim()),
          isFalse,
          reason:
              'Vorlage ${template.id} darf keinen kryptischen Code (${template.title}) als Titel tragen.',
        );
        expect(template.structure.blocks, isNotEmpty);
        expect(
          template.structure.isValid,
          isTrue,
          reason:
              'Vorlage ${template.code} (${template.title}) verletzt Schema v1: ${template.structure.validate()}',
        );
        expect(template.effectiveDurationSec, greaterThan(600));
      }
    });

    test('alle 52 Vorlagen überstehen einen vollständigen JSON-Roundtrip verlustfrei', () {
      for (final template in allTemplates) {
        final rawJsonString = jsonEncode(template.structure.toJson());
        final decodedMap =
            jsonDecode(rawJsonString) as Map<String, dynamic>;
        final restored = WorkoutStructure.fromJson(decodedMap);

        expect(
          restored.isValid,
          isTrue,
          reason: 'Roundtrip ungültig für ${template.code}',
        );
        expect(restored.sport, template.structure.sport);
        expect(restored.blocks.length, template.structure.blocks.length);
        expect(
          jsonEncode(restored.toJson()),
          rawJsonString,
          reason: 'JSON-Abweichung nach Roundtrip bei ${template.code}',
        );
      }
    });

    test('In-Memory-Suche findet "R14", "R 14", "L27", "FatMax" und "Bergsprints" zuverlässig', () {
      final resR14Compact = WorkoutTemplateRepository.filterTemplatesInMemory(
        allTemplates,
        searchQuery: 'R14',
      );
      expect(resR14Compact.any((t) => t.code == 'R 14'), isTrue);

      final resR14Spaced = WorkoutTemplateRepository.filterTemplatesInMemory(
        allTemplates,
        searchQuery: 'R 14',
      );
      expect(resR14Spaced.any((t) => t.code == 'R 14'), isTrue);

      final resL27 = WorkoutTemplateRepository.filterTemplatesInMemory(
        allTemplates,
        searchQuery: 'L27',
      );
      expect(resL27.any((t) => t.code == 'L 27'), isTrue);

      final resFatMax = WorkoutTemplateRepository.filterTemplatesInMemory(
        allTemplates,
        searchQuery: 'FatMax',
      );
      expect(resFatMax.length, greaterThanOrEqualTo(5));
      expect(resFatMax.any((t) => t.code == 'R 03'), isTrue);

      final resBergsprints = WorkoutTemplateRepository.filterTemplatesInMemory(
        allTemplates,
        searchQuery: 'Bergsprints',
      );
      expect(resBergsprints, isNotEmpty);
      expect(resBergsprints.any((t) => t.code == 'L 23'), isTrue);
    });

    test('WorkoutBlockExtractor extrahiert Distanzblöcke ("200 m" statt "03:00 min") und deckelt targetHrLabel <= maxHr für alle 52 Vorlagen', () {
      const maxHr = 186;
      const thresholds = AthleteThresholds(
        ftp: 285,
        lthr: 168,
        runThresholdPaceSecPerKm: 255, // 4:15 min/km
        cssSecPer100m: 98,
      );

      // Gezielte Distanzprüfung an L 21 (enthält 200-m-Intervalle)
      final l21 = runTemplates.firstWhere((t) => t.code == 'L 21');
      final plannedL21 = PlannedWorkout(
        id: 'pw_l21',
        athleteId: 'ath_test',
        createdBy: 'coach_test',
        localDate: '2026-10-20',
        sport: l21.sport,
        title: l21.displayTitleWithCode,
        description: l21.description,
        plannedDurationSec: l21.effectiveDurationSec,
        structure: l21.structure.toJson(),
        templateId: l21.id,
        templateCode: l21.code,
      );

      final l21Steps = WorkoutBlockExtractor.extractSteps(
        plannedL21,
        thresholds: thresholds,
        maxHr: maxHr,
      );
      final dist200Steps =
          l21Steps.where((s) => s.distanceM == 200).toList();
      expect(dist200Steps, isNotEmpty);
      for (final step in dist200Steps) {
        expect(step.formattedDuration, '200 m');
        expect(step.formattedDuration, isNot('03:00 min'));
      }

      // Physiologische Prüfung über ALLE 52 Vorlagen (sowohl mit LTHR als auch rein über maxHr)
      for (final template in allTemplates) {
        final planned = PlannedWorkout(
          id: 'pw_${template.id}',
          athleteId: 'ath_test',
          createdBy: 'coach_test',
          localDate: '2026-10-20',
          sport: template.sport,
          title: template.displayTitleWithCode,
          description: template.description,
          plannedDurationSec: template.effectiveDurationSec,
          structure: template.structure.toJson(),
          templateId: template.id,
          templateCode: template.code,
        );

        for (final th in const [thresholds, AthleteThresholds.empty]) {
          final steps = WorkoutBlockExtractor.extractSteps(
            planned,
            thresholds: th,
            maxHr: maxHr,
          );
          expect(
            steps,
            isNotEmpty,
            reason: 'Keine Blöcke extrahiert für ${template.code}',
          );

          for (final step in steps) {
            expect(step.targetHrLabel, isNotNull);
            final bpmValues = _parseBpmNumbers(step.targetHrLabel!);
            expect(bpmValues, isNotEmpty);
            for (final bpm in bpmValues) {
              expect(
                bpm,
                lessThanOrEqualTo(maxHr),
                reason:
                    'HF-Ziel ${step.targetHrLabel} überschreitet maxHr ($maxHr) in ${template.code} (${step.label})',
              );
            }
          }
        }
      }
    });

    testWidgets(
      'WorkoutProfileChart rendert alle 52 Vorlagen inkl. R 40 & L 32 auf 240px Breite im Light & Dark Mode ohne Overflow',
      (tester) async {
        final r40 = bikeTemplates.firstWhere((t) => t.code == 'R 40');
        final l32 = runTemplates.firstWhere((t) => t.code == 'L 32');

        for (final theme in [
          ThemeData.light(),
          ThemeData.dark(),
        ]) {
          // 1. Expliziter Stresstest auf schmaler 240px-Spalte für R 40 & L 32
          for (final complexTemplate in [r40, l32]) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 240,
                      child: WorkoutProfileChart(
                        structure: complexTemplate.structure,
                        height: 110,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
            expect(
              find.byKey(const Key('workout_profile_chart_container')),
              findsOneWidget,
            );
          }

          // 2. Kompletter Katalog-Durchlauf aller 52 Vorlagen ohne jeglichen Render-Fehler
          for (final template in allTemplates) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 240,
                      child: WorkoutProfileChart(
                        structure: template.structure,
                        height: 96,
                      ),
                    ),
                  ),
                ),
              ),
            );
            expect(
              tester.takeException(),
              isNull,
              reason:
                  'Render-Fehler bei ${template.code} im Theme ${theme.brightness}',
            );
          }
        }
      },
    );
  });
}
