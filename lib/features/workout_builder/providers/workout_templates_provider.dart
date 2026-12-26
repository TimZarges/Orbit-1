/// Datei-Header: `lib/features/workout_builder/providers/workout_templates_provider.dart`
/// Zweck: Reaktiver Riverpod-StreamProvider für die Workout-Datenbank (eigene Vorlagen,
/// geteilte Trainer-Vorlagen und alle 52 offiziellen ORBIT-Katalog-Einheiten).
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../data/orbit_pdf_workout_catalog.dart';
import '../models/workout_template.dart';
import '../repositories/workout_template_repository.dart';

/// Provider für das [WorkoutTemplateRepository].
final workoutTemplateRepositoryProvider =
    Provider<WorkoutTemplateRepository>((ref) {
  return WorkoutTemplateRepository();
});

/// Reaktiver StreamProvider für alle verfügbaren Workout-Vorlagen des aktuellen Nutzers.
/// Fällt ohne initialisiertes Firebase (z. B. in reinen Widget-Tests) direkt auf den
/// 52er-ORBIT-Standardkatalog zurück.
final workoutTemplatesProvider = StreamProvider<List<WorkoutTemplate>>((ref) {
  if (Firebase.apps.isEmpty) {
    return Stream.value(OrbitPdfWorkoutCatalog.getAllTemplates());
  }
  final authUser = ref.watch(authStateChangesProvider).valueOrNull ??
      FirebaseAuth.instance.currentUser;
  if (authUser == null) {
    return Stream.value(OrbitPdfWorkoutCatalog.getAllTemplates());
  }
  final userDoc = ref.watch(userDocumentProvider).valueOrNull;
  final coachId = userDoc?['coachId'] as String?;
  final repo = ref.watch(workoutTemplateRepositoryProvider);
  return repo.watchTemplates(userId: authUser.uid, coachId: coachId);
});
