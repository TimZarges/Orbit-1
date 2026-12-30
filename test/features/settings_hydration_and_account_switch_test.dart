/// Datei-Header: `test/features/settings_hydration_and_account_switch_test.dart`
/// Zweck: Regression-Tests für die reaktive Firestore-/Auth-Hydration von
/// `SettingsController` nach Browser-Reload (`Cmd + Shift + R`) sowie den sauberen
/// Reset bei Logout und Account-Wechsel (Athlet <-> Trainer im selben Browser).
/// Architektur-Einordnung: Automatisierte Unit-Test-Suite (`test/features/`).
library;

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/core/view_level/view_level_config.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/auth/providers/user_provider.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

void main() {
  test(
    'hydratisiert experienceLevel=expert nach asynchronem Reload-Stream und aktiviert showOneHzCharts',
    () async {
      final docController = StreamController<Map<String, dynamic>?>();
      addTearDown(docController.close);

      final container = ProviderContainer(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
          userDocumentProvider.overrideWith((ref) => docController.stream),
        ],
      );
      addTearDown(container.dispose);

      // Direkt nach dem Start (bevor Auth/Firestore-Stream feuert): Default advanced
      expect(
        container.read(settingsControllerProvider).experienceLevel,
        ExperienceLevel.advanced,
      );
      expect(
        container.read(activeViewLevelConfigProvider).showOneHzCharts,
        isFalse,
      );

      // Asynchrones Eintreffen des Firestore-Nutzerdokuments (nach IndexedDB-Auth-Restore)
      docController.add({
        'uid': 'athlete_expert_1',
        'role': 'ATHLETE',
        'settings': {
          'experienceLevel': 'expert',
          'mapTilesConsentGranted': true,
        },
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final settings = container.read(settingsControllerProvider);
      expect(settings.experienceLevel, ExperienceLevel.expert);
      expect(settings.mapTilesConsentGranted, isTrue);

      final viewConfig = container.read(activeViewLevelConfigProvider);
      expect(viewConfig.showOneHzCharts, isTrue);
      expect(viewConfig.showGpxPreview, isTrue);
    },
  );

  test(
    'überschreibt lokale Änderungen nicht durch verzögerte Snapshots und setzt bei Account-Wechsel sauber zurück',
    () async {
      final docController = StreamController<Map<String, dynamic>?>();
      addTearDown(docController.close);

      final container = ProviderContainer(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
          userDocumentProvider.overrideWith((ref) => docController.stream),
        ],
      );
      addTearDown(container.dispose);

      // Provider wie in der App beim Start aktivieren
      container.read(settingsControllerProvider);

      // 1. Account A (Athlet, Expert + Karten-Opt-in aktiv)
      docController.add({
        'uid': 'athlete_a',
        'role': 'ATHLETE',
        'settings': {
          'experienceLevel': 'expert',
          'mapTilesConsentGranted': true,
        },
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(settingsControllerProvider).experienceLevel,
        ExperienceLevel.expert,
      );
      expect(
        container.read(settingsControllerProvider).mapTilesConsentGranted,
        isTrue,
      );

      // 2. Lokale Änderung durch Nutzer: darf von verzögertem Snapshot nicht überschrieben werden
      container
          .read(settingsControllerProvider.notifier)
          .setExperienceLevel(ExperienceLevel.beginner);
      docController.add({
        'uid': 'athlete_a',
        'role': 'ATHLETE',
        'settings': {
          'experienceLevel': 'expert',
          'mapTilesConsentGranted': true,
        },
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(settingsControllerProvider).experienceLevel,
        ExperienceLevel.beginner,
      );

      // 3. Logout (null): vollständiger Reset inkl. DSGVO-Karten-Opt-in
      docController.add(null);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(
        container.read(settingsControllerProvider).mapTilesConsentGranted,
        isFalse,
      );
      expect(
        container.read(settingsControllerProvider).experienceLevel,
        ExperienceLevel.advanced,
      );

      // 4. Account B (Trainer im selben Browser, ohne Karten-Opt-in, Basis-Download-Modus)
      docController.add({
        'uid': 'coach_b',
        'role': 'TRAINER',
        'settings': {
          'coachMode': 'SIMPLE_DOWNLOAD',
        },
      });
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      final coachSettings = container.read(settingsControllerProvider);
      expect(coachSettings.mapTilesConsentGranted, isFalse);
      expect(coachSettings.coachMode, CoachGlobalMode.simpleDownload);

      final coachView = container.read(activeViewLevelConfigProvider);
      expect(coachView.isTrainer, isTrue);
      expect(coachView.isCoachBasicDownloadMode, isTrue);
    },
  );
}
