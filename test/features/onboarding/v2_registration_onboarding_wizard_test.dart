/// Datei-Header: `test/features/onboarding/v2_registration_onboarding_wizard_test.dart`
/// Zweck: Widget-Tests für den V2.0.2 Option-A+ Registrierungs- & Onboarding-Flow
/// (`V2RegistrationOnboardingWizard`): Athlet & Coach, `ViewLevelConfig`-Auswahl,
/// strukturiertes `PLZ`+`ISO-Land`, leere initiale Verfügbarkeit (Track 6.6),
/// transparente Fehleranzeige sowie 0 Overflows auf `390×844` & `1440×900` (Light & Dark).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/core/metrics/term_resolver.dart';
import 'package:orbit/features/coach_link/models/coach_global_mode.dart';
import 'package:orbit/features/onboarding/widgets/v2_registration_onboarding_wizard.dart';

void main() {
  testWidgets(
    'Athlet durchläuft 3 Schritte mit PLZ/Land und leerer Verfügbarkeit (Track 6.6)',
    (tester) async {
      V2RegistrationSubmission? captured;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: V2RegistrationOnboardingWizard(
              isAlreadySignedInOverride: false,
              onSubmitOverride: (sub) async {
                captured = sub;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Schritt 1: Ohne Einwilligung erscheint klares Fehler-Banner
      await tester.enterText(
        find.byKey(const Key('v2_reg_email_field')),
        'athlete@orbit-test.local',
      );
      await tester.enterText(
        find.byKey(const Key('v2_reg_password_field')),
        'OrbitTest2027!',
      );
      await tester.enterText(
        find.byKey(const Key('v2_reg_confirm_password_field')),
        'OrbitTest2027!',
      );
      await tester.ensureVisible(find.byKey(const Key('v2_reg_next_button')));
      await tester.tap(find.byKey(const Key('v2_reg_next_button')));
      await tester.pump();
      expect(find.byKey(const Key('v2_reg_error_banner')), findsOneWidget);

      // Art.-9-Einwilligung explizit setzen und zu Schritt 2 wechseln
      final consentBox = find.byKey(const Key('v2_reg_consent_checkbox'));
      await tester.ensureVisible(consentBox);
      await tester.tap(consentBox);
      await tester.pump();
      final nextBtn = find.byKey(const Key('v2_reg_next_button'));
      await tester.ensureVisible(nextBtn);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      // Schritt 2: Athlet + Fortgeschritten wählen
      final advCard = find.byKey(const Key('v2_reg_level_advanced'));
      await tester.ensureVisible(advCard);
      await tester.tap(advCard);
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('v2_reg_next_button')));
      await tester.tap(find.byKey(const Key('v2_reg_next_button')));
      await tester.pumpAndSettle();

      // Schritt 3: Name + PLZ eingeben und abschließen
      await tester.enterText(
        find.byKey(const Key('v2_reg_name_field')),
        'Lena Läuferin',
      );
      await tester.enterText(
        find.byKey(const Key('v2_reg_postal_code_field')),
        '50667',
      );
      await tester.enterText(
        find.byKey(const Key('v2_reg_city_field')),
        'Köln',
      );
      final finishBtn = find.byKey(const Key('v2_reg_finish_btn'));
      await tester.ensureVisible(finishBtn);
      await tester.tap(finishBtn);
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.role, 'ATHLETE');
      expect(captured!.athleteLevel, ExperienceLevel.advanced);
      expect(captured!.displayName, 'Lena Läuferin');
      expect(captured!.homePostalCode, '50667');
      expect(captured!.homeCountryCode, 'DE');
      expect(captured!.gdprAndTermsAccepted, isTrue);
      // Kritische Track-6.6-Regel: Keine vorausgefüllte Verfügbarkeit!
      expect(captured!.initialTrainingContext.weeklyAvailability, isEmpty);
    },
  );

  testWidgets(
    'Coach wählt Basis & Download, überspringt Schritt 3 und rendert ohne Overflow auf 390×844 & 1440×900 (Light & Dark)',
    (tester) async {
      final overflowErrors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          overflowErrors.add(details);
        } else {
          prevOnError?.call(details);
        }
      };

      try {
        for (final size in const [Size(390, 844), Size(1440, 900)]) {
          for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
            await tester.binding.setSurfaceSize(size);
            V2RegistrationSubmission? captured;

            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  key: UniqueKey(),
                  theme: theme,
                  home: V2RegistrationOnboardingWizard(
                    isAlreadySignedInOverride: false,
                    onSubmitOverride: (sub) async {
                      captured = sub;
                    },
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            // Schritt 1
            await tester.enterText(
              find.byKey(const Key('v2_reg_email_field')),
              'coach@orbit-test.local',
            );
            await tester.enterText(
              find.byKey(const Key('v2_reg_password_field')),
              'CoachPass2027!',
            );
            await tester.enterText(
              find.byKey(const Key('v2_reg_confirm_password_field')),
              'CoachPass2027!',
            );
            final consent = find.byKey(const Key('v2_reg_consent_checkbox'));
            await tester.ensureVisible(consent);
            await tester.tap(consent);
            await tester.pump();
            final next1 = find.byKey(const Key('v2_reg_next_button'));
            await tester.ensureVisible(next1);
            await tester.tap(next1);
            await tester.pumpAndSettle();

            // Schritt 2: Coach + Basis & Download
            final coachCard = find.byKey(const Key('v2_reg_role_coach'));
            await tester.ensureVisible(coachCard);
            await tester.tap(coachCard);
            await tester.pump();
            final basicMode = find.byKey(const Key('v2_reg_coach_mode_basic'));
            await tester.ensureVisible(basicMode);
            await tester.tap(basicMode);
            await tester.pump();
            final next2 = find.byKey(const Key('v2_reg_next_button'));
            await tester.ensureVisible(next2);
            await tester.tap(next2);
            await tester.pumpAndSettle();

            // Schritt 3: Überspringen & Konto erstellen
            final skipBtn = find.byKey(const Key('v2_reg_skip_finish_btn'));
            await tester.ensureVisible(skipBtn);
            await tester.tap(skipBtn);
            await tester.pumpAndSettle();

            expect(captured, isNotNull);
            expect(captured!.role, 'TRAINER');
            expect(captured!.coachMode, CoachGlobalMode.simpleDownload);
            expect(captured!.displayName, isEmpty);
            expect(captured!.homePostalCode, isEmpty);
            expect(
              captured!.initialTrainingContext.weeklyAvailability,
              isEmpty,
            );
          }
        }
      } finally {
        FlutterError.onError = prevOnError;
        await tester.binding.setSurfaceSize(null);
      }

      expect(overflowErrors, isEmpty);
    },
  );
}
