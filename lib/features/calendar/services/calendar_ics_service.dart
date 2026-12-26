/// Datei-Header: `lib/features/calendar/services/calendar_ics_service.dart`
/// Zweck: Reine, datensparsame iCalendar- (`.ics`, RFC 5545) und Google-Kalender-
/// Integrationslogik für ORBIT V2.0.0:
/// - Export geplanter Trainingseinheiten als Standard-`.ics` (Google/Apple/Outlook)
/// - Direkter 1-Klick-Link zum Anlegen einer Einheit in Google Kalender
/// - Lokaler `.ics`-Import (z. B. Google-Kalender-Export) zur Erkennung belegter
///   Zeitfenster pro Wochentag OHNE Speicherung privater Termin-Titel (DSGVO).
/// Architektur-Einordnung: Service-/Domänenschicht (`lib/features/calendar/services/`).
library;

import '../models/planned_workout.dart';

/// Ergebnis eines lokalen `.ics`-Kalenderimports pro Wochentag (`1 = Mo` .. `7 = So`).
class IcsBusyImportResult {
  /// Belegte Zeitfenster im 24h-Format je Wochentag (z. B. `{1: ['09:00–17:00']}`).
  final Map<int, List<String>> busyWindowsByWeekday;

  /// Gesamtanzahl der erfolgreich erkannten Termine.
  final int parsedEventsCount;

  /// Erstellt ein [IcsBusyImportResult].
  const IcsBusyImportResult({
    required this.busyWindowsByWeekday,
    required this.parsedEventsCount,
  });
}

/// Dienst für Google-Kalender-Deep-Links sowie `.ics`-Export und -Import (RFC 5545).
class CalendarIcsService {
  const CalendarIcsService._();

  /// Maskiert Sonderzeichen gemäß RFC 5545 für `.ics`-Textfelder.
  static String _escapeIcs(String raw) {
    return raw
        .replaceAll('\\', '\\\\')
        .replaceAll(';', '\\;')
        .replaceAll(',', '\\,')
        .replaceAll('\r\n', '\\n')
        .replaceAll('\n', '\\n');
  }

  /// Formatiert ein [DateTime] als lokales RFC-5545-Datum (`yyyyMMdd`).
  static String _formatIcsDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  /// Formatiert ein [DateTime] als UTC-Zeitstempel (`yyyyMMddTHHmmssZ`).
  static String _formatIcsUtcStamp(DateTime dt) {
    final u = dt.toUtc();
    final y = u.year.toString().padLeft(4, '0');
    final m = u.month.toString().padLeft(2, '0');
    final d = u.day.toString().padLeft(2, '0');
    final hh = u.hour.toString().padLeft(2, '0');
    final mm = u.minute.toString().padLeft(2, '0');
    final ss = u.second.toString().padLeft(2, '0');
    return '$y$m${d}T$hh$mm${ss}Z';
  }

  /// Erzeugt eine Standard-`.ics`-Datei (RFC 5545) für eine oder mehrere geplante
  /// Trainingseinheiten. Enthält bewusst KEINE sensiblen Gesundheitsdaten (Art. 9 DSGVO).
  static String buildIcsForWorkouts(
    List<PlannedWorkout> workouts, {
    DateTime? generatedAt,
  }) {
    final stamp = _formatIcsUtcStamp(generatedAt ?? DateTime.now());
    final buf = StringBuffer()
      ..write('BEGIN:VCALENDAR\r\n')
      ..write('VERSION:2.0\r\n')
      ..write('PRODID:-//ORBIT Training//Calendar Export V2//DE\r\n')
      ..write('CALSCALE:GREGORIAN\r\n')
      ..write('METHOD:PUBLISH\r\n');

    for (final w in workouts) {
      final date = DateTime.tryParse(w.localDate);
      if (date == null) continue;
      final nextDay = date.add(const Duration(days: 1));
      final codePrefix = (w.templateCode != null &&
              w.templateCode!.trim().isNotEmpty &&
              !w.title
                  .toUpperCase()
                  .startsWith(w.templateCode!.trim().toUpperCase()))
          ? '${w.templateCode!.trim()} · '
          : '';
      final summary = 'ORBIT [$codePrefix${w.title}] (${w.formattedDuration})';

      final descParts = <String>[
        'Sport: ${w.sport}',
        'Dauer: ${w.formattedDuration}',
        if (w.description != null && w.description!.trim().isNotEmpty)
          w.description!.trim(),
        if (w.nutrition != null && w.nutrition!.hasContent)
          'Verpflegung: ${w.nutrition!.formattedSummary(isEn: false)}',
      ];

      buf
        ..write('BEGIN:VEVENT\r\n')
        ..write('UID:orbit-workout-${w.id.isNotEmpty ? w.id : w.localDate}@orbit.training\r\n')
        ..write('DTSTAMP:$stamp\r\n')
        ..write('DTSTART;VALUE=DATE:${_formatIcsDate(date)}\r\n')
        ..write('DTEND;VALUE=DATE:${_formatIcsDate(nextDay)}\r\n')
        ..write('SUMMARY:${_escapeIcs(summary)}\r\n')
        ..write('DESCRIPTION:${_escapeIcs(descParts.join('\n'))}\r\n')
        ..write('END:VEVENT\r\n');
    }

    buf.write('END:VCALENDAR\r\n');
    return buf.toString();
  }

  /// Erzeugt einen 1-Klick-Deep-Link zum direkten Übernehmen einer geplanten Einheit
  /// in Google Kalender (`calendar.google.com/calendar/render?action=TEMPLATE`).
  static Uri buildGoogleCalendarUrl(PlannedWorkout workout) {
    final date = DateTime.tryParse(workout.localDate) ?? DateTime.now();
    final nextDay = date.add(const Duration(days: 1));
    final datesParam = '${_formatIcsDate(date)}/${_formatIcsDate(nextDay)}';

    final codePrefix = (workout.templateCode != null &&
            workout.templateCode!.trim().isNotEmpty &&
            !workout.title
                .toUpperCase()
                .startsWith(workout.templateCode!.trim().toUpperCase()))
        ? '${workout.templateCode!.trim()} · '
        : '';
    final title = 'ORBIT: $codePrefix${workout.title} (${workout.formattedDuration})';

    final details = <String>[
      'Sport: ${workout.sport}',
      'Geplante Dauer: ${workout.formattedDuration}',
      if (workout.description != null && workout.description!.trim().isNotEmpty)
        workout.description!.trim(),
      if (workout.nutrition != null && workout.nutrition!.hasContent)
        'Verpflegung: ${workout.nutrition!.formattedSummary(isEn: false)}',
    ].join('\n');

    return Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': title,
      'dates': datesParam,
      'details': details,
    });
  }

  /// Parst einen `.ics`-Zeitstempel (`YYYYMMDDTHHMMSS[Z]` oder `YYYYMMDD`) in ein lokales [DateTime].
  static DateTime? _parseIcsDateTime(String rawValue) {
    final cleaned = rawValue.trim();
    final match = RegExp(
      r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?(Z)?)?',
    ).firstMatch(cleaned);
    if (match == null) return null;

    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = match.group(4) != null ? int.parse(match.group(4)!) : 0;
    final minute = match.group(5) != null ? int.parse(match.group(5)!) : 0;
    final isUtc = match.group(7) == 'Z';

    return isUtc
        ? DateTime.utc(year, month, day, hour, minute).toLocal()
        : DateTime(year, month, day, hour, minute);
  }

  /// Parst eine exportierte `.ics`-Datei (z. B. aus Google Kalender, Apple Kalender
  /// oder Outlook) rein lokal und extrahiert ausschließlich die belegten Zeitfenster
  /// (`HH:mm–HH:mm`) pro Wochentag — **ohne private Termin-Titel zu speichern** (DSGVO).
  static IcsBusyImportResult parseBusySlotsFromIcs(String icsContent) {
    // Gefaltete RFC-5545-Zeilen (`\r\n ` oder `\n `) wieder zusammenführen
    final unfolded = icsContent
        .replaceAll('\r\n ', '')
        .replaceAll('\r\n\t', '')
        .replaceAll('\n ', '')
        .replaceAll('\n\t', '');
    final lines = unfolded.split(RegExp(r'\r?\n'));

    final busyByDay = <int, Set<String>>{
      for (int d = 1; d <= 7; d++) d: <String>{},
    };
    var inEvent = false;
    DateTime? dtStart;
    DateTime? dtEnd;
    var isAllDay = false;
    var count = 0;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line == 'BEGIN:VEVENT') {
        inEvent = true;
        dtStart = null;
        dtEnd = null;
        isAllDay = false;
        continue;
      }
      if (line == 'END:VEVENT') {
        if (inEvent && dtStart != null) {
          final weekday = dtStart.weekday;
          if (isAllDay) {
            busyByDay[weekday]!.add('Ganztägig belegt');
          } else {
            final end = dtEnd ?? dtStart.add(const Duration(hours: 1));
            final startStr =
                '${dtStart.hour.toString().padLeft(2, '0')}:${dtStart.minute.toString().padLeft(2, '0')}';
            final endStr =
                '${end.hour.toString().padLeft(2, '0')}:${end.minute.toString().padLeft(2, '0')}';
            busyByDay[weekday]!.add('$startStr–$endStr');
          }
          count++;
        }
        inEvent = false;
        continue;
      }
      if (!inEvent) continue;

      final colonIdx = line.indexOf(':');
      if (colonIdx <= 0) continue;
      final keyPart = line.substring(0, colonIdx).toUpperCase();
      final valPart = line.substring(colonIdx + 1);

      if (keyPart.startsWith('DTSTART')) {
        isAllDay = keyPart.contains('VALUE=DATE') && !valPart.contains('T');
        dtStart = _parseIcsDateTime(valPart);
      } else if (keyPart.startsWith('DTEND')) {
        dtEnd = _parseIcsDateTime(valPart);
      }
    }

    return IcsBusyImportResult(
      busyWindowsByWeekday: {
        for (int d = 1; d <= 7; d++) d: (busyByDay[d]!.toList()..sort()),
      },
      parsedEventsCount: count,
    );
  }
}
