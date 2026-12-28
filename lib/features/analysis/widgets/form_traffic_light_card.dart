import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/metrics/term_resolver.dart';
import '../models/form_traffic_light.dart';
import 'analysis_info_sheet.dart';

/// Visuelle Karte für die physiologische Form-Ampel.
class FormTrafficLightCard extends StatelessWidget {
  final FormTrafficLight form;
  final ExperienceLevel experienceLevel;

  const FormTrafficLightCard({
    super.key,
    required this.form,
    this.experienceLevel = ExperienceLevel.beginner,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final statusColor = form.statusColorFor(isDark: isDark);

    return Semantics(
      container: true,
      label:
          'Form-Ampel: Zustand ${form.titleDe}. ${form.descriptionDe}. ${form.dataBasisTextDe}.',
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
            // Kopfzeile: Titel und Info-Button
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.speed_outlined, size: 20, color: accent),
                    const SizedBox(width: 8),
                    Text(
                      'Form-Ampel',
                      style: AppTypography.title.copyWith(color: primaryText),
                    ),
                  ],
                ),
                Semantics(
                  button: true,
                  label: 'Information zur Form-Ampel anzeigen',
                  child: IconButton(
                    icon: Icon(
                      Icons.info_outline,
                      size: 20,
                      color: secondaryText,
                    ),
                    constraints:
                        const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () =>
                        AnalysisInfoSheet.showFormTrafficLight(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Status-Badge mit kontrastgeprüfter Leitfarbe (Light & Dark)
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: statusColor.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(form.icon, size: 16, color: statusColor),
                      const SizedBox(width: 6),
                      Text(
                        form.titleDe,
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

            // Physiologische Erläuterung
            Text(
              form.descriptionDe,
              style: AppTypography.bodySmall.copyWith(
                color: primaryText.withValues(alpha: 0.88),
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),

            // Kennzahlen-Zeile (Fitness, Ermüdung, Frische) bei ausreichender Datenlage
            if (form.status != FormStatus.insufficientData) ...[
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _MetricColumn(
                      label:
                          TermResolver.resolve(MetricTerm.ctl, experienceLevel),
                      value: form.ctl.round().toString(),
                      term: MetricTerm.ctl,
                      level: experienceLevel,
                    ),
                  ),
                  Container(width: 1, height: 32, color: borderColor),
                  Expanded(
                    child: _MetricColumn(
                      label:
                          TermResolver.resolve(MetricTerm.atl, experienceLevel),
                      value: form.atl.round().toString(),
                      term: MetricTerm.atl,
                      level: experienceLevel,
                    ),
                  ),
                  Container(width: 1, height: 32, color: borderColor),
                  Expanded(
                    child: _MetricColumn(
                      label:
                          TermResolver.resolve(MetricTerm.tsb, experienceLevel),
                      value: (form.tsb >= 0
                          ? '+${form.tsb.round()}'
                          : '${form.tsb.round()}'),
                      term: MetricTerm.tsb,
                      level: experienceLevel,
                      highlightColor: statusColor,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],

            // Fußnote: Datenbasis
            Row(
              children: [
                Icon(
                  Icons.history_outlined,
                  size: 14,
                  color: secondaryText,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    form.dataBasisTextDe,
                    style: AppTypography.label.copyWith(
                      color: secondaryText,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricColumn extends StatelessWidget {
  final String label;
  final String value;
  final MetricTerm term;
  final ExperienceLevel level;
  final Color? highlightColor;

  const _MetricColumn({
    required this.label,
    required this.value,
    required this.term,
    required this.level,
    this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    return InkWell(
      onTap: () =>
          AnalysisInfoSheet.showTerm(context, term: term, level: level),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label.copyWith(color: secondaryText),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.info_outline, size: 12, color: secondaryText),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: AppTypography.title.copyWith(
                fontWeight: FontWeight.bold,
                color: highlightColor ?? primaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
