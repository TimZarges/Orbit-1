/// Datei-Header: `lib/features/notifications/services/notification_service.dart`
/// Zweck: Verwaltung von kontextbezogenen Push-Berechtigungen (mit farbsystemkonformem
/// Light-/Dark-Dialog nach `docs/design/COLOR_SYSTEM_V1.md`) und Deep-Link-Routing
/// beim Tippen auf Benachrichtigungen.
/// Architektur-Einordnung: Service-Schicht (`lib/features/notifications/services/`).
library;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../repositories/notification_repository.dart';

/// Service zur Verwaltung von Push-Berechtigungen im Kontext, Notification Channels und Deep Linking.
class NotificationService {
  final NotificationRepository _repository;

  /// Erstellt den [NotificationService].
  NotificationService({NotificationRepository? repository})
      : _repository = repository ?? NotificationRepository();

  /// Zugriff auf das zugrundeliegende NotificationRepository.
  NotificationRepository get repository => _repository;

  /// Fragt die Push-Berechtigung im Kontext an (z. B. nach Trainer-Verknüpfung oder beim ersten Chat).
  /// Zeigt vorher eine verständliche Erklärung gemäß `COLOR_SYSTEM_V1.md` (Light = Navy, Dark = Volt).
  static Future<bool> requestPermissionInContext(
    BuildContext context, {
    required String contextReason,
  }) async {
    final granted = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final accent = AppColors.primaryAccent(isDark: isDark);
        final onAccent = isDark ? AppColors.navy : AppColors.white;
        final primaryText = AppColors.primaryText(isDark: isDark);
        final secondaryText = AppColors.secondaryText(isDark: isDark);
        final subtleBg = AppColors.subtleSurface(isDark: isDark);
        return AlertDialog(
          backgroundColor: AppColors.cardBg(isDark: isDark),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
          title: Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                color: accent,
                size: 24,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Benachrichtigungen',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                    color: primaryText,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                contextReason,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.bedtime_outlined,
                      size: 16,
                      color: secondaryText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pushes beachten deine Ruhezeiten und enthalten keine sensiblen Gesundheitsdaten.',
                        style: TextStyle(fontSize: 11.5, color: secondaryText),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'Nicht jetzt',
                style: TextStyle(color: secondaryText),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: onAccent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(
                'Aktivieren',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: onAccent,
                ),
              ),
            ),
          ],
        );
      },
    );

    return granted ?? false;
  }

  /// Verarbeitet eingehende Deep Links aus Notification Clicks.
  static void handleNotificationClick(
    BuildContext context,
    Map<String, dynamic> data,
  ) {
    // 1. Explizite Route prüfen (z. B. '/activities/act_123', '/health', '/thresholds')
    final explicitRoute = data['route'] as String?;
    if (explicitRoute != null && explicitRoute.isNotEmpty) {
      context.push(explicitRoute);
      return;
    }

    final type = (data['type'] as String?)?.toUpperCase();
    switch (type) {
      case 'ACTIVITY':
      case 'ACTIVITY_ANALYSIS':
        final activityId = data['activityId'] as String?;
        if (activityId != null && activityId.isNotEmpty) {
          context.push('/activities/$activityId');
        } else {
          context.push('/');
        }
        break;
      case 'HEALTH':
      case 'RECOVERY_BRIEFING':
        context.push('/health');
        break;
      case 'THRESHOLD':
        context.push('/thresholds');
        break;
      case 'CHAT':
        final chatId = data['chatId'] as String?;
        if (chatId != null && chatId.isNotEmpty) {
          context.push('/chat/$chatId');
        } else {
          context.push('/chats');
        }
        break;
      case 'WORKOUT':
      case 'CALENDAR':
        context.push('/calendar');
        break;
      case 'DIAGNOSTICS':
        context.push('/diagnostics');
        break;
      case 'SUMMARY':
        context.push('/analysis');
        break;
      default:
        context.push('/');
        break;
    }
  }
}
