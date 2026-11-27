/// Datei-Header: `lib/features/notifications/models/app_notification.dart`
/// Zweck: Datenmodell für In-App-Mitteilungen (`users/{uid}/notifications/{id}`)
/// in ORBIT V2.0.0 Phase 2.6 (Chat-Nachrichten, erkannte PRs, geplante Trainings,
/// absolvierte Einheiten, Einheits-Kommentare sowie Schwellenwert-/Sync-Hinweise).
/// Architektur-Einordnung: Modellschicht (`lib/features/notifications/models/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';

/// Typen von In-App-Mitteilungen in ORBIT (V1 + V2.0.0 Phase 2.6).
enum NotificationType {
  /// Neue 1:1-Chat-Nachricht von Coach oder Athlet.
  chatMessage,

  /// Neuer persönlicher Rekord (z. B. 5-Min-Power, 5-km-Bestzeit).
  prAchieved,

  /// Neues geplantes Training vom Coach im Kalender.
  workoutPlanned,

  /// Neue absolvierte Trainingseinheit (z. B. für den Coach).
  activityCompleted,

  /// Neuer Kommentar an einer absolvierten oder geplanten Einheit.
  activityComment,

  /// Neuer sportwissenschaftlicher Schwellenwert erkannt (z. B. FTP, CSS).
  thresholdFound,

  /// Garmin-Synchronisation erfolgreich abgeschlossen.
  garminSynced,

  /// Legacy-Typ: Neues Workout vom Trainer zugewiesen.
  workoutAssigned,

  /// Legacy-Typ: Kommentar des Trainers.
  coachComment,

  /// Allgemeine System- oder Sicherheitsmitteilung.
  system;

  /// Wandelt den String-Code aus Firestore in das Enum um.
  static NotificationType fromString(String? val) {
    switch (val?.toUpperCase()) {
      case 'CHAT_MESSAGE':
        return NotificationType.chatMessage;
      case 'PR_ACHIEVED':
        return NotificationType.prAchieved;
      case 'WORKOUT_PLANNED':
        return NotificationType.workoutPlanned;
      case 'ACTIVITY_COMPLETED':
        return NotificationType.activityCompleted;
      case 'ACTIVITY_COMMENT':
        return NotificationType.activityComment;
      case 'THRESHOLD_FOUND':
        return NotificationType.thresholdFound;
      case 'GARMIN_SYNCED':
        return NotificationType.garminSynced;
      case 'WORKOUT_ASSIGNED':
        return NotificationType.workoutAssigned;
      case 'COACH_COMMENT':
        return NotificationType.coachComment;
      default:
        return NotificationType.system;
    }
  }

  /// Gibt den Firestore-kompatiblen String-Schlüssel zurück.
  String toDbString() {
    switch (this) {
      case NotificationType.chatMessage:
        return 'CHAT_MESSAGE';
      case NotificationType.prAchieved:
        return 'PR_ACHIEVED';
      case NotificationType.workoutPlanned:
        return 'WORKOUT_PLANNED';
      case NotificationType.activityCompleted:
        return 'ACTIVITY_COMPLETED';
      case NotificationType.activityComment:
        return 'ACTIVITY_COMMENT';
      case NotificationType.thresholdFound:
        return 'THRESHOLD_FOUND';
      case NotificationType.garminSynced:
        return 'GARMIN_SYNCED';
      case NotificationType.workoutAssigned:
        return 'WORKOUT_ASSIGNED';
      case NotificationType.coachComment:
        return 'COACH_COMMENT';
      case NotificationType.system:
        return 'SYSTEM';
    }
  }
}

/// Datenmodell für eine In-App-Mitteilung (`users/{uid}/notifications/{id}`).
class AppNotification {
  /// Eindeutige ID des Dokuments.
  final String id;

  /// Deutsche Überschrift der Mitteilung (Standard).
  final String title;

  /// Optionale englische Überschrift der Mitteilung.
  final String? titleEn;

  /// Deutscher Fließtext oder Details.
  final String body;

  /// Optionaler englischer Fließtext.
  final String? bodyEn;

  /// Typ der Mitteilung für Icon und semantische Zuordnung.
  final NotificationType type;

  /// Optionales Deep-Link-Ziel (z. B. `/chat/...`, `/activities/...`, `/calendar`).
  final String? route;

  /// Optionale Ziel-Dokument-ID (z. B. `chatId`, `activityId`, `workoutId`).
  final String? targetId;

  /// Optionaler Zieltyp (`CHAT`, `ACTIVITY`, `PLANNED_WORKOUT`, `PR`).
  final String? targetType;

  /// Status, ob die Mitteilung bereits gelesen wurde (synchron mit `isRead`).
  final bool read;

  /// Zeitstempel der Erstellung.
  final DateTime createdAt;

  /// Erstellt eine [AppNotification]-Instanz.
  const AppNotification({
    required this.id,
    required this.title,
    this.titleEn,
    required this.body,
    this.bodyEn,
    required this.type,
    this.route,
    this.targetId,
    this.targetType,
    this.read = false,
    required this.createdAt,
  });

  /// Alias für `read` gemäß V2-Datenmodell (`isRead`).
  bool get isRead => read;

  /// Liefert den lokalisierten Titel passend zur gewählten App-Sprache.
  String localizedTitle({required bool isEn}) {
    if (isEn && titleEn != null && titleEn!.trim().isNotEmpty) {
      return titleEn!.trim();
    }
    return title;
  }

  /// Liefert den lokalisierten Text passend zur gewählten App-Sprache.
  String localizedBody({required bool isEn}) {
    if (isEn && bodyEn != null && bodyEn!.trim().isNotEmpty) {
      return bodyEn!.trim();
    }
    return body;
  }

  /// Erstellt eine Instanz aus einem Firestore-Dokument.
  factory AppNotification.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return AppNotification.fromMap(doc.id, data);
  }

  /// Erstellt eine Instanz aus einer Roh-Map.
  factory AppNotification.fromMap(String id, Map<String, dynamic> data) {
    DateTime created;
    final rawCreated = data['createdAt'];
    if (rawCreated is Timestamp) {
      created = rawCreated.toDate();
    } else if (rawCreated is String) {
      created = DateTime.tryParse(rawCreated) ?? DateTime.now();
    } else {
      created = DateTime.now();
    }

    final resolvedRead =
        (data['isRead'] as bool?) ?? (data['read'] as bool?) ?? false;

    return AppNotification(
      id: id,
      title: data['title'] as String? ?? 'Mitteilung',
      titleEn: data['titleEn'] as String?,
      body: data['body'] as String? ?? '',
      bodyEn: data['bodyEn'] as String?,
      type: NotificationType.fromString(data['type'] as String?),
      route: data['route'] as String?,
      targetId: data['targetId'] as String?,
      targetType: data['targetType'] as String?,
      read: resolvedRead,
      createdAt: created,
    );
  }

  /// Wandelt das Modell in eine Firestore-kompatible Map um (`read` + `isRead` synchron).
  Map<String, dynamic> toMap() {
    return {
      'title': title,
      if (titleEn != null && titleEn!.trim().isNotEmpty)
        'titleEn': titleEn!.trim(),
      'body': body,
      if (bodyEn != null && bodyEn!.trim().isNotEmpty) 'bodyEn': bodyEn!.trim(),
      'type': type.toDbString(),
      if (route != null && route!.trim().isNotEmpty) 'route': route!.trim(),
      if (targetId != null && targetId!.trim().isNotEmpty)
        'targetId': targetId!.trim(),
      if (targetType != null && targetType!.trim().isNotEmpty)
        'targetType': targetType!.trim(),
      'read': read,
      'isRead': read,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  /// Erzeugt eine Kopie mit gezielt geänderten Feldern.
  AppNotification copyWith({
    String? id,
    String? title,
    String? titleEn,
    String? body,
    String? bodyEn,
    NotificationType? type,
    String? route,
    String? targetId,
    String? targetType,
    bool? read,
    DateTime? createdAt,
  }) {
    return AppNotification(
      id: id ?? this.id,
      title: title ?? this.title,
      titleEn: titleEn ?? this.titleEn,
      body: body ?? this.body,
      bodyEn: bodyEn ?? this.bodyEn,
      type: type ?? this.type,
      route: route ?? this.route,
      targetId: targetId ?? this.targetId,
      targetType: targetType ?? this.targetType,
      read: read ?? this.read,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}
