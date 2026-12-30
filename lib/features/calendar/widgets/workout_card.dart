/// Datei-Header: `lib/features/calendar/widgets/workout_card.dart`
/// Zweck: Einheitliche, wiederverwendbare Karte für geplante Trainingseinheiten
/// im Kalender (Woche, Monat, Liste) mit proportionaler Z1–Z7-Mini-Block-Vorschau,
/// Ernährungs-Badge und strikter `COLOR_SYSTEM_V1.md`-Treue (Light & Dark Mode).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/calendar/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/localization/app_strings.dart';
import '../../../core/utils/orbit_date_formatter.dart';
import '../../workout_builder/models/workout_builder_models.dart';
import '../../workout_builder/widgets/orbit_workout_code_badge.dart';
import '../../workout_builder/widgets/workout_profile_chart.dart';
import '../domain/workout_block_extractor.dart';
import '../models/planned_workout.dart';

/// Einheitliche, wiederverwendbare Karte für geplante Trainingseinheiten im Kalender.
///
/// Was: Stellt geplante Einheiten klar unterscheidbar von absolvierten Aktivitäten
/// dar — mit Sportart-Farbstreifen (markenunabhängig), Status-Badge (`Geplant`,
/// `Erledigt`, `Übersprungen`), Dauer, Verpflegungshinweis und Z1–Z7-Mini-Vorschau.
/// Warum: Vollständig kompatibel mit Light & Dark Mode gemäß `COLOR_SYSTEM_V1.md`.
class WorkoutCard extends StatelessWidget {
  /// Das anzuzeigende geplante Workout.
  final PlannedWorkout workout;

  /// Optionaler Klick-Handler (z. B. zum Öffnen des [WorkoutDetailSheet]).
  final VoidCallback? onTap;

  /// Ob das Datum zusätzlich angezeigt werden soll (z. B. in Listenansichten).
  final bool showDate;

  /// Optionaler Callback zum Nach-oben-Verschieben innerhalb desselben Tages.
  final VoidCallback? onMoveUp;

  /// Optionaler Callback zum Nach-unten-Verschieben innerhalb desselben Tages.
  final VoidCallback? onMoveDown;

  /// Erstellt eine [WorkoutCard].
  const WorkoutCard({
    super.key,
    required this.workout,
    this.onTap,
    this.showDate = false,
    this.onMoveUp,
    this.onMoveDown,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final sportColor =
        AppColors.resolveSportColor(workout.sport, isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final cardBorder = AppColors.cardBorderFor(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);

    final Color statusBadgeColor;
    final String statusText;
    final IconData statusIcon;

    if (workout.isCompleted) {
      statusBadgeColor = AppColors.statusSuccess(isDark: isDark);
      statusText = 'Erledigt';
      statusIcon = Icons.check_circle_outline;
    } else if (workout.isSkipped) {
      statusBadgeColor = secondaryText;
      statusText = 'Übersprungen';
      statusIcon = Icons.cancel_outlined;
    } else {
      statusBadgeColor = AppColors.statusWarning(isDark: isDark);
      statusText = 'Geplant';
      statusIcon = Icons.schedule;
    }

    // Blöcke für die Mini-Vorschau extrahieren
    final extractedSteps = WorkoutBlockExtractor.extractSteps(workout);

    return Container(
      key: Key('calendar_planned_workout_card_${workout.id}'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Linksbündiger, markenunabhängiger Disziplin-Farbbalken
                Container(width: 4, color: sportColor),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (workout.effectiveTemplateCode != null) ...[
                              OrbitWorkoutCodeBadge(
                                key: Key(
                                  'workout_card_code_${workout.id}',
                                ),
                                code: workout.effectiveTemplateCode!,
                                compact: true,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Icon(
                              _getSportIcon(workout.sport),
                              size: 16,
                              color: sportColor,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              AppStrings.sportLabel(workout.sport),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: sportColor,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (showDate) ...[
                              const SizedBox(width: 8),
                              Text(
                                OrbitDateFormatter.formatDateString(
                                  workout.localDate,
                                ),
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: secondaryText,
                                ),
                              ),
                            ],
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusBadgeColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    statusIcon,
                                    size: 12,
                                    color: statusBadgeColor,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    statusText,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: statusBadgeColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (onMoveUp != null || onMoveDown != null) ...[
                              const SizedBox(width: 4),
                              if (onMoveUp != null)
                                IconButton(
                                  key: Key('workout_move_up_${workout.id}'),
                                  icon: Icon(
                                    Icons.keyboard_arrow_up,
                                    size: 18,
                                    color: secondaryText,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                    minHeight: 26,
                                  ),
                                  tooltip: 'Nach oben verschieben',
                                  onPressed: onMoveUp,
                                ),
                              if (onMoveDown != null)
                                IconButton(
                                  key: Key('workout_move_down_${workout.id}'),
                                  icon: Icon(
                                    Icons.keyboard_arrow_down,
                                    size: 18,
                                    color: secondaryText,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 26,
                                    minHeight: 26,
                                  ),
                                  tooltip: 'Nach unten verschieben',
                                  onPressed: onMoveDown,
                                ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          workout.cleanTitle,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: primaryText,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Text(
                              workout.formattedDuration,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            if (workout.formattedDistance != null) ...[
                              Text(
                                ' · ',
                                style: TextStyle(color: secondaryText),
                              ),
                              Text(
                                workout.formattedDistance!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: secondaryText,
                                ),
                              ),
                            ],
                            if (workout.plannedLoad != null) ...[
                              Text(
                                ' · ',
                                style: TextStyle(color: secondaryText),
                              ),
                              Text(
                                '${workout.plannedLoad!.toStringAsFixed(0)} Load',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: secondaryText,
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (workout.nutrition != null &&
                            workout.nutrition!.hasContent) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.local_drink_outlined,
                                size: 12,
                                color: secondaryText,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  workout.nutrition!
                                      .formattedSummary(isEn: false),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: secondaryText,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        // Konsistente Z1–Z7 Mini-Blockleiste
                        _buildMiniBlockBar(
                          extractedSteps,
                          isDark: isDark,
                          subtleBg: subtleBg,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Baut einen farbkodierten Z1–Z7 Mini-Blockbalken, der die Struktur des Workouts visualisiert.
  Widget _buildMiniBlockBar(
    List<ExtractedWorkoutStep> steps, {
    required bool isDark,
    required Color subtleBg,
  }) {
    if (steps.isEmpty) return const SizedBox.shrink();

    if (workout.structure != null) {
      try {
        final raw = workout.structure!;
        final normalized = raw.containsKey('schemaVersion')
            ? raw
            : <String, dynamic>{'schemaVersion': 1, ...raw};
        final struct = WorkoutStructure.migrateStructure(normalized);
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: WorkoutProfileChart(
            structure: struct,
            height: 24,
            showLabels: false,
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          ),
        );
      } catch (e) {
        debugPrint('[WorkoutCard] Fallback auf flache Block-Balken: $e');
      }
    }

    final totalDuration = steps.fold<int>(0, (sum, s) => sum + s.durationSec);
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 20,
          color: subtleBg,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: steps.map((s) {
              final flexVal = totalDuration > 0
                  ? ((s.durationSec / totalDuration) * 100)
                      .round()
                      .clamp(1, 100)
                  : 1;
              final heightFraction = (s.zone / 7.0).clamp(0.28, 1.0);
              return Expanded(
                flex: flexVal,
                child: Container(
                  height: 16 * heightFraction,
                  color: AppColors.zoneColor(s.zone, isDark: isDark),
                  margin: const EdgeInsets.symmetric(horizontal: 0.5),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  /// Liefert das Disziplin-Icon.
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
