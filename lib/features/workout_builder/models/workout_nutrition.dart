/// Datei-Header: `lib/features/workout_builder/models/workout_nutrition.dart`
/// Zweck: Strukturiertes Ernährungs- & Verpflegungsmodell für Trainings-Vorlagen
/// (`workoutTemplates`) und geplante Trainingseinheiten (`plannedWorkouts`) in ORBIT V2.0.0 Phase 2.5.
/// Architektur-Einordnung: Modellschicht (`lib/features/workout_builder/models/`).
library;

/// Optionale Ernährungs- und Verpflegungsvorgaben für eine strukturierte Trainingseinheit.
///
/// Was: Speichert sportwissenschaftlich relevante Verpflegungsrichtwerte wie
/// Kohlenhydrataufnahme (`carbsGramsPerHour` in g/h), Flüssigkeitsmenge
/// (`fluidsMlPerHour` in ml/h) sowie freie Praxis-Notizen (`notes`, z. B. Gels,
/// Elektrolyte oder Verträglichkeitshinweise).
/// Warum: Alle Felder sind strikt optional (DSGVO-Datenminimierung) und sowohl
/// in der Coach-Vorlagenbibliothek als auch in der Athleten-Detailansicht nutzbar.
class WorkoutNutrition {
  /// Empfohlene Kohlenhydrataufnahme in Gramm pro Stunde (z. B. `60` oder `90`).
  final int? carbsGramsPerHour;

  /// Empfohlene Flüssigkeitsaufnahme in Millilitern pro Stunde (z. B. `500` oder `750`).
  final int? fluidsMlPerHour;

  /// Freie Verpflegungs- und Einnahmehinweise (z. B. „1 Gel alle 30 min, 1 Flasche Iso“).
  final String? notes;

  /// Erstellt ein unveränderliches [WorkoutNutrition]-Objekt.
  const WorkoutNutrition({
    this.carbsGramsPerHour,
    this.fluidsMlPerHour,
    this.notes,
  });

  /// Gibt `true` zurück, wenn keinerlei Verpflegungsangaben hinterlegt sind.
  bool get isEmpty =>
      (carbsGramsPerHour == null || carbsGramsPerHour! <= 0) &&
      (fluidsMlPerHour == null || fluidsMlPerHour! <= 0) &&
      (notes == null || notes!.trim().isEmpty);

  /// Gibt `true` zurück, sobald mindestens ein Ernährungs- oder Trinkhinweis vorliegt.
  bool get hasContent => !isEmpty;

  /// Erstellt eine Kopie mit gezielt aktualisierten Feldern.
  WorkoutNutrition copyWith({
    int? carbsGramsPerHour,
    int? fluidsMlPerHour,
    String? notes,
  }) {
    return WorkoutNutrition(
      carbsGramsPerHour: carbsGramsPerHour ?? this.carbsGramsPerHour,
      fluidsMlPerHour: fluidsMlPerHour ?? this.fluidsMlPerHour,
      notes: notes ?? this.notes,
    );
  }

  /// Liefert eine kompakte, zweisprachige Zusammenfassung für Karten & Detailansichten.
  String formattedSummary({required bool isEn}) {
    final parts = <String>[];
    if (carbsGramsPerHour != null && carbsGramsPerHour! > 0) {
      parts.add(
        isEn ? '$carbsGramsPerHour g/h carbs' : '$carbsGramsPerHour g/h KH',
      );
    }
    if (fluidsMlPerHour != null && fluidsMlPerHour! > 0) {
      parts.add('$fluidsMlPerHour ml/h');
    }
    if (notes != null && notes!.trim().isNotEmpty) {
      parts.add(notes!.trim());
    }
    return parts.join(' · ');
  }

  /// Konvertiert die Verpflegungsvorgaben in ein Firestore-kompatibles Map-Objekt.
  Map<String, dynamic> toMap() {
    return {
      if (carbsGramsPerHour != null && carbsGramsPerHour! > 0)
        'carbsGramsPerHour': carbsGramsPerHour,
      if (fluidsMlPerHour != null && fluidsMlPerHour! > 0)
        'fluidsMlPerHour': fluidsMlPerHour,
      if (notes != null && notes!.trim().isNotEmpty) 'notes': notes!.trim(),
    };
  }

  /// Parst ein Firestore-Feld (`nutrition`) fehlertolerant (Map oder Legacy-String).
  static WorkoutNutrition? fromDynamic(dynamic raw) {
    if (raw == null) return null;
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : WorkoutNutrition(notes: trimmed);
    }
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final carbs = (map['carbsGramsPerHour'] as num?)?.round();
      final fluids = (map['fluidsMlPerHour'] as num?)?.round();
      final notes = (map['notes'] as String?)?.trim();
      final parsed = WorkoutNutrition(
        carbsGramsPerHour: (carbs != null && carbs > 0) ? carbs : null,
        fluidsMlPerHour: (fluids != null && fluids > 0) ? fluids : null,
        notes: (notes != null && notes.isNotEmpty) ? notes : null,
      );
      return parsed.hasContent ? parsed : null;
    }
    return null;
  }
}
