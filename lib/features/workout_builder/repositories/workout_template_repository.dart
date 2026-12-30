/// Datei-Header: `lib/features/workout_builder/repositories/workout_template_repository.dart`
/// Zweck: Firestore-Repository für das Laden, Suchen, Duplizieren und Verwalten von
/// strukturierten Trainingsvorlagen (`workoutTemplates`) inklusive nahtloser Integration
/// aller **52 offiziellen ORBIT-Katalog-Einheiten (`R 01`–`R 41` & `L 01`–`L 32`)**.
/// Architektur-Einordnung: Datenhaltungsschicht (`lib/features/workout_builder/repositories/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../data/orbit_pdf_workout_catalog.dart';
import '../data/template_seed_data.dart';
import '../models/workout_template.dart';

/// Repository für das Laden, Speichern und Verwalten von Workout-Vorlagen.
class WorkoutTemplateRepository {
  /// Firestore-Instanz (optional überschreibbar für Tests).
  final FirebaseFirestore _firestore;

  /// Gibt an, ob die 52 integrierten ORBIT-PDF-Katalogvorlagen automatisch beigemischt werden.
  final bool includeSystemCatalog;

  /// Erstellt das [WorkoutTemplateRepository].
  WorkoutTemplateRepository({
    FirebaseFirestore? firestore,
    this.includeSystemCatalog = true,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  /// Referenz auf die Top-Level-Collection `workoutTemplates`.
  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection('workoutTemplates');

  /// Führt Nutzer-/Coach-Vorlagen aus Firestore dedupliziert mit dem 52er-ORBIT-Katalog zusammen
  /// und reichert bestehende Firestore-Dokumente ohne `code`-Feld sauber aus dem Katalog an.
  List<WorkoutTemplate> _mergeWithCatalog(List<WorkoutTemplate> firestoreList) {
    if (!includeSystemCatalog) return firestoreList;

    final catalogAll = OrbitPdfWorkoutCatalog.getAllTemplates();
    final catalogCodeById = <String, String>{};
    final catalogCodeBySportTitle = <String, String>{};
    for (final sys in catalogAll) {
      final sysCode = sys.normalizedCode;
      if (sysCode == null) continue;
      catalogCodeById[sys.id] = sysCode;
      final key =
          '${sys.sport.toUpperCase()}|${WorkoutTemplate.cleanDisplayTitle(sys.title).toLowerCase()}';
      catalogCodeBySportTitle[key] = sysCode;
    }

    final enrichedFirestore = <WorkoutTemplate>[];
    final existingCodes = <String>{};
    final existingIds = <String>{};
    for (final t in firestoreList) {
      existingIds.add(t.id);
      var resolvedCode = t.normalizedCode;
      resolvedCode ??= catalogCodeById[t.id];
      resolvedCode ??= catalogCodeBySportTitle[
          '${t.sport.toUpperCase()}|${WorkoutTemplate.cleanDisplayTitle(t.title).toLowerCase()}'];
      final enriched = (resolvedCode != null && t.code == null)
          ? t.copyWith(code: resolvedCode)
          : t;
      enrichedFirestore.add(enriched);
      if (resolvedCode != null) {
        existingCodes.add(resolvedCode);
      }
    }

    final catalog = catalogAll.where((sys) {
      final sysCode = sys.normalizedCode;
      if (existingIds.contains(sys.id)) return false;
      if (sysCode != null && existingCodes.contains(sysCode)) return false;
      return true;
    });

    return [...enrichedFirestore, ...catalog];
  }

  /// Parst Firestore-Vorlagen fehlertolerant, sodass ein einzelnes fehlerhaftes Dokument
  /// niemals die restlichen Vorlagen oder den 52er-ORBIT-Katalog blockiert.
  List<WorkoutTemplate> _parseDocsSafely(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    final parsed = <WorkoutTemplate>[];
    for (final doc in docs) {
      try {
        parsed.add(WorkoutTemplate.fromFirestore(doc));
      } catch (e) {
        debugPrint(
          '[WorkoutTemplateRepository] Überspringe fehlerhafte Vorlage ${doc.id}: $e',
        );
      }
    }
    return parsed;
  }

  /// Stream aller für den Nutzer relevanten Vorlagen (eigene Vorlagen, geteilte Coach-Vorlagen
  /// sowie die 52 offiziellen ORBIT-Katalog-Einheiten `R 01`–`R 41` & `L 01`–`L 32`).
  Stream<List<WorkoutTemplate>> watchTemplates({
    required String userId,
    String? coachId,
  }) async* {
    // Sofortiger lokaler Startwert mit dem 52er-Katalog, damit die Bibliothek ohne Verzögerung
    // und auch bei kurzzeitigen Firestore-Verbindungsfehlern sofort bedienbar bleibt.
    if (includeSystemCatalog) {
      yield OrbitPdfWorkoutCatalog.getAllTemplates();
    }

    try {
      await for (final snapshot in _collection
          .where('ownerId', isEqualTo: userId)
          .limit(150)
          .snapshots()) {
        final userTemplates = _parseDocsSafely(snapshot.docs);

        if (coachId != null && coachId.isNotEmpty) {
          try {
            final coachSnapshot = await _collection
                .where('ownerId', isEqualTo: coachId)
                .where('visibility', isEqualTo: 'SHARED_WITH_MY_ATHLETES')
                .limit(150)
                .get();

            final coachTemplates = _parseDocsSafely(coachSnapshot.docs);
            yield _mergeWithCatalog([...userTemplates, ...coachTemplates]);
            continue;
          } catch (e) {
            debugPrint(
              '[WorkoutTemplateRepository] Coach-Vorlagen nicht geladen: $e',
            );
          }
        }

        yield _mergeWithCatalog(userTemplates);
      }
    } catch (e) {
      debugPrint(
        '[WorkoutTemplateRepository] Firestore-Stream-Fehler, Fallback auf ORBIT-Katalog: $e',
      );
      if (includeSystemCatalog) {
        yield OrbitPdfWorkoutCatalog.getAllTemplates();
      }
    }
  }

  /// Lädt Vorlagen einmalig mit optionalen Filtern (Sportart, Kurzcode `R 14`/`L 27`, Suchbegriff, Favoriten).
  Future<List<WorkoutTemplate>> getTemplates({
    required String userId,
    String? coachId,
    String? sport,
    String? searchQuery,
    bool? onlyFavorites,
  }) async {
    final query = _collection.where('ownerId', isEqualTo: userId).limit(150);
    final snapshot = await query.get();

    var templates =
        snapshot.docs.map((doc) => WorkoutTemplate.fromFirestore(doc)).toList();

    if (coachId != null && coachId.isNotEmpty) {
      try {
        final coachSnapshot = await _collection
            .where('ownerId', isEqualTo: coachId)
            .where('visibility', isEqualTo: 'SHARED_WITH_MY_ATHLETES')
            .limit(150)
            .get();

        templates.addAll(
          coachSnapshot.docs.map((doc) => WorkoutTemplate.fromFirestore(doc)),
        );
      } catch (e) {
        debugPrint(
          '[WorkoutTemplateRepository] Coach-Vorlagen nicht geladen: $e',
        );
      }
    }

    templates = _mergeWithCatalog(templates);

    if (sport != null && sport.isNotEmpty && sport.toUpperCase() != 'ALL') {
      templates = templates
          .where((t) => t.sport.toUpperCase() == sport.toUpperCase())
          .toList();
    }

    if (onlyFavorites == true) {
      templates = templates.where((t) => t.isFavorite).toList();
    }

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      templates = filterTemplatesInMemory(templates, searchQuery: searchQuery);
    }

    return templates;
  }

  /// Schnelle In-Memory-Suche über Kurzcode (`R14` matcht `R 14`), Titel, Beschreibung, Tags und Verpflegung.
  static List<WorkoutTemplate> filterTemplatesInMemory(
    List<WorkoutTemplate> input, {
    String? sport,
    String? searchQuery,
    bool onlyFavorites = false,
    String sourceFilter = 'ALL',
    String? currentUserId,
  }) {
    var result = input;

    if (sport != null && sport.isNotEmpty && sport.toUpperCase() != 'ALL') {
      final targetSport = sport.toUpperCase();
      result =
          result.where((t) => t.sport.toUpperCase() == targetSport).toList();
    }

    if (onlyFavorites) {
      result = result.where((t) => t.isFavorite).toList();
    }

    if (sourceFilter == 'CATALOG') {
      result = result
          .where(
            (t) =>
                t.isSystemTemplate ||
                t.ownerId == OrbitPdfWorkoutCatalog.catalogOwnerId ||
                (t.code != null && t.code!.isNotEmpty),
          )
          .toList();
    } else if (sourceFilter == 'CUSTOM' && currentUserId != null) {
      result = result
          .where((t) => !t.isSystemTemplate && t.ownerId == currentUserId)
          .toList();
    }

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      final q = searchQuery.trim().toLowerCase();
      final qCompact = q.replaceAll(' ', '');
      result = result.where((t) {
        final codeLower = (t.code ?? '').toLowerCase();
        final codeCompact = codeLower.replaceAll(' ', '');
        final codeMatch = codeLower.contains(q) || codeCompact.contains(qCompact);
        final titleMatch = t.title.toLowerCase().contains(q);
        final descMatch = t.description?.toLowerCase().contains(q) ?? false;
        final tagMatch = t.tags.any(
          (tag) =>
              tag.toLowerCase().contains(q) ||
              tag.toLowerCase().replaceAll(' ', '').contains(qCompact),
        );
        final nutritionMatch =
            t.nutrition?.notes?.toLowerCase().contains(q) ?? false;
        return codeMatch ||
            titleMatch ||
            descMatch ||
            tagMatch ||
            nutritionMatch;
      }).toList();
    }

    return result;
  }

  /// Erstellt eine neue persönliche Vorlage in Firestore.
  Future<WorkoutTemplate> createTemplate(WorkoutTemplate template) async {
    final docRef = _collection.doc();
    final toSave = template.copyWith(
      id: docRef.id,
      isSystemTemplate: false,
    );
    await docRef.set(toSave.toFirestore());
    return toSave;
  }

  /// Dupliziert eine bestehende Vorlage (auch System-Katalogvorlagen) als eigene editierbare Kopie in Firestore.
  Future<WorkoutTemplate> duplicateTemplate(
    WorkoutTemplate source, {
    required String ownerId,
    String suffix = ' (Kopie)',
  }) async {
    final copy = source.copyWith(
      id: '',
      ownerId: ownerId,
      visibility: 'SHARED_WITH_MY_ATHLETES',
      title: '${source.displayTitleWithCode}$suffix',
      clearCode: true,
      isFavorite: false,
      isSystemTemplate: false,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    return createTemplate(copy);
  }

  /// Aktualisiert eine bestehende persönliche Vorlage.
  Future<void> updateTemplate(WorkoutTemplate template) async {
    await _collection.doc(template.id).update(template.toFirestore());
  }

  /// Löscht eine persönliche Vorlage.
  Future<void> deleteTemplate(String templateId) async {
    await _collection.doc(templateId).delete();
  }

  /// Schaltet den Favoritenstatus um (legt für Katalog-Vorlagen bei Bedarf ein eigenes Favoriten-Dokument an).
  Future<void> toggleFavorite(
    String templateId,
    bool currentFavorite, {
    WorkoutTemplate? template,
    String? ownerId,
  }) async {
    if (template != null && template.isSystemTemplate && ownerId != null) {
      final copy = template.copyWith(
        id: '${ownerId}_${template.id}',
        ownerId: ownerId,
        isSystemTemplate: false,
        isFavorite: !currentFavorite,
        updatedAt: DateTime.now(),
      );
      await _collection.doc(copy.id).set(copy.toFirestore());
      return;
    }
    await _collection.doc(templateId).update({
      'isFavorite': !currentFavorite,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Befüllt die Vorlagenbibliothek initial mit den Startvorlagen, falls noch keine eigenen existieren.
  Future<int> seedInitialTemplatesIfEmpty(String userId) async {
    final existing =
        await _collection.where('ownerId', isEqualTo: userId).limit(1).get();

    if (existing.docs.isNotEmpty) {
      return 0;
    }

    final seeds = TemplateSeedData.getInitialTemplates(currentUserId: userId);
    final batch = _firestore.batch();

    for (final template in seeds) {
      final docRef = _collection.doc();
      final toSave = template.copyWith(id: docRef.id);
      batch.set(docRef, toSave.toFirestore());
    }

    await batch.commit();
    return seeds.length;
  }
}
