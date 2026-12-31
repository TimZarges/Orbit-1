/// Datei-Header: `lib/features/chat/repositories/chat_repository.dart`
/// Zweck: Firestore-/Storage-Repository für 1:1-Chats (`chats/{chatId}`),
/// Nachrichten-Streams (Text + eingebettete Aktivitäten/geplante Einheiten),
/// Soft-Delete sowie Einheits-Kommentare mit optionalem „Im Chat teilen“
/// (ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Datenhaltungsschicht (`lib/features/chat/repositories/`).
library;

import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import '../models/chat_conversation.dart';
import '../models/chat_message.dart';
import '../models/training_comment.dart';

/// Repository für Echtzeit-Chat, Nachrichten-Streaming, Einheits-Kommentare und Anhänge.
class ChatRepository {
  final FirebaseFirestore _firestore;
  final FirebaseStorage _storage;

  /// Erstellt das [ChatRepository].
  ChatRepository({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _storage = storage ?? FirebaseStorage.instance;

  /// Stream einer einzelnen Konversation (`chats/{chatId}`).
  Stream<ChatConversation?> watchConversation(String chatId) {
    return _firestore.collection('chats').doc(chatId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return ChatConversation.fromDocument(doc);
    });
  }

  /// Stream aller Konversationen eines Nutzers (sowohl als Coach als auch als Athlet).
  Stream<List<ChatConversation>> watchUserConversations(String uid) {
    if (uid.isEmpty) {
      return Stream.value(const []);
    }
    return _firestore
        .collection('chats')
        .where(
          Filter.or(
            Filter('coachId', isEqualTo: uid),
            Filter('athleteId', isEqualTo: uid),
          ),
        )
        .limit(50)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => ChatConversation.fromDocument(doc, currentUid: uid))
          .toList();
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    });
  }

  /// Stream der neuesten Nachrichten einer Konversation (neueste zuerst).
  Stream<List<ChatMessage>> watchMessages(String chatId, {int limit = 50}) {
    return _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snapshot) {
      return snapshot.docs
          .map((doc) => ChatMessage.fromDocument(doc, chatId))
          .toList();
    });
  }

  /// Sendet eine neue Nachricht (Text, Bild, Datei, Aktivität oder geplante Einheit).
  Future<ChatMessage> sendMessage({
    required String chatId,
    required String senderId,
    required MessageType type,
    String? text,
    String? mediaUrl,
    String? fileName,
    int? fileSizeBytes,
    String? attachedActivityId,
    String? attachedPlannedWorkoutId,
    ActivityShareSnapshot? activityShare,
    PlannedWorkoutShareSnapshot? plannedWorkoutShare,
  }) async {
    final now = DateTime.now();
    final messageDoc =
        _firestore.collection('chats').doc(chatId).collection('messages').doc();

    final message = ChatMessage(
      id: messageDoc.id,
      chatId: chatId,
      senderId: senderId,
      type: type,
      text: text,
      mediaUrl: mediaUrl,
      fileName: fileName,
      fileSizeBytes: fileSizeBytes,
      attachedActivityId: attachedActivityId ?? activityShare?.activityId,
      attachedPlannedWorkoutId:
          attachedPlannedWorkoutId ?? plannedWorkoutShare?.plannedWorkoutId,
      activityShare: activityShare,
      plannedWorkoutShare: plannedWorkoutShare,
      status: MessageStatus.sent,
      createdAt: now,
    );

    await messageDoc.set(message.toMap());
    return message;
  }

  /// Führt ein Soft-Delete einer eigenen Nachricht durch (`status = 'DELETED'`).
  Future<void> softDeleteMessage({
    required String chatId,
    required String messageId,
    required String senderId,
  }) async {
    final docRef = _firestore
        .collection('chats')
        .doc(chatId)
        .collection('messages')
        .doc(messageId);

    await docRef.update({
      'status': 'DELETED',
      'text': 'Diese Nachricht wurde gelöscht.',
      'mediaUrl': FieldValue.delete(),
      'fileName': FieldValue.delete(),
      'fileSizeBytes': FieldValue.delete(),
      'attachedActivityId': FieldValue.delete(),
      'attachedPlannedWorkoutId': FieldValue.delete(),
      'activityShare': FieldValue.delete(),
      'plannedWorkoutShare': FieldValue.delete(),
      'deletedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Aktualisiert den Gelesen-Status (`chats/{chatId}/state/{uid}`).
  Future<void> markChatAsRead(String chatId, String uid) async {
    try {
      await _firestore
          .collection('chats')
          .doc(chatId)
          .collection('state')
          .doc(uid)
          .set(
        {'lastReadAt': FieldValue.serverTimestamp()},
        SetOptions(merge: true),
      );
    } catch (e) {
      // Offline- oder Berechtigungsfehler ohne personenbezogene Daten protokollieren
      debugPrint(
        'ChatRepository.markChatAsRead fehlgeschlagen: ${e.runtimeType}',
      );
    }
  }

  /// Stream aller Kommentare an einer absolvierten Aktivität oder geplanten Einheit.
  Stream<List<TrainingComment>> watchTrainingComments({
    required String parentCollection,
    required String parentId,
  }) {
    return _firestore
        .collection(parentCollection)
        .doc(parentId)
        .collection('comments')
        .orderBy('createdAt', descending: false)
        .limit(100)
        .snapshots()
        .map(
          (snap) => snap.docs.map(TrainingComment.fromDocument).toList(),
        );
  }

  /// Ermittelt die aktive 1:1-Chat-ID (`{athleteId}_{coachId}`) für ein Athleten-/Coach-Duo.
  /// Nutzt ausschließlich Einzel-Feld-Queries auf `coachLinks` (kein Composite-Index-Risiko)
  /// und heilt fehlende V1-Bestands-Chat-Dokumente einmalig serverseitig via `ensureActiveCoachChat`.
  Future<String?> resolveActiveChatId({
    required String athleteId,
    String? coachId,
  }) async {
    String? resolvedCoachId =
        (coachId != null && coachId.trim().isNotEmpty) ? coachId.trim() : null;

    if (resolvedCoachId == null) {
      // Einzel-Feld-Query (vermeidet Composite-Index-Fehler) + lokaler ACTIVE-Filter
      final linksSnap = await _firestore
          .collection('coachLinks')
          .where('athleteId', isEqualTo: athleteId)
          .get();
      for (final doc in linksSnap.docs) {
        final data = doc.data();
        if (data['status'] == 'ACTIVE' &&
            data['coachId'] is String &&
            (data['coachId'] as String).trim().isNotEmpty) {
          resolvedCoachId = (data['coachId'] as String).trim();
          break;
        }
      }
    }

    if (resolvedCoachId == null || resolvedCoachId.isEmpty) {
      return null;
    }

    final candidateId = '${athleteId}_$resolvedCoachId';
    try {
      final chatSnap =
          await _firestore.collection('chats').doc(candidateId).get();
      if (chatSnap.exists) {
        return chatSnap.data()?['status'] != 'REVOKED' ? candidateId : null;
      }
    } catch (_) {
      // Bei noch fehlendem Chat-Dokument greift die serverseitige Heilung unten
    }

    // V1-Bestands-Link ohne Chat-Dokument: einmalig serverseitig idempotent anlegen
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'europe-west3')
          .httpsCallable('ensureActiveCoachChat');
      final res = await callable.call({
        'athleteId': athleteId,
        'coachId': resolvedCoachId,
      });
      final data = res.data;
      if (data is Map &&
          data['chatId'] is String &&
          (data['chatId'] as String).isNotEmpty &&
          data['status'] != 'REVOKED') {
        return data['chatId'] as String;
      }
    } catch (_) {
      // Kein aktiver Link oder temporär nicht erreichbar -> null (kein stummes Vortäuschen)
    }
    return null;
  }

  /// Speichert einen Kommentar an einer Aktivität oder geplanten Einheit und
  /// teilt ihn bei `shareToChat == true` nahtlos mit Einheits-Karte in den 1:1-Chat.
  /// Setzt `sharedToChat` nur dann auf `true`, wenn `sendMessage(...)` tatsächlich erfolgreich war.
  Future<TrainingComment> addTrainingComment({
    required String parentCollection,
    required String parentId,
    required String authorId,
    required String authorName,
    required String authorRole,
    required String text,
    bool shareToChat = false,
    String? athleteId,
    String? coachId,
    ActivityShareSnapshot? activitySnapshot,
    PlannedWorkoutShareSnapshot? plannedWorkoutSnapshot,
  }) async {
    final trimmed = text.trim();
    String? targetChatId;
    bool actuallyShared = false;

    if (shareToChat && athleteId != null && athleteId.isNotEmpty) {
      targetChatId = await resolveActiveChatId(
        athleteId: athleteId,
        coachId: coachId,
      );
      if (targetChatId != null) {
        try {
          if (activitySnapshot != null) {
            await sendMessage(
              chatId: targetChatId,
              senderId: authorId,
              type: MessageType.activityShare,
              text: trimmed,
              attachedActivityId: activitySnapshot.activityId,
              activityShare: activitySnapshot,
            );
          } else if (plannedWorkoutSnapshot != null) {
            await sendMessage(
              chatId: targetChatId,
              senderId: authorId,
              type: MessageType.workoutShare,
              text: trimmed,
              attachedPlannedWorkoutId: plannedWorkoutSnapshot.plannedWorkoutId,
              plannedWorkoutShare: plannedWorkoutSnapshot,
            );
          } else {
            await sendMessage(
              chatId: targetChatId,
              senderId: authorId,
              type: MessageType.text,
              text: trimmed,
            );
          }
          actuallyShared = true;
        } catch (_) {
          // Spiegelung fehlgeschlagen -> Kommentar trotzdem speichern, aber ehrlich als nicht geteilt markieren
          actuallyShared = false;
        }
      }
    }

    final commentDoc = _firestore
        .collection(parentCollection)
        .doc(parentId)
        .collection('comments')
        .doc();

    final comment = TrainingComment(
      id: commentDoc.id,
      authorId: authorId,
      authorName: authorName,
      authorRole: authorRole.toUpperCase(),
      text: trimmed,
      sharedToChat: actuallyShared,
      chatId: actuallyShared ? targetChatId : null,
      createdAt: DateTime.now(),
    );

    await commentDoc.set(comment.toMap());
    return comment;
  }

  /// Lädt einen Bildanhang in Cloud Storage hoch (max. 10 MB).
  Future<String> uploadImage({
    required String chatId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    final ref = _storage.ref().child('chats/$chatId/images/$fileName');
    final metadata = SettableMetadata(contentType: 'image/jpeg');
    final uploadTask = await ref.putData(bytes, metadata);
    return await uploadTask.ref.getDownloadURL();
  }

  /// Lädt einen Dateianhang in Cloud Storage hoch (max. 25 MB).
  Future<String> uploadFile({
    required String chatId,
    required Uint8List bytes,
    required String fileName,
    String contentType = 'application/octet-stream',
  }) async {
    final ref = _storage.ref().child('chats/$chatId/files/$fileName');
    final metadata = SettableMetadata(contentType: contentType);
    final uploadTask = await ref.putData(bytes, metadata);
    return await uploadTask.ref.getDownloadURL();
  }
}
