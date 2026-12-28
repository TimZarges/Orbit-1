/// Datei-Header: `lib/features/chat/widgets/chat_bubble.dart`
/// Zweck: Einzelne Chat-Nachrichtenblase im 1:1-Coach-Athleten-Chat mit
/// Unterstützung für Text, Bilder, Dateien sowie eingebettete Momentaufnahmen
/// absolvierter Aktivitäten (`activityShare`) und geplanter Einheiten
/// (`plannedWorkoutShare`) gemäß `docs/design/COLOR_SYSTEM_V1.md` (Light & Dark)
/// und Zeitstempeln im Format `dd.mm.yy • 24h` (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/widgets/`).
library;

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../activities/widgets/activity_gpx_or_pictogram_badge.dart';
import '../models/chat_message.dart';

/// Einzelne Chat-Nachrichtenblase mit optional eingebetteter Einheits-Karte.
///
/// Was: Rendert Text, Medien und/oder kompakte Trainings-Karten (absolvierte Aktivität
/// oder geplante Einheit) samt optional begleitendem Kommentar und direktem Deep-Link.
/// Warum: Ermöglicht das direkte Besprechen einzelner Einheiten im 1:1-Chat
/// inklusive nahtlosem „Auch im Chat teilen“-Flow.
class ChatBubble extends StatelessWidget {
  /// Darzustellende Nachricht.
  final ChatMessage message;

  /// Gibt an, ob die Nachricht vom aktuell angemeldeten Nutzer stammt.
  final bool isMe;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optionaler Callback für Soft-Delete eigener Nachrichten.
  final VoidCallback? onDelete;

  /// Optionaler Callback beim Tipp auf eine angehängte absolvierte Aktivität.
  final ValueChanged<String>? onActivityTap;

  /// Optionaler Callback beim Tipp auf eine angehängte geplante Einheit.
  final ValueChanged<String>? onPlannedWorkoutTap;

  /// Erstellt eine [ChatBubble].
  const ChatBubble({
    super.key,
    required this.message,
    required this.isMe,
    this.languageCode = 'de',
    this.onDelete,
    this.onActivityTap,
    this.onPlannedWorkoutTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = languageCode == 'en';
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);

    if (message.isDeleted) {
      return Align(
        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.78, 560.0),
          ),
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor),
          ),
          child: Text(
            isEn
                ? 'This message was deleted.'
                : 'Diese Nachricht wurde gelöscht.',
            style: AppTypography.label.copyWith(
              fontStyle: FontStyle.italic,
              color: secondaryText,
            ),
          ),
        ),
      );
    }

    // Strikt nach COLOR_SYSTEM_V1: Light Mode = Navy #001F47 (kein Volt auf Hell),
    // Dark Mode = tiefes Navy/Anthrazit mit klarem Kontrast & Volt-Statusindikator.
    final bubbleColor = isMe
        ? (isDark ? const Color(0xFF0A2E5C) : AppColors.navy)
        : AppColors.cardBg(isDark: isDark);
    final textColor =
        isMe ? AppColors.white : AppColors.primaryText(isDark: isDark);
    final timestampColor =
        isMe ? AppColors.white.withValues(alpha: 0.72) : secondaryText;

    final borderRadius = BorderRadius.only(
      topLeft: const Radius.circular(16),
      topRight: const Radius.circular(16),
      bottomLeft: Radius.circular(isMe ? 16 : 4),
      bottomRight: Radius.circular(isMe ? 4 : 16),
    );

    return Align(
      alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: isMe && onDelete != null
            ? () => _showContextMenu(context, isEn: isEn)
            : null,
        onSecondaryTap: isMe && onDelete != null
            ? () => _showContextMenu(context, isEn: isEn)
            : null,
        child: Container(
          key: Key('chat_bubble_${message.id}'),
          constraints: BoxConstraints(
            maxWidth: math.min(MediaQuery.sizeOf(context).width * 0.78, 560.0),
          ),
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: bubbleColor,
            borderRadius: borderRadius,
            border: isMe
                ? (isDark
                    ? Border.all(
                        color: AppColors.volt.withValues(alpha: 0.35),
                      )
                    : null)
                : Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment:
                isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Medienanhänge
              if (message.type == MessageType.image)
                _buildImageContent(context),
              if (message.type == MessageType.file)
                _buildFileContent(context, textColor, isDark: isDark),

              // Eingebettete absolvierte Aktivität
              if (message.activityShare != null)
                _buildActivityCard(
                  context,
                  message.activityShare!,
                  isDark: isDark,
                  isEn: isEn,
                ),

              // Eingebettete geplante Trainingseinheit
              if (message.plannedWorkoutShare != null)
                _buildPlannedWorkoutCard(
                  context,
                  message.plannedWorkoutShare!,
                  isDark: isDark,
                  isEn: isEn,
                ),

              // Begleitender oder reiner Text (auch gemeinsam mit geteilter Einheit!)
              if (message.text != null && message.text!.trim().isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(
                    top: message.hasAttachedTraining ? 6 : 0,
                  ),
                  child: Text(
                    message.text!.trim(),
                    style: AppTypography.body.copyWith(
                      color: textColor,
                      fontSize: 14.5,
                      height: 1.35,
                    ),
                  ),
                ),
              const SizedBox(height: 5),

              // Zeitstempel (`dd.mm.yy • 24h`) & Zustellungsstatus
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _formatDateTimeDdMmYy24h(message.createdAt),
                    style: AppTypography.label.copyWith(
                      fontSize: 11.5,
                      color: timestampColor,
                    ),
                  ),
                  if (isMe) ...[
                    const SizedBox(width: 4),
                    if (message.status == MessageStatus.sending)
                      SizedBox(
                        width: 10,
                        height: 10,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            AppColors.white.withValues(alpha: 0.7),
                          ),
                        ),
                      )
                    else if (message.status == MessageStatus.failed)
                      Icon(
                        Icons.error_outline,
                        size: 12,
                        color: AppColors.statusError(isDark: isDark),
                      )
                    else
                      Icon(
                        Icons.done_all,
                        size: 13,
                        color: isDark
                            ? AppColors.volt
                            : AppColors.white.withValues(alpha: 0.85),
                      ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rendert einen Bildanhang in der Chat-Blase.
  Widget _buildImageContent(BuildContext context) {
    if (message.mediaUrl == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.network(
          message.mediaUrl!,
          fit: BoxFit.cover,
          loadingBuilder: (ctx, child, progress) {
            if (progress == null) return child;
            return Container(
              height: 180,
              color: Colors.black12,
              child: const Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
          errorBuilder: (ctx, err, _) => Container(
            height: 100,
            color: Colors.black12,
            alignment: Alignment.center,
            child: const Icon(Icons.broken_image, size: 36, color: Colors.grey),
          ),
        ),
      ),
    );
  }

  /// Rendert einen Dateianhang in der Chat-Blase.
  Widget _buildFileContent(
    BuildContext context,
    Color textColor, {
    required bool isDark,
  }) {
    final accent = AppColors.primaryAccent(isDark: isDark);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: isMe
              ? Colors.white.withValues(alpha: 0.12)
              : AppColors.subtleSurface(isDark: isDark),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insert_drive_file_outlined,
              size: 22,
              color: isMe ? AppColors.white : accent,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    message.fileName ?? 'Datei',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: textColor,
                    ),
                  ),
                  if (message.fileSizeBytes != null)
                    Text(
                      _formatFileSize(message.fileSizeBytes!),
                      style: AppTypography.label.copyWith(
                        fontSize: 11.5,
                        color: isMe
                            ? Colors.white70
                            : AppColors.secondaryText(isDark: isDark),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Rendert eine antippbare Karte für eine absolvierte Aktivität im Chat.
  Widget _buildActivityCard(
    BuildContext context,
    ActivityShareSnapshot share, {
    required bool isDark,
    required bool isEn,
  }) {
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final sportColor = AppColors.resolveSportColor(share.sport, isDark: isDark);

    return InkWell(
      key: Key('chat_activity_card_${share.activityId}'),
      onTap:
          onActivityTap != null ? () => onActivityTap!(share.activityId) : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Linke Kachelseite: Sportart-Icon, Titel, Datum & Kernmetriken
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: sportColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              _getSportIcon(share.sport),
                              size: 16,
                              color: sportColor,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  share.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.title.copyWith(
                                    fontSize: 13.5,
                                    color: primaryText,
                                  ),
                                ),
                                Text(
                                  '${_localizeSport(share.sport, isEn: isEn)} · ${share.formattedDateDdMmYy}',
                                  style: AppTypography.label.copyWith(
                                    fontSize: 11.5,
                                    color: secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          _StatItem(
                            label: isEn ? 'Duration' : 'Dauer',
                            value: share.formattedDuration,
                            primaryText: primaryText,
                            secondaryText: secondaryText,
                          ),
                          if (share.distanceM > 0)
                            _StatItem(
                              label: isEn ? 'Distance' : 'Distanz',
                              value: share.formattedDistance,
                              primaryText: primaryText,
                              secondaryText: secondaryText,
                            ),
                          if (share.avgPowerW != null && share.avgPowerW! > 0)
                            _StatItem(
                              label: isEn ? 'Avg Power' : 'Ø Leistung',
                              value: '${share.avgPowerW!.round()} W',
                              primaryText: primaryText,
                              secondaryText: secondaryText,
                            ),
                          if (share.avgHr != null && share.avgHr! > 0)
                            _StatItem(
                              label: isEn ? 'Avg HR' : 'Ø Puls',
                              value: '${share.avgHr!.round()} bpm',
                              primaryText: primaryText,
                              secondaryText: secondaryText,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // Rechte Kachelseite (COROS-Stil): Freigestellte GPX-Spur oder Sport-Piktogramm
                ActivityGpxOrPictogramBadge(
                  sport: share.sport,
                  gpxPreviewPoints: share.gpxPreviewPoints,
                  width: 74,
                  height: 60,
                  keySuffix: 'chat_${share.activityId}',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  isEn ? 'Open analysis' : 'Details ansehen',
                  style: AppTypography.label.copyWith(
                    fontWeight: FontWeight.w700,
                    color: accent,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_forward_ios, size: 10, color: accent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Rendert eine antippbare Karte für eine geplante Trainingseinheit im Chat.
  Widget _buildPlannedWorkoutCard(
    BuildContext context,
    PlannedWorkoutShareSnapshot share, {
    required bool isDark,
    required bool isEn,
  }) {
    final cardBg = AppColors.cardBg(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final sportColor = AppColors.resolveSportColor(share.sport, isDark: isDark);

    return InkWell(
      key: Key('chat_workout_card_${share.plannedWorkoutId}'),
      onTap: onPlannedWorkoutTap != null
          ? () => onPlannedWorkoutTap!(share.plannedWorkoutId)
          : null,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: sportColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.event_note_outlined,
                    size: 16,
                    color: sportColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        share.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.title.copyWith(
                          fontSize: 13.5,
                          color: primaryText,
                        ),
                      ),
                      Text(
                        '${isEn ? 'Planned' : 'Geplant'} · ${_localizeSport(share.sport, isEn: isEn)} · ${share.formattedDateDdMmYy}',
                        style: AppTypography.label.copyWith(
                          fontSize: 11.5,
                          color: secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _StatItem(
                  label: isEn ? 'Duration' : 'Dauer',
                  value: share.formattedDuration,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                ),
                if (share.plannedLoad != null && share.plannedLoad! > 0)
                  _StatItem(
                    label: isEn ? 'Load' : 'Belastung',
                    value: '${share.plannedLoad!.round()} Load',
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  isEn ? 'Open workout' : 'Einheit öffnen',
                  style: AppTypography.label.copyWith(
                    fontWeight: FontWeight.w700,
                    color: accent,
                    fontSize: 11.5,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.arrow_forward_ios, size: 10, color: accent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Öffnet das Kontextmenü zum Soft-Delete einer eigenen Nachricht.
  void _showContextMenu(BuildContext context, {required bool isEn}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: AppColors.cardBg(isDark: isDark),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                Icons.delete_outline,
                color: AppColors.statusError(isDark: isDark),
              ),
              title: Text(
                isEn ? 'Delete message' : 'Nachricht löschen',
                style: TextStyle(color: AppColors.statusError(isDark: isDark)),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                onDelete?.call();
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Formatiert einen Zeitstempel strikt als `dd.mm.yy • HH:mm` (24h).
  String _formatDateTimeDdMmYy24h(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = (local.year % 100).toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$d.$m.$y • $hh:$mm';
  }

  /// Formatiert Byte-Größen menschenlesbar.
  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// Übersetzt den technischen Sportart-Code in eine saubere DE/EN-Bezeichnung.
  String _localizeSport(String sport, {required bool isEn}) {
    switch (sport.trim().toUpperCase()) {
      case 'BIKE':
      case 'CYCLING':
        return isEn ? 'Bike' : 'Rad';
      case 'RUN':
      case 'RUNNING':
        return isEn ? 'Run' : 'Lauf';
      case 'SWIM':
      case 'SWIMMING':
        return isEn ? 'Swim' : 'Schwimmen';
      case 'STRENGTH':
        return isEn ? 'Strength' : 'Kraft';
      case 'TRIATHLON':
        return 'Triathlon';
      default:
        return isEn ? 'Workout' : 'Training';
    }
  }

  /// Liefert das passende Sportart-Icon.
  IconData _getSportIcon(String sport) {
    switch (sport.toUpperCase()) {
      case 'BIKE':
        return Icons.directions_bike_rounded;
      case 'RUN':
        return Icons.directions_run_rounded;
      case 'SWIM':
        return Icons.pool_rounded;
      case 'TRIATHLON':
        return Icons.sports_score_rounded;
      default:
        return Icons.fitness_center_rounded;
    }
  }
}

/// Kompaktes Kennzahlen-Paar innerhalb einer eingebetteten Trainings-Karte.
class _StatItem extends StatelessWidget {
  /// Beschriftung der Kennzahl.
  final String label;

  /// Formatierter Mess- oder Zielwert.
  final String value;

  /// Primäre Textfarbe.
  final Color primaryText;

  /// Sekundäre Beschriftungsfarbe.
  final Color secondaryText;

  /// Erstellt ein [_StatItem].
  const _StatItem({
    required this.label,
    required this.value,
    required this.primaryText,
    required this.secondaryText,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.label.copyWith(
            fontSize: 11.5,
            color: secondaryText,
          ),
        ),
        Text(
          value,
          style: AppTypography.body.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
      ],
    );
  }
}
