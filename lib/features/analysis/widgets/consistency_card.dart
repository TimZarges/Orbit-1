import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/consistency_summary.dart';

/// Karte für Trainingskonsistenz und Regelmäßigkeit.
class ConsistencyCard extends StatelessWidget {
  final ConsistencySummary consistency;

  const ConsistencyCard({
    super.key,
    required this.consistency,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    return Semantics(
      container: true,
      label:
          'Konsistenz: ${consistency.statusTextDe}. Serie: ${consistency.streakWeeks} Wochen.',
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
            // Kopfzeile
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.calendar_today_outlined,
                      size: 20,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Konsistenz',
                      style: AppTypography.title.copyWith(color: primaryText),
                    ),
                  ],
                ),
                if (consistency.streakWeeks > 1)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: accent.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department,
                          size: 14,
                          color: accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${consistency.streakWeeks} Wochen Serie',
                          style: AppTypography.label.copyWith(
                            color: primaryText,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            // Große Kennzahl
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '${consistency.activeDays}',
                  style: AppTypography.display.copyWith(
                    fontSize: 32,
                    color: primaryText,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  ' / ${consistency.totalDays} Tage',
                  style: AppTypography.title.copyWith(
                    color: secondaryText,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '(${consistency.activePercent} % aktiv)',
                    style: AppTypography.bodySmall.copyWith(
                      color: secondaryText,
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Visuelle Punkte-Reihe (für 7-Tage-Woche oder 4-Wochen-Muster)
            Row(
              children:
                  List.generate(consistency.totalDays <= 7 ? 7 : 14, (index) {
                final isActive = index < consistency.activeDays;
                return Expanded(
                  child: Container(
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      color: isActive ? accent : borderColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 10),

            // Statustext
            Text(
              consistency.statusTextDe,
              style: AppTypography.bodySmall.copyWith(
                color: secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
