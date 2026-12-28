/// Datei-Header: `lib/features/home/widgets/race_countdown_card.dart`
/// Zweck: Theme-konforme Saisonziel- und Wettkampf-Countdown-Karte (A-, B-, C-Rennen)
/// ohne Drop-Shadow und ohne Volt-Fläche im Light Mode (`COLOR_SYSTEM_V1.md`).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/home/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/race_goal.dart';

/// Karte mit Countdown zum persönlichen Hauptwettkampf (A-, B- oder C-Priorität).
class RaceCountdownCard extends StatelessWidget {
  final RaceGoal raceGoal;
  final VoidCallback? onEdit;
  final VoidCallback? onTap;

  /// Erstellt eine [RaceCountdownCard].
  const RaceCountdownCard({
    super.key,
    required this.raceGoal,
    this.onEdit,
    this.onTap,
  });

  /// Liefert die kontrastgeprüfte Hintergrundfarbe des Prioritäts-Badges.
  Color _getPriorityBgColor({required bool isDark}) {
    switch (raceGoal.priority.toUpperCase()) {
      case 'A':
        return AppColors.primaryAccent(isDark: isDark);
      case 'B':
        return isDark ? const Color(0xFF0284C7) : const Color(0xFF0369A1);
      case 'C':
      default:
        return AppColors.subtleSurface(isDark: isDark);
    }
  }

  /// Liefert die kontrastgeprüfte Textfarbe des Prioritäts-Badges.
  Color _getPriorityTextColor({required bool isDark}) {
    switch (raceGoal.priority.toUpperCase()) {
      case 'A':
        return AppColors.onPrimaryAccent(isDark: isDark);
      case 'B':
        return Colors.white;
      case 'C':
      default:
        return AppColors.primaryText(isDark: isDark);
    }
  }

  /// Liefert das passende Sportart-Icon für den Wettkampf.
  IconData _getSportIcon() {
    switch (raceGoal.sport.toUpperCase()) {
      case 'BIKE':
        return Icons.directions_bike;
      case 'RUN':
        return Icons.directions_run;
      case 'SWIM':
        return Icons.pool;
      case 'TRIATHLON':
      default:
        return Icons.emoji_events_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accentColor = AppColors.primaryAccent(isDark: isDark);
    final priorityBg = _getPriorityBgColor(isDark: isDark);
    final priorityText = _getPriorityTextColor(isDark: isDark);

    final days = raceGoal.daysRemaining;
    final isUpcoming = days >= 0;

    return Semantics(
      container: true,
      label:
          'Wettkampf ${raceGoal.title}, Priorität ${raceGoal.priority}, am ${raceGoal.date}. ${raceGoal.formattedCountdown}',
      child: InkWell(
        onTap: onTap ?? onEdit,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Kopfzeile: Saisonziel & Prioritäts-Badge
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: subtleBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            _getSportIcon(),
                            size: 18,
                            color: accentColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'Saisonziel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label
                                .copyWith(color: secondaryText),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Prioritäts-Badge
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: priorityBg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${raceGoal.priority}-Rennen',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.label.copyWith(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                              color: priorityText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (onEdit != null)
                    IconButton(
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: secondaryText,
                      ),
                      onPressed: onEdit,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      tooltip: 'Wettkampf bearbeiten',
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Wettkampf-Titel
              Text(
                raceGoal.title,
                style: AppTypography.headline.copyWith(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 6),

              // Details: Distanz, Zielzeit oder Ziel-Watt
              if (raceGoal.distance != null ||
                  raceGoal.targetTime != null ||
                  raceGoal.targetPowerWatts != null) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (raceGoal.distance != null) ...[
                      Text(
                        raceGoal.distance!,
                        style: TextStyle(
                          fontSize: 12,
                          color: secondaryText,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (raceGoal.targetTime != null ||
                          raceGoal.targetPowerWatts != null)
                        Text('•', style: TextStyle(color: secondaryText)),
                    ],
                    if (raceGoal.targetTime != null) ...[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.timer_outlined,
                            size: 14,
                            color: primaryText,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Ziel: ${raceGoal.targetTime}',
                            style: TextStyle(
                              fontSize: 12,
                              color: primaryText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (raceGoal.targetPowerWatts != null) ...[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bolt_outlined,
                            size: 14,
                            color: AppColors.channelPowerFor(isDark: isDark),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${raceGoal.targetPowerWatts} W',
                            style: TextStyle(
                              fontSize: 12,
                              color: primaryText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
              ],

              // Countdown-Hervorhebung
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isUpcoming
                            ? accentColor.withValues(alpha: 0.14)
                            : subtleBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        raceGoal.formattedCountdown,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          fontWeight: FontWeight.bold,
                          color: isUpcoming ? accentColor : secondaryText,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    raceGoal.date,
                    style: AppTypography.label.copyWith(color: secondaryText),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
