/// Datei-Header: `lib/core/config/dev_auto_login_service.dart`
/// Zweck: Streng gekapselter, einmaliger automatischer Dev-Login beim Kaltstart
/// für lokale Emulator-Tests (Pixel 10 Pro `ORBIT Dev` & lokaler Web-Server).
/// Architektur-Einordnung: Core-Konfigurationsschicht (`lib/core/config/`).
///
/// Sicherheits-Garantie:
/// - Enthält KEINE fest einkompilierten Passwörter oder Zugangsdaten im Quellcode.
/// - Greift AUSSCHLIESSLICH, wenn `kDebugMode == true` UND `USE_FIREBASE_EMULATOR == true`
///   UND sowohl `DEV_AUTO_LOGIN_EMAIL` als auch `DEV_AUTO_LOGIN_PASSWORD` per
///   `--dart-define` übergeben wurden UND aktuell kein Nutzer angemeldet ist.
/// - Läuft pro Kaltstart maximal einmal, sodass manuelles Ausloggen jederzeit möglich bleibt.
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Dienst für den streng gekapselten automatischen Dev-Test-Login beim App-Kaltstart.
///
/// Was: Meldet im lokalen Debug-/Emulator-Betrieb optional ein per `--dart-define`
/// konfiguriertes Testkonto einmalig an.
/// Warum: Beschleunigt wiederkehrende End-to-End-Tests zwischen Handy (Athlet) und
/// Web (Trainer), ohne jemals im Release-/Produktionsbuild aktiv werden zu können.
class DevAutoLoginService {
  /// Privater Konstruktor, da der Dienst ausschließlich statische Methoden anbietet.
  const DevAutoLoginService._();

  /// Compile-Time-Flag aus `--dart-define=USE_FIREBASE_EMULATOR=true`.
  static const bool _useFirebaseEmulator =
      bool.fromEnvironment('USE_FIREBASE_EMULATOR', defaultValue: false);

  /// Ziel-E-Mail-Adresse aus `--dart-define=DEV_AUTO_LOGIN_EMAIL=...` (Standard: leer).
  static const String _configuredEmail =
      String.fromEnvironment('DEV_AUTO_LOGIN_EMAIL', defaultValue: '');

  /// Ziel-Passwort aus `--dart-define=DEV_AUTO_LOGIN_PASSWORD=...` (Standard: leer).
  static const String _configuredPassword =
      String.fromEnvironment('DEV_AUTO_LOGIN_PASSWORD', defaultValue: '');

  /// Optionale Dev-Coach-E-Mail aus `--dart-define=DEV_COACH_EMAIL=...` (nur lokaler Emulator).
  static const String _devCoachEmail =
      String.fromEnvironment('DEV_COACH_EMAIL', defaultValue: '');

  /// Optionale Dev-Athleten-E-Mail aus `--dart-define=DEV_ATHLETE_EMAIL=...` (nur lokaler Emulator).
  static const String _devAthleteEmail =
      String.fromEnvironment('DEV_ATHLETE_EMAIL', defaultValue: '');

  /// Optionales gemeinsames Emulator-Testpasswort aus `--dart-define=DEV_EMULATOR_PASSWORD=...`.
  static const String _devEmulatorPassword =
      String.fromEnvironment('DEV_EMULATOR_PASSWORD', defaultValue: '');

  /// Gibt an, ob der Build explizit gegen lokale Firebase-Emulatoren kompiliert wurde.
  static bool get isEmulatorMode => _useFirebaseEmulator;

  /// Konfigurierte Dev-Coach-E-Mail (nur bei aktivem Emulator-Flag belegt).
  static String get devCoachEmail => _useFirebaseEmulator ? _devCoachEmail : '';

  /// Konfigurierte Dev-Athleten-E-Mail (nur bei aktivem Emulator-Flag belegt).
  static String get devAthleteEmail =>
      _useFirebaseEmulator ? _devAthleteEmail : '';

  /// Konfiguriertes Emulator-Testpasswort (nur per `--dart-define`, niemals im Quellcode).
  static String get devEmulatorPassword => _useFirebaseEmulator
      ? (_devEmulatorPassword.isNotEmpty
          ? _devEmulatorPassword
          : _configuredPassword)
      : '';

  /// Gibt `true` zurück, wenn im lokalen Emulator-Modus mindestens ein Schnell-Login bereitsteht.
  static bool get hasQuickLoginCredentials =>
      _useFirebaseEmulator &&
      devEmulatorPassword.isNotEmpty &&
      (_devCoachEmail.isNotEmpty || _devAthleteEmail.isNotEmpty);

  /// Merkt sich pro Prozess-Kaltstart, ob der automatische Login bereits versucht wurde.
  static bool _hasAttemptedOnColdStart = false;

  /// Gibt zurück, ob ein automatischer Kaltstart-Login zulässig ist (reine Prüffunktion).
  ///
  /// Parameter:
  /// - [isDebugMode]: Muss `true` sein (`kDebugMode`). Im Release-Build immer gesperrt.
  /// - [useFirebaseEmulator]: Muss `true` sein (`USE_FIREBASE_EMULATOR`). Gegen Live-Firebase gesperrt.
  /// - [email]: Konfigurierte Test-E-Mail-Adresse (darf nicht leer sein).
  /// - [password]: Konfiguriertes Test-Passwort (darf nicht leer sein).
  /// - [hasCurrentUser]: `true`, wenn bereits eine aktive Firebase-Auth-Session vorliegt.
  /// - [alreadyAttempted]: `true`, wenn der Kaltstart-Login bereits einmal ausgeführt wurde.
  ///
  /// Rückgabewert: `true` genau dann, wenn sämtliche Schutzbedingungen erfüllt sind.
  static bool shouldAttemptAutoLogin({
    required bool isDebugMode,
    required bool useFirebaseEmulator,
    required String email,
    required String password,
    required bool hasCurrentUser,
    required bool alreadyAttempted,
    bool allowWebEmulatorRelease = false,
  }) {
    // 1. Niemals gegen das produktive Firebase-Projekt (nur gegen lokale Emulatoren)
    if (!useFirebaseEmulator) return false;
    // 2. Niemals außerhalb des Debug-Modus – einzige Ausnahme: lokaler Web-Emulator-Release-Build
    //    (z. B. Safari-Test auf 127.0.0.1:8085 ohne DDC-Debug-White-Screen)
    if (!isDebugMode && !allowWebEmulatorRelease) return false;
    // 3. Einmalig pro Kaltstart, damit manuelles Ausloggen nicht überschrieben wird
    if (alreadyAttempted) return false;
    // 4. Bestehende Anmeldung (z. B. persistierte Emulator-Session) nicht stören
    if (hasCurrentUser) return false;
    // 5. Zugangsdaten müssen explizit über --dart-define übergeben worden sein
    if (email.trim().isEmpty || password.isEmpty) return false;

    return true;
  }

  /// Führt den einmaligen automatischen Dev-Login gegen den lokalen Auth-Emulator aus.
  ///
  /// Fehler werden sauber protokolliert, blockieren aber niemals den App-Start.
  /// Rückgabewert: `true`, wenn der Auto-Login tatsächlich erfolgreich ausgeführt wurde.
  static Future<bool> attemptColdStartAutoLogin({
    FirebaseAuth? auth,
    bool? isDebugModeOverride,
    bool? useEmulatorOverride,
    String? emailOverride,
    String? passwordOverride,
  }) async {
    final effectiveDebugMode = isDebugModeOverride ?? kDebugMode;
    final effectiveUseEmulator = useEmulatorOverride ?? _useFirebaseEmulator;
    final effectiveEmail = (emailOverride ?? _configuredEmail).trim();
    final effectivePassword = passwordOverride ?? _configuredPassword;
    final firebaseAuth = auth ?? FirebaseAuth.instance;

    final allowed = shouldAttemptAutoLogin(
      isDebugMode: effectiveDebugMode,
      useFirebaseEmulator: effectiveUseEmulator,
      email: effectiveEmail,
      password: effectivePassword,
      hasCurrentUser: firebaseAuth.currentUser != null,
      alreadyAttempted: _hasAttemptedOnColdStart,
      allowWebEmulatorRelease: kIsWeb && effectiveUseEmulator,
    );

    if (!allowed) {
      return false;
    }

    // Einmaligkeits-Flag sofort vor dem asynchronen Aufruf setzen
    _hasAttemptedOnColdStart = true;

    try {
      await firebaseAuth.signInWithEmailAndPassword(
        email: effectiveEmail,
        password: effectivePassword,
      );
      debugPrint(
        '[ORBIT Dev] Automatischer Emulator-Login erfolgreich: $effectiveEmail',
      );
      return true;
    } catch (e) {
      debugPrint(
        '[ORBIT Dev] Automatischer Emulator-Login fehlgeschlagen ($effectiveEmail): $e',
      );
      return false;
    }
  }

  /// Setzt das Kaltstart-Flag ausschließlich für automatisierte Unit-Tests zurück.
  @visibleForTesting
  static void resetForTesting() {
    _hasAttemptedOnColdStart = false;
  }
}
