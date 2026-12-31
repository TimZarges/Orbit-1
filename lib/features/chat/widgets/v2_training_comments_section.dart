/// Datei-Header: `lib/features/chat/widgets/v2_training_comments_section.dart`
/// Zweck: Kompakter, farbsystemtreuer Kommentarbereich für Coach und Athlet
/// direkt an einer absolvierten Aktivität (`V2ActivityDetailCockpitScreen`)
/// oder einer geplanten Trainingseinheit (`WorkoutDetailSheet`) inklusive
/// Option „Auch im Chat teilen“ (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/widgets/`).
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../auth/providers/user_provider.dart';
import '../models/chat_message.dart';
import '../models/training_comment.dart';
import '../providers/chat_providers.dart';

/// Callback-Signatur für testbare Kommentar-Übermittlung in Widget-Tests.
typedef CommentSubmitCallback = Future<void> Function(
  String text, {
  required bool shareToChat,
});

/// Kommentar-Sektion direkt an einer absolvierten oder geplanten Trainingseinheit.
///
/// Was: Zeigt alle Kommentare in Echtzeit mit Rollen-Badge (`Coach` / `Athlet`),
/// Zeitstempel (`dd.mm.yy • 24h`) und „Im Chat geteilt“-Hinweis an und bietet ein
/// Eingabefeld mit Checkbox „Auch im Chat teilen“ (DE & EN).
/// Warum: Verbindet sportfachliches Einheits-Feedback nahtlos mit dem 1:1-Chat,
/// ohne zwischen Screens springen zu müssen.
class V2TrainingCommentsSection extends ConsumerStatefulWidget {
  /// Firestore-Zielcollection (`activities` oder `plannedWorkouts`).
  final String parentCollection;

  /// Dokument-ID der kommentierten Einheit.
  final String parentId;

  /// UID des zugehörigen Athleten (für Chat-Auflösung beim Teilen).
  final String athleteId;

  /// Optionale Coach-UID (falls bereits bekannt).
  final String? coachId;

  /// Optionaler Snapshot für absolvierte Aktivität beim Teilen in den Chat.
  final ActivityShareSnapshot? activitySnapshot;

  /// Optionaler Snapshot für geplante Einheit beim Teilen in den Chat.
  final PlannedWorkoutShareSnapshot? plannedWorkoutSnapshot;

  /// Sprachcode (`de` oder `en`).
  final String languageCode;

  /// Optional injizierte Kommentarliste für automatisierte Widget-Tests.
  final List<TrainingComment>? commentsOverride;

  /// Optional injizierter Submit-Handler für automatisierte Widget-Tests.
  final CommentSubmitCallback? onSubmitOverride;

  /// Erstellt die [V2TrainingCommentsSection].
  const V2TrainingCommentsSection({
    super.key,
    required this.parentCollection,
    required this.parentId,
    required this.athleteId,
    this.coachId,
    this.activitySnapshot,
    this.plannedWorkoutSnapshot,
    this.languageCode = 'de',
    this.commentsOverride,
    this.onSubmitOverride,
  });

  @override
  ConsumerState<V2TrainingCommentsSection> createState() =>
      _V2TrainingCommentsSectionState();
}

/// Zustandsklasse für Texteingabe, gecachten Kommentar-Stream, „Im Chat teilen“-Toggle und `dispose()`.
class _V2TrainingCommentsSectionState
    extends ConsumerState<V2TrainingCommentsSection> {
  final TextEditingController _controller = TextEditingController();
  bool _shareToChat = false;
  bool _isSending = false;
  String? _errorText;
  Stream<List<TrainingComment>>? _commentsStream;

  @override
  void initState() {
    super.initState();
    _initCommentsStream();
  }

  @override
  void didUpdateWidget(covariant V2TrainingCommentsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.parentCollection != widget.parentCollection ||
        oldWidget.parentId != widget.parentId ||
        oldWidget.commentsOverride != widget.commentsOverride) {
      _initCommentsStream();
    }
  }

  /// Initialisiert den Echtzeit-Kommentarstream einmalig statt bei jedem `build()`-Durchlauf.
  void _initCommentsStream() {
    if (widget.commentsOverride != null || Firebase.apps.isEmpty) {
      _commentsStream = null;
      return;
    }
    _commentsStream = ref.read(chatRepositoryProvider).watchTrainingComments(
          parentCollection: widget.parentCollection,
          parentId: widget.parentId,
        );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Formatiert einen Zeitstempel strikt im ORBIT-Format `dd.mm.yy • HH:mm`.
  String _formatDdMmYy24h(DateTime dt) {
    final local = dt.toLocal();
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = (local.year % 100).toString().padLeft(2, '0');
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$d.$m.$y • $hh:$mm';
  }

  /// Speichert den neuen Kommentar und teilt ihn auf Wunsch in den 1:1-Chat.
  Future<void> _submitComment() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _isSending) return;

    setState(() {
      _isSending = true;
      _errorText = null;
    });

    try {
      bool actuallySharedToChat = false;
      if (widget.onSubmitOverride != null) {
        await widget.onSubmitOverride!(text, shareToChat: _shareToChat);
        actuallySharedToChat = _shareToChat;
      } else {
        final currentUser = FirebaseAuth.instance.currentUser;
        if (currentUser == null) {
          throw StateError('Not authenticated');
        }
        final userDoc = ref.read(userDocumentProvider).value;
        final role = (userDoc?['role'] as String? ?? 'ATHLETE').toUpperCase();
        final profile = userDoc?['profile'] is Map
            ? Map<String, dynamic>.from(userDoc!['profile'] as Map)
            : const <String, dynamic>{};
        final displayName = (profile['displayName'] as String?)?.trim() ??
            '${profile['firstName'] ?? ''} ${profile['lastName'] ?? ''}'.trim();
        final resolvedName = displayName.isNotEmpty
            ? displayName
            : (role == 'TRAINER' ? 'Coach' : 'Athlet');

        final resolvedCoachId = widget.coachId ??
            (role == 'TRAINER'
                ? currentUser.uid
                : userDoc?['coachId'] as String?);

        final savedComment =
            await ref.read(chatRepositoryProvider).addTrainingComment(
                  parentCollection: widget.parentCollection,
                  parentId: widget.parentId,
                  authorId: currentUser.uid,
                  authorName: resolvedName,
                  authorRole: role,
                  text: text,
                  shareToChat: _shareToChat,
                  athleteId: widget.athleteId,
                  coachId: resolvedCoachId,
                  activitySnapshot: widget.activitySnapshot,
                  plannedWorkoutSnapshot: widget.plannedWorkoutSnapshot,
                );
        actuallySharedToChat = savedComment.sharedToChat;
      }

      if (mounted) {
        final requestedShare = _shareToChat;
        _controller.clear();
        setState(() => _shareToChat = false);
        final isEn = widget.languageCode == 'en';
        final String snackText;
        if (actuallySharedToChat) {
          snackText = isEn
              ? 'Comment saved & shared in chat.'
              : 'Kommentar gespeichert & im Chat geteilt.';
        } else if (requestedShare) {
          snackText = isEn
              ? 'Comment saved — sharing to chat is only available with an active coach connection.'
              : 'Kommentar gespeichert – im Chat teilen ist erst mit aktiver Trainer-Verbindung möglich.';
        } else {
          snackText = isEn ? 'Comment saved.' : 'Kommentar gespeichert.';
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(snackText)),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorText = widget.languageCode == 'en'
              ? 'Could not save comment: $e'
              : 'Kommentar konnte nicht gespeichert werden: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _isSending = false);
      }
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

    return Container(
      key: const Key('v2_training_comments_section'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.forum_outlined, size: 18, color: accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEn ? 'Session Comments' : 'Kommentare zur Einheit',
                  style: AppTypography.title.copyWith(
                    fontSize: 15,
                    color: primaryText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Kommentarliste (Override in Tests oder Echtzeit-Stream aus Firestore)
          if (widget.commentsOverride != null || Firebase.apps.isEmpty)
            _buildCommentsList(
              widget.commentsOverride ?? const [],
              isDark: isDark,
              isEn: isEn,
              subtleBg: subtleBg,
              borderColor: borderColor,
              primaryText: primaryText,
              secondaryText: secondaryText,
              accent: accent,
            )
          else
            StreamBuilder<List<TrainingComment>>(
              stream: _commentsStream,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: accent,
                        ),
                      ),
                    ),
                  );
                }
                final comments = snapshot.data ?? const [];
                return _buildCommentsList(
                  comments,
                  isDark: isDark,
                  isEn: isEn,
                  subtleBg: subtleBg,
                  borderColor: borderColor,
                  primaryText: primaryText,
                  secondaryText: secondaryText,
                  accent: accent,
                );
              },
            ),

          const SizedBox(height: 12),

          // Eingabefeld
          TextField(
            key: const Key('comment_input_field'),
            controller: _controller,
            minLines: 1,
            maxLines: 3,
            style: TextStyle(color: primaryText, fontSize: 14),
            decoration: InputDecoration(
              hintText: isEn
                  ? 'Write feedback or question on this session...'
                  : 'Feedback oder Frage zu dieser Einheit schreiben...',
              hintStyle: TextStyle(color: secondaryText, fontSize: 13),
              filled: true,
              fillColor: subtleBg,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: accent, width: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Toggle „Im Chat teilen“ + Senden-Button
          Row(
            children: [
              Expanded(
                child: InkWell(
                  key: const Key('comment_share_to_chat_toggle'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _shareToChat = !_shareToChat),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        key: const Key('comment_share_to_chat_checkbox'),
                        value: _shareToChat,
                        activeColor: accent,
                        checkColor: onAccent,
                        visualDensity: VisualDensity.compact,
                        onChanged: (v) =>
                            setState(() => _shareToChat = v ?? false),
                      ),
                      Flexible(
                        child: Text(
                          isEn ? 'Also share in chat' : 'Im Chat teilen',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                key: const Key('comment_submit_button'),
                onPressed: _isSending ? null : _submitComment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: onAccent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _isSending
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: onAccent,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 16),
                label: Text(
                  isEn ? 'Send' : 'Senden',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),

          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorText!,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.statusError(isDark: isDark),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Rendert die Liste bestehender Kommentare oder einen ruhigen Leerzustand.
  Widget _buildCommentsList(
    List<TrainingComment> comments, {
    required bool isDark,
    required bool isEn,
    required Color subtleBg,
    required Color borderColor,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
  }) {
    if (comments.isEmpty) {
      return Text(
        isEn
            ? 'No comments yet. Start the discussion directly on this session.'
            : 'Noch keine Kommentare. Tausche dich hier direkt zur Einheit aus.',
        style: TextStyle(fontSize: 12, color: secondaryText),
      );
    }

    return Column(
      children: comments.map((c) {
        final isCoach = c.authorRole == 'TRAINER';
        return Container(
          key: Key('training_comment_${c.id}'),
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    c.authorName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isCoach ? 'Coach' : (isEn ? 'Athlete' : 'Athlet'),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _formatDdMmYy24h(c.createdAt),
                    style: TextStyle(fontSize: 11.5, color: secondaryText),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                c.text,
                style:
                    TextStyle(fontSize: 13, height: 1.35, color: primaryText),
              ),
              if (c.sharedToChat) ...[
                const SizedBox(height: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.chat_outlined, size: 12, color: accent),
                    const SizedBox(width: 4),
                    Text(
                      isEn ? 'Shared in chat' : 'Im Chat geteilt',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
      }).toList(),
    );
  }
}
