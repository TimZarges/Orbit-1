# ORBIT Version 2.0.0 — Umfassender Pre-Test-Audit-Bericht (Phasen 2.1–2.6)

> **Branch:** `main` · **Basis V1.0.3 (`release/v1.0.0`):** `e30bc84` (unverändert, geschützt)  
> **Produktionsschutz:** Kein `firebase deploy` auf `orbit-app-mvp`; alle Prüfungen ausschließlich lokal gegen die Firebase Emulator Suite (`auth`, `firestore`, `storage`, `functions`).  
> **Prüfumfang:** Vollständigkeit Phasen 2.1–2.6, Code-Effizienz & Lifecycle, `COLOR_SYSTEM_V1`, Markenreinheit, DSGVO/Security Rules, 100 % deutsche Kommentare sowie direkte Behebung aller gefundenen Code-Mängel.

---

## 1. Gesamtergebnis (Ehrliche Einordnung)

| Prüfbereich | Status | Kurzfazit |
|---|---|---|
| **Vollständigkeit Phasen 2.1–2.6** | **Bestanden (mit dokumentierten V2.1-Follow-ups)** | Alle 6 V2.0.0-Phasen sind End-to-End in Flutter, Cloud Functions und Security Rules hinter `ReleaseConfig.isV2Enabled` umgesetzt und lokal lauffähig. |
| **Code-Effizienz, State & Lifecycle** | **Gehärtet & bestanden** | 12 konkrete Performance-/Rebuild-/Stream-Leak-/Lifecycle-Mängel in V2-Screens & -Widgets wurden im Audit gefunden und direkt behoben. |
| **Design (`COLOR_SYSTEM_V1`) & Markenreinheit** | **Gehärtet & bestanden** | 6 Volt-auf-Hell-/Farbtoken-Verstöße sowie verbliebenes `TSS`-Branding in Push-Texten und Dialogen wurden direkt behoben. |
| **Sicherheit & DSGVO (Art. 9 / 17 / 20)** | **Gehärtet & bestanden** | `ACTIVE`-Link-Validierung im Kalender-Trigger, vollständige Löschung von `beta_feedback` + Chat-/Feedback-Storage in `deleteAccount`, `timeoutSeconds: 300` sowie paralleler Chat-Export in `exportAccount` ergänzt; alle Rules-Tests grün. |
| **Kommentar-Qualität (100 % Deutsch)** | **Bestanden** | Fehlende Datei-Header und Feld-/Funktions-JSDoc/Dartdoc in V2-Dateien wurden ergänzt (`scripts/check_phase_ready.sh`: 100 %). |
| **Automatisierte Qualitätstore** | **100 % Grün** | `flutter analyze`: **0 Errors / 0 Warnings / 0 Infos** · `functions build + lint`: **0 Errors** · Flutter-Tests: **330/330** · Backend- & Emulator-Rules-Tests: **16/16 Suiten (160/160 Tests)** · Functions-Exporte: **43**. |

---

## 2. Vollständigkeits-Matrix (Phasen 2.1 bis 2.6)

| Phase | Zielumfang | Umsetzung & Prüfstatus | Offene / ehrliche Abgrenzung (kein Schönfärben) |
|---|---|---|---|
| **2.1 Profil Fortgeschritten & Datenqualität** | Optionales Profil (RHR, HFmax `PROFILE`/`MEASURED_10S`, LTHR/Pace/FTP + Messdatum, PRs `DEVICE`/`CALCULATED`), `dataQuality` (`movingTimeSec` vs. `elapsedTimeSec`, Puls-Lücken > 5 %, `NO_HR` niemals Belastung `0`) | **Umgesetzt & getestet** (`v2_advanced_profile_view.dart`, `dataQuality.ts`, `activityTrigger.ts`). | Siehe Abschnitt 4: (a) Schwellenwert-Speicherpfade noch nicht zentral synchronisiert; (b) V2-Profilansicht blendet V1-Avatar-/Namensbearbeitung und `V1AthleteCoachConnectionCard` aus; (c) Auto-Pause-`null`-Werte in dichten 1-Hz-Arrays können zur HR-Ausfallquote beitragen. |
| **2.2 Leistungsdiagnostik & Zonen** | LTHR-Anker vor `% HFmax` (kein blindes `220 − Alter`), 10s-Max-Plausibilität, Daniels-VDOT inkl. >18-Monate-Warnung, Coggan-FTP Z1–Z7, LIT/MIT/HIT, manuelle Anpassung & Coach-Sicht | **Umgesetzt & getestet** (`v2_zones_diagnostics_screen.dart`, `zones_v2_calculator.dart`, `zonesV2.ts`). | Automatische Extraktion von `measured10sMaxHrBpm` direkt aus dem FIT-Upload-Parser fehlt noch (funktioniert aktuell mit geseedetem/manuell hinterlegtem 10s-Wert). |
| **2.3 History Garmin Sync & Bulk-Upload 300+** | Chunked Upload (`.fit`/`.fit.gz`), SHA-256-Duplikat-Schutz, Abbruch-Button, 30-Tage-Garmin-Backfill-Fenster & Emulator-Simulation | **Umgesetzt & getestet** (`bulk_fit_upload_engine.dart`, `v2_bulk_import_and_garmin_history_screen.dart`, `bulkImportAndHistorySync.test.ts`). | `importBulkActivityFile` nutzt derzeit Base64 über `httpsCallable` (effektives HTTP-Limit ca. 7,3 MB statt beworbener 25 MB); Umstellung auf Cloud-Storage-Signed-URL-Streaming ist als V2.1-Aufgabe vermerkt. |
| **2.4 Training Details & 1-Hz-Cockpit** | `TRIMPexp` (1-Hz, 95.-Perzentil-Anker, ungedeckelt > 100), `GAP` (Minetti 2002, ohne Höhe ausgeblendet), PR-Gleitfenster (verstrichene Zeit), aufklappbare Rechenwege („Keine Blackbox“), 1-Hz-Charts, **GPX-Spur in `#CDFB17`**, 2D-RPE-Quadrant | **Umgesetzt & getestet** (`v2_activity_detail_cockpit_screen.dart`, `v2_one_hz_charts_widget.dart`, `v2_gpx_track_card.dart`, `trimpGapPr.ts`). | Historische 90-Tage-TRIMP-Historie für den persönlichen 95.-Perzentil-Anker wird derzeit noch nicht automatisch aus `dailyMetrics` geladen (nutzt Bodenwert `40` bzw. `personalAnchorOverride`). |
| **2.5 Datenbank, Workout-Builder & Planung** | Vorlagen-Bibliothek (Suche, Filter, Duplizieren), proportionaler Z1–Z7-Builder mit Ernährungsfeld, Einplanen pro Athlet, Empfang auf Heute & Kalender, strikte V1-Kapselung | **Umgesetzt & getestet** (`workout_template_library_screen.dart`, `workout_builder_screen.dart`, `workout_detail_sheet.dart`). | Vollständige Light-/Dark- & `COLOR_SYSTEM_V1`-Korrektur im `_BlockEditorBottomSheet` direkt durchgeführt; älterer V1-`WorkoutBlockEditorSheet` bleibt als Legacy-V1-Komponente im Codebase-Follow-up. |
| **2.6 Chat, Kommentare & Mitteilungen** | 1:1 Chat inkl. eingebetteter Einheits-Karte & Deep-Link, Einheits-Kommentare inkl. *„Im Chat teilen“*, Mitteilungs-Center (Chat, PRs, Trainings) mit Ungelesen-Badge & *„Alle als gelesen markieren“* | **Umgesetzt & getestet** (`chat_screen.dart`, `v2_training_comments_section.dart`, `notification_center_sheet.dart`, `firestore.rules`, `functions/src/chat/index.ts`). | `storage.rules` nutzt für Chat-Medien noch `split('_')` statt des in `firestore.rules` bereits gehärteten Unterstrich-UID-sicheren Pfads (Follow-up für Chat-Medienanhänge). |

---

## 3. Direkt im Code behobene Mängel (Audit-Fixes)

### 3.1 Performance, State-Stabilität & Speicher-/Lifecycle-Sicherheit (Flutter)
1. **`V2ActivityDetailCockpitScreen` (`lib/features/activities/screens/v2_activity_detail_cockpit_screen.dart`):**
   - **Problem:** Bei jedem `build()` (z. B. RPE-Auswahl, Scrollen, Tooltip) wurden alle 1-Hz-Schleifen (`TRIMPexp`, `GAP`, `HR-Zonen`, Sliding-Window-PRs) komplett neu berechnet; zudem meldete `NO_HR` fälschlich eine fehlende HF, wenn der Storage-Stream leer war, Firestore aber `summary.avgHr > 0` enthielt.
   - **Fix:** Memoisierung aller Analyse-Ergebnisse im State (`_recomputeCachedAnalytics` bei Daten-/Stream-Änderung), saubere `NO_HR`-Prüfung mit Fallback auf `summary.avgHr`, `debugPrint` statt stillem `catch (_) {}`.
2. **`V2OneHzChartsWidget` (`lib/features/activities/widgets/v2_one_hz_charts_widget.dart`):**
   - **Problem:** `_extractGapOverlaySpots()` indizierte `gapSeries[pt.timeSec]` statt über den echten Stream-Index (falscher Offset bzw. fehlende Punkte bei Lücken/Pausen), und Chart-Spots wurden bei jedem `build()` neu alloziert.
   - **Fix:** Exaktes Index-Mapping (`_timeSecToStreamIndex`) sowie Caching von `_cachedPrimarySpots` und `_cachedGapSpots`.
3. **`V2GpxTrackCard` (`lib/features/activities/widgets/v2_gpx_track_card.dart`):**
   - **Problem:** `gpsPoints` wurde bei jedem `build()` als neue Liste aufgebaut, wodurch `shouldRepaint` stets `true` lieferte und `RepaintBoundary` aushebelte.
   - **Fix:** Extraktion und Caching von `_gpsPoints` in `initState` / `didUpdateWidget`.
4. **`WorkoutTemplateLibraryScreen` & `WorkoutTemplateRepository` (`lib/features/workout_builder/...`):**
   - **Problem:** Bei jedem einzelnen Tastendruck in der Suche startete ein `FutureBuilder` in `build()` 1–2 unbegrenzte Firestore-`.get()`-Abfragen; `nutrition.notes` fehlte in der Suche; fehlende `mounted`-Guards nach `Navigator.push`; ISO-Datum `yyyy-MM-dd` im SnackBar statt `dd.mm.yy`.
   - **Fix:** Gecachtes `_templatesFuture` mit In-Memory-Filterung (`_applyFilters`), `.limit(100)` im Repository, Einbezug von `nutrition.notes`, `mounted`-Prüfung, `dd.mm.yy`-Formatierung, `debugPrint` statt leerem `catch`.
5. **`V2TrainingCommentsSection` & `ActivitySharePickerSheet` (`lib/features/chat/widgets/...`):**
   - **Problem:** Firestore-`.snapshots()`-Streams wurden innerhalb von `build()` bei jedem Checkbox-Toggle bzw. Rebuild neu erstellt (Listener-Flackern & unnötige Reads).
   - **Fix:** Streams werden stabil in `initState` / `didUpdateWidget` gecacht; `ActivitySharePickerSheet` rendert Fehlerzustände sauber.
6. **`BulkFitUploadEngine` (`lib/features/activities/services/bulk_fit_upload_engine.dart`):**
   - **Problem:** Ein abgebrochener/fehlgeschlagener Upload ließ seinen SHA-256-Fingerprint im `seenHashes`-Set zurück und blockierte spätere Wiederholungen derselben Datei.
   - **Fix:** Synchrone Reservierung für parallele Chunk-Duplikaterkennung mit sauberer Freigabe (`seenHashes.remove(fingerprint)`) bei Fehler/Abbruch.
7. **Weitere Lifecycle-, Reaktivitäts- & Batch-Fixes:**
   - `chat_input_bar.dart` & `garmin_connection_screen.dart`: Fehlende `mounted`-Prüfungen nach `await` ergänzt.
   - `garmin_provider.dart`: `garminStatusStreamProvider` beobachtet jetzt `authStateChangesProvider` (reaktiv bei Account-Wechsel/Dev-Auto-Login).
   - `notifications_provider.dart`: `markAllAsRead()` chunked `WriteBatch` in 400er-Pakete (verhindert Firestore-500-Ops-Limit-Absturz).
   - `notification_center_sheet.dart`: `try/catch` + `debugPrint` & `mounted`-sichere Deep-Link-Navigation.
   - `chat_repository.dart`: `.limit(50)` auf `watchUserConversations(uid)`.
   - `activity_detail_loader.dart`: Umstellung auf `ConsumerWidget` mit `releaseConfigProvider` + lokalisierter DE/EN-Fehleranzeige.
   - `threshold_history_chart.dart`: `CustomPaint` in `RepaintBoundary` gekapselt.
   - `v2_zones_diagnostics_screen.dart`: Validierung `minValue <= maxValue` in `_ManualZoneEditDialog` & lokalisierte PR-Distanz-Labels.
   - Leere `catch (_) {}`-Blöcke in V2-Dateien (`v2_zones_diagnostics_screen.dart`, `v2_advanced_profile_view.dart`, `v2_bulk_import_and_garmin_history_screen.dart`, `workout_card.dart`, `workout_template_repository.dart`, `v2_activity_detail_cockpit_screen.dart`) durch sauberes `debugPrint`-Logging ersetzt.

### 3.2 Design (`COLOR_SYSTEM_V1`) & Markenreinheit (Regel 8)
- `lib/features/workout_builder/screens/workout_builder_screen.dart` (`_BlockEditorBottomSheet`): 9 hartcodierte `AppColors.volt`- und Dark-Mode-Flächen im Light Mode auf strikte `COLOR_SYSTEM_V1`-Tokens (`AppColors.cardBg`, `subtleSurface`, `primaryAccent`, `zoneColor`) umgestellt.
- `lib/features/calendar/widgets/create_workout_dialog.dart`: Speichern-Button von hartcodiertem `AppColors.volt` auf `AppColors.primaryAccent(isDark: ...)` umgestellt.
- `lib/features/notifications/services/notification_service.dart`: Hartcodiertes `Color(0xFFCDFB17)` & helle Standardflächen auf Theme-Tokens umgestellt.
- `lib/features/diagnostics/widgets/recompute_confirmation_dialog.dart`: Volt-auf-Weiß-Verstoß behoben und `TSS` durch `ORBIT Belastung` ersetzt.
- `lib/features/diagnostics/screens/v2_zones_diagnostics_screen.dart` & `lib/features/profile/widgets/v2_advanced_profile_view.dart`: `AppColors.coral` durch `AppColors.statusError(isDark: isDark)` ersetzt; fehlende EN-Übersetzung (`Server region`) ergänzt.

### 3.3 Backend, Datenschutz (DSGVO) & Sportwissenschaft (`functions/src/`)
- `functions/src/notifications/index.ts` & `functions/src/__tests__/notifications.test.ts`: Geschützten Markenbegriff `TSS` aus Push-Texten entfernt (`ORBIT Belastung`), `tss?: number | null` unterstützt (`NO_HR` zeigt niemals Belastung `0`).
- `functions/src/metrics/activityTrigger.ts`: Übergabe von `tss: calculatedTss` statt `?? 0`; Unterdrückung von Push- und Coach-Mitteilungs-Stürmen bei `data.source === "BULK_UPLOAD"`.
- `functions/src/calendar/index.ts`: Explizite Prüfung `linkDoc.data()?.status === "ACTIVE"` vor Denormalisierung von `coachId`; Datum in `WORKOUT_PLANNED`-Mitteilungen/Pushes im ORBIT-Format `dd.mm.yy`.
- `functions/src/chat/index.ts`: Korrekte englische Fallback-Labels (`bodyEn`) bei Einheitsanhängen in `onMessageCreated`; Unterstützung beider `quietHours`-Schlüsselformate (`start`/`end` und `from`/`to`).
- `functions/src/auth.ts`: `deleteAccount` mit `timeoutSeconds: 300`, zusätzlicher Bereinigung von `beta_feedback` sowie Storage-Präfixen `betaFeedback/${uid}/` und `chats/${chatId}/`; Parallelisierung der Chat-Nachrichten-Exporte in `exportAccount` via `Promise.all`.
- `functions/src/import/activityParser.ts`: Lange Pausen verwerfen keine nachfolgenden 1-Hz-Records mehr (`Math.max(elapsedTimeSec + 60, durationSec * 2, 1)`); Übergabe von `timeStreamSec` an `detectSlidingWindowPrs`.

### 3.4 100 % deutsche Kommentare
- Fehlende deutsche Datei-Header und Klassen-/Feld-/Funktions-Dokumentationskommentare ergänzt in: `chat_conversation.dart`, `chat_providers.dart`, `workout_template_repository.dart`, `notification_service.dart`, `recompute_confirmation_dialog.dart`, `functions/src/notifications/index.ts`, `functions/src/calendar/index.ts`, `functions/src/import/activityParser.ts`.

---

## 4. Ehrliche Architektur- & Follow-up-Liste (für V2.1 / nach Tims Feedback)

Diese Punkte sind **bewusst nicht versteckt**, sondern als geplante Architektur-Verbesserungen für die Feedback-Runde dokumentiert:

1. **Schwellenwert-Datenpfade vereinheitlichen (Phase 2.1 / 2.2):** `V2AdvancedProfileView` schreibt `users/{uid}.thresholds`, `V2ZonesDiagnosticsScreen` schreibt `users/{uid}/diagnostics/zones`, während `activityTrigger.ts` `users/{uid}/thresholdHistory` liest. Eine gemeinsame Synchronisationsschicht vermeidet langfristige Abweichungen.
2. **V2-`ProfileScreen` Stamm- & Verbindungs-Navigation (Phase 2.1):** Bei `isV2Enabled == true` ersetzt `V2AdvancedProfileView` die `V1SimpleProfileView` komplett, wodurch Avatar-/Namensbearbeitung und `V1AthleteCoachConnectionCard` aktuell nicht direkt im V2-Profil-Tab sichtbar sind.
3. **Automatische 10s-Max-HF-Extraktion im FIT-Parser (Phase 2.2):** Die Plausibilitätsprüfung ist vollständig implementiert und getestet; das automatische Berechnen und Speichern eines gleitenden 10s-Maximums aus neu importierten 1-Hz-FIT-Dateien folgt im Backend-Parser.
4. **Bulk-Upload > 7,3 MB & Aggregat-Debouncing (Phase 2.3):** Migration von Base64-`httpsCallable` auf Cloud-Storage-Signed-URL-Upload für sehr große Multi-Sport-FIT-Dateien (> 7 MB) sowie Debouncing von `updateAggregates` während 300+-Datei-Imports.
5. **90-Tage-TRIMP-Anker aus `dailyMetrics` (Phase 2.4):** Automatische Abfrage der persönlichen 90-Tage-TRIMP-Historie für den 95.-Perzentil-Anker im Parser und Cockpit (derzeit Bodenwert `40` sofern kein `personalAnchorOverride` gesetzt ist).
6. **Auto-Pause-Nullen in HR-Ausfallquote (Phase 2.1):** Pausen-Sekunden ohne Puls in dichten 1-Hz-Arrays von aktiven Sensor-Dropouts trennen.
7. **Legacy-V1-Komponenten & Router-/Storage-Härtung:** Mehrsprachigkeit (`EN`) für Legacy-V1-`GarminConnectionScreen` und `WorkoutBlockEditorSheet`, V2-Direkt-URL-Guard in `AppRouter` bei `isV2Enabled == false`, Vereinheitlichung der `storage.rules`-Chat-Prüfung für Unterstrich-UIDs sowie schrittweise Bereinigung älterer `// Prototype`-Regeln in `firestore.rules`.

---

## 5. Vier-Perspektiven-Abnahme (`AGENTS.md` Abschnitt 8.3)

1. **Sportwissenschaft & Daten-Integrität:** Kein `220 − Alter` als Wahrheit, LTHR-Anker vor `% HFmax`, kein `NO_HR` → Belastung `0` mehr (weder im Cockpit noch in Push-Benachrichtigungen), GAP-Index-Mapping korrigiert, lange Pausen verwerfen keine End-Records mehr, Rechenwege auf Tipp transparent aufklappbar.
2. **Senior Developer / Architektur:** `0 Errors / 0 Warnings / 0 Infos` in `flutter analyze`, `0 Errors` in TS-Build & ESLint, 100 % deutsche Kommentare, Stream-/Berechnungs-Memoisierung in den schwersten V2-Screens, `RepaintBoundary` auf Charts/GPX, `mounted`-Checks & `WriteBatch`-Chunking.
3. **Athlet & Coach UX:** Strikte `COLOR_SYSTEM_V1`-Treue (kein Volt auf Hell im Workout-Builder, Dialogen & Mitteilungen; GPX-Spur bleibt `#CDFB17`), `dd.mm.yy` & `24h` auch in Planungs-SnackBar und Kalender-Mitteilungen, DE & EN vervollständigt.
4. **DSGVO & Recht:** `ACTIVE`-Coach-Link-Prüfung auch im Kalender-Trigger, `deleteAccount` bereinigt `beta_feedback` + Storage-Präfixe mit 300s-Timeout, `exportAccount` exportiert Chat-Nachrichten parallel und ohne OAuth-Secrets; alle Security-Rules-Tests im lokalen Emulator grün.

---

## 6. Verifizierte Terminal-Nachweise (Evidence-Only)

### 6.1 `bash scripts/check_phase_ready.sh` & Cloud-Functions-Exporte
```text
-> 1/5 Prüfe Flutter Analyze (0 Errors, 0 Warnings, 0 Infos)...
   [OK] Flutter Analyze: 0 Errors, 0 Warnings, 0 Infos.
-> 2/5 Prüfe TypeScript-Build & ESLint in functions/ (0 Errors)...
   [OK] TypeScript-Build & Linting in functions/: 0 Errors.
-> 3/5 Prüfe deutsche Dokumentations-Kommentare in allen bestehenden & geänderten .dart- und .ts-Dateien...
   [OK] 100 % aller bestehenden und geänderten .dart- und .ts-Produktionsdateien besitzen deutsche Dokumentations-Kommentare.
-> 4/5 Führe alle Flutter Unit- und Widget-Tests aus...
   00:21 +330: All tests passed!
   [OK] Alle Unit- und Widget-Tests erfolgreich bestanden.
-> 5/5 Prüfe Dokumentations-Status (PROGRESS.md & ROADMAP_V1_TO_V4.md)...
   [OK] PROGRESS.md ist vorhanden und gepflegt.
  [ERFOLG] Alle 5 Pre-Merge-Bedingungen zu 100 % erfüllt!
EXPORTS_COUNT=43
```

### 6.2 Lokale Firebase Emulator Suite (Backend- & Security-Rules-Tests)
```text
$ npm --prefix functions run build && npm --prefix functions run lint && npx -y firebase-tools emulators:exec --only firestore,storage --project orbit-app-mvp "npm --prefix functions test"
PASS src/__tests__/notifications.test.ts
PASS src/__tests__/corpusStress.test.ts (14.109 s)
PASS src/__tests__/rules.test.ts
PASS src/__tests__/activityParser.test.ts
PASS src/__tests__/coachLink.test.ts
PASS src/__tests__/garmin.test.ts
PASS src/__tests__/auth.test.ts
PASS src/__tests__/bulkImportAndHistorySync.test.ts
PASS src/__tests__/metricsReference.test.ts
PASS src/__tests__/chat.test.ts
PASS src/__tests__/trimpGapPr.test.ts
PASS src/__tests__/healthScores.test.ts
PASS src/__tests__/dataQuality.test.ts
PASS src/__tests__/diagnostics.test.ts
PASS src/__tests__/zonesV2.test.ts
PASS src/__tests__/metrics.test.ts

Test Suites: 16 passed, 16 total
Tests:       160 passed, 160 total
Snapshots:   0 total
Time:        25.128 s
Ran all test suites.
✔  Script exited successfully (code 0)
```

### 6.3 Manueller Testleitfaden
- Schritt-für-Schritt-Testliste für Handy (`ORBIT Dev` auf Pixel 10 Pro) und Safari (`http://localhost:8085/`): [`docs/beta/V2_0_0_MANUAL_TEST_CHECKLIST.md`](../beta/V2_0_0_MANUAL_TEST_CHECKLIST.md)
