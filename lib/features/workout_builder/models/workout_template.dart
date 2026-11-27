import 'package:cloud_firestore/cloud_firestore.dart';
import 'workout_block.dart';
import 'workout_nutrition.dart';
import 'workout_structure.dart';

/// Repräsentiert eine Vorlage für eine strukturierte Trainingseinheit (`workoutTemplates/{templateId}`).
class WorkoutTemplate {
  /// Eindeutige ID des Vorlagendokuments.
  final String id;

  /// UID des Besitzers (Athlet oder Trainer).
  final String ownerId;

  /// Sichtbarkeit: PRIVATE, SHARED_WITH_MY_ATHLETES, PUBLIC.
  final String visibility;

  /// Sportart: TRIATHLON, SWIM, BIKE, RUN, STRENGTH.
  final String sport;

  /// Titel der Vorlage (z. B. "4x4 Schwellenintervalle").
  final String title;

  /// Optionale Beschreibung oder Trainingshinweise.
  final String? description;

  /// Strukturierte Intervalle (Schema v1).
  final WorkoutStructure structure;

  /// Optionale Ernährungs- und Verpflegungshinweise zur Einheit (Phase 2.5).
  final WorkoutNutrition? nutrition;

  /// Optional gespeicherte geschätzte Gesamtdauer in Sekunden (Phase 2.5).
  final int? estimatedDurationSec;

  /// Tags für Filterung und Kategorisierung (z. B. ['Sweet Spot', 'FTP', 'Schwellenbereich']).
  final List<String> tags;

  /// Gibt an, ob der aktuelle Nutzer diese Vorlage als Favorit markiert hat.
  final bool isFavorite;

  /// Erstellungszeitpunkt.
  final DateTime? createdAt;

  /// Letzter Aktualisierungszeitpunkt.
  final DateTime? updatedAt;

  const WorkoutTemplate({
    required this.id,
    required this.ownerId,
    this.visibility = 'PRIVATE',
    required this.sport,
    required this.title,
    this.description,
    required this.structure,
    this.nutrition,
    this.estimatedDurationSec,
    this.tags = const [],
    this.isFavorite = false,
    this.createdAt,
    this.updatedAt,
  });

  /// Prüft, ob die Vorlage vom Trainer mit seinen Athleten geteilt ist.
  bool get isSharedWithAthletes => visibility == 'SHARED_WITH_MY_ATHLETES';

  /// Liefert die geschätzte Gesamtdauer in Sekunden (aus Feld oder aus den Blöcken summiert).
  int get effectiveDurationSec {
    if (estimatedDurationSec != null && estimatedDurationSec! > 0) {
      return estimatedDurationSec!;
    }
    return estimateBlocksDurationSec(structure.blocks);
  }

  /// Summiert rekursiv die geschätzte Dauer aller Blöcke einer Vorlage in Sekunden.
  static int estimateBlocksDurationSec(List<WorkoutBlock> blocks) {
    var total = 0;
    for (final block in blocks) {
      if (block is StepBlock) {
        if (block.target.durationSec != null && block.target.durationSec! > 0) {
          total += block.target.durationSec!;
        } else if (block.target.distanceM != null &&
            block.target.distanceM! > 0) {
          // Realistische Schätzung (~5:00 min/km bzw. ~1:40 min/100m als Vorschau)
          total += ((block.target.distanceM! / 1000.0) * 300).round();
        }
      } else if (block is RepeatBlock) {
        total += block.count * estimateBlocksDurationSec(block.blocks);
      }
    }
    return total;
  }

  /// Erstellt eine Kopie der Vorlage mit gezielt aktualisierten Feldern.
  WorkoutTemplate copyWith({
    String? id,
    String? ownerId,
    String? visibility,
    String? sport,
    String? title,
    String? description,
    WorkoutStructure? structure,
    WorkoutNutrition? nutrition,
    bool clearNutrition = false,
    int? estimatedDurationSec,
    List<String>? tags,
    bool? isFavorite,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return WorkoutTemplate(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      visibility: visibility ?? this.visibility,
      sport: sport ?? this.sport,
      title: title ?? this.title,
      description: description ?? this.description,
      structure: structure ?? this.structure,
      nutrition: clearNutrition ? null : (nutrition ?? this.nutrition),
      estimatedDurationSec: estimatedDurationSec ?? this.estimatedDurationSec,
      tags: tags ?? this.tags,
      isFavorite: isFavorite ?? this.isFavorite,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Konvertiert in eine Map für Firestore.
  Map<String, dynamic> toFirestore() {
    final duration = effectiveDurationSec;
    return {
      'ownerId': ownerId,
      'visibility': visibility,
      'sport': sport.toUpperCase(),
      'title': title,
      if (description != null && description!.isNotEmpty)
        'description': description,
      'structure': structure.toJson(),
      if (nutrition != null && nutrition!.hasContent)
        'nutrition': nutrition!.toMap(),
      if (duration > 0) 'estimatedDurationSec': duration,
      'tags': tags,
      'isFavorite': isFavorite,
      'createdAt': createdAt != null
          ? Timestamp.fromDate(createdAt!)
          : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Erstellt eine Vorlage aus einem Firestore-Dokument.
  factory WorkoutTemplate.fromFirestore(
      DocumentSnapshot<Map<String, dynamic>> doc,) {
    final data = doc.data() ?? {};
    final rawStructure = data['structure'] as Map<String, dynamic>? ?? {};
    final struct = rawStructure.isNotEmpty
        ? WorkoutStructure.migrateStructure(rawStructure)
        : WorkoutStructure(
            sport: data['sport'] as String? ?? 'BIKE', blocks: const [],);

    final tagsList =
        (data['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
            [];

    return WorkoutTemplate(
      id: doc.id,
      ownerId: data['ownerId'] as String? ?? '',
      visibility: data['visibility'] as String? ?? 'PRIVATE',
      sport: (data['sport'] as String? ?? 'BIKE').toUpperCase(),
      title: data['title'] as String? ?? 'Unbenannte Vorlage',
      description: data['description'] as String?,
      structure: struct,
      nutrition: WorkoutNutrition.fromDynamic(data['nutrition']),
      estimatedDurationSec: (data['estimatedDurationSec'] as num?)?.round(),
      tags: tagsList,
      isFavorite: data['isFavorite'] as bool? ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
