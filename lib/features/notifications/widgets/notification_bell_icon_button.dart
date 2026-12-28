/// Datei-Header: `lib/features/notifications/widgets/notification_bell_icon_button.dart`
/// Zweck: AppBar-Glockensymbol mit dezentem Ungelesen-Badge gemäß
/// `docs/design/COLOR_SYSTEM_V1.md` (Light Mode: Logo-Navy `#001F47` + weißer Text,
/// kein Volt; Dark Mode: Logo-Volt `#CDFB17` + Navy-Text) für ORBIT V2.0.0 Phase 2.6.
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/notifications/widgets/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../settings/providers/settings_provider.dart';
import '../providers/notifications_provider.dart';
import 'notification_center_sheet.dart';

/// Interaktiver AppBar-Button mit Benachrichtigungsglocke und Ungelesen-Badge.
///
/// Was: Beobachtet `unreadNotificationsCountProvider` und öffnet beim Tipp das
/// [NotificationCenterSheet].
/// Warum: Hält sich strikt an das ORBIT-Farbsystem (kein Volt auf hellem Grund).
class NotificationBellIconButton extends ConsumerWidget {
  /// Erstellt den [NotificationBellIconButton].
  const NotificationBellIconButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unreadCount = ref.watch(unreadNotificationsCountProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          key: const Key('notification_bell_button'),
          icon: const Icon(Icons.notifications_outlined),
          tooltip: lang == 'en' ? 'Notifications' : 'Mitteilungen',
          onPressed: () {
            NotificationCenterSheet.show(context);
          },
        ),
        if (unreadCount > 0)
          Positioned(
            right: 6,
            top: 6,
            child: IgnorePointer(
              child: Container(
                key: const Key('notification_unread_badge'),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text(
                    unreadCount > 9 ? '9+' : '$unreadCount',
                    style: TextStyle(
                      color: onAccent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
