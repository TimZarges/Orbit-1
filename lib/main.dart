import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'firebase_options_dev.dart';

import 'core/design/app_theme.dart';
import 'core/routing/app_router.dart';
import 'core/config/app_config.dart';
import 'core/config/app_check_service.dart';
import 'core/config/dev_auto_login_service.dart';
import 'core/config/release_config.dart';
import 'core/utils/crash_reporter.dart';
import 'l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'features/beta_feedback/widgets/beta_bug_reporter_sheet.dart';
import 'features/beta_feedback/widgets/global_floating_bug_beetle.dart';
import 'features/settings/providers/settings_provider.dart';

/// Einstiegspunkt der ORBIT-Applikation.
///
/// Initialisiert Firebase (Standard oder Emulatoren für Tests), App Check mit
/// Play Integrity, den CrashReporter (DSGVO-Opt-in) und startet die [OrbitApp].
void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );

      const useEmulators =
          bool.fromEnvironment('USE_FIREBASE_EMULATOR', defaultValue: false);
      if (useEmulators) {
        // Physisches Android-Gerät mit `adb reverse` nutzt explizit IPv4 `127.0.0.1`
        // mit `automaticHostMapping: false`, da FlutterFire sonst `127.0.0.1`/`localhost`
        // automatisch auf `10.0.2.2` (nur Android-AVD) umschreibt und auf dem Pixel 10 Pro fehlschlägt.
        const localHostString = String.fromEnvironment(
          'FIREBASE_EMULATOR_HOST',
          defaultValue: '127.0.0.1',
        );
        FirebaseFirestore.instance.useFirestoreEmulator(
          localHostString,
          8081,
          automaticHostMapping: false,
        );
        await FirebaseAuth.instance.useAuthEmulator(
          localHostString,
          9099,
          automaticHostMapping: false,
        );
        if (kIsWeb) {
          // Explizite lokale Persistence in Safari/Web für stabile Emulator-Sessions
          try {
            await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
          } catch (e) {
            debugPrint('[ORBIT Dev] Web Persistence-Hinweis: $e');
          }
        }
        await FirebaseStorage.instance.useStorageEmulator(
          localHostString,
          9199,
          automaticHostMapping: false,
        );
        FirebaseFunctions.instanceFor(region: 'europe-west3')
            .useFunctionsEmulator(
          localHostString,
          5001,
          automaticHostMapping: false,
        );
        debugPrint(
          '[ORBIT Dev] Firebase Emulatoren aktiv auf $localHostString '
          '(Auth:9099, Firestore:8081, Storage:9199, Functions:5001)',
        );
        // Streng gekapselter Dev-Auto-Login (nur Debug + Emulator + --dart-define)
        await DevAutoLoginService.attemptColdStartAutoLogin();
      } else {
        // App Check (Play Integrity / Debug Provider) nur außerhalb lokaler Emulatoren aktivieren,
        // um reCAPTCHA-/Netzwerkfehler gegen den lokalen Auth-Emulator zu verhindern.
        await AppCheckService.initialize();
      }
    }

    // Crashlytics Opt-in Guard (standardmäßig deaktiviert ohne DSGVO-Einwilligung)
    await CrashReporter.initialize(hasConsent: false);
  } catch (e) {
    debugPrint('Initialization error: $e');
  }

  runApp(
    const ProviderScope(
      child: OrbitApp(),
    ),
  );
}

/// Haupt-Widget der ORBIT-Applikation.
///
/// Konfiguriert das Dark/Light-Theme, Lokalisierung (DE/EN) und bindet den
/// [GlobalFloatingBugBeetle] über `MaterialApp.builder` auf oberster Z-Index-Ebene ein.
class OrbitApp extends ConsumerWidget {
  const OrbitApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Granulare Selektoren gemäß Effizienz-Gebot (AGENTS.md Regel 10)
    final goRouter = ref.watch(goRouterProvider);
    final themeMode = ref.watch(
      settingsControllerProvider.select((s) => s.themeMode),
    );
    final languageCode = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    // In V1.0.0 bleibt die Bugmeldung sauber in der Topbar; kein schwebender Overlay-Button.
    final isV2Enabled = ref.watch(
      releaseConfigProvider.select((cfg) => cfg.isV2Enabled),
    );

    return VersionGateWrapper(
      child: RepaintBoundary(
        key: orbitRepaintBoundaryKey,
        child: MaterialApp.router(
          title: ReleaseConfig.isDevFlavor ? 'ORBIT Dev' : 'ORBIT',
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          locale: Locale(languageCode),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [
            Locale('de', ''),
            Locale('en', ''),
          ],
          routerConfig: goRouter,
          builder: (context, child) {
            return Stack(
              children: [
                if (child != null) child,
                if (isV2Enabled) const GlobalFloatingBugBeetle(),
              ],
            );
          },
        ),
      ),
    );
  }
}
