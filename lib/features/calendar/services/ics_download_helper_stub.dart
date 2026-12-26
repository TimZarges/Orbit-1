/// Datei-Header: `lib/features/calendar/services/ics_download_helper_stub.dart`
/// Zweck: Nicht-Web-Stub für [downloadIcsFile] (gibt `false` zurück, damit die UI
/// alternativ den Google-Kalender-Direktlink oder Zwischenablage anbieten kann).
library;

/// Fallback außerhalb des Browsers.
Future<bool> downloadIcsFileImpl({
  required String filename,
  required String icsContent,
}) async =>
    false;
