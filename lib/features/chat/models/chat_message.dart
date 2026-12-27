/// Datei-Header: `lib/features/chat/models/chat_message.dart`
/// Zweck: Datenmodelle für 1:1-Chat-Nachrichten (`chats/{chatId}/messages/{messageId}`)
/// inklusive kompakter Snapshots für absolvierte Aktivitäten (`ActivityShareSnapshot`)
/// und geplante Trainingseinheiten (`PlannedWorkoutShareSnapshot`) in ORBIT V2.0.0 Phase 2.6.
/// Architektur-Einordnung: Modellschicht (`lib/features/chat/models/`).
library;

import 'package:cloud_firestore/cloud_firestore.dart';
import '../../activities/models/activity.dart';

/// Unterstützte Nachrichtentypen im 1:1-Coach-Athleten-Chat.
enum MessageType {
  /// Klassische Textnachricht.
  text,

  /// Bildanhang.
  image,

  /// Dateianhang.
  file,

  /// Eingebettete Momentaufnahme einer absolvierten Aktivität (optional mit Text).
  activityShare,

  /// Eingebettete Momentaufnahme einer geplanten Trainingseinheit (optional mit Text).
  workoutShare,
}

/// Zustellungs- und Lebenszyklusstatus einer Chat-Nachricht.
enum MessageStatus {
  /// Wird aktuell übertragen.
  sending,

  /// Erfolgreich in Firestore gespeichert.
  sent,

  /// Versand fehlgeschlagen.
  failed,

  /// Vom Absender per Soft-Delete entfernt.
  deleted,
}

/// Formatiert ein ISO-Datum (`yyyy-MM-dd`) oder `dd.mm.yy` einheitlich zu `dd.mm.yy`.
String formatCompactTrainingDateDdMmYy(String rawDate) {
  final trimmed = rawDate.trim();
  if (trimmed.isEmpty) return '';
  final dt = DateTime.tryParse(trimmed);
  if (dt != null) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = (dt.year % 100).toString().padLeft(2, '0');
    return '$d.$m.$y';
  }
  return trimmed;
}

/// Momentaufnahme einer geteilten absolvierten Trainingseinheit im Chat.
///
/// Was: Hält die kompakten Kernmetriken (Titel, Sportart, Datum, Dauer, Distanz,
/// Leistung, Puls, Hauptmetrik) für die direkte Darstellung als Karte im Chat.
/// Warum: Das Teilen gewährt keinen neuen Datenzugriff über die Security Rules hinaus,
/// sondern kapselt eine lesbare Vorschau mit direktem Deep-Link (`activityId`).
class ActivityShareSnapshot {
  /// Firestore-ID der referenzierten Aktivität.
  final String activityId;

  /// Titel der Einheit.
  final String title;

  /// Sportart (`BIKE`, `RUN`, `SWIM`, `TRIATHLON`, `STRENGTH`, `OTHER`).
  final String sport;

  /// Lokales Datum der Einheit (`yyyy-MM-dd` oder `dd.mm.yy`).
  final String date;

  /// Dauer in Sekunden.
  final int durationSec;

  /// Distanz in Metern.
  final double distanceM;

  /// Optionale Durchschnittsleistung in Watt.
  final double? avgPowerW;

  /// Optionale durchschnittliche Herzfrequenz in bpm.
  final double? avgHr;

  /// Optionaler ORBIT-Score / Belastungswert.
  final double? orbitScore;

  /// Optionale reduzierte GPX-Spur für die freigestellte Strecken-Vorschau im Chat.
  final List<GpxPreviewPoint>? gpxPreviewPoints;

  /// Liefert `true`, wenn der Snapshot eine gültige GPX-Spur (>= 2 Punkte) enthält.
  bool get hasGpxTrack => (gpxPreviewPoints?.length ?? 0) >= 2;

  /// Erstellt eine [ActivityShareSnapshot].
  const ActivityShareSnapshot({
    required this.activityId,
    required this.title,
    required this.sport,
    required this.date,
    required this.durationSec,
    required this.distanceM,
    this.avgPowerW,
    this.avgHr,
    this.orbitScore,
    this.gpxPreviewPoints,
  });

  /// Erzeugt eine [ActivityShareSnapshot] aus einer Firestore-Map.
  factory ActivityShareSnapshot.fromMap(Map<String, dynamic> map) {
    return ActivityShareSnapshot(
      activityId: map['activityId'] as String? ?? '',
      title: map['title'] as String? ?? 'Training',
      sport: map['sport'] as String? ?? 'OTHER',
      date: map['date'] as String? ?? '',
      durationSec: (map['durationSec'] as num?)?.toInt() ?? 0,
      distanceM: (map['distanceM'] as num?)?.toDouble() ?? 0.0,
      avgPowerW: (map['avgPowerW'] as num?)?.toDouble(),
      avgHr: (map['avgHr'] as num?)?.toDouble(),
      orbitScore: (map['orbitScore'] as num?)?.toDouble(),
      gpxPreviewPoints: GpxPreviewPoint.parseList(map['gpxPreviewPoints']),
    );
  }

  /// Konvertiert den Snapshot in eine Firestore-kompatible Map.
  Map<String, dynamic> toMap() {
    final compactPreview = gpxPreviewPoints != null &&
            gpxPreviewPoints!.length >= 2
        ? GpxPreviewPoint.downsample(gpxPreviewPoints!, maxPoints: 48)
            .map((p) => p.toMap())
            .toList(growable: false)
        : null;
    return {
      'activityId': activityId,
      'title': title,
      'sport': sport,
      'date': date,
      'durationSec': durationSec,
      'distanceM': distanceM,
      if (avgPowerW != null) 'avgPowerW': avgPowerW,
      if (avgHr != null) 'avgHr': avgHr,
      if (orbitScore != null) 'orbitScore': orbitScore,
      if (compactPreview != null) 'gpxPreviewPoints': compactPreview,
    };
  }

  /// Liefert das Datum im verbindlichen ORBIT-Format `dd.mm.yy`.
  String get formattedDateDdMmYy => formatCompactTrainingDateDdMmYy(date);

  /// Liefert die formatierte Dauer (`h:mm:ss h` bzw. `m:ss min`).
  String get formattedDuration {
    final h = durationSec ~/ 3600;
    final m = (durationSec % 3600) ~/ 60;
    final s = durationSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')} h';
    }
    return '$m:${s.toString().padLeft(2, '0')} min';
  }

  /// Liefert die formatierte Distanz (`m` für Schwimmen, `km` sonst).
  String get formattedDistance {
    if (distanceM <= 0) return '';
    if (sport.toUpperCase() == 'SWIM') {
      return '${distanceM.round()} m';
    }
    return '${(distanceM / 1000).toStringAsFixed(1)} km';
  }

  /// Liefert die prägnanteste Hauptmetrik für kompakte Vorschauen.
  String get primaryMetric {
    if (avgPowerW != null && avgPowerW! > 0) {
      return '${avgPowerW!.round()} W';
    }
    if (distanceM > 0) {
      return formattedDistance;
    }
    if (avgHr != null && avgHr! > 0) {
      return '${avgHr!.round()} bpm';
    }
    return formattedDuration;
  }
}

/// Momentaufnahme einer geteilten geplanten Trainingseinheit im Chat (Phase 2.6).
class PlannedWorkoutShareSnapshot {
  /// Firestore-ID der referenzierten geplanten Einheit (`plannedWorkouts/{id}`).
  final String plannedWorkoutId;

  /// Titel der geplanten Einheit.
  final String title;

  /// Sportart (`TRIATHLON`, `BIKE`, `RUN`, `SWIM`, `STRENGTH`).
  final String sport;

  /// Lokales Zieldatum (`yyyy-MM-dd` oder `dd.mm.yy`).
  final String date;

  /// Geplante Dauer in Sekunden.
  final int plannedDurationSec;

  /// Optionale geplante Belastung.
  final double? plannedLoad;

  /// Optionaler kompakter Ernährungs-/Verpflegungshinweis.
  final String? nutritionSummary;

  /// Erstellt eine [PlannedWorkoutShareSnapshot].
  const PlannedWorkoutShareSnapshot({
    required this.plannedWorkoutId,
    required this.title,
    required this.sport,
    required this.date,
    required this.plannedDurationSec,
    this.plannedLoad,
    this.nutritionSummary,
  });

  /// Erzeugt eine [PlannedWorkoutShareSnapshot] aus einer Firestore-Map.
  factory PlannedWorkoutShareSnapshot.fromMap(Map<String, dynamic> map) {
    return PlannedWorkoutShareSnapshot(
      plannedWorkoutId: map['plannedWorkoutId'] as String? ?? '',
      title: map['title'] as String? ?? 'Geplante Einheit',
      sport: map['sport'] as String? ?? 'BIKE',
      date: map['date'] as String? ?? '',
      plannedDurationSec: (map['plannedDurationSec'] as num?)?.toInt() ?? 0,
      plannedLoad: (map['plannedLoad'] as num?)?.toDouble(),
      nutritionSummary: map['nutritionSummary'] as String?,
    );
  }

  /// Konvertiert den Snapshot in eine Firestore-kompatible Map.
  Map<String, dynamic> toMap() {
    return {
      'plannedWorkoutId': plannedWorkoutId,
      'title': title,
      'sport': sport,
      'date': date,
      'plannedDurationSec': plannedDurationSec,
      if (plannedLoad != null) 'plannedLoad': plannedLoad,
      if (nutritionSummary != null && nutritionSummary!.trim().isNotEmpty)
        'nutritionSummary': nutritionSummary!.trim(),
    };
  }

  /// Liefert das Datum im verbindlichen ORBIT-Format `dd.mm.yy`.
  String get formattedDateDdMmYy => formatCompactTrainingDateDdMmYy(date);

  /// Liefert die geplante Dauer kompakt formatiert (`1h 15m` bzw. `45 min`).
  String get formattedDuration {
    if (plannedDurationSec <= 0) return '—';
    final h = plannedDurationSec ~/ 3600;
    final m = (plannedDurationSec % 3600) ~/ 60;
    if (h > 0 && m > 0) return '${h}h ${m}m';
    if (h > 0) return '${h}h';
    return '$m min';
  }

  /// Liefert die Hauptmetrik für die kompakte Chat-Karte.
  String get primaryMetric {
    if (plannedLoad != null && plannedLoad! > 0) {
      return '${plannedLoad!.round()} Load';
    }
    return formattedDuration;
  }
}

/// Modell für eine Chat-Nachricht (`chats/{chatId}/messages/{messageId}`).
class ChatMessage {
  /// Dokument-ID der Nachricht.
  final String id;

  /// ID des übergeordneten Chats (`{athleteId}_{coachId}`).
  final String chatId;

  /// UID des Absenders.
  final String senderId;

  /// Nachrichtentyp.
  final MessageType type;

  /// Optionaler Nachrichtentext (auch in Kombination mit geteilter Einheit zulässig).
  final String? text;

  /// Optionale Medien-URL (Bild/Datei).
  final String? mediaUrl;

  /// Optionaler Dateiname bei Dateianhang.
  final String? fileName;

  /// Optionale Dateigröße in Bytes.
  final int? fileSizeBytes;

  /// Optionale Referenz-ID einer angehängten absolvierten Aktivität.
  final String? attachedActivityId;

  /// Optionale Referenz-ID einer angehängten geplanten Einheit.
  final String? attachedPlannedWorkoutId;

  /// Optionaler Snapshot einer angehängten absolvierten Aktivität.
  final ActivityShareSnapshot? activityShare;

  /// Optionaler Snapshot einer angehängten geplanten Trainingseinheit.
  final PlannedWorkoutShareSnapshot? plannedWorkoutShare;

  /// Zustellungsstatus.
  final MessageStatus status;

  /// Erstellungszeitpunkt.
  final DateTime createdAt;

  /// Optionaler Soft-Delete-Zeitstempel.
  final DateTime? deletedAt;

  /// Erstellt eine [ChatMessage].
  const ChatMessage({
    required this.id,
    required this.chatId,
    required this.senderId,
    required this.type,
    this.text,
    this.mediaUrl,
    this.fileName,
    this.fileSizeBytes,
    this.attachedActivityId,
    this.attachedPlannedWorkoutId,
    this.activityShare,
    this.plannedWorkoutShare,
    this.status = MessageStatus.sent,
    required this.createdAt,
    this.deletedAt,
  });

  /// Parst ein Firestore-Dokument in eine [ChatMessage].
  factory ChatMessage.fromDocument(DocumentSnapshot doc, String chatId) {
    final data = (doc.data() as Map<String, dynamic>?) ?? {};
    return ChatMessage.fromMap(doc.id, chatId, data);
  }

  /// Parst eine Roh-Map in eine [ChatMessage] (auch für Unit-Tests nutzbar).
  factory ChatMessage.fromMap(
    String id,
    String chatId,
    Map<String, dynamic> data,
  ) {
    final typeStr = data['type'] as String? ?? 'TEXT';
    final MessageType type;
    switch (typeStr.toUpperCase()) {
      case 'IMAGE':
        type = MessageType.image;
        break;
      case 'FILE':
        type = MessageType.file;
        break;
      case 'ACTIVITY_SHARE':
        type = MessageType.activityShare;
        break;
      case 'WORKOUT_SHARE':
        type = MessageType.workoutShare;
        break;
      case 'TEXT':
      default:
        type = MessageType.text;
        break;
    }

    final statusStr = data['status'] as String? ?? 'SENT';
    final MessageStatus status;
    switch (statusStr.toUpperCase()) {
      case 'DELETED':
        status = MessageStatus.deleted;
        break;
      case 'SENDING':
        status = MessageStatus.sending;
        break;
      case 'FAILED':
        status = MessageStatus.failed;
        break;
      case 'SENT':
      default:
        status = MessageStatus.sent;
        break;
    }

    ActivityShareSnapshot? share;
    if (data['activityShare'] is Map) {
      share = ActivityShareSnapshot.fromMap(
        Map<String, dynamic>.from(data['activityShare'] as Map),
      );
    }

    PlannedWorkoutShareSnapshot? workoutShare;
    if (data['plannedWorkoutShare'] is Map) {
      workoutShare = PlannedWorkoutShareSnapshot.fromMap(
        Map<String, dynamic>.from(data['plannedWorkoutShare'] as Map),
      );
    }

    DateTime created = DateTime.now();
    final rawCreated = data['createdAt'];
    if (rawCreated is Timestamp) {
      created = rawCreated.toDate();
    } else if (rawCreated is String) {
      created = DateTime.tryParse(rawCreated) ?? DateTime.now();
    }

    DateTime? deleted;
    final rawDeleted = data['deletedAt'];
    if (rawDeleted is Timestamp) {
      deleted = rawDeleted.toDate();
    } else if (rawDeleted is String) {
      deleted = DateTime.tryParse(rawDeleted);
    }

    return ChatMessage(
      id: id,
      chatId: chatId,
      senderId: data['senderId'] as String? ?? '',
      type: type,
      text: data['text'] as String?,
      mediaUrl: data['mediaUrl'] as String?,
      fileName: data['fileName'] as String?,
      fileSizeBytes: (data['fileSizeBytes'] as num?)?.toInt(),
      attachedActivityId:
          (data['attachedActivityId'] as String?) ?? share?.activityId,
      attachedPlannedWorkoutId: (data['attachedPlannedWorkoutId'] as String?) ??
          workoutShare?.plannedWorkoutId,
      activityShare: share,
      plannedWorkoutShare: workoutShare,
      status: status,
      createdAt: created,
      deletedAt: deleted,
    );
  }

  /// Konvertiert die Nachricht in eine Firestore-kompatible Map.
  Map<String, dynamic> toMap() {
    final String typeStr;
    switch (type) {
      case MessageType.text:
        typeStr = 'TEXT';
        break;
      case MessageType.image:
        typeStr = 'IMAGE';
        break;
      case MessageType.file:
        typeStr = 'FILE';
        break;
      case MessageType.activityShare:
        typeStr = 'ACTIVITY_SHARE';
        break;
      case MessageType.workoutShare:
        typeStr = 'WORKOUT_SHARE';
        break;
    }

    final resolvedActId = attachedActivityId ?? activityShare?.activityId;
    final resolvedWorkoutId =
        attachedPlannedWorkoutId ?? plannedWorkoutShare?.plannedWorkoutId;

    return {
      'senderId': senderId,
      'type': typeStr,
      if (text != null) 'text': text,
      if (mediaUrl != null) 'mediaUrl': mediaUrl,
      if (fileName != null) 'fileName': fileName,
      if (fileSizeBytes != null) 'fileSizeBytes': fileSizeBytes,
      if (resolvedActId != null && resolvedActId.isNotEmpty)
        'attachedActivityId': resolvedActId,
      if (resolvedWorkoutId != null && resolvedWorkoutId.isNotEmpty)
        'attachedPlannedWorkoutId': resolvedWorkoutId,
      if (activityShare != null) 'activityShare': activityShare!.toMap(),
      if (plannedWorkoutShare != null)
        'plannedWorkoutShare': plannedWorkoutShare!.toMap(),
      'status': status.name.toUpperCase(),
      'createdAt': Timestamp.fromDate(createdAt),
      if (deletedAt != null) 'deletedAt': Timestamp.fromDate(deletedAt!),
    };
  }

  /// Gibt `true` zurück, wenn die Nachricht per Soft-Delete entfernt wurde.
  bool get isDeleted => status == MessageStatus.deleted;

  /// Gibt `true` zurück, wenn eine absolvierte oder geplante Einheit eingebettet ist.
  bool get hasAttachedTraining =>
      activityShare != null || plannedWorkoutShare != null;

  /// Erstellt eine Kopie mit gezielt geänderten Feldern.
  ChatMessage copyWith({
    String? id,
    String? chatId,
    String? senderId,
    MessageType? type,
    String? text,
    String? mediaUrl,
    String? fileName,
    int? fileSizeBytes,
    String? attachedActivityId,
    String? attachedPlannedWorkoutId,
    ActivityShareSnapshot? activityShare,
    PlannedWorkoutShareSnapshot? plannedWorkoutShare,
    MessageStatus? status,
    DateTime? createdAt,
    DateTime? deletedAt,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      chatId: chatId ?? this.chatId,
      senderId: senderId ?? this.senderId,
      type: type ?? this.type,
      text: text ?? this.text,
      mediaUrl: mediaUrl ?? this.mediaUrl,
      fileName: fileName ?? this.fileName,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      attachedActivityId: attachedActivityId ?? this.attachedActivityId,
      attachedPlannedWorkoutId:
          attachedPlannedWorkoutId ?? this.attachedPlannedWorkoutId,
      activityShare: activityShare ?? this.activityShare,
      plannedWorkoutShare: plannedWorkoutShare ?? this.plannedWorkoutShare,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}
