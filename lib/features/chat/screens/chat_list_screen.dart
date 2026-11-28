/// Datei-Header: `lib/features/chat/screens/chat_list_screen.dart`
/// Zweck: Übersicht aller aktiven 1:1-Coach-Athleten-Konversationen für Trainer
/// und Athleten mit Suche, Ungelesen-Zähler und direktem Sprung in den Chat
/// gemäß `docs/design/COLOR_SYSTEM_V1.md` (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Präsentationsschicht (`lib/features/chat/screens/`).
library;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/design/app_colors.dart';
import '../../../core/design/app_typography.dart';
import '../../auth/providers/auth_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../models/chat_conversation.dart';
import '../providers/chat_providers.dart';

/// Übersicht aller aktiven 1:1-Konversationen (Coach & Athlet).
class ChatListScreen extends ConsumerStatefulWidget {
  /// Optional injizierte Konversationsliste für automatisierte Widget-Tests.
  final List<ChatConversation>? conversationsOverride;

  /// Optional injizierte Nutzer-UID für automatisierte Widget-Tests.
  final String? currentUidOverride;

  /// Erstellt den [ChatListScreen].
  const ChatListScreen({
    super.key,
    this.conversationsOverride,
    this.currentUidOverride,
  });

  @override
  ConsumerState<ChatListScreen> createState() => _ChatListScreenState();
}

/// Zustandsklasse für Suchfeld inkl. `dispose()`.
class _ChatListScreenState extends ConsumerState<ChatListScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Formatiert den letzten Nachrichtenzeitpunkt als `HH:mm` (heute) oder `dd.mm.yy`.
  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    if (local.year == now.year &&
        local.month == now.month &&
        local.day == now.day) {
      return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    }
    final d = local.day.toString().padLeft(2, '0');
    final m = local.month.toString().padLeft(2, '0');
    final y = (local.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final lang = ref.watch(
      settingsControllerProvider.select((s) => s.languageCode),
    );
    final isEn = lang == 'en';
    final cardBg = AppColors.cardBg(isDark: isDark);
    final subtleBg = AppColors.subtleSurface(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;

    final String currentUid;
    if (widget.currentUidOverride != null) {
      currentUid = widget.currentUidOverride!;
    } else if (Firebase.apps.isNotEmpty) {
      currentUid = ref.watch(authStateChangesProvider).valueOrNull?.uid ??
          FirebaseAuth.instance.currentUser?.uid ??
          '';
    } else {
      currentUid = '';
    }

    return Scaffold(
      key: const Key('v2_chat_list_screen'),
      backgroundColor: AppColors.scaffoldBg(isDark: isDark),
      appBar: AppBar(
        title: Text(
          isEn ? '1:1 Messages' : '1:1 Nachrichten',
          style: AppTypography.headline.copyWith(
            fontSize: 18,
            color: primaryText,
          ),
        ),
        backgroundColor: cardBg,
        foregroundColor: primaryText,
        elevation: 0,
      ),
      body: Column(
        children: [
          // Suchleiste
          Container(
            color: cardBg,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              key: const Key('chat_list_search_field'),
              controller: _searchController,
              style: TextStyle(color: primaryText),
              decoration: InputDecoration(
                hintText: isEn
                    ? 'Search conversations...'
                    : 'Nachrichten durchsuchen...',
                hintStyle: TextStyle(color: secondaryText),
                prefixIcon: Icon(Icons.search, size: 20, color: secondaryText),
                filled: true,
                fillColor: subtleBg,
                contentPadding:
                    const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (val) =>
                  setState(() => _searchQuery = val.trim().toLowerCase()),
            ),
          ),
          Divider(height: 1, color: borderColor),

          // Liste der Konversationen
          Expanded(
            child: widget.conversationsOverride != null
                ? _buildList(
                    widget.conversationsOverride!,
                    currentUid: currentUid,
                    isDark: isDark,
                    isEn: isEn,
                    primaryText: primaryText,
                    secondaryText: secondaryText,
                    accent: accent,
                    onAccent: onAccent,
                    borderColor: borderColor,
                  )
                : ref.watch(userConversationsProvider(currentUid)).when(
                      data: (conversations) => _buildList(
                        conversations,
                        currentUid: currentUid,
                        isDark: isDark,
                        isEn: isEn,
                        primaryText: primaryText,
                        secondaryText: secondaryText,
                        accent: accent,
                        onAccent: onAccent,
                        borderColor: borderColor,
                      ),
                      loading: () => Center(
                        child: CircularProgressIndicator(color: accent),
                      ),
                      error: (err, _) => Center(
                        child: Text(
                          '${isEn ? 'Error' : 'Fehler'}: $err',
                          style: TextStyle(color: secondaryText),
                        ),
                      ),
                    ),
          ),
        ],
      ),
    );
  }

  /// Rendert die gefilterte Liste aller 1:1-Konversationen.
  Widget _buildList(
    List<ChatConversation> conversations, {
    required String currentUid,
    required bool isDark,
    required bool isEn,
    required Color primaryText,
    required Color secondaryText,
    required Color accent,
    required Color onAccent,
    required Color borderColor,
  }) {
    final filtered = conversations.where((c) {
      if (_searchQuery.isEmpty) return true;
      final name = c.otherUserName?.toLowerCase() ?? '';
      final lastText = c.lastMessageText?.toLowerCase() ?? '';
      return name.contains(_searchQuery) || lastText.contains(_searchQuery);
    }).toList();

    if (filtered.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.forum_outlined, size: 48, color: secondaryText),
            const SizedBox(height: 12),
            Text(
              isEn ? 'No active chats yet.' : 'Keine aktiven Chats vorhanden.',
              style: AppTypography.body.copyWith(color: secondaryText),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      itemCount: filtered.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, indent: 72, color: borderColor),
      itemBuilder: (context, index) {
        final conversation = filtered[index];
        final unread = conversation.unreadFor(currentUid);
        final fallbackName = currentUid == conversation.athleteId
            ? 'Coach'
            : (isEn ? 'Athlete' : 'Athlet');
        final displayName =
            (conversation.otherUserName?.trim().isNotEmpty == true)
                ? conversation.otherUserName!.trim()
                : fallbackName;

        return ListTile(
          key: Key('chat_list_item_${conversation.id}'),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          leading: Stack(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: accent.withValues(alpha: 0.14),
                child: Text(
                  displayName.isNotEmpty ? displayName[0].toUpperCase() : 'O',
                  style: AppTypography.title.copyWith(
                    fontSize: 17,
                    color: accent,
                  ),
                ),
              ),
              if (unread > 0)
                Positioned(
                  right: 0,
                  top: 0,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                    constraints:
                        const BoxConstraints(minWidth: 16, minHeight: 16),
                    child: Text(
                      unread > 9 ? '9+' : '$unread',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        color: onAccent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          title: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body.copyWith(
                    fontWeight: unread > 0 ? FontWeight.bold : FontWeight.w600,
                    color: primaryText,
                  ),
                ),
              ),
              if (conversation.lastMessageTime != null)
                Text(
                  _formatTime(conversation.lastMessageTime!),
                  style: AppTypography.label.copyWith(
                    fontSize: 11,
                    color: unread > 0 ? accent : secondaryText,
                    fontWeight:
                        unread > 0 ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
            ],
          ),
          subtitle: Text(
            conversation.lastMessageText ??
                (isEn ? 'No messages yet' : 'Noch keine Nachrichten'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTypography.label.copyWith(
              color: unread > 0 ? primaryText : secondaryText,
              fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.normal,
            ),
          ),
          onTap: () {
            context.push(
              '/chat/${conversation.id}?athleteId=${conversation.athleteId}&name=${Uri.encodeComponent(displayName)}',
            );
          },
        );
      },
    );
  }
}
