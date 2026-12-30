/// Datei-Header: `lib/features/workout_builder/models/workout_template.dart`
/// Zweck: Datenmodell einer strukturierten Trainingsvorlage (`workoutTemplates/{templateId}`),
/// einschließlich offiziellem Einheits-Kurzcode (z. B. `R 01`..`R 41`, `L 01`..`L 32`),
/// Katalog-Kennzeichnung (`isSystemTemplate`) und sportartspezifischer Dauerschätzung.
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'workout_block.dart';
import 'workout_intensity.dart';
import 'workout_nutrition.dart';
import 'workout_structure.dart';

/// Repräsentiert eine Vorlage für eine strukturierte Trainingseinheit (`workoutTemplates/{templateId}`).
class WorkoutTemplate {
  /// Eindeutige ID des Vorlagendokuments.
  final String id;

  /// Optionaler offizieller Einheits-Code (z. B. `"R 14"` für Rad oder `"L 27"` für Lauf).
  final String? code;

  /// UID des Besitzers (`"orbit_catalog"` bei integrierten System-Vorlagen, sonst Athlet/Trainer).
  final String ownerId;

  /// Sichtbarkeit: `PRIVATE`, `SHARED_WITH_MY_ATHLETES`, `PUBLIC`.
  final String visibility;

  /// Sportart: `TRIATHLON`, `SWIM`, `BIKE`, `RUN`, `STRENGTH`.
  final String sport;

  /// Titel der Vorlage (z. B. `"Kraftausdauer stehend 8x1'30\""`).
  final String title;

  /// Optionale Beschreibung oder Trainingshinweise.
  final String? description;

  /// Strukturierte Intervalle (Schema v1).
  final WorkoutStructure structure;

  /// Optionale Ernährungs- und Verpflegungshinweise zur Einheit (Phase 2.5).
  final WorkoutNutrition? nutrition;

  /// Optional gespeicherte geschätzte Gesamtdauer in Sekunden (Phase 2.5).
  final int? estimatedDurationSec;

  /// Tags für Filterung und Kategorisierung (z. B. `['FatMax', 'FTP', 'VO2max']`).
  final List<String> tags;

  /// Gibt an, ob der aktuelle Nutzer diese Vorlage als Favorit markiert hat.
  final bool isFavorite;

  /// Kennzeichnet schreibgeschützte Standard-Vorlagen aus dem offiziellen ORBIT-Katalog.
  final bool isSystemTemplate;

  /// Erstellungszeitpunkt.
  final DateTime? createdAt;

  /// Letzter Aktualisierungszeitpunkt.
  final DateTime? updatedAt;

  /// Erstellt eine [WorkoutTemplate]-Instanz.
  const WorkoutTemplate({
    required this.id,
    this.code,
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
    this.isSystemTemplate = false,
    this.createdAt,
    this.updatedAt,
  });

  /// Prüft, ob die Vorlage vom Trainer mit seinen Athleten geteilt ist.
  bool get isSharedWithAthletes => visibility == 'SHARED_WITH_MY_ATHLETES';

  /// Liefert den bereinigten Anzeigenamen der Vorlage ohne `L01`–`R41`-Präfix.
  String get displayTitle => cleanDisplayTitle(title);

  /// Liefert den bereinigten Anzeigenamen für UI-Listen, Dialoge und SnackBars.
  ///
  /// Hinweis (V2.0.1): Das Kürzel (`L01`–`R41`) wird bewusst nicht mehr im
  /// UI-Titel angezeigt, sondern exakt 1× im [exportFilename] geführt.
  String get displayTitleWithCode => displayTitle;

  /// Normalisiert das optionale Vorlagen-Kürzel kompakt ohne Leerzeichen
  /// (z. B. `"R 01"` → `"R01"`, `"l 14"` → `"L14"`), inkl. Fallback-Ableitung
  /// aus Dokument-ID (`pdf_r_01`) oder historischem Titel-Präfix.
  String? get normalizedCode => resolveCode(
        code: code,
        id: id,
        rawTitle: title,
      );

  /// Normalisiert ein Kürzel (`"R 01"` → `"R01"`) oder gibt `null` zurück.
  static String? normalizeCode(String? rawCode) {
    final trimmed = rawCode?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    final compact = trimmed.toUpperCase().replaceAll(RegExp(r'\s+'), '');
    return compact.isEmpty ? null : compact;
  }

  /// Ermittelt ein normalisiertes `L01`–`R41`-Kürzel robust aus explizitem `code`,
  /// Katalog-Dokument-ID (`pdf_r_01`, `pdf_l_11`) oder historischem Titel-Präfix.
  static String? resolveCode({
    String? code,
    String? id,
    String? rawTitle,
  }) {
    final direct = normalizeCode(code);
    if (direct != null) return direct;

    // Fallback 1: Katalog-ID-Muster wie `pdf_r_01` oder `pdf_l_11`
    if (id != null && id.trim().isNotEmpty) {
      final idMatch = RegExp(
        r'(?:^|_)([rl])_?(\d{1,2})(?:$|_)',
        caseSensitive: false,
      ).firstMatch(id.trim());
      if (idMatch != null) {
        final letter = idMatch.group(1)!.toUpperCase();
        final numStr = idMatch.group(2)!.padLeft(2, '0');
        return '$letter$numStr';
      }
    }

    // Fallback 2: Historisches Präfix im gespeicherten Roh-Titel (`R 01 – ...`, `[L 11] ...`)
    if (rawTitle != null && rawTitle.trim().isNotEmpty) {
      final titleMatch = RegExp(
        r'^\s*\[?([RL])\s?(\d{1,2})\]?(?=\s|[-–—:|·]|$)',
        caseSensitive: false,
      ).firstMatch(rawTitle);
      if (titleMatch != null) {
        final letter = titleMatch.group(1)!.toUpperCase();
        final numStr = titleMatch.group(2)!.padLeft(2, '0');
        return '$letter$numStr';
      }
    }

    return null;
  }

  /// Erzeugt einen sauberen, eindeutigen Export-Dateinamen, in dem das
  /// Vorlagen-Kürzel (`L01`–`R41`) exakt **1×** klar erkennbar vorkommt
  /// (ohne Doppelungen wie `R01_R01`).
  String exportFilename({String extension = 'fit'}) {
    final cleanExt = extension.trim().replaceFirst(RegExp(r'^\.+'), '');
    final baseCleanTitle = cleanDisplayTitle(title);
    // Umlaute & Sonderzeichen dateisystemsicher normalisieren
    final slug = baseCleanTitle
        .replaceAll('Ä', 'Ae')
        .replaceAll('Ö', 'Oe')
        .replaceAll('Ü', 'Ue')
        .replaceAll('ä', 'ae')
        .replaceAll('ö', 'oe')
        .replaceAll('ü', 'ue')
        .replaceAll('ß', 'ss')
        .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    final codePrefix = normalizedCode;
    final parts = <String>[
      if (codePrefix != null) codePrefix,
      if (slug.isNotEmpty) slug,
    ];
    final stem = parts.isNotEmpty ? parts.join('_') : 'ORBIT_Workout';
    return cleanExt.isNotEmpty ? '$stem.$cleanExt' : stem;
  }

  /// Liefert die geschätzte Gesamtdauer in Sekunden (aus Feld oder sportartgerecht aus den Blöcken summiert).
  int get effectiveDurationSec {
    if (estimatedDurationSec != null && estimatedDurationSec! > 0) {
      return estimatedDurationSec!;
    }
    return estimateBlocksDurationSec(structure.blocks, sport: sport);
  }

  /// Summiert rekursiv die geschätzte Dauer aller Blöcke einer Vorlage in Sekunden.
  /// Berücksichtigt sportartspezifische Geschwindigkeiten (`SWIM` ~1:45/100m, `RUN` moduliert nach `% vVO2max`).
  static int estimateBlocksDurationSec(
    List<WorkoutBlock> blocks, {
    String sport = 'BIKE',
  }) {
    final upperSport = sport.toUpperCase();
    var total = 0;
    for (final block in blocks) {
      if (block is StepBlock) {
        if (block.target.durationSec != null && block.target.durationSec! > 0) {
          total += block.target.durationSec!;
        } else if (block.target.distanceM != null &&
            block.target.distanceM! > 0) {
          final distM = block.target.distanceM!;
          if (upperSport == 'SWIM') {
            if (block.intensity is SwimPaceIntensity) {
              final sec100 = (block.intensity as SwimPaceIntensity).secPer100m;
              total += ((distM / 100.0) * sec100).round();
            } else {
              // Realistische Schwimm-Vorschau: 1:45 min/100m (= 105 s / 100 m)
              total += ((distM / 100.0) * 105).round();
            }
          } else if (upperSport == 'RUN') {
            if (block.intensity is PaceIntensity) {
              final secKm = (block.intensity as PaceIntensity).secPerKm;
              total += ((distM / 1000.0) * secKm).round();
            } else if (block.intensity is PctVvo2maxIntensity) {
              final v = block.intensity as PctVvo2maxIntensity;
              final avgPct = ((v.low + v.high) / 2.0).clamp(45.0, 140.0);
              // Referenz vVO2max ~ 3:45/km (225s/km bei 100%); 50% -> ~5:30/km, 90% -> ~4:10/km
              final estSecPerKm =
                  (225.0 * (100.0 / avgPct)).clamp(150.0, 420.0);
              total += ((distM / 1000.0) * estSecPerKm).round();
            } else {
              // Standard Lauf-Vorschau: 4:45 min/km (= 285 s / km)
              total += ((distM / 1000.0) * 285).round();
            }
          } else {
            // Rad-Distanz-Vorschau (~30 km/h = 120 s / km)
            total += ((distM / 1000.0) * 120).round();
          }
        }
      } else if (block is RepeatBlock) {
        total +=
            block.count * estimateBlocksDurationSec(block.blocks, sport: sport);
      }
    }
    return total;
  }

  /// Entfernt historische Kurzcode-Präfixe (`R 01`, `L 14`, `[R 03]`, `R 01 – `)
  /// aus einem Workout-Titel, damit Listen-Karten, Kalender-Sidebars und
  /// geplante Einheiten stets sprechende Titel ohne kryptische Codes anzeigen.
  static String cleanDisplayTitle(String rawTitle) {
    final cleaned = rawTitle
        .replaceFirst(
          RegExp(r'^\s*(?:\[?[RL]\s?\d{1,2}\]?\s*(?:[-–—:|·]\s*)?)+'),
          '',
        )
        .trim();
    return cleaned.isNotEmpty ? cleaned : rawTitle.trim();
  }

  /// Erstellt eine Kopie der Vorlage mit gezielt aktualisierten Feldern.
  WorkoutTemplate copyWith({
    String? id,
    String? code,
    bool clearCode = false,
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
    bool? isSystemTemplate,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return WorkoutTemplate(
      id: id ?? this.id,
      code: clearCode ? null : (code ?? this.code),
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
      isSystemTemplate: isSystemTemplate ?? this.isSystemTemplate,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Konvertiert in eine Map für Firestore.
  Map<String, dynamic> toFirestore() {
    final duration = effectiveDurationSec;
    return {
      'ownerId': ownerId,
      if (code != null && code!.trim().isNotEmpty) 'code': code!.trim(),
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
      'isSystemTemplate': isSystemTemplate,
      'createdAt': createdAt != null
          ? Timestamp.fromDate(createdAt!)
          : FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Erstellt eine Vorlage aus einem Firestore-Dokument.
  factory WorkoutTemplate.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? {};
    final sportUpper = (data['sport'] as String? ?? 'BIKE').toUpperCase();
    final rawStructure = data['structure'] as Map<String, dynamic>? ?? {};
    WorkoutStructure struct;
    if (rawStructure.isNotEmpty) {
      try {
        struct = WorkoutStructure.migrateStructure(
          rawStructure.containsKey('schemaVersion')
              ? rawStructure
              : <String, dynamic>{'schemaVersion': 1, ...rawStructure},
        );
      } catch (e) {
        // Legacy- oder fehlerhafte Struktur einzelner Dokumente blockiert niemals die gesamte Bibliothek
        debugPrint(
          '[WorkoutTemplate] Struktur-Fallback für ${doc.id}: $e',
        );
        struct = WorkoutStructure(sport: sportUpper, blocks: const []);
      }
    } else {
      struct = WorkoutStructure(sport: sportUpper, blocks: const []);
    }

    final tagsList =
        (data['tags'] as List<dynamic>?)?.map((e) => e.toString()).toList() ??
            [];

    return WorkoutTemplate(
      id: doc.id,
      code: data['code'] as String?,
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
      isSystemTemplate: data['isSystemTemplate'] as bool? ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}
