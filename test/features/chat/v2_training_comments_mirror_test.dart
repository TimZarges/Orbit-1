/// Datei-Header: `test/features/chat/v2_training_comments_mirror_test.dart`
/// Zweck: Widget-Test für Commit 3 (v2.0.16):
/// Verifiziert das ruhige, jargonfreie Feedback beim Kommentar-Teilen in den Chat.
/// Architektur-Einordnung: Automatisierter Widget-Test (`test/features/chat/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/chat/widgets/v2_training_comments_section.dart';

void main() {
  group('Commit 3 — Kommentar-zu-Chat-Spiegelung Feedback', () {
    testWidgets(
      'V2TrainingCommentsSection meldet erfolgreiches Teilen im Chat ohne Technik-Jargon',
      (tester) async {
        bool capturedShareFlag = false;
        String capturedText = '';

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: V2TrainingCommentsSection(
                    parentCollection: 'activities',
                    parentId: 'act_1',
                    athleteId: 'ath_1',
                    commentsOverride: const [],
                    onSubmitOverride: (text, {required bool shareToChat}) async {
                      capturedText = text;
                      capturedShareFlag = shareToChat;
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byType(TextField),
          'Beine fühlten sich heute locker an.',
        );
        await tester.tap(find.byType(Checkbox));
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        expect(capturedText, 'Beine fühlten sich heute locker an.');
        expect(capturedShareFlag, isTrue);
        expect(
          find.text('Kommentar gespeichert & im Chat geteilt.'),
          findsOneWidget,
        );
      },
    );
  });
}
