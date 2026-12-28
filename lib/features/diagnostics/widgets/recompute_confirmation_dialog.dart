/// Datei-Header: `lib/features/diagnostics/widgets/recompute_confirmation_dialog.dart`
/// Zweck: Bestätigungsdialog für die Schwellenwert-Übernahme mit optionaler
/// Neuberechnung vergangener 60 Tage (strikt nach `docs/design/COLOR_SYSTEM_V1.md`).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/diagnostics/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/threshold_proposal.dart';

/// Dialog zur Bestätigung der Schwellenwert-Übernahme mit optionaler Neuberechnung der Historie.
class RecomputeConfirmationDialog extends StatefulWidget {
  /// Der zu übernehmende Schwellenwert-Vorschlag.
  final ThresholdProposal proposal;

  /// Callback beim Abbrechen des Dialogs.
  final VoidCallback onCancel;

  /// Callback beim Bestätigen (`true` = vergangene 60 Tage neu berechnen).
  final ValueChanged<bool> onConfirm;

  /// Erstellt den [RecomputeConfirmationDialog].
  const RecomputeConfirmationDialog({
    super.key,
    required this.proposal,
    required this.onCancel,
    required this.onConfirm,
  });

  @override
  State<RecomputeConfirmationDialog> createState() =>
      _RecomputeConfirmationDialogState();
}

class _RecomputeConfirmationDialogState
    extends State<RecomputeConfirmationDialog> {
  bool _recomputePastWorkouts = false;

  @override
  Widget build(BuildContext context) {
    final proposal = widget.proposal;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      backgroundColor: cardBg,
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: subtleBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.check_circle_outline,
              color: accent,
              size: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Schwellenwert übernehmen',
              style: AppTypography.title.copyWith(color: primaryText),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Möchtest du den vorgeschlagenen Wert von ${proposal.formattedProposedValue} für ${proposal.typeLabelDe} übernehmen?',
              style: AppTypography.body.copyWith(color: primaryText),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: subtleBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: borderColor),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.calendar_today_outlined,
                    size: 18,
                    color: secondaryText,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Gültig ab heute. Bestehende Vergangenheitsdaten bleiben standardmäßig unangetastet.',
                      style: AppTypography.label.copyWith(color: secondaryText),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Divider(color: borderColor),
            const SizedBox(height: 12),
            Text(
              'Vergangene Einheiten neu berechnen?',
              style: AppTypography.title.copyWith(
                fontSize: 15,
                color: primaryText,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Berechnet ORBIT Belastung, Intensitätsfaktor und deine Formkurve für die letzten 60 Tage mit dem neuen Schwellenwert nach. (Dauer ca. 15–30 Sekunden)',
              style: AppTypography.label.copyWith(color: secondaryText),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _recomputePastWorkouts,
              onChanged: (val) {
                setState(() {
                  _recomputePastWorkouts = val ?? false;
                });
              },
              title: Text(
                'Ja, vergangene Einheiten neu berechnen',
                style: AppTypography.body.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: primaryText,
                ),
              ),
              subtitle: Text(
                'Standardmäßig deaktiviert, um historische Verläufe stabil zu halten.',
                style: AppTypography.label.copyWith(color: secondaryText),
              ),
              activeColor: accent,
              checkColor: onAccent,
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      actions: [
        TextButton(
          onPressed: widget.onCancel,
          child: Text(
            'Abbrechen',
            style: AppTypography.body.copyWith(color: secondaryText),
          ),
        ),
        ElevatedButton(
          onPressed: () => widget.onConfirm(_recomputePastWorkouts),
          style: ElevatedButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: onAccent,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            elevation: 0,
          ),
          child: Text(
            'Übernehmen',
            style: AppTypography.body.copyWith(
              fontWeight: FontWeight.bold,
              color: onAccent,
            ),
          ),
        ),
      ],
    );
  }
}
