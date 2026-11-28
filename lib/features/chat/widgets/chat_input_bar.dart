/// Datei-Header: `lib/features/chat/widgets/chat_input_bar.dart`
/// Zweck: Eingabeleiste für den 1:1-Coach-Athleten-Chat mit Textfeld,
/// Senden-Button sowie Anhangsmenü für absolvierte Aktivitäten, geplante
/// Einheiten, Bilder und Dateien gemäß `docs/design/COLOR_SYSTEM_V1.md`
/// (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/widgets/`).
library;

import 'package:flutter/material.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../models/chat_message.dart';
import 'activity_share_picker_sheet.dart';

/// Eingabeleiste für den 1:1-Chat mit Textfeld und Trainings-Sharing.
class ChatInputBar extends StatefulWidget {
  /// Athleten-ID zum Laden teilbarer Aktivitäten & geplanter Einheiten.
  final String athleteId;

  /// Gibt an, ob die Coach-Athleten-Verbindung beendet (`REVOKED`) ist.
  final bool isRevoked;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Callback zum Senden einer Textnachricht.
  final ValueChanged<String> onSendText;

  /// Callback zum Teilen einer absolvierten Aktivität.
  final ValueChanged<ActivityShareSnapshot> onShareActivity;

  /// Optionaler Callback zum Teilen einer geplanten Trainingseinheit.
  final ValueChanged<PlannedWorkoutShareSnapshot>? onSharePlannedWorkout;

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
    this.onAttachImage,
    this.onAttachFile,
  });

  @override
  State<ChatInputBar> createState() => _ChatInputBarState();
}

/// Zustandsklasse für die Chat-Eingabeleiste inkl. `dispose()`.
class _ChatInputBarState extends State<ChatInputBar> {
  final TextEditingController _controller = TextEditingController();
  bool _canSend = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTextChanged);
  }

  /// Aktualisiert den aktiven Status des Senden-Buttons bei Texteingabe.
  void _onTextChanged() {
    final can = _controller.text.trim().isNotEmpty;
    if (can != _canSend) {
      setState(() => _canSend = can);
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    super.dispose();
  }

  /// Sendet den eingegebenen Nachrichtentext und leert das Feld.
  void _handleSend() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    widget.onSendText(text);
    _controller.clear();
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
                    borderRadius: BorderRadius.circular(8),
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
                  if (selection.activity != null) {
                    widget.onShareActivity(selection.activity!);
                  } else if (selection.plannedWorkout != null) {
                    widget.onSharePlannedWorkout
                        ?.call(selection.plannedWorkout!);
                  }
                },
              ),
              if (widget.onAttachImage != null)
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: subtleBg,
                      borderRadius: BorderRadius.circular(8),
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
                      borderRadius: BorderRadius.circular(8),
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
              borderRadius: BorderRadius.circular(12),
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
        child: Row(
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

            // Text-Eingabefeld
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: subtleBg,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: borderColor),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: TextField(
                  key: const Key('chat_input_field'),
                  controller: _controller,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _handleSend(),
                  style: TextStyle(color: primaryText, fontSize: 14.5),
                  decoration: InputDecoration(
                    hintText:
                        isEn ? 'Write a message...' : 'Nachricht schreiben...',
                    hintStyle: TextStyle(color: secondaryText, fontSize: 14),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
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
      ),
    );
  }
}
