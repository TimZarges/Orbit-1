import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';

/// Modal mit einer Übersicht aller Tastaturkürzel im Coach-Desktop.
class KeyboardShortcutsDialog extends StatelessWidget {
  const KeyboardShortcutsDialog({super.key});

  static void show(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) => const KeyboardShortcutsDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final primaryText = AppColors.primaryText(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      backgroundColor:
          isDark ? AppColors.darkElevatedSurface : AppColors.lightCardSurface,
      child: Container(
        padding: const EdgeInsets.all(24),
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: subtleBg,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.keyboard_outlined,
                        size: 20,
                        color: accent,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'Tastaturkürzel (Coach)',
                      style: AppTypography.title.copyWith(
                        fontSize: 18,
                        color: primaryText,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Schließen',
                ),
              ],
            ),
            const SizedBox(height: 20),
            Divider(height: 1, color: AppColors.cardBorderFor(isDark: isDark)),
            const SizedBox(height: 16),
            _buildShortcutRow('?', 'Diese Übersicht öffnen', isDark: isDark),
            _buildShortcutRow(
              'Cmd + K  /  Strg + K',
              'Athleten-Suche fokussieren',
              isDark: isDark,
            ),
            _buildShortcutRow('/', 'Schnellsuche im Raster', isDark: isDark),
            _buildShortcutRow(
              'Alt + Ziehen',
              'Einheit duplizieren / kopieren',
              isDark: isDark,
            ),
            _buildShortcutRow(
              'Pfeiltasten ↑ ↓',
              'In der Athletenliste navigieren',
              isDark: isDark,
            ),
            _buildShortcutRow(
              'Enter',
              'Ausgewählten Athleten öffnen',
              isDark: isDark,
            ),
            _buildShortcutRow(
              'Esc',
              'Suche / Dialoge schließen',
              isDark: isDark,
            ),
            const SizedBox(height: 20),
            Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).pop(),
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Verstanden'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rendert eine einzelne Tastaturkürzel-Zeile mit Theme-konformen Farben.
  Widget _buildShortcutRow(
    String keys,
    String description, {
    required bool isDark,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.subtleSurface(isDark: isDark),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.cardBorderFor(isDark: isDark),
              ),
            ),
            child: Text(
              keys,
              style: AppTypography.label.copyWith(
                fontWeight: FontWeight.bold,
                color: AppColors.primaryText(isDark: isDark),
                fontFamily: 'monospace',
              ),
            ),
          ),
          Text(
            description,
            style: AppTypography.body.copyWith(
              fontSize: 13,
              color: AppColors.secondaryText(isDark: isDark),
            ),
          ),
        ],
      ),
    );
  }
}
