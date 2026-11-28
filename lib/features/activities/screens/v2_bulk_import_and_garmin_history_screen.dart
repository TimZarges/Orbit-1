/// Datei-Header: `lib/features/activities/screens/v2_bulk_import_and_garmin_history_screen.dart`
/// Zweck: ORBIT V2.0.0 Bildschirm „Bulk-Upload & History Garmin Sync“ (Phase 2.3).
/// Bietet Athleten eine kontrollierte Stapelverarbeitung für 300+ `.fit`/`.fit.gz`/`.tcx`/`.gpx`-Dateien
/// (Chunking, Retry, Duplikat-Schutz, Abbruch, Fortschritts- & Datenqualitäts-Zusammenfassung)
/// sowie einen fensterbasierten historischen Garmin-Backfill (90 / 180 / 365 Tage in ≤ 30-Tage-Blöcken)
/// mit Live-Status-Tracking und lokalem Emulator-Support.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/activities/screens/`),
/// strikt nach `docs/design/COLOR_SYSTEM_V1.md` (Light `#001F47`, Dark `#CDFB17`), DE/EN, `dd.mm.yy`.
library;

import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/utils/country_date_time_formatter.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../integrations/models/garmin_status.dart';
import '../../integrations/providers/garmin_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/bulk_import_models.dart';
import '../providers/activities_provider.dart';
import '../services/bulk_fit_upload_engine.dart';

/// V2.0.0 Bildschirm für historischen Datenimport (Bulk-Upload 300+ & History Garmin Sync).
///
/// Was:
/// - Tab 1 (**Bulk-Upload**): Multi-File-Auswahl (Android 16 SAF & Web), Chunk-Verarbeitung,
///   Duplikat-Schutz, Abbruch-Button und kompakte Ergebnis- & Datenqualitäts-Zusammenfassung.
/// - Tab 2 (**History Garmin Sync**): Zeitraumwahl (90 / 180 / 365 Tage in ≤ 30-Tage-Fenstern),
///   Live-Status-Tracking aus `integrationStatus/garmin` und sicherer Emulator-Modus.
/// Warum: Ermöglicht die vollständige Übernahme mehrjähriger Trainingshistorien hinter
/// `ReleaseConfig.isV2Enabled`, ohne V1.0.3 oder das produktive Garmin-Setup zu beeinflussen.
class V2BulkImportAndGarminHistoryScreen extends ConsumerStatefulWidget {
  /// Optionaler Ziel-Tab (`0` = Bulk-Upload, `1` = History Garmin Sync).
  final int initialTabIndex;

  /// Optionaler Test-Override für die Datei-Auswahl (ohne nativen FilePicker).
  final Future<List<BulkImportFileInput>> Function()? pickFilesOverride;

  /// Optionaler Test-Override für die [BulkFitUploadEngine].
  final BulkFitUploadEngine? engineOverride;

  /// Optionaler Test-Override für den aktuellen [GarminStatus].
  final GarminStatus? garminStatusOverride;

  /// Optionaler Test-Callback für den Start des historischen Garmin-Syncs.
  final Future<Map<String, dynamic>> Function(int days)?
      onTriggerHistorySyncOverride;

  /// Erstellt den [V2BulkImportAndGarminHistoryScreen].
  const V2BulkImportAndGarminHistoryScreen({
    super.key,
    this.initialTabIndex = 0,
    this.pickFilesOverride,
    this.engineOverride,
    this.garminStatusOverride,
    this.onTriggerHistorySyncOverride,
  });

  @override
  ConsumerState<V2BulkImportAndGarminHistoryScreen> createState() =>
      _V2BulkImportAndGarminHistoryScreenState();
}

class _V2BulkImportAndGarminHistoryScreenState
    extends ConsumerState<V2BulkImportAndGarminHistoryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  BulkImportProgressState _bulkState = const BulkImportProgressState();
  BulkUploadCancelToken? _cancelToken;

  int _selectedHistoryDays = 180;
  bool _isTriggeringHistory = false;
  String? _historyFeedbackMessage;
  bool _historyFeedbackIsError = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
      vsync: this,
    );
  }

  @override
  void dispose() {
    // Laufenden Stapel beim Verlassen sauber abbrechen und Controller freigeben
    _cancelToken?.cancel();
    _tabController.dispose();
    super.dispose();
  }

  /// Öffnet den plattformübergreifenden Multi-File-Picker (Android SAF & Web)
  /// und startet die kontrollierte Chunk-Verarbeitung für bis zu 300+ Dateien.
  Future<void> _pickAndStartBulkUpload(bool isEn) async {
    if (_bulkState.isRunning) return;

    List<BulkImportFileInput> selectedInputs;
    try {
      if (widget.pickFilesOverride != null) {
        selectedInputs = await widget.pickFilesOverride!();
      } else {
        // SAF Android 16 & Web: FileType.any wählt mehrere .fit/.fit.gz-Dateien gleichzeitig
        final picked = await FilePicker.pickFiles(
          type: FileType.any,
        );
        selectedInputs = picked
            .map(
              (f) => BulkImportFileInput(
                fileName: f.name,
                readBytes: f.readAsBytes,
              ),
            )
            .toList();
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _bulkState = _bulkState.copyWith(
            errorMessage: isEn
                ? 'Could not open file picker: $e'
                : 'Dateiauswahl fehlgeschlagen: $e',
          );
        });
      }
      return;
    }

    if (selectedInputs.isEmpty) return;

    String? uid;
    try {
      if (Firebase.apps.isNotEmpty) {
        uid = FirebaseAuth.instance.currentUser?.uid;
      }
    } catch (e) {
      debugPrint(
        '[V2BulkImport] Auth-UID beim Upload-Start nicht verfügbar: $e',
      );
    }

    final engine = widget.engineOverride ??
        BulkFitUploadEngine(
          jobStatusWriter: uid != null
              ? BulkFitUploadEngine.firestoreJobWriter(uid: uid)
              : null,
        );

    final token = BulkUploadCancelToken();
    _cancelToken = token;

    final finalState = await engine.runBatch(
      files: selectedInputs,
      cancelToken: token,
      isEn: isEn,
      onProgress: (progressState) {
        if (mounted) {
          setState(() => _bulkState = progressState);
        }
      },
    );

    if (mounted) {
      setState(() => _bulkState = finalState);
      if (finalState.importedCount > 0 && uid != null) {
        ref.invalidate(activitiesProvider);
        ref.invalidate(homeDashboardProvider(uid));
      }
    }
  }

  /// Startet den fensterbasierten historischen Garmin-Backfill (≤ 30-Tage-Blöcke).
  Future<void> _triggerGarminHistorySync(bool isEn) async {
    if (_isTriggeringHistory) return;
    setState(() {
      _isTriggeringHistory = true;
      _historyFeedbackMessage = null;
      _historyFeedbackIsError = false;
    });

    try {
      final Map<String, dynamic> res;
      if (widget.onTriggerHistorySyncOverride != null) {
        res = await widget.onTriggerHistorySyncOverride!(_selectedHistoryDays);
      } else {
        res = await ref
            .read(garminServiceProvider)
            .triggerHistorySync(days: _selectedHistoryDays);
      }

      final totalWindows = (res['totalWindows'] as num?)?.toInt() ??
          (_selectedHistoryDays / 30).ceil();
      final simulated = res['simulated'] == true;
      final rateLimited = res['rateLimited'] == true;

      if (mounted) {
        setState(() {
          if (rateLimited) {
            _historyFeedbackMessage = isEn
                ? 'Garmin rate limit reached — backfill paused safely to protect your quota.'
                : 'Garmin-Ratenlimit erreicht – Backfill zum Schutz deines Kontingents sicher pausiert.';
            _historyFeedbackIsError = true;
          } else if (simulated) {
            _historyFeedbackMessage = isEn
                ? 'Local emulator history sync completed ($_selectedHistoryDays days in $totalWindows windows).'
                : 'Lokaler Emulator History-Sync abgeschlossen ($_selectedHistoryDays Tage in $totalWindows Fenstern).';
          } else {
            _historyFeedbackMessage = isEn
                ? 'Historical Garmin backfill started ($_selectedHistoryDays days in $totalWindows × 30-day windows).'
                : 'Historischer Garmin-Backfill gestartet ($_selectedHistoryDays Tage in $totalWindows × 30-Tage-Fenstern).';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _historyFeedbackMessage = GarminService.resolveErrorMessage(e);
          _historyFeedbackIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _isTriggeringHistory = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Granulare Riverpod-Selektoren (AGENTS.md Regel 10)
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final countryCode = ref.watch(
      settingsControllerProvider.select((s) => s.countryCode),
    );

    final isEn = lang == 'en';
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    // Strikt nach COLOR_SYSTEM_V1.md: Light `#001F47`, Dark `#CDFB17`
    final accentColor = AppColors.primaryAccent(isDark: isDark);
    final onAccentColor = isDark ? AppColors.navy : AppColors.white;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    final garminStatus = widget.garminStatusOverride ??
        ref.watch(garminStatusStreamProvider).valueOrNull ??
        const GarminStatus();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: Text(
          isEn
              ? 'History Import & Bulk Upload'
              : 'Daten-Historie & Bulk-Upload',
        ),
        bottom: TabBar(
          controller: _tabController,
          labelColor: accentColor,
          unselectedLabelColor: secondaryText,
          indicatorColor: accentColor,
          tabs: [
            Tab(
              key: const Key('v2_import_tab_bulk'),
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              text: isEn ? 'Bulk Upload (300+)' : 'Bulk-Upload (300+)',
            ),
            const Tab(
              key: Key('v2_import_tab_garmin'),
              icon: Icon(Icons.history_rounded, size: 18),
              text: 'History Garmin Sync',
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildBulkUploadTab(
              isEn: isEn,
              isDark: isDark,
              cardBg: cardBg,
              borderColor: borderColor,
              primaryText: primaryText,
              secondaryText: secondaryText,
              accentColor: accentColor,
              onAccentColor: onAccentColor,
            ),
            _buildGarminHistoryTab(
              status: garminStatus,
              isEn: isEn,
              isDark: isDark,
              countryCode: countryCode,
              cardBg: cardBg,
              borderColor: borderColor,
              primaryText: primaryText,
              secondaryText: secondaryText,
              accentColor: accentColor,
              onAccentColor: onAccentColor,
            ),
          ],
        ),
      ),
    );
  }

  /// Baut Tab 1: Kontrollierter Bulk-Upload für 300+ `.fit`/`.fit.gz`-Dateien.
  Widget _buildBulkUploadTab({
    required bool isEn,
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
    required Color onAccentColor,
  }) {
    final st = _bulkState;
    final successColor = AppColors.statusSuccess(isDark: isDark);
    final warningColor = AppColors.statusWarning(isDark: isDark);
    final errorColor = AppColors.statusError(isDark: isDark);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Einführungs- & Aktionskarte
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEn
                    ? 'Bulk Import (300+ .fit / .fit.gz files)'
                    : 'Massen-Import (300+ .fit- / .fit.gz-Dateien)',
                style: AppTypography.title.copyWith(
                  color: primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isEn
                    ? 'Select hundreds of .fit, .fit.gz, .tcx or .gpx files at once. ORBIT uploads them in stable chunks with automatic duplicate detection, retry logic, and Phase 2.1 data quality checks.'
                    : 'Wähle mehrere hundert .fit-, .fit.gz-, .tcx- oder .gpx-Dateien gleichzeitig aus. ORBIT verarbeitet sie in stabilen Stapeln (Chunks) mit automatischem Duplikat-Schutz, Retry-Logik und Datenqualitäts-Prüfung.',
                style: AppTypography.bodySmall.copyWith(
                  color: secondaryText,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const Key('v2_bulk_upload_start_button'),
                      onPressed: st.isRunning
                          ? null
                          : () => _pickAndStartBulkUpload(isEn),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentColor,
                        foregroundColor: onAccentColor,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.folder_open_rounded, size: 18),
                      label: Text(
                        isEn
                            ? 'Select .FIT Files & Start'
                            : '.FIT-Dateien wählen & starten',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (st.isRunning) ...[
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      key: const Key('v2_bulk_upload_cancel_button'),
                      onPressed: () => _cancelToken?.cancel(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: errorColor,
                        side: BorderSide(color: errorColor),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: Text(isEn ? 'Cancel' : 'Abbrechen'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Live-Fortschritts- & Ergebnis-Karte
        if (st.isRunning || st.hasResult)
          Container(
            key: const Key('v2_bulk_upload_progress_card'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      st.isRunning
                          ? Icons.sync_rounded
                          : st.isCancelled
                              ? Icons.cancel_outlined
                              : Icons.check_circle_outline_rounded,
                      size: 20,
                      color: st.isRunning
                          ? accentColor
                          : st.isCancelled
                              ? warningColor
                              : successColor,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        st.isRunning
                            ? (isEn
                                ? 'Processing batch...'
                                : 'Stapelverarbeitung läuft...')
                            : st.isCancelled
                                ? (isEn
                                    ? 'Import cancelled'
                                    : 'Import abgebrochen')
                                : (isEn
                                    ? 'Bulk import finished'
                                    : 'Bulk-Upload abgeschlossen'),
                        style: AppTypography.title.copyWith(
                          color: primaryText,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${(st.progress * 100).round()} %',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: accentColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: st.progress,
                  color: accentColor,
                  backgroundColor: borderColor,
                ),
                const SizedBox(height: 10),
                Text(
                  st.summaryLine(isEn: isEn),
                  key: const Key('v2_bulk_upload_summary_line'),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 12),

                // Zähler-Badges (Importiert / Duplikate / Fehlerhaft)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _CounterChip(
                      label: isEn
                          ? 'Imported: ${st.importedCount}'
                          : 'Importiert: ${st.importedCount}',
                      color: successColor,
                    ),
                    _CounterChip(
                      label: isEn
                          ? 'Duplicates: ${st.duplicateCount}'
                          : 'Duplikate: ${st.duplicateCount}',
                      color: secondaryText,
                    ),
                    _CounterChip(
                      label: isEn
                          ? 'Failed: ${st.failedCount}'
                          : 'Fehlerhaft: ${st.failedCount}',
                      color: st.failedCount > 0 ? errorColor : secondaryText,
                    ),
                  ],
                ),

                // Datenqualitäts-Zusammenfassung aus Phase 2.1
                if (st.hrDropoutWarningCount > 0 || st.noHrCount > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('v2_bulk_upload_quality_summary'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: warningColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: warningColor),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEn
                              ? 'Data Quality Notes (Phase 2.1)'
                              : 'Datenqualitäts-Hinweise (Phase 2.1)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (st.hrDropoutWarningCount > 0)
                          Text(
                            isEn
                                ? '• ${st.hrDropoutWarningCount} activity(ies) with > 5 % HR dropouts'
                                : '• ${st.hrDropoutWarningCount} Einheit(en) mit > 5 % Puls-Lücken',
                            style: TextStyle(fontSize: 12, color: primaryText),
                          ),
                        if (st.noHrCount > 0)
                          Text(
                            isEn
                                ? '• ${st.noHrCount} activity(ies) marked "Without HR" (never load 0)'
                                : '• ${st.noHrCount} Einheit(en) als „Ohne Puls“ markiert (niemals Belastung 0)',
                            style: TextStyle(fontSize: 12, color: primaryText),
                          ),
                      ],
                    ),
                  ),
                ],

                // Kompakte Fehlerliste (bei fehlerhaften Dateien)
                if (st.failedOutcomes.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      isEn
                          ? 'Show failed files (${st.failedOutcomes.length})'
                          : 'Fehlerhafte Dateien anzeigen (${st.failedOutcomes.length})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: errorColor,
                      ),
                    ),
                    children: st.failedOutcomes
                        .take(25)
                        .map(
                          (o) => ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.error_outline,
                              size: 16,
                              color: errorColor,
                            ),
                            title: Text(
                              o.fileName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            subtitle: Text(
                              o.errorMessage ?? '',
                              style: TextStyle(
                                fontSize: 11,
                                color: secondaryText,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),

        if (st.errorMessage != null) ...[
          const SizedBox(height: 12),
          Text(
            st.errorMessage!,
            style: TextStyle(color: errorColor, fontSize: 13),
          ),
        ],
      ],
    );
  }

  /// Baut Tab 2: History Garmin Sync (zeitraumgesteuerte ≤ 30-Tage-Fenster & Status-Tracking).
  Widget _buildGarminHistoryTab({
    required GarminStatus status,
    required bool isEn,
    required bool isDark,
    required String countryCode,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accentColor,
    required Color onAccentColor,
  }) {
    final successColor = AppColors.statusSuccess(isDark: isDark);
    final warningColor = AppColors.statusWarning(isDark: isDark);
    final errorColor = AppColors.statusError(isDark: isDark);
    final windowCount = (_selectedHistoryDays / 30).ceil();

    final fromStr = status.backfillFrom != null
        ? CountryDateTimeFormatter.formatDate(
            status.backfillFrom!,
            countryCode: countryCode,
          )
        : null;
    final toStr = status.backfillTo != null
        ? CountryDateTimeFormatter.formatDate(
            status.backfillTo!,
            countryCode: countryCode,
          )
        : null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Zeitraum- & Start-Karte
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEn
                    ? 'Historical Garmin Backfill'
                    : 'Historischer Garmin-Backfill',
                style: AppTypography.title.copyWith(
                  color: primaryText,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isEn
                    ? 'Requests past months from Garmin Connect in API-compliant 30-day windows with automatic rate-limit protection.'
                    : 'Ruft vergangene Monate bei Garmin Connect in API-konformen 30-Tage-Blöcken mit automatischem Rate-Limit-Schutz ab.',
                style: AppTypography.bodySmall.copyWith(
                  color: secondaryText,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [90, 180, 365].map((days) {
                  final selected = _selectedHistoryDays == days;
                  final label = days == 90
                      ? (isEn ? '3 Months (90d)' : '3 Monate (90 T.)')
                      : days == 180
                          ? (isEn ? '6 Months (180d)' : '6 Monate (180 T.)')
                          : (isEn ? '12 Months (365d)' : '12 Monate (365 T.)');
                  return ChoiceChip(
                    key: Key('v2_garmin_history_days_$days'),
                    label: Text(label),
                    selected: selected,
                    selectedColor: accentColor,
                    labelStyle: TextStyle(
                      color: selected ? onAccentColor : primaryText,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) =>
                        setState(() => _selectedHistoryDays = days),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Text(
                isEn
                    ? 'Split into $windowCount API windows (≤ 30 days each) to avoid Garmin HTTP 400 / 429 limits.'
                    : 'Aufteilung in $windowCount API-Fenster (je max. 30 Tage) zur Einhaltung der Garmin-Grenzen.',
                style: TextStyle(fontSize: 12, color: secondaryText),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                key: const Key('v2_garmin_history_start_button'),
                onPressed: _isTriggeringHistory
                    ? null
                    : () => _triggerGarminHistorySync(isEn),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accentColor,
                  foregroundColor: onAccentColor,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: _isTriggeringHistory
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onAccentColor,
                        ),
                      )
                    : const Icon(Icons.cloud_download_outlined, size: 18),
                label: Text(
                  isEn
                      ? 'Start Historical Garmin Sync'
                      : 'Historischen Garmin-Sync starten',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (_historyFeedbackMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _historyFeedbackMessage!,
                  key: const Key('v2_garmin_history_feedback'),
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _historyFeedbackIsError ? errorColor : successColor,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Live-Status-Tracking aus Firestore (`integrationStatus/garmin`)
        Container(
          key: const Key('v2_garmin_history_status_card'),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isEn ? 'Backfill Status' : 'Backfill-Status',
                      style: AppTypography.title.copyWith(
                        color: primaryText,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  _CounterChip(
                    label: _localizedBackfillState(
                      status.backfillState,
                      isEn: isEn,
                    ),
                    color: status.backfillState == 'RATE_LIMITED'
                        ? warningColor
                        : status.backfillState == 'IN_PROGRESS'
                            ? accentColor
                            : status.backfillState == 'IDLE'
                                ? secondaryText
                                : successColor,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (status.backfillTotalWindows > 0) ...[
                LinearProgressIndicator(
                  value: (status.backfillCompletedWindows /
                          status.backfillTotalWindows)
                      .clamp(0.0, 1.0),
                  color: accentColor,
                  backgroundColor: borderColor,
                ),
                const SizedBox(height: 8),
                Text(
                  isEn
                      ? 'Windows: ${status.backfillCompletedWindows} / ${status.backfillTotalWindows} (${status.targetDays} days)'
                      : 'Fenster: ${status.backfillCompletedWindows} / ${status.backfillTotalWindows} (${status.targetDays} Tage)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
              ],
              if (fromStr != null && toStr != null) ...[
                const SizedBox(height: 4),
                Text(
                  isEn
                      ? 'Period: $fromStr – $toStr'
                      : 'Zeitraum: $fromStr – $toStr',
                  style: TextStyle(fontSize: 12, color: secondaryText),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _CounterChip(
                    label: isEn
                        ? 'Activities: ${status.receivedActivities}'
                        : 'Aktivitäten: ${status.receivedActivities}',
                    color: primaryText,
                  ),
                  _CounterChip(
                    label: isEn
                        ? 'Health days: ${status.receivedHealthDays}'
                        : 'Gesundheitstage: ${status.receivedHealthDays}',
                    color: primaryText,
                  ),
                ],
              ),
              if (status.backfillNotes != null &&
                  status.backfillNotes!.trim().isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  status.backfillNotes!,
                  style: TextStyle(fontSize: 12, color: secondaryText),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Übersetzt den kanonischen Backfill-Statuscode in DE/EN.
  String _localizedBackfillState(String code, {required bool isEn}) {
    switch (code.toUpperCase()) {
      case 'IN_PROGRESS':
        return isEn ? 'In progress' : 'Läuft';
      case 'COMPLETED':
        return isEn ? 'Completed' : 'Abgeschlossen';
      case 'SIMULATED_COMPLETED':
        return isEn ? 'Emulator done' : 'Emulator abgeschlossen';
      case 'RATE_LIMITED':
        return isEn ? 'Rate limited' : 'Ratenlimit pausiert';
      default:
        return isEn ? 'Ready' : 'Bereit';
    }
  }
}

/// Kompaktes Status-/Zähler-Badge im Clean Professional Design.
class _CounterChip extends StatelessWidget {
  final String label;
  final Color color;

  const _CounterChip({
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
