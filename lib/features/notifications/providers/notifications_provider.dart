/// Datei-Header: `lib/features/notifications/providers/notifications_provider.dart`
/// Zweck: Riverpod-Streams und Controller für das In-App-Mitteilungscenter
/// (`users/{uid}/notifications`) ohne künstliches Fake-Seeding (Zero-Trust Policy,
/// ORBIT V2.0.0 Phase 2.6).
/// Architektur-Einordnung: Geschäftslogik / Provider-Schicht (`lib/features/notifications/providers/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/app_notification.dart';

/// Echtzeit-Stream aller Mitteilungen des aktuell angemeldeten Nutzers.
///
/// Was: Reagiert reaktiv auf `authStateChangesProvider` und abonniert
/// `users/{uid}/notifications` sortiert nach `createdAt` absteigend.
/// Warum: Funktioniert zuverlässig auch nach asynchronem Login (z. B. Dev-Auto-Login)
/// und zeigt ausschließlich echte, persistierte Mitteilungen ohne Fake-Seeding.
final notificationsStreamProvider =
    StreamProvider.autoDispose<List<AppNotification>>((ref) {
  if (Firebase.apps.isEmpty) {
    return Stream.value(const []);
  }
  final authAsync = ref.watch(authStateChangesProvider);
  final user = authAsync.valueOrNull ?? FirebaseAuth.instance.currentUser;
  if (user == null) {
    return Stream.value(const []);
  }

  return FirebaseFirestore.instance
      .collection('users')
      .doc(user.uid)
      .collection('notifications')
      .orderBy('createdAt', descending: true)
      .limit(60)
      .snapshots()
      .map(
        (snap) => snap.docs.map(AppNotification.fromFirestore).toList(),
      );
});

/// Provider für die Anzahl ungelesener Mitteilungen.
///
/// Steuert die Sichtbarkeit und Ziffer des Ungelesen-Badges an der AppBar-Glocke.
final unreadNotificationsCountProvider = Provider.autoDispose<int>((ref) {
  final asyncNotifications = ref.watch(notificationsStreamProvider);
  return asyncNotifications.maybeWhen(
    data: (list) => list.where((n) => !n.isRead).length,
    orElse: () => 0,
  );
});

/// Controller für Aktionen im Mitteilungscenter (Einzel- & Massen-Quittierung).
class NotificationsController {
  final FirebaseFirestore? _firestoreOverride;

  /// Erstellt den [NotificationsController].
  NotificationsController({FirebaseFirestore? firestore})
      : _firestoreOverride = firestore;

  FirebaseFirestore get _db => _firestoreOverride ?? FirebaseFirestore.instance;

  /// Markiert eine einzelne Mitteilung als gelesen (`read: true`, `isRead: true`).
  Future<void> markAsRead(String notificationId) async {
    if (Firebase.apps.isEmpty && _firestoreOverride == null) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final docRef = _db
        .collection('users')
        .doc(uid)
        .collection('notifications')
        .doc(notificationId);

    await docRef.update({
      'read': true,
      'isRead': true,
      'readAt': FieldValue.serverTimestamp(),
    });
  }

  /// Markiert alle ungelesenen Mitteilungen des Nutzers atomar als gelesen
  /// (deckt sowohl Legacy-`read == false` als auch V2-`isRead == false` ab).
  Future<void> markAllAsRead() async {
    if (Firebase.apps.isEmpty && _firestoreOverride == null) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final colRef = _db.collection('users').doc(uid).collection('notifications');
    final results = await Future.wait([
      colRef.where('read', isEqualTo: false).get(),
      colRef.where('isRead', isEqualTo: false).get(),
    ]);

    final uniqueDocs = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    for (final snap in results) {
      for (final doc in snap.docs) {
        uniqueDocs[doc.id] = doc;
      }
    }
    if (uniqueDocs.isEmpty) return;

    // Batch-Updates in 400er-Chunks aufteilen (unterhalb des Firestore-500-Op-Limits)
    final allDocs = uniqueDocs.values.toList(growable: false);
    const chunkSize = 400;
    for (int i = 0; i < allDocs.length; i += chunkSize) {
      final batch = _db.batch();
      final end =
          (i + chunkSize > allDocs.length) ? allDocs.length : i + chunkSize;
      for (int j = i; j < end; j++) {
        batch.update(allDocs[j].reference, {
          'read': true,
          'isRead': true,
          'readAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
  }

  /// Erstellt eine neue eigene Mitteilung im Postfach des angemeldeten Nutzers.
  Future<void> createNotification({
    required String title,
    required String body,
    required NotificationType type,
    String? route,
  }) async {
    if (Firebase.apps.isEmpty && _firestoreOverride == null) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final docRef =
        _db.collection('users').doc(uid).collection('notifications').doc();

    final notification = AppNotification(
      id: docRef.id,
      title: title,
      body: body,
      type: type,
      route: route,
      read: false,
      createdAt: DateTime.now(),
    );

    await docRef.set(notification.toMap());
  }
}

/// Provider für den [NotificationsController].
final notificationsControllerProvider =
    Provider<NotificationsController>((ref) {
  return NotificationsController();
});
