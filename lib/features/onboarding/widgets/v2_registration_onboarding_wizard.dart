/// Datei-Header: `lib/features/onboarding/widgets/v2_registration_onboarding_wizard.dart`
/// Zweck: Moderner, schlanker 3-Schritte-Registrierungs- & Onboarding-Assistent
/// für ORBIT V2.0.2+ im strikten Option-A+ Designsystem (Light=Navy `#001F47`,
/// Dark=Volt `#CDFB17`, 3 Radii `10`/`16`/`999`, `0` Card-Shadows, `fontSize >= 11.5`).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/onboarding/widgets/`),
/// verdrahtet autoritativ mit `setInitialRole` (`europe-west3`), `ViewLevelConfig`,
/// unveränderlichen Art.-9-DSGVO-Einwilligungen und leerer initialer Verfügbarkeit
/// (Vorbereitung Track 6.6).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/metrics/term_resolver.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/services/auth_guard_service.dart';
import '../../auth/widgets/password_criteria_checklist.dart';
import '../../coach_link/models/coach_global_mode.dart';
import '../../legal/widgets/legal_documents_sheet.dart';
import '../../profile/models/athlete_training_context.dart';
import '../../settings/providers/settings_provider.dart';

/// Unveränderliches Ergebnismodell des V2.0.2-Registrierungs- & Onboarding-Flows.
class V2RegistrationSubmission {
  /// E-Mail-Adresse des Kontos.
  final String email;

  /// Gewählte Rolle (`ATHLETE` oder `TRAINER`).
  final String role;

  /// Start-Ansichtslevel für Athleten aus [ViewLevelConfig].
  final ExperienceLevel athleteLevel;

  /// Start-Ansichtsmodus für Coaches aus [ViewLevelConfig].
  final CoachGlobalMode coachMode;

  /// Optionaler Anzeigename (darf übersprungen werden).
  final String displayName;

  /// Optionaler Wohnort (Stadt).
  final String homeCity;

  /// Optionale strukturierte Postleitzahl (`postalCode`).
  final String homePostalCode;

  /// Strukturierter ISO-3166-1 alpha-2 Ländercode (`DE`, `AT`, `CH`, …).
  final String homeCountryCode;

  /// Explizite Zustimmung zu AGB, Datenschutz & Art.-9-Gesundheitsdaten.
  final bool gdprAndTermsAccepted;

  /// Initialer Trainingskontext — enthält zwingend eine leere `weeklyAvailability`
  /// (keine Vorauswahl für Track 6.6).
  final AthleteTrainingContext initialTrainingContext;

  /// Erstellt eine [V2RegistrationSubmission].
  const V2RegistrationSubmission({
    required this.email,
    required this.role,
    required this.athleteLevel,
    required this.coachMode,
    required this.displayName,
    required this.homeCity,
    required this.homePostalCode,
    required this.homeCountryCode,
    required this.gdprAndTermsAccepted,
    required this.initialTrainingContext,
  });
}

/// Schlanker 3-Schritte-Registrierungs- & Onboarding-Assistent (Option A+).
///
/// Schritt 1: Konto & Rechtliches (E-Mail, Passwort mit Stärke-Check, AGB/Datenschutz/Art. 9).
/// Schritt 2: Rolle (Athlet vs. Coach) & Start-Ansichtslevel aus `ViewLevelConfig`.
/// Schritt 3: Optionale, überspringbare Basis-Angaben (Name + PLZ/ISO-Land; leere Verfügbarkeit).
class V2RegistrationOnboardingWizard extends ConsumerStatefulWidget {
  /// Optionaler Test-Callback, der den Backend-Abschluss deterministisch abfängt.
  final Future<void> Function(V2RegistrationSubmission submission)?
      onSubmitOverride;

  /// Optionales Flag für Tests, ob bereits ein Firebase-Auth-Konto angemeldet ist.
  final bool? isAlreadySignedInOverride;

  /// Erstellt den [V2RegistrationOnboardingWizard].
  const V2RegistrationOnboardingWizard({
    super.key,
    this.onSubmitOverride,
    this.isAlreadySignedInOverride,
  });

  @override
  ConsumerState<V2RegistrationOnboardingWizard> createState() =>
      _V2RegistrationOnboardingWizardState();
}

class _V2RegistrationOnboardingWizardState
    extends ConsumerState<V2RegistrationOnboardingWizard> {
  static const List<String> _supportedCountries = [
    'DE',
    'AT',
    'CH',
    'ES',
    'IT',
    'FR',
    'NL',
    'BE',
    'LU',
    'GB',
    'US',
  ];

  int _step = 0;
  bool _isSubmitting = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  String? _errorMessage;

  // Schritt 1: Konto & Rechtliches
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();
  bool _gdprConsent = false;

  // Schritt 2: Rolle & Ansichts-Level
  String _role = 'ATHLETE';
  ExperienceLevel _athleteLevel = ExperienceLevel.beginner;
  CoachGlobalMode _coachMode = CoachGlobalMode.simpleDownload;

  // Schritt 3: Optionale Basis-Angaben (überspringbar)
  final _nameCtrl = TextEditingController();
  final _homePostalCodeCtrl = TextEditingController();
  final _homeCityCtrl = TextEditingController();
  String _homeCountryCode = 'DE';

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _nameCtrl.dispose();
    _homePostalCodeCtrl.dispose();
    _homeCityCtrl.dispose();
    super.dispose();
  }

  /// Prüft sicher, ob bereits ein Firebase-Auth-Nutzer angemeldet ist.
  bool get _isAlreadySignedIn {
    if (widget.isAlreadySignedInOverride != null) {
      return widget.isAlreadySignedInOverride!;
    }
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  /// Validiert Schritt 1 (E-Mail, Passwortstärke & explizite Art.-9-Einwilligung).
  bool _validateStep1({required bool isEn}) {
    if (!_isAlreadySignedIn) {
      final email = _emailCtrl.text.trim();
      final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
      if (!emailRegex.hasMatch(email)) {
        setState(() {
          _errorMessage = isEn
              ? 'Please enter a valid email address.'
              : 'Bitte gib eine gültige E-Mail-Adresse ein.';
        });
        return false;
      }
      if (!PasswordCriteriaChecklist.isPasswordValid(
        _passwordCtrl.text,
        _confirmPasswordCtrl.text,
      )) {
        setState(() {
          _errorMessage = isEn
              ? 'Please meet all password requirements and confirm your password.'
              : 'Bitte erfülle alle Passwort-Kriterien und bestätige dein Passwort.';
        });
        return false;
      }
    }
    if (!_gdprConsent) {
      setState(() {
        _errorMessage = isEn
            ? 'Please accept the Terms, Privacy Policy, and Art. 9 GDPR health data consent.'
            : 'Bitte bestätige AGB, Datenschutzerklärung und die ausdrückliche Art.-9-DSGVO-Einwilligung.';
      });
      return false;
    }
    setState(() => _errorMessage = null);
    return true;
  }

  /// Übersetzt Firebase-Auth-/Functions-/Firestore-Fehler verständlich in DE/EN.
  String _localizeError(Object error, {required bool isEn}) {
    if (error is FirebaseAuthException) {
      switch (error.code) {
        case 'email-already-in-use':
          return isEn
              ? 'An account with this email already exists. Please sign in instead.'
              : 'Für diese E-Mail existiert bereits ein Konto. Bitte melde dich stattdessen an.';
        case 'invalid-email':
          return isEn
              ? 'The email address is invalid.'
              : 'Die E-Mail-Adresse ist ungültig.';
        case 'weak-password':
          return isEn
              ? 'The password is too weak. Please choose a stronger password.'
              : 'Das Passwort ist zu schwach. Bitte wähle ein stärkeres Passwort.';
        case 'network-request-failed':
          return isEn
              ? 'No network connection. Please check your internet and retry.'
              : 'Keine Netzwerkverbindung. Bitte prüfe deine Verbindung und versuche es erneut.';
      }
    }
    if (error is FirebaseFunctionsException) {
      if (error.code == 'unauthenticated') {
        return isEn
            ? 'Session expired. Please sign in again.'
            : 'Sitzung abgelaufen. Bitte melde dich erneut an.';
      }
      if (error.code == 'permission-denied') {
        return isEn
            ? 'Access denied while saving your profile. Please retry.'
            : 'Zugriff beim Speichern des Profils verweigert. Bitte versuche es erneut.';
      }
      if (error.code == 'unavailable') {
        return isEn
            ? 'ORBIT server temporarily unreachable. Please retry in a moment.'
            : 'ORBIT-Server kurzzeitig nicht erreichbar. Bitte gleich erneut versuchen.';
      }
    }
    if (error is FirebaseException && error.code == 'permission-denied') {
      return isEn
          ? 'Permission denied while saving profile data.'
          : 'Keine Berechtigung zum Speichern der Profildaten.';
    }
    return isEn
        ? 'Registration could not be completed. Please try again.'
        : 'Registrierung konnte nicht abgeschlossen werden. Bitte versuche es erneut.';
  }

  /// Baut die strukturierte [V2RegistrationSubmission] mit leerer Verfügbarkeit.
  V2RegistrationSubmission _buildSubmission({required bool skippedOptional}) {
    final name = skippedOptional ? '' : _nameCtrl.text.trim();
    final postalCode = skippedOptional ? '' : _homePostalCodeCtrl.text.trim();
    final city = skippedOptional ? '' : _homeCityCtrl.text.trim();
    final country = TrainingLocationInfo.normalizeCountryCode(_homeCountryCode);

    // WICHTIG (Track 6.6): Niemals Trainings-Verfügbarkeiten vorausfüllen!
    final initialContext = AthleteTrainingContext(
      weeklyAvailability: const {},
      homeLocation: TrainingLocationInfo(
        city: city,
        postalCode: postalCode,
        countryCode: country,
      ),
    );

    return V2RegistrationSubmission(
      email: _emailCtrl.text.trim().toLowerCase(),
      role: _role,
      athleteLevel: _athleteLevel,
      coachMode: _coachMode,
      displayName: name,
      homeCity: city,
      homePostalCode: postalCode,
      homeCountryCode: country,
      gdprAndTermsAccepted: _gdprConsent,
      initialTrainingContext: initialContext,
    );
  }

  /// Führt den vollständigen Registrierungs- & Onboarding-Abschluss aus.
  Future<void> _completeRegistration({required bool skippedOptional}) async {
    final lang = ref.read(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    if (!_validateStep1(isEn: isEn)) {
      setState(() => _step = 0);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    final submission = _buildSubmission(skippedOptional: skippedOptional);
    // Blockiert zwischenzeitliche GoRouter-Redirects bis setInitialRole abgeschlossen ist
    ref.read(registrationInProgressProvider.notifier).state = true;

    try {
      if (widget.onSubmitOverride != null) {
        await widget.onSubmitOverride!(submission);
        if (mounted) {
          setState(() => _isSubmitting = false);
        }
        return;
      }

      // 1. Firebase-Auth-Konto erstellen (Verifizierungs-Mail läuft parallel zu setInitialRole)
      if (FirebaseAuth.instance.currentUser == null) {
        await ref.read(authServiceProvider).signUpWithEmail(
              submission.email,
              _passwordCtrl.text.trim(),
              triggerVerificationEmail: false,
            );
      }

      final activeUser = FirebaseAuth.instance.currentUser;
      final Future<void> verificationFuture =
          (activeUser != null && !activeUser.emailVerified)
              ? AuthGuardService.triggerVerificationEmailSafely(activeUser)
              : Future<void>.value();

      final uid = activeUser?.uid;
      final effectiveName = submission.displayName.isNotEmpty
          ? submission.displayName
          : (submission.role == 'TRAINER' ? 'ORBIT Coach' : 'ORBIT Athlet');
      final nameParts = effectiveName.split(RegExp(r'\s+'));
      final firstName = nameParts.first;
      final lastName =
          nameParts.length > 1 ? nameParts.sublist(1).join(' ') : '';
      final currentSettings = ref.read(settingsControllerProvider);

      final profilePayload = <String, dynamic>{
        'displayName': effectiveName,
        'firstName': firstName,
        if (lastName.isNotEmpty) 'lastName': lastName,
        'countryCode': submission.homeCountryCode,
        'experienceLevel': submission.athleteLevel.name.toUpperCase(),
        'trainingContext': submission.initialTrainingContext.toMap(),
      };

      final settingsPayload = <String, dynamic>{
        'language': currentSettings.languageCode,
        'countryCode': submission.homeCountryCode,
        'themeMode': currentSettings.themeMode.name,
        'units': 'metric',
        'experienceLevel': submission.athleteLevel.name,
        if (submission.role == 'TRAINER')
          'coachMode': submission.coachMode.name,
      };

      // 2. Autoritatives serverseitiges Setup (parallel zur Bestätigungs-Mail)
      try {
        await Future.wait<void>([
          verificationFuture,
          FirebaseFunctions.instanceFor(region: 'europe-west3')
              .httpsCallable('setInitialRole')
              .call({
            'role': submission.role,
            'profile': profilePayload,
            'settings': settingsPayload,
            'consents': {
              'healthData': {
                'at': DateTime.now().toUtc().toIso8601String(),
                'version': 'v2.0',
              },
              'privacyVersion': 'v2.0',
              'termsVersion': 'v2.0',
            },
          }).then((_) {}),
        ]);
      } on FirebaseFunctionsException catch (e) {
        if (e.code != 'already-exists') {
          rethrow;
        }
        // Falls Rolle bereits gesetzt war: nur erlaubte Profil-/Settings-Felder aktualisieren
        if (uid != null) {
          await FirebaseFirestore.instance.collection('users').doc(uid).set(
            {
              'onboardingCompleted': true,
              'profile': profilePayload,
              'settings': settingsPayload,
            },
            SetOptions(merge: true),
          );
        }
      }

      // 3. Lokale App-Einstellungen synchronisieren
      final settingsNotifier = ref.read(settingsControllerProvider.notifier);
      settingsNotifier.setExperienceLevel(submission.athleteLevel);
      settingsNotifier.setCountryCode(submission.homeCountryCode);
      if (submission.role == 'TRAINER') {
        settingsNotifier.setCoachMode(submission.coachMode);
      }

      // Sperre freigeben und genau 1× direkt zum Ziel-Screen wechseln
      ref.read(registrationInProgressProvider.notifier).state = false;
      if (!mounted) return;
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (refreshedUser != null &&
          !AuthGuardService.canAccessApp(refreshedUser)) {
        context.go('/verify-email');
      } else {
        context.go('/');
      }
    } catch (e) {
      ref.read(registrationInProgressProvider.notifier).state = false;
      if (mounted) {
        setState(() {
          _errorMessage = _localizeError(e, isEn: isEn);
          _isSubmitting = false;
        });
      }
    } finally {
      if (ref.read(registrationInProgressProvider)) {
        ref.read(registrationInProgressProvider.notifier).state = false;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final pageBg = Theme.of(context).scaffoldBackgroundColor;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final errorColor = AppColors.statusError(isDark: isDark);

    final stepTitles = isEn
        ? const [
            'Account & Legal',
            'Role & View Level',
            'Optional Basics',
          ]
        : const [
            'Konto & Rechtliches',
            'Rolle & Ansichts-Level',
            'Optionale Basis-Angaben',
          ];

    return Scaffold(
      key: const Key('v2_registration_onboarding_scaffold'),
      backgroundColor: pageBg,
      appBar: AppBar(
        backgroundColor: cardBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: _step > 0
            ? IconButton(
                key: const Key('v2_reg_back_button'),
                icon: Icon(Icons.arrow_back, color: primaryText),
                onPressed: _isSubmitting
                    ? null
                    : () => setState(() {
                          _step -= 1;
                          _errorMessage = null;
                        }),
              )
            : null,
        title: Row(
          children: [
            SvgPicture.asset(
              isDark
                  ? 'assets/brand/orbit-mark-dark-volt.svg'
                  : 'assets/brand/orbit-mark-badge-light.svg',
              width: 26,
              height: 26,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isEn ? 'Create ORBIT Account' : 'ORBIT Konto erstellen',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.title.copyWith(
                  fontSize: 16,
                  color: primaryText,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('v2_reg_lang_toggle'),
            onPressed: () {
              ref
                  .read(settingsControllerProvider.notifier)
                  .setLanguage(isEn ? 'de' : 'en');
            },
            child: Text(
              isEn ? 'DE' : 'EN',
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
          TextButton(
            key: const Key('v2_reg_login_shortcut'),
            onPressed: () => context.go('/login'),
            child: Text(
              isEn ? 'Sign In' : 'Anmelden',
              style: TextStyle(
                color: accent,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Schritt-Fortschritt (3 klare Balken)
                    Row(
                      children: [
                        for (int i = 0; i < 3; i++) ...[
                          Expanded(
                            child: Container(
                              height: 4,
                              decoration: BoxDecoration(
                                color: i <= _step ? accent : borderColor,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                          if (i < 2) const SizedBox(width: 6),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isEn
                          ? 'Step ${_step + 1} of 3 · ${stepTitles[_step]}'
                          : 'Schritt ${_step + 1} von 3 · ${stepTitles[_step]}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      stepTitles[_step],
                      style: AppTypography.headline.copyWith(
                        fontSize: 21,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Aktiver Schritt-Inhalt
                    if (_step == 0)
                      _buildStep1AccountAndLegal(
                        isEn: isEn,
                        isDark: isDark,
                        accent: accent,
                        subtleBg: subtleBg,
                        borderColor: borderColor,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      )
                    else if (_step == 1)
                      _buildStep2RoleAndViewLevel(
                        isEn: isEn,
                        isDark: isDark,
                        accent: accent,
                        onAccent: onAccent,
                        subtleBg: subtleBg,
                        borderColor: borderColor,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      )
                    else
                      _buildStep3OptionalBasics(
                        isEn: isEn,
                        subtleBg: subtleBg,
                        borderColor: borderColor,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),

                    // Fehler-Banner (niemals stummes catch!)
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        key: const Key('v2_reg_error_banner'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: errorColor.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: errorColor),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.error_outline,
                              size: 18,
                              color: errorColor,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _errorMessage!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: primaryText,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 20),

                    // Primäre & optionale Schritt-Aktionen
                    if (_step < 2)
                      SizedBox(
                        height: 48,
                        child: ElevatedButton(
                          key: const Key('v2_reg_next_button'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: onAccent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: _isSubmitting
                              ? null
                              : () {
                                  if (_step == 0 &&
                                      !_validateStep1(isEn: isEn)) {
                                    return;
                                  }
                                  setState(() {
                                    _step += 1;
                                    _errorMessage = null;
                                  });
                                },
                          child: Text(
                            isEn ? 'Continue' : 'Weiter',
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      )
                    else
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              key: const Key('v2_reg_finish_btn'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: onAccent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _isSubmitting
                                  ? null
                                  : () => _completeRegistration(
                                        skippedOptional: false,
                                      ),
                              child: _isSubmitting
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: onAccent,
                                      ),
                                    )
                                  : Text(
                                      isEn
                                          ? 'Create Account'
                                          : 'Konto erstellen',
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              key: const Key('v2_reg_skip_finish_btn'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: primaryText,
                                side: BorderSide(color: borderColor),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              onPressed: _isSubmitting
                                  ? null
                                  : () => _completeRegistration(
                                        skippedOptional: true,
                                      ),
                              child: Text(
                                isEn
                                    ? 'Skip & Create Account'
                                    : 'Überspringen & Konto erstellen',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Schritt 1: E-Mail, Passwort inkl. Kriterien-Checkliste & rechtliche Einwilligung.
  Widget _buildStep1AccountAndLegal({
    required bool isEn,
    required bool isDark,
    required Color accent,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final lang = isEn ? 'en' : 'de';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_isAlreadySignedIn) ...[
          TextField(
            key: const Key('v2_reg_email_field'),
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: InputDecoration(
              labelText: isEn ? 'Email address' : 'E-Mail-Adresse',
              prefixIcon: const Icon(Icons.email_outlined, size: 18),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('v2_reg_password_field'),
            controller: _passwordCtrl,
            obscureText: _obscurePassword,
            onChanged: (_) => setState(() {}),
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: isEn ? 'Password' : 'Passwort',
              prefixIcon: const Icon(Icons.lock_outline, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('v2_reg_confirm_password_field'),
            controller: _confirmPasswordCtrl,
            obscureText: _obscureConfirm,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: isEn ? 'Confirm password' : 'Passwort bestätigen',
              prefixIcon: const Icon(Icons.lock_outline, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscureConfirm
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
                onPressed: () =>
                    setState(() => _obscureConfirm = !_obscureConfirm),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: PasswordCriteriaChecklist(
              password: _passwordCtrl.text,
              confirmPassword: _confirmPasswordCtrl.text,
              languageCode: lang,
            ),
          ),
          const SizedBox(height: 14),
        ],

        // Rechtliche Dokumente & explizite Art.-9-Einwilligung (nicht vorangekreuzt)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    key: const Key('v2_reg_consent_checkbox'),
                    value: _gdprConsent,
                    activeColor: accent,
                    onChanged: (v) => setState(() => _gdprConsent = v ?? false),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        isEn
                            ? 'I accept the Terms and Privacy Policy and explicitly consent to the processing of my endurance training and health data (revocable at any time, hosted securely in Germany).'
                            : 'Ich akzeptiere die Nutzungsbedingungen und Datenschutzerklärung und willige ausdrücklich in die Verarbeitung meiner Trainings- und Gesundheitsdaten ein (jederzeit widerrufbar, sicherer Serverstandort Deutschland).',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.4,
                          color: primaryText,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  TextButton.icon(
                    key: const Key('v2_reg_privacy_link'),
                    onPressed: () => LegalDocumentsSheet.show(
                      context,
                      initialTab: LegalDocumentTab.privacy,
                      lang: lang,
                    ),
                    icon: Icon(
                      Icons.privacy_tip_outlined,
                      size: 15,
                      color: accent,
                    ),
                    label: Text(
                      isEn ? 'Privacy & Terms' : 'Datenschutz & AGB',
                      style: TextStyle(fontSize: 12, color: accent),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('v2_reg_imprint_link'),
                    onPressed: () => LegalDocumentsSheet.show(
                      context,
                      initialTab: LegalDocumentTab.imprint,
                      lang: lang,
                    ),
                    icon: Icon(Icons.gavel_outlined, size: 15, color: accent),
                    label: Text(
                      isEn ? 'Legal Notice' : 'Impressum',
                      style: TextStyle(fontSize: 12, color: accent),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Schritt 2: Rollenwahl (Athlet vs. Coach) & Start-Ansichtslevel (`ViewLevelConfig`).
  Widget _buildStep2RoleAndViewLevel({
    required bool isEn,
    required bool isDark,
    required Color accent,
    required Color onAccent,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isEn ? 'How do you use ORBIT?' : 'Wie nutzt du ORBIT?',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: _SelectableOptionCard(
                key: const Key('v2_reg_role_athlete'),
                selected: _role == 'ATHLETE',
                icon: Icons.directions_run_rounded,
                title: isEn ? 'Athlete' : 'Athlet',
                subtitle: isEn
                    ? 'Plan, track & analyze your own training.'
                    : 'Eigenes Training planen, auswerten & teilen.',
                accent: accent,
                subtleBg: subtleBg,
                borderColor: borderColor,
                primaryText: primaryText,
                secondaryText: secondaryText,
                onTap: () => setState(() => _role = 'ATHLETE'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SelectableOptionCard(
                key: const Key('v2_reg_role_coach'),
                selected: _role == 'TRAINER',
                icon: Icons.groups_outlined,
                title: isEn ? 'Coach' : 'Coach',
                subtitle: isEn
                    ? 'Manage athletes, plans, chat & analysis.'
                    : 'Athleten betreuen, planen, chatten & auswerten.',
                accent: accent,
                subtleBg: subtleBg,
                borderColor: borderColor,
                primaryText: primaryText,
                secondaryText: secondaryText,
                onTap: () => setState(() => _role = 'TRAINER'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          _role == 'TRAINER'
              ? (isEn
                  ? 'Choose your Coach view mode (changeable anytime)'
                  : 'Wähle deinen Coach-Modus (jederzeit änderbar)')
              : (isEn
                  ? 'Choose your starting view level (changeable anytime)'
                  : 'Wähle dein Start-Ansichtslevel (jederzeit änderbar)'),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
        const SizedBox(height: 8),
        if (_role == 'ATHLETE') ...[
          _SelectableOptionCard(
            key: const Key('v2_reg_level_beginner'),
            selected: _athleteLevel == ExperienceLevel.beginner,
            icon: Icons.spa_outlined,
            title: isEn ? 'Basic' : 'Basis',
            subtitle: isEn
                ? 'Calm daily focus with today\'s session, form traffic light, pace/HR and chat — no jargon.'
                : 'Ruhige Alltagssicht mit heutiger Einheit, Form-Ampel, Tempo/Puls und Chat — ohne Fachjargon.',
            accent: accent,
            subtleBg: subtleBg,
            borderColor: borderColor,
            primaryText: primaryText,
            secondaryText: secondaryText,
            onTap: () =>
                setState(() => _athleteLevel = ExperienceLevel.beginner),
          ),
          const SizedBox(height: 8),
          _SelectableOptionCard(
            key: const Key('v2_reg_level_advanced'),
            selected: _athleteLevel == ExperienceLevel.advanced,
            icon: Icons.insights_outlined,
            title: isEn ? 'Advanced' : 'Fortgeschritten',
            subtitle: isEn
                ? 'Adds weekly load trends, lap/interval blocks, zone distribution and threshold overview.'
                : 'Zusätzlich Wochenbelastung, Runden-Blöcke, Zonen-Verteilung und Schwellen-Überblick.',
            accent: accent,
            subtleBg: subtleBg,
            borderColor: borderColor,
            primaryText: primaryText,
            secondaryText: secondaryText,
            onTap: () =>
                setState(() => _athleteLevel = ExperienceLevel.advanced),
          ),
          const SizedBox(height: 8),
          _SelectableOptionCard(
            key: const Key('v2_reg_level_expert'),
            selected: _athleteLevel == ExperienceLevel.expert,
            icon: Icons.science_outlined,
            title: isEn ? 'Expert' : 'Experte',
            subtitle: isEn
                ? 'Full 1-Hz telemetry, expandable formula breakdowns, data quality transparency and diagnostics.'
                : 'Volle 1-Hz-Telemetrie, aufklappbare Rechenwege, Datenqualität und Leistungsdiagnostik.',
            accent: accent,
            subtleBg: subtleBg,
            borderColor: borderColor,
            primaryText: primaryText,
            secondaryText: secondaryText,
            onTap: () => setState(() => _athleteLevel = ExperienceLevel.expert),
          ),
        ] else ...[
          _SelectableOptionCard(
            key: const Key('v2_reg_coach_mode_basic'),
            selected: _coachMode == CoachGlobalMode.simpleDownload,
            icon: Icons.download_outlined,
            title: isEn ? 'Basic & Download' : 'Basis & Download',
            subtitle: isEn
                ? 'Focus on workout planning, 1:1 chat and direct original .FIT file downloads.'
                : 'Fokus auf Trainingsplanung, 1:1-Chat und direkten .FIT-Originaldatei-Download.',
            accent: accent,
            subtleBg: subtleBg,
            borderColor: borderColor,
            primaryText: primaryText,
            secondaryText: secondaryText,
            onTap: () =>
                setState(() => _coachMode = CoachGlobalMode.simpleDownload),
          ),
          const SizedBox(height: 8),
          _SelectableOptionCard(
            key: const Key('v2_reg_coach_mode_full'),
            selected: _coachMode == CoachGlobalMode.fullAnalysis,
            icon: Icons.analytics_outlined,
            title: isEn ? 'Full Analysis' : 'Vollanalyse',
            subtitle: isEn
                ? 'Complete 1-Hz telemetry, zones, lap blocks and load trends for all connected athletes.'
                : 'Komplette 1-Hz-Auswertung, Zonen, Runden-Blöcke und Belastungstrends für alle Athleten.',
            accent: accent,
            subtleBg: subtleBg,
            borderColor: borderColor,
            primaryText: primaryText,
            secondaryText: secondaryText,
            onTap: () =>
                setState(() => _coachMode = CoachGlobalMode.fullAnalysis),
          ),
        ],
      ],
    );
  }

  /// Schritt 3: Optionale, überspringbare Basis-Angaben (Name + PLZ/ISO-Land).
  /// Trainings-Verfügbarkeiten bleiben bewusst leer (Track 6.6).
  Widget _buildStep3OptionalBasics({
    required bool isEn,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          isEn
              ? 'All fields below are optional — you can skip and edit them anytime in your profile.'
              : 'Alle Angaben sind freiwillig — du kannst sie überspringen und jederzeit im Profil ergänzen.',
          style: TextStyle(fontSize: 12.5, color: secondaryText, height: 1.4),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const Key('v2_reg_name_field'),
          controller: _nameCtrl,
          decoration: InputDecoration(
            labelText: isEn ? 'Name (optional)' : 'Name (optional)',
            hintText: isEn ? 'e.g. Alex Meyer' : 'z. B. Alex Meyer',
            prefixIcon: const Icon(Icons.person_outline, size: 18),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                key: const Key('v2_reg_postal_code_field'),
                controller: _homePostalCodeCtrl,
                decoration: InputDecoration(
                  labelText: isEn ? 'Postal code (optional)' : 'PLZ (optional)',
                  hintText: '50667',
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: DropdownButtonFormField<String>(
                key: const Key('v2_reg_country_dropdown'),
                initialValue: _homeCountryCode,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: isEn ? 'Country' : 'Land',
                ),
                items: _supportedCountries
                    .map(
                      (c) => DropdownMenuItem<String>(
                        value: c,
                        child: Text(c),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() => _homeCountryCode = val);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('v2_reg_city_field'),
          controller: _homeCityCtrl,
          decoration: InputDecoration(
            labelText: isEn ? 'Home city (optional)' : 'Wohnort (optional)',
            hintText: isEn ? 'e.g. Cologne' : 'z. B. Köln',
            prefixIcon: const Icon(Icons.home_outlined, size: 18),
          ),
        ),
      ],
    );
  }
}

/// Flache Option-A+ Auswahlkarte (`10px` Radius, 1px Border, 0 Shadows).
class _SelectableOptionCard extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final Color subtleBg;
  final Color borderColor;
  final Color primaryText;
  final Color secondaryText;
  final VoidCallback onTap;

  const _SelectableOptionCard({
    super.key,
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.subtleBg,
    required this.borderColor,
    required this.primaryText,
    required this.secondaryText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.10) : subtleBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? accent : borderColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: selected ? accent : secondaryText),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: secondaryText,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
