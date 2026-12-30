/// Datei-Header: `test/features/workout_builder/curated_database_filter_test.dart`
/// Zweck: Verifiziert, dass generische Dummy-Seed-Vorlagen deaktiviert sind,
/// Legacy-`seed_*`-Dokumente sauber ausgefiltert werden und ausschließlich der
/// kuratierte Datei-Katalog (`OrbitPdfWorkoutCatalog`, `R01`–`R41` & `L01`–`L32`)
/// sowie explizit selbst erstellte Vorlagen angezeigt werden.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/workout_builder/data/orbit_pdf_workout_catalog.dart';
import 'package:orbit/features/workout_builder/data/template_seed_data.dart';
import 'package:orbit/features/workout_builder/models/workout_builder_models.dart';
import 'package:orbit/features/workout_builder/models/workout_template.dart';

void main() {
  test('TemplateSeedData liefert 0 generische Dummy-Vorlagen', () {
    expect(
      TemplateSeedData.getInitialTemplates(currentUserId: 'coach_1'),
      isEmpty,
    );
  });

  test(
    'isLegacySeedTemplate filtert alte seed_* Vorlagen aus, lässt Katalog und eigene Vorlagen passieren',
    () {
      const legacySeed = WorkoutTemplate(
        id: 'seed_bike_01',
        ownerId: 'coach_1',
        sport: 'BIKE',
        title: 'Sweet Spot 3x10 min',
        structure: WorkoutStructure(sport: 'BIKE', blocks: []),
      );
      const autoIdLegacySeed = WorkoutTemplate(
        id: 'randomFirestoreAutoId987',
        ownerId: 'uid_123',
        sport: 'SWIM',
        title: 'CSS-Test (400m / 200m)',
        structure: WorkoutStructure(sport: 'SWIM', blocks: []),
      );
      const customUserTemplate = WorkoutTemplate(
        id: 'custom_coach_tpl_42',
        ownerId: 'coach_1',
        sport: 'BIKE',
        title: 'Eigene Berg-Einheit',
        structure: WorkoutStructure(sport: 'BIKE', blocks: []),
      );
      final catalogFirst = OrbitPdfWorkoutCatalog.getAllTemplates().first;

      expect(TemplateSeedData.isLegacySeedTemplate(legacySeed), isTrue);
      expect(TemplateSeedData.isLegacySeedTemplate(autoIdLegacySeed), isTrue);
      expect(TemplateSeedData.isLegacySeedTemplate(customUserTemplate), isFalse);
      expect(TemplateSeedData.isLegacySeedTemplate(catalogFirst), isFalse);
    },
  );
}
