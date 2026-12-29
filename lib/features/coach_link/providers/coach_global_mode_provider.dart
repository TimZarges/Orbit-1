import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/coach_global_mode.dart';

/// Zentraler Provider für den globalen Ansichtsmodus des Coaches (Single Source of Truth).
///
/// Leitet sich reaktiv aus `settingsControllerProvider.select((s) => s.coachMode)` ab,
/// sodass Änderungen im Profil, im Trainer-Dashboard und aus Firestore immer 100 %
/// synchron über dieselbe Quelle laufen und sich niemals gegenseitig überschreiben.
final coachGlobalModeProvider = StateProvider<CoachGlobalMode>((ref) {
  return ref.watch(settingsControllerProvider.select((s) => s.coachMode));
});
