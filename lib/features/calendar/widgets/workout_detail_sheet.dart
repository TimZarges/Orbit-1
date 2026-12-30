/// Datei-Header: `lib/features/calendar/widgets/workout_detail_sheet.dart`
/// Zweck: Vollständige Detailansicht einer geplanten Trainingseinheit (ORBIT V2.0.0
/// Phase 2.5) mit proportionalem Z1–Z7-Blockbalken, Schritt-für-Schritt-Zielwerten,
/// Coach-Notizen, Ernährungs-/Verpflegungsfeld, Status-Steuerung (`COMPLETED`,
/// `SKIPPED`, `PLANNED`) und Datums-Verschiebung — strikt nach `COLOR_SYSTEM_V1.md`
/// (Light & Dark), DE & EN sowie `dd.mm.yy`.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/calendar/widgets/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/config/release_config.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/localization/app_strings.dart';
import '../../activities/models/activity.dart';
import '../../activities/providers/activities_provider.dart';
import '../../auth/providers/user_provider.dart';
import '../../chat/models/chat_message.dart';
import '../../chat/widgets/v2_training_comments_section.dart';
import '../../home/providers/home_dashboard_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../../workout_builder/domain/workout_calculator.dart';
import '../../workout_builder/models/workout_structure.dart';
import '../../workout_builder/models/workout_template.dart';
import '../../workout_builder/widgets/workout_profile_chart.dart';
import '../domain/workout_block_extractor.dart';
import '../services/calendar_ics_service.dart';
import '../services/ics_download_helper.dart';
import '../models/planned_workout.dart';
import '../providers/calendar_provider.dart';

/// Lädt die Schwellenwert-Felder eines fremden Athleten aus `users/{athleteId}`,
/// damit Coaches beim Öffnen einer Athleten-Einheit dessen reale Zielwerte sehen.
final _athleteProfileDocProvider =
    FutureProvider.family<Map<String, dynamic>?, String>((ref, athleteId) async {
  if (athleteId.isEmpty || Firebase.apps.isEmpty) return null;
  try {
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(athleteId)
        .get();
    return doc.data();
  } catch (e) {
    debugPrint(
      '[WorkoutDetailSheet] Athleten-Profil ($athleteId) nicht ladbar: $e',
    );
    return null;
  }
});

/// Öffnet das Bottom Sheet mit den Details, Blöcken, Verpflegung und Aktionen für ein [PlannedWorkout].
void showWorkoutDetailSheet(BuildContext context, PlannedWorkout workout) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor:
        isDark ? AppColors.darkElevatedSurface : AppColors.lightCardSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (context) => WorkoutDetailSheet(workout: workout),
  );
}

/// Detaillierte Ansicht einer geplanten Einheit mit Z1–Z7 Block-Grafik, Schritt-für-Schritt
/// Zielwert-Tabelle, Coach-Notizen, Ernährungsfeld und Status-/Verschiebe-Aktionen.
class WorkoutDetailSheet extends ConsumerWidget {
  /// Das anzuzeigende geplante Workout.
  final PlannedWorkout workout;

  /// Erstellt das [WorkoutDetailSheet].
  const WorkoutDetailSheet({super.key, required this.workout});

  /// Formatiert ein ISO-Datum (`yyyy-MM-dd`) strikt im Format `dd.mm.yy`.
  String _formatDdMmYy(String isoDate) {
    final parsed = DateTime.tryParse(isoDate);
    if (parsed == null) return isoDate;
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    final y = (parsed.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';

    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final successColor = AppColors.statusSuccess(isDark: isDark);
    final errorColor = AppColors.statusError(isDark: isDark);

    final repo = ref.watch(plannedWorkoutRepositoryProvider);
    final activitiesAsync = ref.watch(activitiesProvider);
    final activities = activitiesAsync.valueOrNull ?? const <Activity>[];

    // Schwellenwerte des Ziel-Athleten abrufen (Coach sieht Athleten-Werte aus users/{athleteId})
    String? currentUid;
    if (Firebase.apps.isNotEmpty) {
      try {
        currentUid = FirebaseAuth.instance.currentUser?.uid;
      } catch (e) {
        debugPrint('[WorkoutDetailSheet] Auth-UID nicht verfügbar: $e');
      }
    }
    final isViewingOtherAthlete = workout.athleteId.isNotEmpty &&
        currentUid != null &&
        workout.athleteId != currentUid;
    final userDoc = isViewingOtherAthlete
        ? ref.watch(_athleteProfileDocProvider(workout.athleteId)).valueOrNull
        : ref.watch(userDocumentProvider).valueOrNull;
    final thresholdsMap = userDoc?['thresholds'] as Map<String, dynamic>?;
    final ftp = (userDoc?['ftp'] as num?)?.toDouble() ??
        (thresholdsMap?['ftpWatts'] as num?)?.toDouble() ??
        (thresholdsMap?['ftp'] as num?)?.toDouble();
    final lthr = (userDoc?['lthr'] as num?)?.toInt() ??
        (thresholdsMap?['lthrBpm'] as num?)?.toInt() ??
        (thresholdsMap?['lthr'] as num?)?.toInt();
    final runPace = (userDoc?['runThresholdPace'] as num?)?.toInt() ??
        (thresholdsMap?['runThresholdPaceSecPerKm'] as num?)?.toInt() ??
        (thresholdsMap?['runThresholdPace'] as num?)?.toInt();
    final css = (userDoc?['css'] as num?)?.toInt() ??
        (thresholdsMap?['swimThresholdPaceSecPer100m'] as num?)?.toInt() ??
        (thresholdsMap?['css'] as num?)?.toInt();

    final thresholds = AthleteThresholds(
      ftp: ftp,
      lthr: lthr,
      runThresholdPaceSecPerKm: runPace,
      cssSecPer100m: css,
    );
    final maxHr = (userDoc?['maxHeartRate'] as num?)?.toInt() ??
        (thresholdsMap?['maxHrBpm'] as num?)?.toInt();

    // Struktur für WorkoutProfileChart normalisieren (inkl. schemaVersion: 1)
    WorkoutStructure? parsedStructure;
    if (workout.structure != null &&
        workout.structure!['blocks'] is List &&
        (workout.structure!['blocks'] as List).isNotEmpty) {
      try {
        final raw = workout.structure!;
        final normalized = raw.containsKey('schemaVersion')
            ? raw
            : <String, dynamic>{'schemaVersion': 1, ...raw};
        parsedStructure = WorkoutStructure.migrateStructure(normalized);
      } catch (e) {
        debugPrint('[WorkoutDetailSheet] Struktur-Migration Fallback: $e');
      }
    }

    // 1:1 strukturierte Trainingsblöcke extrahieren
    final steps = WorkoutBlockExtractor.extractSteps(
      workout,
      thresholds: thresholds,
      maxHr: maxHr,
    );

    // Verknüpfte Aktivität finden (falls vorhanden)
    Activity? linkedActivity;
    final linkedId = workout.linkedActivityId;
    if (linkedId != null && linkedId.isNotEmpty) {
      for (final a in activities) {
        if (a.id == linkedId) {
          linkedActivity = a;
          break;
        }
      }
    }

    // Unverknüpfte Aktivitäten am selben Tag (für manuelle Zuordnung)
    final sameDayUnmatched = activities.where((a) {
      return a.localDate == workout.localDate &&
          (a.plannedWorkoutId == null || a.plannedWorkoutId!.isEmpty);
    }).toList();

    final sportColor =
        AppColors.resolveSportColor(workout.sport, isDark: isDark);

    void invalidateWorkouts() {
      ref.invalidate(homeDashboardProvider(workout.athleteId));
      ref.invalidate(athleteCurrentWeekWorkoutsProvider(workout.athleteId));
      ref.invalidate(athleteCurrentMonthWorkoutsProvider(workout.athleteId));
      ref.invalidate(weekSummaryProvider(workout.athleteId));
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.90,
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag Handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: borderColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),

              // Header mit Sportart, Datum (dd.mm.yy), Löschen, Bug-Report & Schließen
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: sportColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: sportColor.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _getSportIcon(workout.sport),
                          size: 14,
                          color: sportColor,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          AppStrings.sportLabel(
                            workout.sport,
                            lang: isEn ? 'en' : 'de',
                          ),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: sportColor,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (WorkoutTemplate.normalizeCode(workout.templateCode) !=
                      null) ...[
                    const SizedBox(width: 8),
                    Container(
                      key: const Key('planned_workout_header_code_badge'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.18 : 0.10),
                        borderRadius: BorderRadius.circular(10),
                        border:
                            Border.all(color: accent.withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.insert_drive_file_outlined,
                            size: 13,
                            color: accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            WorkoutTemplate.normalizeCode(
                              workout.templateCode,
                            )!,
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: accent,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Text(
                    _formatDdMmYy(workout.localDate),
                    key: const Key('workout_detail_date_text'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: secondaryText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(Icons.delete_outline, color: errorColor),
                    tooltip: isEn ? 'Delete workout' : 'Einheit löschen',
                    onPressed: () async {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(
                            isEn ? 'Delete workout?' : 'Einheit löschen?',
                          ),
                          content: Text(
                            isEn
                                ? 'Remove this planned workout from the training plan?'
                                : 'Möchtest du diese geplante Einheit wirklich aus dem Trainingsplan entfernen?',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx, false),
                              child: Text(isEn ? 'Cancel' : 'Abbrechen'),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: errorColor,
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: Text(isEn ? 'Delete' : 'Löschen'),
                            ),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        await repo.delete(workout.id);
                        invalidateWorkouts();
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                  ),
                  IconButton(
                    key: const Key('workout_detail_close_button'),
                    icon: Icon(Icons.close, color: primaryText),
                    tooltip: isEn ? 'Close' : 'Schließen',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),

              const SizedBox(height: 8),

              // Titel
              Text(
                workout.title,
                style: AppTypography.headline.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),

              // Coach-Notizen / Beschreibung
              if (workout.description != null &&
                  workout.description!.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  key: const Key('workout_detail_coach_notes'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEn ? 'Coach Notes' : 'Coach-Notizen',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: secondaryText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        workout.description!.trim(),
                        style: TextStyle(fontSize: 13, color: primaryText),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),

              // Geplante Kennzahlen (Dauer, Distanz, Belastung)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  children: [
                    _buildInfoColumn(
                      isEn ? 'Planned Duration' : 'Geplante Dauer',
                      workout.formattedDuration,
                      primaryText: primaryText,
                      secondaryText: secondaryText,
                    ),
                    if (workout.formattedDistance != null) ...[
                      const SizedBox(width: 24),
                      _buildInfoColumn(
                        isEn ? 'Distance' : 'Distanz',
                        workout.formattedDistance!,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    ],
                    if (workout.plannedLoad != null) ...[
                      const SizedBox(width: 24),
                      _buildInfoColumn(
                        isEn ? 'Planned Load' : 'Belastung',
                        '${workout.plannedLoad!.toStringAsFixed(0)} Load',
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                      ),
                    ],
                  ],
                ),
              ),

              // Ernährungs- & Verpflegungs-Karte (Phase 2.5)
              if (workout.nutrition != null &&
                  workout.nutrition!.hasContent) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('workout_detail_nutrition_card'),
                  width: double.infinity,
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
                        children: [
                          Icon(
                            Icons.local_drink_outlined,
                            size: 16,
                            color: accent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            isEn
                                ? 'Nutrition & Fueling'
                                : 'Ernährung & Verpflegung',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: primaryText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        workout.nutrition!.formattedSummary(isEn: isEn),
                        style: TextStyle(fontSize: 13, color: primaryText),
                      ),
                    ],
                  ),
                ),
              ],

              // Google Kalender & .ics Export (hinter Feature-Flag für V3/V4 ausgeblendet)
              if (FeatureFlags.enableCalendarTransfer) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('workout_detail_google_calendar_button'),
                      icon: Icon(Icons.event_outlined, size: 16, color: accent),
                      label: Text(
                        isEn ? 'Add to Google Calendar' : 'In Google Kalender',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      onPressed: () async {
                        final uri =
                            CalendarIcsService.buildGoogleCalendarUrl(workout);
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      },
                    ),
                    OutlinedButton.icon(
                      key: const Key('workout_detail_ics_export_button'),
                      icon: Icon(
                        Icons.download_outlined,
                        size: 16,
                        color: accent,
                      ),
                      label: Text(
                        isEn ? 'Export .ics' : '.ics herunterladen',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      onPressed: () async {
                        final ics =
                            CalendarIcsService.buildIcsForWorkouts([workout]);
                        final ok = await downloadIcsFile(
                          filename: 'orbit_${workout.localDate}.ics',
                          icsContent: ics,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? (isEn
                                        ? 'Downloaded orbit_${workout.localDate}.ics.'
                                        : 'orbit_${workout.localDate}.ics heruntergeladen.')
                                    : (isEn
                                        ? 'Use "Add to Google Calendar" on mobile.'
                                        : 'Nutze am Handy direkt „In Google Kalender“.'),
                              ),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 18),

              // Visuelle Block-Grafik (WorkoutProfileChart mit Fallback auf flachen Balken)
              Text(
                isEn
                    ? 'Workout Profile (${steps.length} blocks)'
                    : 'Trainingsprofil (${steps.length} Blöcke)',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 8),
              if (parsedStructure != null)
                WorkoutProfileChart(
                  structure: parsedStructure,
                  thresholds: thresholds,
                  height: 112,
                )
              else
                _buildFullWidthBlockBar(
                  steps,
                  isDark: isDark,
                  subtleBg: subtleBg,
                  borderColor: borderColor,
                ),

              const SizedBox(height: 18),

              // Detaillierte Schritt-für-Schritt Blockliste
              Text(
                isEn
                    ? 'Detailed Blocks & Zone Targets'
                    : 'Detaillierte Block-Schritte & Zielwerte',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 8),
              ...steps.map(
                (step) => _buildStepTile(
                  step,
                  isDark: isDark,
                  cardBg: cardBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  accent: accent,
                ),
              ),

              // Einheits-Kommentare inkl. „Im Chat teilen“ (Phase 2.6, strikt hinter isV2Enabled)
              if (ref.watch(
                    releaseConfigProvider.select((cfg) => cfg.isV2Enabled),
                  ) &&
                  workout.id.isNotEmpty) ...[
                const SizedBox(height: 16),
                V2TrainingCommentsSection(
                  parentCollection: 'plannedWorkouts',
                  parentId: workout.id,
                  athleteId: workout.athleteId,
                  coachId: workout.coachId,
                  languageCode: lang,
                  plannedWorkoutSnapshot: PlannedWorkoutShareSnapshot(
                    plannedWorkoutId: workout.id,
                    title: workout.title,
                    sport: workout.sport,
                    date: workout.localDate,
                    plannedDurationSec: workout.plannedDurationSec,
                    plannedLoad: workout.plannedLoad,
                    nutritionSummary:
                        workout.nutrition?.formattedSummary(isEn: isEn),
                  ),
                ),
              ],

              // Soll-Ist Abgleich (falls verknüpft)
              if (linkedActivity != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: successColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border:
                        Border.all(color: successColor.withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 18,
                            color: successColor,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${isEn ? 'Completed' : 'Absolviert'}: ${linkedActivity.title}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: successColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _buildComparisonText(workout, linkedActivity),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: primaryText),
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () async {
                          await repo.unlinkActivity(
                            workoutId: workout.id,
                            activityId: linkedActivity!.id,
                          );
                          invalidateWorkouts();
                          if (context.mounted) Navigator.pop(context);
                        },
                        icon: const Icon(Icons.link_off, size: 16),
                        label: Text(
                          isEn ? 'Unlink activity' : 'Zuordnung aufheben',
                        ),
                        style: TextButton.styleFrom(
                          foregroundColor: successColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Manuelle Zuordnung anbieten, falls noch offen und passende Aktivität vorliegt
              if (workout.isPlanned && sameDayUnmatched.isNotEmpty) ...[
                const SizedBox(height: 18),
                Text(
                  isEn
                      ? 'Link today\'s activity:'
                      : 'Aktivität von heute zuordnen:',
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 8),
                for (final act in sameDayUnmatched)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _getSportIcon(act.sport),
                          color: AppColors.resolveSportColor(
                            act.sport,
                            isDark: isDark,
                          ),
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                act.title,
                                style: TextStyle(
                                  color: primaryText,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                '${(act.durationSec / 60).toStringAsFixed(0)} min · ${act.sport}',
                                style: TextStyle(
                                  color: secondaryText,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: onAccent,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                          ),
                          onPressed: () async {
                            await repo.linkActivity(
                              workoutId: workout.id,
                              activityId: act.id,
                              matchStatus: 'MANUAL',
                            );
                            invalidateWorkouts();
                            if (context.mounted) Navigator.pop(context);
                          },
                          child: Text(
                            isEn ? 'Link' : 'Zuordnen',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],

              const SizedBox(height: 20),

              // Reaktive Workout-Aktionen (Status aktualisieren & verschieben)
              Text(
                isEn ? 'Actions' : 'Aktionen',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 10),

              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!workout.isCompleted)
                    ActionChip(
                      key: const Key('workout_action_mark_completed'),
                      backgroundColor: successColor.withValues(alpha: 0.14),
                      side: BorderSide(color: successColor.withValues(alpha: 0.4)),
                      avatar: Icon(
                        Icons.check_circle_outline,
                        size: 16,
                        color: successColor,
                      ),
                      label: Text(
                        isEn ? 'Mark completed' : 'Als erledigt markieren',
                        style: TextStyle(
                          color: primaryText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: () async {
                        await repo.markCompleted(workout.id);
                        invalidateWorkouts();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ActionChip(
                    key: const Key('workout_action_postpone_tomorrow'),
                    backgroundColor: subtleBg,
                    side: BorderSide(color: borderColor),
                    avatar: Icon(
                      Icons.calendar_today,
                      size: 16,
                      color: accent,
                    ),
                    label: Text(
                      isEn ? 'Move to tomorrow' : 'Auf morgen verschieben',
                      style: TextStyle(color: primaryText),
                    ),
                    onPressed: () async {
                      final current = DateTime.tryParse(workout.localDate) ??
                          DateTime.now();
                      final tomorrow = current.add(const Duration(days: 1));
                      final dateStr = DateFormat('yyyy-MM-dd').format(tomorrow);
                      await repo.reschedule(
                        workoutId: workout.id,
                        newLocalDate: dateStr,
                      );
                      invalidateWorkouts();
                      if (context.mounted) Navigator.pop(context);
                    },
                  ),
                  ActionChip(
                    key: const Key('workout_action_pick_date'),
                    backgroundColor: subtleBg,
                    side: BorderSide(color: borderColor),
                    avatar: Icon(
                      Icons.date_range,
                      size: 16,
                      color: accent,
                    ),
                    label: Text(
                      isEn ? 'Pick date...' : 'Datum wählen...',
                      style: TextStyle(color: primaryText),
                    ),
                    onPressed: () async {
                      final initial = DateTime.tryParse(workout.localDate) ??
                          DateTime.now();
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: initial,
                        firstDate: DateTime(2025),
                        lastDate: DateTime(2030),
                      );
                      if (picked != null) {
                        final dateStr = DateFormat('yyyy-MM-dd').format(picked);
                        await repo.reschedule(
                          workoutId: workout.id,
                          newLocalDate: dateStr,
                        );
                        invalidateWorkouts();
                        if (context.mounted) Navigator.pop(context);
                      }
                    },
                  ),
                  if (!workout.isSkipped && !workout.isCompleted)
                    ActionChip(
                      key: const Key('workout_action_mark_skipped'),
                      backgroundColor: subtleBg,
                      side: BorderSide(color: borderColor),
                      avatar: Icon(
                        Icons.cancel_outlined,
                        size: 16,
                        color: errorColor,
                      ),
                      label: Text(
                        isEn ? 'Mark skipped' : 'Als übersprungen markieren',
                        style: TextStyle(color: primaryText),
                      ),
                      onPressed: () async {
                        await repo.markSkipped(workout.id);
                        invalidateWorkouts();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  if (workout.isSkipped || workout.isCompleted)
                    ActionChip(
                      key: const Key('workout_action_reopen'),
                      backgroundColor: subtleBg,
                      side: BorderSide(color: borderColor),
                      avatar: Icon(
                        Icons.refresh,
                        size: 16,
                        color: accent,
                      ),
                      label: Text(
                        isEn ? 'Reopen' : 'Wieder öffnen',
                        style: TextStyle(color: primaryText),
                      ),
                      onPressed: () async {
                        await repo.markPlanned(workout.id);
                        invalidateWorkouts();
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rendert den durchgehenden, proportionalen Z1–Z7 Block-Balken über die volle Breite.
  Widget _buildFullWidthBlockBar(
    List<ExtractedWorkoutStep> steps, {
    required bool isDark,
    required Color subtleBg,
    required Color borderColor,
  }) {
    if (steps.isEmpty) return const SizedBox.shrink();
    final totalDuration = steps.fold<int>(0, (acc, s) => acc + s.durationSec);

    return RepaintBoundary(
      child: Container(
        height: 50,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(
          color: subtleBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: steps.map((s) {
            final flexVal = totalDuration > 0
                ? ((s.durationSec / totalDuration) * 100).round().clamp(1, 100)
                : 1;
            final heightFraction = (s.zone / 7.0).clamp(0.28, 1.0);
            final zColor = AppColors.zoneColor(s.zone, isDark: isDark);

            return Expanded(
              flex: flexVal,
              child: Container(
                height: 44 * heightFraction,
                margin: const EdgeInsets.symmetric(horizontal: 0.5),
                decoration: BoxDecoration(
                  color: zColor,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(3)),
                ),
                child: Center(
                  child: s.durationSec >= 120 && flexVal >= 8
                      ? Text(
                          'Z${s.zone}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  /// Rendert eine einzelne Block-Kachel mit Zonenfarbe (`Z1–Z7`) und berechneten Zielwerten.
  Widget _buildStepTile(
    ExtractedWorkoutStep step, {
    required bool isDark,
    required Color cardBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
  }) {
    final zColor = AppColors.zoneColor(step.zone, isDark: isDark);
    return Container(
      key: Key('workout_step_${step.stepIndex}'),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(width: 4, color: zColor),
            Expanded(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  children: [
                    // Block-Nummer & Bezeichnung
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${step.stepIndex} ${step.label}',
                            style: TextStyle(
                              color: primaryText,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            step.cadenceLabel != null &&
                                    step.cadenceLabel!.isNotEmpty
                                ? '${step.formattedDuration} · ${step.cadenceLabel}'
                                : step.formattedDuration,
                            style: TextStyle(
                              color: secondaryText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (step.note != null && step.note!.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(
                              step.note!,
                              style: TextStyle(
                                color: secondaryText,
                                fontSize: 11.5,
                                fontStyle: FontStyle.italic,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),

                    // Zone & % Intensität
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: zColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: zColor.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        'Z${step.zone} (${step.intensityPercentLabel})',
                        style: TextStyle(
                          color: zColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5,
                        ),
                      ),
                    ),

                    const SizedBox(width: 8),

                    // Konkrete Zielwerte (Watt / Pace / HR)
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (step.targetWattsLabel != null)
                            Text(
                              step.targetWattsLabel!,
                              style: TextStyle(
                                color: accent,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          if (step.targetPaceLabel != null)
                            Text(
                              step.targetPaceLabel!,
                              style: TextStyle(
                                color: isDark
                                    ? AppColors.z2Dark
                                    : AppColors.z2Light,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          if (step.targetHrLabel != null)
                            Text(
                              step.targetHrLabel!,
                              style: TextStyle(
                                color: AppColors.statusError(isDark: isDark),
                                fontSize: 11.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rendert eine kompakte Kennzahlen-Spalte in der Kopfbox.
  Widget _buildInfoColumn(
    String label,
    String value, {
    required Color primaryText,
    required Color secondaryText,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: secondaryText, fontSize: 11.5)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: primaryText,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  /// Baut den kompakten Soll-/Ist-Vergleichstext.
  String _buildComparisonText(PlannedWorkout plan, Activity act) {
    if (plan.plannedDurationSec == 0) {
      return 'Dauer: ${(act.durationSec / 60).toStringAsFixed(0)} min';
    }
    final percent = (act.durationSec / plan.plannedDurationSec) * 100;
    return '${percent.toStringAsFixed(0)} % der geplanten Dauer (${(act.durationSec / 60).toStringAsFixed(0)} min absolviert).';
  }

  /// Liefert das passende Sportart-Icon.
  IconData _getSportIcon(String sport) {
    switch (sport.toUpperCase()) {
      case 'SWIM':
        return Icons.pool;
      case 'BIKE':
        return Icons.directions_bike;
      case 'RUN':
        return Icons.directions_run;
      case 'STRENGTH':
        return Icons.fitness_center;
      case 'TRIATHLON':
        return Icons.sports_score;
      default:
        return Icons.sports;
    }
  }
}
