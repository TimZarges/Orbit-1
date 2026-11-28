/// Datei-Header: `lib/features/chat/models/chat_conversation.dart`
/// Zweck: Datenmodell für eine 1:1-Konversation (`chats/{chatId}`) zwischen einem
/// aktiv verknüpften Coach und Athleten inklusive Ungelesen-Zähler und letzter Nachricht.
/// Architektur-Einordnung: Modellschicht (`lib/features/chat/models/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';

/// Modell für eine Chat-Konversation (`chats/{chatId}`).
class ChatConversation {
  /// Dokument-ID des Chats (kanonisch `{athleteId}_{coachId}`).
  final String id;

  /// Firebase-UID des beteiligten Athleten.
  final String athleteId;

  /// Firebase-UID des beteiligten Trainers.
  final String coachId;

  /// Verknüpfungsstatus (`ACTIVE` oder `REVOKED`).
  final String status;

  /// Vorschautext der zuletzt gesendeten Nachricht.
  final String? lastMessageText;

  /// Zeitstempel der letzten Nachricht.
  final DateTime? lastMessageTime;

  /// UID des Absenders der letzten Nachricht.
  final String? lastMessageSenderId;

  /// Nachrichtentyp der letzten Nachricht (`TEXT`, `ACTIVITY_SHARE`, `WORKOUT_SHARE`, ...).
  final String? lastMessageType;

  /// Anzahl ungelesener Nachrichten je Teilnehmer-UID.
  final Map<String, int> unreadCounts;

  /// Zeitpunkt der letzten Aktivität im Chat.
  final DateTime updatedAt;

  /// Aufgelöster Anzeigename des jeweiligen Gesprächspartners.
  final String? otherUserName;

  /// Optionale Rolle des Gesprächspartners (`TRAINER` oder `ATHLETE`).
  final String? otherUserRole;

  /// Erstellt eine [ChatConversation]-Instanz.
  const ChatConversation({
    required this.id,
    required this.athleteId,
    required this.coachId,
    this.status = 'ACTIVE',
    this.lastMessageText,
    this.lastMessageTime,
    this.lastMessageSenderId,
    this.lastMessageType,
    this.unreadCounts = const {},
    required this.updatedAt,
    this.otherUserName,
    this.otherUserRole,
  });

  factory ChatConversation.fromDocument(
    DocumentSnapshot doc, {
    String? currentUid,
  }) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};

    final athleteId = data['athleteId'] as String? ?? '';
    final coachId = data['coachId'] as String? ?? '';

    final lastMsg = data['lastMessage'] as Map<String, dynamic>? ?? {};
    final unreadMap = (data['unreadCount'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, (v as num).toInt()),
        ) ??
        {};

    final athleteName = data['athleteName'] as String?;
    final coachName = data['coachName'] as String?;
    String? resolvedOtherName = data['otherUserName'] as String?;
    if ((resolvedOtherName == null || resolvedOtherName.trim().isEmpty) &&
        currentUid != null) {
      resolvedOtherName = currentUid == athleteId ? coachName : athleteName;
    }

    return ChatConversation(
      id: doc.id,
      athleteId: athleteId,
      coachId: coachId,
      status: data['status'] as String? ?? 'ACTIVE',
      lastMessageText: lastMsg['text'] as String?,
      lastMessageTime: (lastMsg['sentAt'] as Timestamp?)?.toDate(),
      lastMessageSenderId: lastMsg['senderId'] as String?,
      lastMessageType: lastMsg['type'] as String?,
      unreadCounts: unreadMap,
      updatedAt: (data['updatedAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      otherUserName: resolvedOtherName,
      otherUserRole: data['otherUserRole'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'athleteId': athleteId,
      'coachId': coachId,
      'status': status,
      if (lastMessageText != null)
        'lastMessage': {
          'text': lastMessageText,
          'senderId': lastMessageSenderId,
          if (lastMessageTime != null)
            'sentAt': Timestamp.fromDate(lastMessageTime!),
          'type': lastMessageType ?? 'TEXT',
        },
      'unreadCount': unreadCounts,
      'updatedAt': Timestamp.fromDate(updatedAt),
    };
  }

  bool get isActive => status == 'ACTIVE';

  int unreadFor(String uid) => unreadCounts[uid] ?? 0;

  String getOtherParticipantId(String currentUid) {
    return currentUid == athleteId ? coachId : athleteId;
  }
}
