/// Datei-Header: `lib/features/chat/widgets/chat_input_bar.dart`
/// Zweck: Eingabeleiste für den 1:1-Coach-Athleten-Chat mit Textfeld,
/// Desktop-Tastatursteuerung (`Enter` = Senden, `Shift+Enter` = Zeilenumbruch),
/// entfernbarer Vorschauleiste für angehängte Trainingseinheiten (gemeinsamer Versand
/// von Karte + Begleittext) sowie Anhangsmenü gemäß `docs/design/COLOR_SYSTEM_V1.md`
/// (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/widgets/`).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../activities/widgets/activity_gpx_or_pictogram_badge.dart';
import '../models/chat_message.dart';
import 'activity_share_picker_sheet.dart';

/// Eingabeleiste für den 1:1-Chat mit Textfeld, Einheits-Vorschau und Trainings-Sharing.
class ChatInputBar extends StatefulWidget {
  /// Athleten-ID zum Laden teilbarer Aktivitäten & geplanter Einheiten.
  final String athleteId;

  /// Gibt an, ob die Coach-Athleten-Verbindung beendet (`REVOKED`) ist.
  final bool isRevoked;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Callback zum Senden einer reinen Textnachricht.
  final ValueChanged<String> onSendText;

  /// Callback zum Teilen einer absolvierten Aktivität (Abwärtskompatibilität ohne Begleittext).
  final ValueChanged<ActivityShareSnapshot> onShareActivity;

  /// Optionaler Callback zum Teilen einer geplanten Trainingseinheit (Abwärtskompatibilität).
  final ValueChanged<PlannedWorkoutShareSnapshot>? onSharePlannedWorkout;

  /// Optionaler Callback zum gemeinsamen Senden einer absolvierten Aktivität samt Begleittext.
  final void Function(ActivityShareSnapshot activity, String? text)?
      onShareActivityWithText;

  /// Optionaler Callback zum gemeinsamen Senden einer geplanten Einheit samt Begleittext.
  final void Function(PlannedWorkoutShareSnapshot workout, String? text)?
      onSharePlannedWorkoutWithText;

  /// Optionaler Callback für Bildanhang.
  final VoidCallback? onAttachImage;

  /// Optionaler Callback für Dateianhang.
  final VoidCallback? onAttachFile;

  /// Erstellt die [ChatInputBar].
  const ChatInputBar({
    super.key,
    required this.athleteId,
    this.isRevoked = false,
    this.languageCode = 'de',
    required this.onSendText,
    required this.onShareActivity,
    this.onSharePlannedWorkout,
    this.onShareActivityWithText,
    this.onSharePlannedWorkoutWithText,
    this.onAttachImage,
    this.onAttachFile,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

/// Zustandsklasse für die Chat-Eingabeleiste inkl. sauberem `dispose()` von Controller & FocusNode.
class _ChatInputBarState extends State<ChatInputBar> {
  final TextEditingController _controller = TextEditingController();
  late final FocusNode _inputFocusNode;
  bool _hasText = false;
  ActivityShareSnapshot? _pendingActivity;
  PlannedWorkoutShareSnapshot? _pendingPlannedWorkout;

  /// Gibt `true` zurück, wenn aktuell eine Einheit als Vorschau angehängt ist.
  bool get _hasAttachment =>
      _pendingActivity != null || _pendingPlannedWorkout != null;

  /// Gibt `true` zurück, wenn Text oder eine angehängte Einheit versendet werden kann.
  bool get _canSend => _hasText || _hasAttachment;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
    _inputFocusNode = FocusNode(onKeyEvent: _handleKeyEvent);
  }

  /// Aktualisiert den aktiven Status des Senden-Buttons bei Texteingabe.
  void _onTextChanged() {
    final hasText = _controller.text.trim().isNotEmpty;
    if (hasText != _hasText) {
      setState(() => _hasText = hasText);
    }
  }

  /// Fängt am Desktop/Web `Enter` / `NumpadEnter` (ohne `Shift`) zum Senden ab,
  /// während `Shift+Enter` einen regulären Zeilenumbruch im Textfeld erzeugt.
  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.enter ||
            event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
      if (!HardwareKeyboard.instance.isShiftPressed) {
        if (_canSend) {
          _handleSend();
        }
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  /// Entfernt eine vorgemerkte Trainingseinheit aus der Vorschauleiste.
  void _clearPendingAttachment() {
    setState(() {
      _pendingActivity = null;
      _pendingPlannedWorkout = null;
    });
  }

  /// Versendet eine angehängte Einheit gemeinsam mit dem eingegebenen Text
  /// (oder eine reine Textnachricht) und leert anschließend Eingabefeld & Vorschau.
  void _handleSend() {
    final text = _controller.text.trim();
    final pendingAct = _pendingActivity;
    final pendingWorkout = _pendingPlannedWorkout;
    if (text.isEmpty && pendingAct == null && pendingWorkout == null) {
      return;
    }

    final optionalText = text.isNotEmpty ? text : null;

    if (pendingAct != null) {
      if (widget.onShareActivityWithText != null) {
        widget.onShareActivityWithText!(pendingAct, optionalText);
      } else {
        widget.onShareActivity(pendingAct);
        if (optionalText != null) {
          widget.onSendText(optionalText);
        }
      }
    } else if (pendingWorkout != null) {
      if (widget.onSharePlannedWorkoutWithText != null) {
        widget.onSharePlannedWorkoutWithText!(pendingWorkout, optionalText);
      } else {
        widget.onSharePlannedWorkout?.call(pendingWorkout);
        if (optionalText != null) {
          widget.onSendText(optionalText);
        }
      }
    } else {
      widget.onSendText(text);
    }

    _controller.clear();
    if (_pendingActivity != null || _pendingPlannedWorkout != null) {
      setState(() {
        _pendingActivity = null;
        _pendingPlannedWorkout = null;
      });
    }
  }

  /// Öffnet das Auswahlmenü zum Anhängen einer Einheit, eines Bildes oder einer Datei.
  void _showAttachmentOptions() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);

    showModalBottomSheet<void>(
      context: context,
      constraints: const BoxConstraints(maxWidth: 560),
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                key: const Key('chat_attach_training_option'),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: subtleBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.fitness_center, color: accent, size: 20),
                ),
                title: Text(
                  isEn
                      ? 'Share activity or workout'
                      : 'Aktivität oder geplante Einheit teilen',
                  style: AppTypography.body.copyWith(
                    fontWeight: FontWeight.bold,
                    color: primaryText,
                  ),
                ),
                subtitle: Text(
                  isEn
                      ? 'Attach a compact training card directly into the chat.'
                      : 'Hängt eine kompakte Einheits-Karte direkt in den Chat an.',
                  style: TextStyle(color: secondaryText, fontSize: 12),
                ),
                onTap: () async {
                  Navigator.of(ctx).pop();
                  final selection =
                      await ActivitySharePickerSheet.showTrainingPicker(
                    context,
                    widget.athleteId,
                    languageCode: widget.languageCode,
                  );
                  if (!mounted || selection == null) return;
                  if (selection.activity != null ||
                      selection.plannedWorkout != null) {
                    setState(() {
                      _pendingActivity = selection.activity;
                      _pendingPlannedWorkout = selection.plannedWorkout;
                    });
                    _inputFocusNode.requestFocus();
                  }
                },
              ),
              if (widget.onAttachImage != null)
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.image_outlined, color: accent, size: 20),
                  ),
                  title: Text(
                    isEn ? 'Send image' : 'Bild senden',
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.bold,
                      color: primaryText,
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'From gallery or camera (max 10 MB).'
                        : 'Aus Galerie oder Kamera (max. 10 MB).',
                    style: TextStyle(color: secondaryText, fontSize: 12),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    widget.onAttachImage?.call();
                  },
                ),
              if (widget.onAttachFile != null)
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.attach_file, color: accent, size: 20),
                  ),
                  title: Text(
                    isEn ? 'Attach file' : 'Datei anhängen',
                    style: AppTypography.body.copyWith(
                      fontWeight: FontWeight.bold,
                      color: primaryText,
                    ),
                  ),
                  subtitle: Text(
                    isEn
                        ? 'FIT file or document (max 25 MB).'
                        : 'FIT-Datei oder Dokument (max. 25 MB).',
                    style: TextStyle(color: secondaryText, fontSize: 12),
                  ),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    widget.onAttachFile?.call();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Rendert die kompakte, per `×` entfernbare Vorschauleiste für eine angehängte Einheit.
  Widget _buildAttachmentPreview({
    required bool isDark,
    required bool isEn,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final activity = _pendingActivity;
    final workout = _pendingPlannedWorkout;
    if (activity == null && workout == null) {
      return const SizedBox.shrink();
    }

    final sport = activity?.sport ?? workout!.sport;
    final title = activity?.title ?? workout!.title;
    final sportColor = AppColors.resolveSportColor(sport, isDark: isDark);
    final sportLabel = _localizeSport(sport, isEn: isEn);
    final String subtitle = activity != null
        ? '$sportLabel · ${activity.formattedDateDdMmYy} · ${activity.primaryMetric}'
        : '${isEn ? 'Planned' : 'Geplant'} · $sportLabel · ${workout!.formattedDateDdMmYy} · ${workout.primaryMetric}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
      child: Container(
        key: const Key('chat_attached_training_preview'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: subtleBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: sportColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                activity != null
                    ? _getSportIcon(sport)
                    : Icons.event_note_outlined,
                size: 16,
                color: sportColor,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label.copyWith(
                      fontSize: 11.5,
                      color: secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            if (activity != null) ...[
              const SizedBox(width: 8),
              ActivityGpxOrPictogramBadge(
                sport: activity.sport,
                gpxPreviewPoints: activity.gpxPreviewPoints,
                width: 52,
                height: 38,
                keySuffix: 'staging_${activity.activityId}',
              ),
            ],
            IconButton(
              key: const Key('chat_remove_attachment_button'),
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              padding: EdgeInsets.zero,
              icon: Icon(Icons.close_rounded, size: 18, color: secondaryText),
              tooltip: isEn ? 'Remove attachment' : 'Anhang entfernen',
              onPressed: _clearPendingAttachment,
            ),
          ],
        ),
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isEn = widget.languageCode == 'en';
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    if (widget.isRevoked) {
      return Container(
        key: const Key('chat_revoked_banner'),
        color: cardBg,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: SafeArea(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: subtleBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline, size: 18, color: secondaryText),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isEn
                        ? 'Connection ended — This chat is archived and read-only.'
                        : 'Verknüpfung beendet – Der Chat ist archiviert und kann nicht mehr fortgeführt werden.',
                    style: AppTypography.label.copyWith(color: secondaryText),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        border: Border(top: BorderSide(color: borderColor)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_hasAttachment)
              _buildAttachmentPreview(
                isDark: isDark,
                isEn: isEn,
                subtleBg: subtleBg,
                borderColor: borderColor,
                primaryText: primaryText,
                secondaryText: secondaryText,
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                // Anhang-Button (Aktivität / geplante Einheit teilen)
                IconButton(
                  key: const Key('chat_attach_button'),
                  icon: Icon(Icons.add_circle_outline, color: accent, size: 26),
                  tooltip: isEn ? 'Attach session' : 'Einheit anhängen',
                  onPressed: _showAttachmentOptions,
                ),
                const SizedBox(width: 4),

                // Text-Eingabefeld (`Enter` = Senden am Desktop, `Shift+Enter` = Zeilenumbruch).
                // Bewusst OHNE äußeren gerahmten Container: das TextField selbst trägt
                // exakt eine ruhige Option-A+-Eingabefläche mit explizitem enabled-/focusedBorder,
                // damit das globale InputDecorationTheme niemals einen zweiten Rahmen erzeugt.
                Expanded(
                  child: TextField(
                    key: const Key('chat_input_field'),
                    controller: _controller,
                    focusNode: _inputFocusNode,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    minLines: 1,
                    maxLines: 4,
                    onSubmitted: (_) => _handleSend(),
                    style: TextStyle(color: primaryText, fontSize: 14.5),
                    decoration: InputDecoration(
                      hintText: _hasAttachment
                          ? (isEn
                              ? 'Add a comment to this session...'
                              : 'Begleittext zur Einheit hinzufügen...')
                          : (isEn
                              ? 'Write a message...'
                              : 'Nachricht schreiben...'),
                      hintStyle: TextStyle(color: secondaryText, fontSize: 14),
                      filled: true,
                      fillColor: subtleBg,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor, width: 1),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor, width: 1),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: accent, width: 1.5),
                      ),
                      disabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor, width: 1),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Senden-Button (strikt COLOR_SYSTEM_V1: Light = Navy, Dark = Volt)
                Material(
                  color: _canSend ? accent : subtleBg,
                  shape: const CircleBorder(),
                  child: IconButton(
                    key: const Key('chat_send_button'),
                    icon: Icon(
                      Icons.send_rounded,
                      size: 18,
                      color: _canSend ? onAccent : secondaryText,
                    ),
                    tooltip: isEn ? 'Send' : 'Senden',
                    onPressed: _canSend ? _handleSend : null,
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
