/// Datei-Header: `lib/features/chat/models/training_comment.dart`
/// Zweck: Datenmodell für Einheits-Kommentare direkt an absolvierten Aktivitäten
/// (`activities/{activityId}/comments/{commentId}`) sowie geplanten Trainingseinheiten
/// (`plannedWorkouts/{workoutId}/comments/{commentId}`) in ORBIT V2.0.0 Phase 2.6.
/// Architektur-Einordnung: Modellschicht (`lib/features/chat/models/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';

/// Modell eines Kommentars von Coach oder Athlet direkt an einer Trainingseinheit.
///
/// Was: Speichert Autor, Rolle, Kommentartext, Erstellungszeitpunkt sowie das
/// Flag `sharedToChat`, wenn der Kommentar zusätzlich als Einheits-Karte in den
/// 1:1-Chat geteilt wurde.
/// Warum: Einheitliche Struktur für absolvierte und geplante Einheiten.
class TrainingComment {
  /// Dokument-ID des Kommentars.
  final String id;

  /// Firebase-UID des Verfassers.
  final String authorId;

  /// Anzeigename des Verfassers.
  final String authorName;

  /// Rolle des Verfassers (`ATHLETE` oder `TRAINER`).
  final String authorRole;

  /// Eigentlicher Kommentartext.
  final String text;

  /// Gibt an, ob dieser Kommentar auch im 1:1-Chat geteilt wurde.
  final bool sharedToChat;

  /// Optionale Chat-ID, in die der Kommentar geteilt wurde.
  final String? chatId;

  /// Erstellungszeitpunkt.
  final DateTime createdAt;

  /// Erstellt einen [TrainingComment].
  const TrainingComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorRole,
    required this.text,
    this.sharedToChat = false,
    this.chatId,
    required this.createdAt,
  });

  /// Erzeugt einen [TrainingComment] aus einem Firestore-Dokument.
  factory TrainingComment.fromDocument(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return TrainingComment.fromMap(doc.id, data);
  }

  /// Erzeugt einen [TrainingComment] aus einer Roh-Map.
  factory TrainingComment.fromMap(String id, Map<String, dynamic> data) {
    DateTime created = DateTime.now();
    final rawCreated = data['createdAt'];
    if (rawCreated is Timestamp) {
      created = rawCreated.toDate();
    } else if (rawCreated is String) {
      created = DateTime.tryParse(rawCreated) ?? DateTime.now();
    }

    return TrainingComment(
      id: id,
      authorId: data['authorId'] as String? ?? '',
      authorName: data['authorName'] as String? ?? 'ORBIT',
      authorRole: (data['authorRole'] as String? ?? 'ATHLETE').toUpperCase(),
      text: data['text'] as String? ?? '',
      sharedToChat: data['sharedToChat'] as bool? ?? false,
      chatId: data['chatId'] as String?,
      createdAt: created,
    );
  }

  /// Konvertiert den Kommentar in eine Firestore-kompatible Map.
  Map<String, dynamic> toMap() {
    return {
      'authorId': authorId,
      'authorName': authorName,
      'authorRole': authorRole.toUpperCase(),
      'text': text.trim(),
      'sharedToChat': sharedToChat,
      if (chatId != null && chatId!.isNotEmpty) 'chatId': chatId,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }
}
