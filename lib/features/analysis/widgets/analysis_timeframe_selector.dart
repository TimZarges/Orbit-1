import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/analysis_timeframe.dart';

/// Auswahlelement für den Analyse-Zeitraum (Woche / Monat / Saison).
class AnalysisTimeframeSelector extends StatelessWidget {
  final AnalysisTimeframe selected;
  final ValueChanged<AnalysisTimeframe> onSelected;

  const AnalysisTimeframeSelector({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    return Container(
      decoration: BoxDecoration(
        color: subtleBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: AnalysisTimeframe.values.map((timeframe) {
          final isSelected = timeframe == selected;
          return Expanded(
            child: Semantics(
              button: true,
              selected: isSelected,
              label: 'Zeitraum ${timeframe.labelDe}',
              child: InkWell(
                onTap: () => onSelected(timeframe),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isSelected ? cardBg : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: isSelected
                        ? Border.all(color: accent.withValues(alpha: 0.45))
                        : null,
                  ),
                  child: Text(
                    timeframe.labelDe,
                    style: AppTypography.bodySmall.copyWith(
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.w500,
                      color: isSelected ? primaryText : secondaryText,
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
