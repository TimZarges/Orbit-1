/// Datei-Header: `test/features/phase2_3_bulk_upload_and_garmin_history_test.dart`
/// Zweck: Automatisierte Unit- und Widget-Tests für ORBIT V2.0.0 Phase 2.3:
/// 1. Chunked Bulk-Upload Engine (`BulkFitUploadEngine`) mit 310-Dateien-Simulation,
///    Duplikat-Erkennung, Retry-Logik, Fehler-Toleranz korrupter Dateien, Abbruch-Token
///    und Datenqualitäts-Zählern (Puls-Lücken > 5 %, `NO_HR`).
/// 2. Widget-Tests für `V2BulkImportAndGarminHistoryScreen` in DE/EN & Light/Dark Mode.
library;

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design/app_colors.dart';
import 'package:orbit/core/design/app_theme.dart';
import 'package:orbit/features/activities/models/bulk_import_models.dart';
import 'package:orbit/features/activities/screens/v2_bulk_import_and_garmin_history_screen.dart';
import 'package:orbit/features/activities/services/bulk_fit_upload_engine.dart';
import 'package:orbit/features/integrations/models/garmin_status.dart';
import 'package:orbit/features/settings/models/app_settings.dart';
import 'package:orbit/features/settings/providers/settings_provider.dart';

/// Erzeugt minimale gültige FIT-Header-Bytes mit eindeutiger Nutzlast (`seed`).
Uint8List _fakeValidFitBytes(int seed) {
  final data = Uint8List(20);
  data[0] = 14; // Header length
  data[8] = 46; // '.'
  data[9] = 70; // 'F'
  data[10] = 73; // 'I'
  data[11] = 84; // 'T'
  data[14] = (seed >> 8) & 0xff;
  data[15] = seed & 0xff;
  return data;
}

/// Erzeugt minimale gültige GZIP-Header-Bytes für `.fit.gz` mit eindeutiger Nutzlast.
Uint8List _fakeValidGzipFitBytes(int seed) {
  final data = Uint8List(16);
  data[0] = 0x1f;
  data[1] = 0x8b;
  data[10] = (seed >> 8) & 0xff;
  data[11] = seed & 0xff;
  return data;
}

/// Hilfs-Controller für deterministische Sprache und Theme in Widget-Tests.
class _FixedSettingsController extends SettingsController {
  final AppSettings _fixed;

  _FixedSettingsController(this._fixed);

  @override
  AppSettings build() => _fixed;
}

Widget _buildTestApp({
  required Widget child,
  required String lang,
  required ThemeMode themeMode,
}) {
  return ProviderScope(
    overrides: [
      settingsControllerProvider.overrideWith(
        () => _FixedSettingsController(
          AppSettings(
            languageCode: lang,
            themeMode: themeMode,
            countryCode: 'DE',
          ),
        ),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeMode,
      home: child,
    ),
  );
}

void main() {
  group('BulkFitUploadEngine (300+ Dateien, Chunking, Duplikate, Retries)', () {
    test(
      'verarbeitet 310 Dateien in kontrollierten Chunks (<=6 parallel), erkennt Duplikate, korrupte Dateien & Retries',
      () async {
        final files = <BulkImportFileInput>[];

        // 300 eindeutige gültige .fit / .fit.gz Dateien
        final generatedBytes = <Uint8List>[];
        for (int i = 0; i < 300; i++) {
          final isGz = i % 5 == 0;
          final bytes =
              isGz ? _fakeValidGzipFitBytes(i + 1) : _fakeValidFitBytes(i + 1);
          generatedBytes.add(bytes);
          files.add(
            BulkImportFileInput(
              fileName: isGz ? 'act_$i.fit.gz' : 'act_$i.fit',
              sizeBytes: bytes.length,
              readBytes: () async => bytes,
            ),
          );
        }

        // 8 exakte In-Batch-Duplikate (byte-identisch zu den ersten 8 Dateien)
        for (int d = 0; d < 8; d++) {
          final dupBytes = generatedBytes[d];
          files.add(
            BulkImportFileInput(
              fileName: 'dup_$d.fit',
              sizeBytes: dupBytes.length,
              readBytes: () async => dupBytes,
            ),
          );
        }

        // 2 fehlerhafte Dateien (1 korrupter Header, 1 leere Datei)
        files.add(
          BulkImportFileInput(
            fileName: 'corrupt.fit',
            sizeBytes: 10,
            readBytes: () async => Uint8List.fromList([1, 2, 3, 4, 5, 6]),
          ),
        );
        files.add(
          BulkImportFileInput(
            fileName: 'empty.fit',
            sizeBytes: 0,
            readBytes: () async => Uint8List(0),
          ),
        );

        int activeConcurrent = 0;
        int maxConcurrent = 0;
        bool retriedOnce = false;
        final recordedJobStates = <String>[];

        final engine = BulkFitUploadEngine(
          chunkSize: 6,
          maxRetries: 2,
          retryBaseDelay: Duration.zero,
          jobStatusWriter: (jobId, st) async {
            recordedJobStates.add(st.toFirestoreJobDoc()['state'] as String);
          },
          uploader: ({
            required String fileName,
            required Uint8List bytes,
            required String fileHash,
            required String jobId,
          }) async {
            activeConcurrent++;
            if (activeConcurrent > maxConcurrent) {
              maxConcurrent = activeConcurrent;
            }
            await Future<void>.delayed(Duration.zero);
            activeConcurrent--;

            // Einmaligen transienten Fehler auf act_5.* simulieren -> Retry muss heilen
            if (fileName.startsWith('act_5.') && !retriedOnce) {
              retriedOnce = true;
              throw Exception('Transient emulator blip');
            }

            return SingleFileUploadResponse(
              activityId: 'id_$fileName',
              isDuplicate: fileName.startsWith('act_10.'), // 1 serverseitiges Duplikat
              hasHrDropoutWarning: fileName.startsWith('act_2.'),
              isWithoutHeartRate: fileName.startsWith('act_3.'),
            );
          },
        );

        final finalState = await engine.runBatch(files: files);

        expect(finalState.isRunning, isFalse);
        expect(finalState.isCancelled, isFalse);
        expect(finalState.totalFiles, 310);
        expect(finalState.processedFiles, 310);
        // 300 gültig minus 1 serverseitiges Duplikat = 299 importiert; 8 client + 1 server = 9 Duplikate
        expect(finalState.importedCount, 299);
        expect(finalState.duplicateCount, 9);
        expect(finalState.failedCount, 2);
        expect(finalState.hrDropoutWarningCount, 1);
        expect(finalState.noHrCount, 1);
        expect(retriedOnce, isTrue);
        expect(maxConcurrent, lessThanOrEqualTo(6));
        expect(recordedJobStates.first, 'RUNNING');
        expect(recordedJobStates.last, 'COMPLETED');
      },
    );

    test('unterstützt sauberen Abbruch über BulkUploadCancelToken', () async {
      final files = List.generate(
        30,
        (i) => BulkImportFileInput(
          fileName: 'ride_$i.fit',
          readBytes: () async => _fakeValidFitBytes(i + 100),
        ),
      );
      final cancelToken = BulkUploadCancelToken();
      int uploadsExecuted = 0;

      final engine = BulkFitUploadEngine(
        chunkSize: 5,
        retryBaseDelay: Duration.zero,
        uploader: ({
          required String fileName,
          required Uint8List bytes,
          required String fileHash,
          required String jobId,
        }) async {
          uploadsExecuted++;
          return SingleFileUploadResponse(
            activityId: 'id_$fileName',
            isDuplicate: false,
          );
        },
      );

      final result = await engine.runBatch(
        files: files,
        cancelToken: cancelToken,
        onProgress: (st) {
          if (st.processedFiles >= 5) {
            cancelToken.cancel();
          }
        },
      );

      expect(result.isCancelled, isTrue);
      expect(result.isRunning, isFalse);
      expect(uploadsExecuted, lessThan(30));
    });
  });

  group('V2BulkImportAndGarminHistoryScreen Widget-Tests (DE/EN, Light/Dark)',
      () {
    testWidgets(
      'DE Light Mode: zeigt Fortschrittszeile, Duplikate, Fehler & Datenqualitäts-Hinweise',
      (tester) async {
        final engine = BulkFitUploadEngine(
          chunkSize: 5,
          retryBaseDelay: Duration.zero,
          uploader: ({
            required String fileName,
            required Uint8List bytes,
            required String fileHash,
            required String jobId,
          }) async {
            return SingleFileUploadResponse(
              activityId: 'act_$fileName',
              isDuplicate: false,
              hasHrDropoutWarning: fileName == 'drop.fit',
              isWithoutHeartRate: fileName == 'nohr.fit',
            );
          },
        );

        await tester.pumpWidget(
          _buildTestApp(
            lang: 'de',
            themeMode: ThemeMode.light,
            child: V2BulkImportAndGarminHistoryScreen(
              engineOverride: engine,
              garminStatusOverride: const GarminStatus(),
              pickFilesOverride: () async => [
                BulkImportFileInput(
                  fileName: 'drop.fit',
                  readBytes: () async => _fakeValidFitBytes(1),
                ),
                BulkImportFileInput(
                  fileName: 'nohr.fit',
                  readBytes: () async => _fakeValidFitBytes(2),
                ),
                BulkImportFileInput(
                  fileName: 'dup.fit',
                  readBytes: () async => _fakeValidFitBytes(1),
                ),
                BulkImportFileInput(
                  fileName: 'bad.fit',
                  readBytes: () async => Uint8List.fromList([0, 1, 2]),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Light Mode Akzent = Logo-Navy (#001F47)
        final startBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('v2_bulk_upload_start_button')),
        );
        expect(startBtn.style?.backgroundColor?.resolve({}), AppColors.navy);

        // Bulk-Upload auslösen
        await tester.tap(find.byKey(const Key('v2_bulk_upload_start_button')));
        await tester.pumpAndSettle();

        expect(
          find.text('4 / 4 verarbeitet · 1 Duplikate übersprungen · 1 fehlerhaft'),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('v2_bulk_upload_quality_summary')),
          findsOneWidget,
        );
        expect(find.textContaining('> 5 % Puls-Lücken'), findsOneWidget);
        expect(find.textContaining('Ohne Puls'), findsOneWidget);
      },
    );

    testWidgets(
      'EN Dark Mode: History Garmin Sync wählt 365 Tage (13 Fenster) und zeigt Status',
      (tester) async {
        int? requestedDays;

        await tester.pumpWidget(
          _buildTestApp(
            lang: 'en',
            themeMode: ThemeMode.dark,
            child: V2BulkImportAndGarminHistoryScreen(
              initialTabIndex: 1,
              garminStatusOverride: GarminStatus(
                state: GarminConnectionState.connected,
                backfillState: 'IN_PROGRESS',
                backfillCompletedWindows: 3,
                backfillTotalWindows: 6,
                targetDays: 180,
                receivedActivities: 14,
                receivedHealthDays: 120,
                backfillFrom: DateTime(2026, 6, 1),
                backfillTo: DateTime(2026, 11, 27),
              ),
              onTriggerHistorySyncOverride: (days) async {
                requestedDays = days;
                return {
                  'success': true,
                  'simulated': true,
                  'totalWindows': 13,
                  'rateLimited': false,
                };
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Dark Mode Akzent = Logo-Volt (#CDFB17)
        final syncBtn = tester.widget<ElevatedButton>(
          find.byKey(const Key('v2_garmin_history_start_button')),
        );
        expect(syncBtn.style?.backgroundColor?.resolve({}), AppColors.volt);

        // 12 Monate (365 Tage) wählen & starten
        await tester.tap(find.byKey(const Key('v2_garmin_history_days_365')));
        await tester.pumpAndSettle();
        expect(find.textContaining('13 API windows'), findsOneWidget);

        await tester.tap(find.byKey(const Key('v2_garmin_history_start_button')));
        await tester.pumpAndSettle();

        expect(requestedDays, 365);
        expect(find.byKey(const Key('v2_garmin_history_feedback')), findsOneWidget);
        expect(find.textContaining('Windows: 3 / 6'), findsOneWidget);
      },
    );
  });
}
