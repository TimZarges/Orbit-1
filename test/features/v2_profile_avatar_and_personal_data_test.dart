/// Datei-Header: `test/features/v2_profile_avatar_and_personal_data_test.dart`
/// Zweck: Widget- & Sicherheits-Tests für V2.0.11:
/// 1. Profilbild-Sektion (`UserAvatarCircle`, Initialen-Fallback, Upload & Entfernen, >= 48x48 dp).
/// 2. Persönliche Daten (Vorname, Nachname, read-only E-Mail, optionale Stammdaten).
/// 3. Speichern sendet strikt keine gesperrten Server-Felder (`role`, `coachId`, `isAdmin`, `metrics`, `email`).
/// 4. `config/storage-cors.json` enthält Upload-Methoden für Browser-Avatare ohne Wildcard `*`.
/// Architektur-Einordnung: Automatisierte Test-Suite (`test/features/`).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/auth/providers/auth_provider.dart';
import 'package:orbit/features/auth/providers/user_provider.dart';
import 'package:orbit/features/profile/services/profile_avatar_service.dart';
import 'package:orbit/features/profile/widgets/user_avatar_circle.dart';
import 'package:orbit/features/profile/widgets/v2_advanced_profile_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final Uint8List tinyPng = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  group('V2.0.11 — Profilbild-Sektion & Persönliche Daten im V2-Profil-Tab', () {
    testWidgets(
      'zeigt UserAvatarCircle mit Initialen-Fallback, read-only E-Mail und speichert persönliche Daten ohne Server-Felder',
      (tester) async {
        Map<String, dynamic>? savedPayload;

        // Desktop-Lesebreite testen (1280x900)
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final initialDoc = <String, dynamic>{
          'uid': 'athlete_profile_1',
          'role': 'ATHLETE',
          'coachId': 'coach_locked_1',
          'isAdmin': false,
          'email': 'tim@orbit.test',
          'firstName': 'Tim',
          'lastName': 'Zarges',
          'profile': {
            'firstName': 'Tim',
            'lastName': 'Zarges',
            'gender': 'male',
            'heightCm': 182,
            'weightKg': 74.5,
          },
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
              userDocumentProvider.overrideWith((ref) => Stream.value(initialDoc)),
            ],
            child: MaterialApp(
              home: V2AdvancedProfileView(
                initialUserDocOverride: initialDoc,
                onSaveOverride: (payload) async {
                  savedPayload = payload;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Profilbild-Sektion mit UserAvatarCircle & Initialen-Fallback „TZ“
        expect(find.byKey(const Key('v2_profile_avatar_section')), findsOneWidget);
        expect(find.byKey(const Key('v2_profile_avatar_circle')), findsOneWidget);
        expect(find.byType(UserAvatarCircle), findsOneWidget);
        expect(find.text('TZ'), findsOneWidget);

        // Mobile-/Touch-Tippfläche >= 48x48 dp
        final uploadBtn = find.byKey(const Key('v2_profile_upload_avatar_btn'));
        expect(uploadBtn, findsOneWidget);
        final uploadSize = tester.getSize(uploadBtn);
        expect(uploadSize.height, greaterThanOrEqualTo(48));

        // 2. E-Mail-Feld ist strikt read-only (disabled)
        final emailField = tester.widget<TextFormField>(
          find.byKey(const Key('v2_profile_email_readonly_field')),
        );
        expect(emailField.enabled, isFalse);

        // 3. Vorname, Nachname & Gewicht ändern und speichern
        await tester.enterText(
          find.byKey(const Key('v2_profile_first_name_field')),
          'Lukas',
        );
        await tester.enterText(
          find.byKey(const Key('v2_profile_last_name_field')),
          'Meyer',
        );
        await tester.enterText(
          find.byKey(const Key('v2_profile_weight_field')),
          '73.0',
        );

        final saveBtn = find.byKey(const Key('v2_profile_personal_save_btn'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(savedPayload, isNotNull);
        expect(savedPayload!['firstName'], 'Lukas');
        expect(savedPayload!['lastName'], 'Meyer');
        expect(savedPayload!['displayName'], 'Lukas Meyer');
        final savedProfile = savedPayload!['profile'] as Map<String, dynamic>;
        expect(savedProfile['heightCm'], 182);
        expect(savedProfile['weightKg'], 73.0);

        // Gesperrte Server-Felder & E-Mail dürfen NIEMALS mitgesendet werden!
        expect(savedPayload!.containsKey('role'), isFalse);
        expect(savedPayload!.containsKey('coachId'), isFalse);
        expect(savedPayload!.containsKey('authorizedCoachIds'), isFalse);
        expect(savedPayload!.containsKey('isAdmin'), isFalse);
        expect(savedPayload!.containsKey('metrics'), isFalse);
        expect(savedPayload!.containsKey('email'), isFalse);
      },
    );

    testWidgets(
      'Avatar-Upload & Entfernen aktualisiert Zustand sauber über ProfileAvatarService',
      (tester) async {
        bool uploaded = false;
        bool removed = false;

        final mockService = ProfileAvatarService(
          uploadOverride: (uid, bytes) async {
            uploaded = true;
            expect(bytes, isNotEmpty);
            return 'data:image/png;base64,${base64Encode(tinyPng)}';
          },
          removeOverride: (uid) async {
            removed = true;
          },
        );

        final initialDoc = <String, dynamic>{
          'uid': 'athlete_avatar_1',
          'role': 'ATHLETE',
          'email': 'avatar@orbit.test',
          'firstName': 'Anna',
          'lastName': 'Berg',
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
              userDocumentProvider.overrideWith((ref) => Stream.value(initialDoc)),
            ],
            child: MaterialApp(
              home: V2AdvancedProfileView(
                initialUserDocOverride: initialDoc,
                avatarServiceOverride: mockService,
                onPickAvatarBytesOverride: () async => tinyPng,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Anfangs kein Foto -> Entfernen-Button ausgeblendet
        expect(find.byKey(const Key('v2_profile_remove_avatar_btn')), findsNothing);

        // 1. Foto hochladen
        await tester.tap(find.byKey(const Key('v2_profile_upload_avatar_btn')));
        await tester.pumpAndSettle();
        expect(uploaded, isTrue);
        expect(find.byKey(const Key('v2_profile_remove_avatar_btn')), findsOneWidget);

        // 2. Foto entfernen -> zurück zum Initialen-Fallback
        await tester.tap(find.byKey(const Key('v2_profile_remove_avatar_btn')));
        await tester.pumpAndSettle();
        expect(removed, isTrue);
        expect(find.byKey(const Key('v2_profile_remove_avatar_btn')), findsNothing);
        expect(find.text('AB'), findsOneWidget);
      },
    );

    test('config/storage-cors.json unterstützt Browser-Avatar-Uploads ohne Wildcard *', () {
      final file = File('config/storage-cors.json');
      expect(file.existsSync(), isTrue);
      final parsed = json.decode(file.readAsStringSync()) as List<dynamic>;
      final rule = parsed.first as Map<String, dynamic>;
      final origins = (rule['origin'] as List<dynamic>).cast<String>();
      final methods = (rule['method'] as List<dynamic>).cast<String>();
      final headers = (rule['responseHeader'] as List<dynamic>).cast<String>();

      expect(origins, isNot(contains('*')));
      expect(origins, contains('https://orbit-app-mvp.web.app'));
      expect(methods, containsAll(['GET', 'HEAD', 'POST', 'PUT', 'DELETE', 'OPTIONS']));
      expect(headers, containsAll(['Content-Type', 'Authorization', 'x-goog-resumable']));
    });
  });
}
