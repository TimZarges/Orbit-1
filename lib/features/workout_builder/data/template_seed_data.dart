/// Datei-Header: `lib/features/workout_builder/data/template_seed_data.dart`
/// Zweck: Historische Kennungsliste ehemaliger generischer Starter-Seed-Vorlagen
/// (`seed_swim_01`–`seed_str_02`). Generische Dummy-Vorlagen sind deaktiviert;
/// die Workout-Datenbank zeigt ausschließlich kuratierte Einheiten aus den
/// offiziellen ORBIT-Dateien (`OrbitPdfWorkoutCatalog`, `R01`–`R41` & `L01`–`L32`)
/// sowie explizit selbst im Builder erstellte Vorlagen.
library;

import '../models/workout_template.dart';

/// Verzeichnis deaktivierter generischer Legacy-Seed-Vorlagen.
class TemplateSeedData {
  const TemplateSeedData._();

  /// Exakte Dokument-IDs der früheren 20 generischen Starter-Seeds.
  static const Set<String> legacySeedIds = {
    'seed_swim_01',
    'seed_swim_02',
    'seed_swim_03',
    'seed_swim_04',
    'seed_swim_05',
    'seed_bike_01',
    'seed_bike_02',
    'seed_bike_03',
    'seed_bike_04',
    'seed_bike_05',
    'seed_bike_06',
    'seed_run_01',
    'seed_run_02',
    'seed_run_03',
    'seed_run_04',
    'seed_run_05',
    'seed_brick_01',
    'seed_brick_02',
    'seed_str_01',
    'seed_str_02',
  };

  /// Exakte `(SPORT|Titel)`-Signaturen der früheren 20 generischen Starter-Seeds,
  /// die in älteren Versionen mit zufälligen Firestore-Auto-IDs gespeichert wurden.
  static const Set<String> legacySeedSportTitles = {
    'SWIM|CSS-Test (400m / 200m)',
    'SWIM|CSS-Schwellenserie 8x100m',
    'SWIM|Ausdauer-Pyramide 2.200m',
    'SWIM|Sprint- und Schnelligkeitsausdauer',
    'SWIM|CSS-Stufenserie Steigerung',
    'BIKE|Sweet Spot 3x10 min',
    'BIKE|Schwellenintervalle 4x4 min',
    'BIKE|Over-Under Laktat-Clearance',
    'BIKE|VO2max 30/30s Mikro-Intervalle',
    'BIKE|Grundlagenausfahrt 90 min',
    'BIKE|Kraftausdauer am Berg 4x5 min',
    'RUN|1000m Schwellenintervalle',
    'RUN|Fahrtspiel dynamisch 40 min',
    'RUN|Bergsprints Anaerob 8x30s',
    'RUN|Tempodauerlauf 30 min zügig',
    'RUN|Langer Grundlagendauerlauf 75 min',
    'BIKE|Koppeleinheit Vorbelastung Rad',
    'RUN|Koppellauf direkt nach Rad',
    'STRENGTH|Rumpfstabilität Triathlon Circuit',
    'STRENGTH|Hüft- und Beinachsen-Prehab',
  };

  /// Prüft, ob eine aus Firestore gelesene Vorlage zu den deaktivierten
  /// generischen Legacy-Seeds gehört (per ID oder exaktem Sport+Titel-Match
  /// ohne offizielles `L01`–`R41`-Kürzel).
  static bool isLegacySeedTemplate(WorkoutTemplate template) {
    final normId = template.id.trim().toLowerCase();
    if (legacySeedIds.contains(normId) ||
        normId.startsWith('seed_') ||
        legacySeedIds.any((seedId) => normId.endsWith('_$seedId'))) {
      return true;
    }
    if (template.normalizedCode == null && !template.isSystemTemplate) {
      final sig = '${template.sport.toUpperCase()}|${template.title.trim()}';
      if (legacySeedSportTitles.contains(sig)) {
        return true;
      }
    }
    return false;
  }

  /// Deaktiviert: Es werden keine generischen Dummy-Vorlagen mehr erzeugt.
  /// Kuratierte Einheiten stammen ausschließlich aus `OrbitPdfWorkoutCatalog`.
  static List<WorkoutTemplate> getInitialTemplates({
    required String currentUserId,
  }) =>
      const <WorkoutTemplate>[];
}
