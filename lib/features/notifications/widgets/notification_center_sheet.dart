/// Datei-Header: `lib/features/notifications/widgets/notification_center_sheet.dart`
/// Zweck: In-App-Mitteilungscenter für ORBIT V2.0.0 Phase 2.6 (Chat-Nachrichten,
/// erkannte PRs, geplante Trainings, absolvierte Einheiten & Kommentare) mit
/// „Alle gelesen“-Funktion, direktem Deep-Link-Sprung, DE/EN-Lokalisierung,
/// `dd.mm.yy • 24h` und strikter `COLOR_SYSTEM_V1.md`-Treue (Light & Dark).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/notifications/widgets/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../../core/routing/app_router.dart';
import '../../beta_feedback/widgets/beta_bug_reporter_sheet.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/app_notification.dart';
import '../providers/notifications_provider.dart';

/// Zentrales Bottom-Sheet für alle In-App-Mitteilungen (Chat, PRs, Trainings, Kommentare).
class NotificationCenterSheet extends ConsumerWidget {
  /// Erstellt das [NotificationCenterSheet].
  const NotificationCenterSheet({super.key});

  /// Zeigt das Mitteilungscenter als modales Bottom-Sheet an.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const NotificationCenterSheet(),
    );
  }

  /// Liefert das semantische Icon je Mitteilungstyp.
  IconData _getIconForType(NotificationType type) {
    switch (type) {
      case NotificationType.chatMessage:
        return Icons.chat_bubble_outline_rounded;
      case NotificationType.prAchieved:
        return Icons.emoji_events_outlined;
      case NotificationType.workoutPlanned:
      case NotificationType.workoutAssigned:
        return Icons.event_note_outlined;
      case NotificationType.activityCompleted:
        return Icons.check_circle_outline_rounded;
      case NotificationType.activityComment:
      case NotificationType.coachComment:
        return Icons.forum_outlined;
      case NotificationType.thresholdFound:
        return Icons.speed_rounded;
      case NotificationType.garminSynced:
        return Icons.sync_rounded;
      case NotificationType.system:
        return Icons.notifications_none_rounded;
    }
  }

  /// Liefert die kontraststarke, farbsystemkonforme Akzentfarbe je Typ (kein Volt auf Hell).
  Color _getColorForType(NotificationType type, {required bool isDark}) {
    switch (type) {
      case NotificationType.chatMessage:
      case NotificationType.activityComment:
      case NotificationType.coachComment:
        return AppColors.primaryAccent(isDark: isDark);
      case NotificationType.prAchieved:
      case NotificationType.thresholdFound:
        return isDark ? AppColors.volt : AppColors.navy;
      case NotificationType.workoutPlanned:
      case NotificationType.workoutAssigned:
        return AppColors.zoneColor(4, isDark: isDark);
      case NotificationType.activityCompleted:
        return AppColors.statusSuccess(isDark: isDark);
      case NotificationType.garminSynced:
        return AppColors.zoneColor(2, isDark: isDark);
      case NotificationType.system:
        return AppColors.secondaryText(isDark: isDark);
    }
  }

  /// Formatiert den Zeitstempel relativ (< 24h) bzw. als `dd.mm.yy • 24h`.
  String _formatTimestamp(DateTime dt, {required bool isEn}) {
    final local = dt.toLocal();
    final diff = DateTime.now().difference(local);
    if (diff.inMinutes >= 0 && diff.inMinutes < 60) {
      final mins = diff.inMinutes < 1 ? 1 : diff.inMinutes;
      return isEn ? '${mins}m ago' : 'vor $mins Min.';
    }
    if (diff.inHours >= 1 && diff.inHours < 24) {
      return isEn ? '${diff.inHours}h ago' : 'vor ${diff.inHours} Std.';
    }
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = (local.year % 100).toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$d.$m.$y • $hh:$mm';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationsAsync = ref.watch(notificationsStreamProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';

    final sheetBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    return Container(
      key: const Key('v2_notification_center_sheet'),
      height: MediaQuery.sizeOf(context).height * 0.76,
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          // Drag-Handle
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: borderColor,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.notifications_active_outlined,
                      color: accent,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      isEn ? 'Notifications' : 'Mitteilungen',
                      style: AppTypography.headline.copyWith(
                        color: primaryText,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const BetaBugReportIconButton(),
                    const SizedBox(width: 4),
                    TextButton(
                      key: const Key('mark_all_notifications_read_button'),
                      onPressed: () async {
                        try {
                          await ref
                              .read(notificationsControllerProvider)
                              .markAllAsRead();
                        } catch (e) {
                          debugPrint(
                            '[NotificationCenter] Alle-gelesen fehlgeschlagen: $e',
                          );
                        }
                      },
                      child: Text(
                        isEn ? 'Mark all read' : 'Alle gelesen',
                        style: AppTypography.label.copyWith(
                          color: accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Divider(color: borderColor, height: 1),

          // Mitteilungsliste
          Expanded(
            child: notificationsAsync.when(
              loading: () => Center(
                child: CircularProgressIndicator(color: accent),
              ),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    isEn
                        ? 'Could not load notifications.'
                        : 'Mitteilungen konnten nicht geladen werden.',
                    style: AppTypography.body.copyWith(color: secondaryText),
                  ),
                ),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.notifications_off_outlined,
                          size: 46,
                          color: secondaryText,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          isEn
                              ? 'No notifications yet'
                              : 'Keine neuen Mitteilungen',
                          style: AppTypography.body.copyWith(
                            color: secondaryText,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final item = list[index];
                    final iconColor = _getColorForType(
                      item.type,
                      isDark: isDark,
                    );
                    final isUnread = !item.isRead;

                    return InkWell(
                      key: Key('notification_item_${item.id}'),
                      onTap: () async {
                        try {
                          await ref
                              .read(notificationsControllerProvider)
                              .markAsRead(item.id);
                        } catch (e) {
                          debugPrint(
                            '[NotificationCenter] Als-gelesen fehlgeschlagen: $e',
                          );
                        }
                        final targetRoute = item.route;
                        if (context.mounted && Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        }
                        if (targetRoute != null && targetRoute.isNotEmpty) {
                          final rootCtx = rootNavigatorKey.currentContext;
                          if (rootCtx != null && rootCtx.mounted) {
                            await rootCtx.push(targetRoute);
                          }
                        }
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isUnread ? subtleBg : sheetBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isUnread ? accent : borderColor,
                            width: isUnread ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Typ-Icon-Badge
                            Container(
                              padding: const EdgeInsets.all(9),
                              decoration: BoxDecoration(
                                color: iconColor.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _getIconForType(item.type),
                                color: iconColor,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),

                            // Texte & Zeitstempel
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          item.localizedTitle(isEn: isEn),
                                          style: AppTypography.body.copyWith(
                                            color: primaryText,
                                            fontSize: 14,
                                            fontWeight: isUnread
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _formatTimestamp(
                                          item.createdAt,
                                          isEn: isEn,
                                        ),
                                        style: AppTypography.label.copyWith(
                                          color: secondaryText,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.localizedBody(isEn: isEn),
                                    style: AppTypography.bodySmall.copyWith(
                                      color: secondaryText,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            // Dezenter Ungelesen-Punkt
                            if (isUnread) ...[
                              const SizedBox(width: 8),
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
