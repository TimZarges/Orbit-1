/// Datei-Header: `test/features/workout_builder/workout_template_filename_test.dart`
/// Zweck: Verifiziert V2.0.1 Punkt 3: `L01`–`R41`-Präfixe werden im UI-Titel
/// vollständig entfernt, bleiben aber exakt 1× klar und ohne Doppelung im
/// Export-Dateinamen (`exportFilename`) erhalten.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/workout_builder/data/orbit_pdf_workout_catalog.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/models/workout_template.dart';

void main() {
  test(
    'displayTitle entfernt L01-R41 Präfixe, exportFilename behält Kürzel exakt 1x ohne Doppelung',
    () {
      const legacy = WorkoutTemplate(
        id: 't1',
        code: 'R 01',
        ownerId: 'coach_1',
        sport: 'BIKE',
        title: '[R 01] R 01 – Grundlage locker',
        structure: WorkoutStructure(sport: 'BIKE', blocks: []),
      );

      expect(legacy.displayTitle, 'Grundlage locker');
      expect(legacy.displayTitleWithCode, 'Grundlage locker');
      expect(legacy.normalizedCode, 'R01');
      expect(legacy.exportFilename(), 'R01_Grundlage_locker.fit');
      expect(
        legacy.exportFilename(extension: 'zwo'),
        'R01_Grundlage_locker.zwo',
      );
      expect(legacy.exportFilename().contains('R01_R01'), isFalse);

      const customWithoutCode = WorkoutTemplate(
        id: 't2',
        ownerId: 'coach_1',
        sport: 'RUN',
        title: 'Schwellenlauf Übergang',
        structure: WorkoutStructure(sport: 'RUN', blocks: []),
      );

      expect(customWithoutCode.displayTitle, 'Schwellenlauf Übergang');
      expect(customWithoutCode.normalizedCode, isNull);
      expect(customWithoutCode.exportFilename(), 'Schwellenlauf_Uebergang.fit');
    },
  );

  test(
    'Alle 52 Katalog-Vorlagen haben saubere UI-Titel und exakt 1x Code im Dateinamen',
    () {
      final all = OrbitPdfWorkoutCatalog.getAllTemplates();
      expect(all.length, 52);
      final prefixRegex = RegExp(r'^\s*\[?[RL]\s?\d{1,2}\]?');

      for (final t in all) {
        expect(
          prefixRegex.hasMatch(t.displayTitle),
          isFalse,
          reason: 'UI-Titel darf kein L01-R41 Präfix tragen: ${t.displayTitle}',
        );
        final code = t.normalizedCode;
        expect(code, isNotNull);
        final filename = t.exportFilename();
        expect(filename.startsWith('${code}_'), isTrue);
        expect(
          RegExp(code!).allMatches(filename).length,
          1,
          reason:
              'Code $code darf im Dateinamen nur exakt 1x vorkommen: $filename',
        );
      }
    },
  );
}
