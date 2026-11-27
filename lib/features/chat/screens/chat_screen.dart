/// Datei-Header: `lib/features/chat/screens/chat_screen.dart`
/// Zweck: Haupt-Bildschirm für den 1:1-Chat zwischen aktiv verbundenem Coach
/// und Athleten mit Echtzeit-Stream, Zeitstempeln (`dd.mm.yy • 24h`), Teilen
/// absolvierter Aktivitäten & geplanter Einheiten und direktem Deep-Link in
/// `V2ActivityDetailCockpitScreen` bzw. `WorkoutDetailSheet` (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/screens/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../calendar/models/planned_workout.dart';
import '../../calendar/widgets/workout_detail_sheet.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/chat_message.dart';
import '../providers/chat_providers.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/chat_input_bar.dart';

/// Haupt-Bildschirm für eine 1:1-Konversation zwischen Athlet und Coach.
class ChatScreen extends ConsumerStatefulWidget {
  /// Firestore-Chat-ID (`{athleteId}_{coachId}`).
  final String chatId;

  /// Optionale Athleten-ID zum Laden teilbarer Einheiten.
  final String? athleteId;

  /// Anzeigename des Gesprächspartners.
  final String otherUserName;

  /// Optional injizierte Nachrichtenliste für automatisierte Widget-Tests.
  final List<ChatMessage>? messagesOverride;

  /// Optional erzwungener `REVOKED`-Status für automatisierte Widget-Tests.
  final bool? isRevokedOverride;

  /// Optional injizierte Nutzer-UID für automatisierte Widget-Tests.
  final String? currentUidOverride;

  /// Optional injizierter Callback beim Senden einer Textnachricht (Tests).
  final ValueChanged<String>? onSendTextOverride;

  /// Optional injizierter Callback beim Tipp auf eine Aktivitäts-Karte (Tests).
  final ValueChanged<String>? onActivityTapOverride;

  /// Optional injizierter Callback beim Tipp auf eine geplante Einheit (Tests).
  final ValueChanged<String>? onPlannedWorkoutTapOverride;

  /// Erstellt den [ChatScreen].
  const ChatScreen({
    super.key,
    required this.chatId,
    this.athleteId,
    this.otherUserName = 'Coach',
    this.messagesOverride,
    this.isRevokedOverride,
    this.currentUidOverride,
    this.onSendTextOverride,
    this.onActivityTapOverride,
    this.onPlannedWorkoutTapOverride,
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

/// Zustandsklasse für [ChatScreen] mit sauberem `dispose()` des ScrollControllers.
class _ChatScreenState extends ConsumerState<ChatScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.messagesOverride == null) {
      _markRead();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// Markiert den Chat für den aktuellen Nutzer als gelesen.
  void _markRead() {
    final uid = widget.currentUidOverride ?? FirebaseAuth.instance.currentUser?.uid;
    if (uid != null && uid.isNotEmpty) {
      ref.read(chatRepositoryProvider).markChatAsRead(widget.chatId, uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);

    final currentUid = widget.currentUidOverride ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    final bool isRevoked;
    if (widget.isRevokedOverride != null) {
      isRevoked = widget.isRevokedOverride!;
    } else {
      final conversationAsync = ref.watch(conversationProvider(widget.chatId));
      isRevoked = conversationAsync.asData?.value?.isActive == false;
    }

    final resolvedAthleteId = widget.athleteId ??
        (widget.chatId.contains('_')
            ? widget.chatId.split('_').first
            : currentUid);

    return Scaffold(
      key: const Key('v2_chat_screen'),
      backgroundColor: AppColors.scaffoldBg(isDark: isDark),
      appBar: AppBar(
        backgroundColor: cardBg,
        foregroundColor: primaryText,
        elevation: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: accent.withValues(alpha: 0.14),
              child: Text(
                widget.otherUserName.isNotEmpty
                    ? widget.otherUserName[0].toUpperCase()
                    : 'C',
                style: AppTypography.title.copyWith(
                  fontSize: 15,
                  color: accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.otherUserName,
                    style: AppTypography.title.copyWith(
                      fontSize: 16,
                      color: primaryText,
                    ),
                  ),
                  Text(
                    isRevoked
                        ? (isEn ? 'Connection ended' : 'Verbindung beendet')
                        : (isEn ? 'Connected' : 'Aktiv verbunden'),
                    style: AppTypography.label.copyWith(
                      fontSize: 11,
                      color: isRevoked
                          ? AppColors.statusError(isDark: isDark)
                          : AppColors.statusSuccess(isDark: isDark),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Divider(height: 1, color: AppColors.cardBorderFor(isDark: isDark)),

          // Nachrichtenliste (Test-Override oder Echtzeit-Stream)
          Expanded(
            child: widget.messagesOverride != null
                ? _buildMessageList(
                    widget.messagesOverride!,
                    currentUid: currentUid,
                    isDark: isDark,
                    isEn: isEn,
                    subtleBg: subtleBg,
                    secondaryText: secondaryText,
                  )
                : ref.watch(messagesProvider(widget.chatId)).when(
                      data: (messages) => _buildMessageList(
                        messages,
                        currentUid: currentUid,
                        isDark: isDark,
                        isEn: isEn,
                        subtleBg: subtleBg,
                        secondaryText: secondaryText,
                      ),
                      loading: () => Center(
                        child: CircularProgressIndicator(color: accent),
                      ),
                      error: (err, _) => Center(
                        child: Text(
                          isEn
                              ? 'Failed to load chat: $err'
                              : 'Fehler beim Laden: $err',
                          style: TextStyle(color: secondaryText),
                        ),
                      ),
                    ),
          ),

          // Eingabeleiste
          ChatInputBar(
            athleteId: resolvedAthleteId,
            isRevoked: isRevoked,
            languageCode: lang,
            onSendText: _handleSendText,
            onShareActivity: _handleShareActivity,
            onSharePlannedWorkout: _handleSharePlannedWorkout,
          ),
        ],
      ),
    );
  }

  /// Rendert die Nachrichtenliste inkl. Datumstrenner im Format `dd.mm.yy`.
  Widget _buildMessageList(
    List<ChatMessage> messages, {
    required String currentUid,
    required bool isDark,
    required bool isEn,
    required Color subtleBg,
    required Color secondaryText,
  }) {
    if (messages.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.chat_bubble_outline,
                size: 46,
                color: secondaryText,
              ),
              const SizedBox(height: 12),
              Text(
                isEn ? 'No messages yet.' : 'Noch keine Nachrichten.',
                style: AppTypography.body.copyWith(color: secondaryText),
              ),
              const SizedBox(height: 4),
              Text(
                isEn
                    ? 'Send a message or attach a session to discuss it directly.'
                    : 'Schreibe eine Nachricht oder hänge eine Einheit zum Besprechen an.',
                textAlign: TextAlign.center,
                style: AppTypography.label.copyWith(color: secondaryText),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      itemCount: messages.length,
      itemBuilder: (context, index) {
        final message = messages[index];
        final isMe = message.senderId == currentUid;

        bool showDateHeader = false;
        if (index == messages.length - 1) {
          showDateHeader = true;
        } else {
          final prevMessage = messages[index + 1];
          if (!_isSameDay(message.createdAt, prevMessage.createdAt)) {
            showDateHeader = true;
          }
        }

        return Column(
          children: [
            if (showDateHeader)
              _buildDateHeader(
                message.createdAt,
                isEn: isEn,
                subtleBg: subtleBg,
                secondaryText: secondaryText,
              ),
            ChatBubble(
              message: message,
              isMe: isMe,
              languageCode: isEn ? 'en' : 'de',
              onDelete: () => _handleDeleteMessage(message),
              onActivityTap: _openActivityDetail,
              onPlannedWorkoutTap: _openPlannedWorkoutDetail,
            ),
          ],
        );
      },
    );
  }

  /// Sendet eine reine Textnachricht.
  void _handleSendText(String text) {
    if (widget.onSendTextOverride != null) {
      widget.onSendTextOverride!(text);
      return;
    }
    final currentUid = widget.currentUidOverride ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    ref.read(chatRepositoryProvider).sendMessage(
          chatId: widget.chatId,
          senderId: currentUid,
          type: MessageType.text,
          text: text,
        );
  }

  /// Sendet eine eingebettete absolvierte Aktivität.
  void _handleShareActivity(ActivityShareSnapshot snapshot) {
    final currentUid = widget.currentUidOverride ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    ref.read(chatRepositoryProvider).sendMessage(
          chatId: widget.chatId,
          senderId: currentUid,
          type: MessageType.activityShare,
          attachedActivityId: snapshot.activityId,
          activityShare: snapshot,
        );
  }

  /// Sendet eine eingebettete geplante Trainingseinheit.
  void _handleSharePlannedWorkout(PlannedWorkoutShareSnapshot snapshot) {
    final currentUid = widget.currentUidOverride ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    ref.read(chatRepositoryProvider).sendMessage(
          chatId: widget.chatId,
          senderId: currentUid,
          type: MessageType.workoutShare,
          attachedPlannedWorkoutId: snapshot.plannedWorkoutId,
          plannedWorkoutShare: snapshot,
        );
  }

  /// Führt Soft-Delete für eine eigene Nachricht aus.
  void _handleDeleteMessage(ChatMessage message) {
    final currentUid = widget.currentUidOverride ??
        FirebaseAuth.instance.currentUser?.uid ??
        '';
    ref.read(chatRepositoryProvider).softDeleteMessage(
          chatId: widget.chatId,
          messageId: message.id,
          senderId: currentUid,
        );
  }

  /// Öffnet beim Tipp auf eine Aktivitäts-Karte direkt die Detailansicht (`/activities/:id`).
  void _openActivityDetail(String activityId) {
    if (widget.onActivityTapOverride != null) {
      widget.onActivityTapOverride!(activityId);
      return;
    }
    context.push('/activities/$activityId');
  }

  /// Lädt beim Tipp auf eine geplante Einheits-Karte das Dokument und öffnet [WorkoutDetailSheet].
  Future<void> _openPlannedWorkoutDetail(String workoutId) async {
    if (widget.onPlannedWorkoutTapOverride != null) {
      widget.onPlannedWorkoutTapOverride!(workoutId);
      return;
    }
    try {
      final doc = await FirebaseFirestore.instance
          .collection('plannedWorkouts')
          .doc(workoutId)
          .get();
      if (!doc.exists || !mounted) return;
      final workout = PlannedWorkout.fromDocument(doc);
      showWorkoutDetailSheet(context, workout);
    } catch (_) {
      if (mounted) {
        await context.push('/calendar');
      }
    }
  }

  /// Prüft, ob zwei Daten auf demselben Kalendertag liegen.
  bool _isSameDay(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  /// Rendert den Datumstrenner im verbindlichen Format `dd.mm.yy`.
  Widget _buildDateHeader(
    DateTime date, {
    required bool isEn,
    required Color subtleBg,
    required Color secondaryText,
  }) {
    final now = DateTime.now();
    final String label;
    if (_isSameDay(date, now)) {
      label = isEn ? 'Today' : 'Heute';
    } else if (_isSameDay(date, now.subtract(const Duration(days: 1)))) {
      label = isEn ? 'Yesterday' : 'Gestern';
    } else {
      final d = date.day.toString().padLeft(2, '0');
      final m = date.month.toString().padLeft(2, '0');
      final y = (date.year % 100).toString().padLeft(2, '0');
      label = '$d.$m.$y';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: subtleBg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: AppTypography.label.copyWith(
              fontSize: 11,
              color: secondaryText,
            ),
          ),
        ),
      ),
    );
  }
}
