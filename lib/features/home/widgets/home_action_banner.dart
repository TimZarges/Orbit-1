/// Datei-Header: `lib/features/home/widgets/home_action_banner.dart`
/// Zweck: Ruhige, kontraststarke Aktions-Banner auf der Heute-Ansicht (z. B. neue
/// Schwellenwerte, ungelesene Trainer-Nachrichten, offene Workout-Zuordnungen).
/// Strikt gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light: `#EEF2F7` + `1 px` Border
/// + Navy-CTA; Dark: Elevated Surface + `1 px` Border + Volt-CTA).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/home/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';

/// Banner für ausstehende Aktionen (z. B. neue Schwellenwerte, ungelesene Nachrichten, Zuordnung).
class HomeActionBanner extends StatelessWidget {
  final int pendingThresholdsCount;
  final int unreadChatMessagesCount;
  final int unmatchedActivitiesCount;
  final VoidCallback? onThresholdsTap;
  final VoidCallback? onChatTap;
  final VoidCallback? onMatchTap;

  /// Erstellt ein [HomeActionBanner].
  const HomeActionBanner({
    super.key,
    this.pendingThresholdsCount = 0,
    this.unreadChatMessagesCount = 0,
    this.unmatchedActivitiesCount = 0,
    this.onThresholdsTap,
    this.onChatTap,
    this.onMatchTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final items = <Widget>[];

    if (pendingThresholdsCount > 0) {
      items.add(
        _buildBannerTile(
          isDark: isDark,
          icon: Icons.auto_awesome,
          title:
              '$pendingThresholdsCount neuer Schwellenwert-Vorschlag verfügbar',
          actionLabel: 'Prüfen',
          onTap: onThresholdsTap,
        ),
      );
    }

    if (unreadChatMessagesCount > 0) {
      items.add(
        _buildBannerTile(
          isDark: isDark,
          icon: Icons.chat_bubble_outline,
          title: unreadChatMessagesCount == 1
              ? '1 neue Nachricht von deinem Trainer'
              : '$unreadChatMessagesCount neue Nachrichten von deinem Trainer',
          actionLabel: 'Chat',
          onTap: onChatTap,
        ),
      );
    }

    if (unmatchedActivitiesCount > 0) {
      items.add(
        _buildBannerTile(
          isDark: isDark,
          icon: Icons.link,
          title: 'Einheit noch keinem geplanten Workout zugeordnet',
          actionLabel: 'Zuordnen',
          onTap: onMatchTap,
        ),
      );
    }

    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      children: items
          .map(
            (w) => Padding(padding: const EdgeInsets.only(bottom: 10), child: w),
          )
          .toList(),
    );
  }

  /// Baut eine ruhige, theme-konforme Aktionszeile ohne Volt-Fläche im Light Mode.
  Widget _buildBannerTile({
    required bool isDark,
    required IconData icon,
    required String title,
    required String actionLabel,
    VoidCallback? onTap,
  }) {
    final bgColor = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final accentColor = AppColors.primaryAccent(isDark: isDark);
    final onAccentColor = AppColors.onPrimaryAccent(isDark: isDark);
    final textColor = AppColors.primaryText(isDark: isDark);

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: accentColor, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              style: AppTypography.bodySmall.copyWith(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: textColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: onTap,
            style: ElevatedButton.styleFrom(
              backgroundColor: accentColor,
              foregroundColor: onAccentColor,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              actionLabel,
              style: AppTypography.label.copyWith(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: onAccentColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
