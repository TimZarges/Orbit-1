# PHASE 02 — Firestore-Kostenbombe, Trigger & Stabilität (P0)

**Gate-In:** Freigabe von Phase 01 (`phase-a1-security-done`).
**Ziel:** O(N²)-Write-Kaskade beseitigen, doppelte Trigger entfernen, unbegrenzte Client-Streams deckeln und Bulk-/Cron-Limits skalierbar machen (`02_Audit_und_Tech_Architektur.md`).
**Out of Scope:** Formeln/Zonen-Inhalte (Phase 3), Recht (Phase 4), UI (Phase 5).

## Aufgaben & Atomare Commits

### Block 2.1 — O(N²)-Kaskade in `updateAggregates` inkrementell umbauen
- Untersuche `functions/src/metrics/activityTrigger.ts` (`updateAggregates`).
- Baue die Neuberechnung inkrementell um:
  1. Starte erst ab `changedDate` (gedeckelt auf max. 90 Tage rückwirkend für CTL/ATL/TSB-Konvergenz, außer expliziter Voll-Rebuild).
  2. Schreibe `dailyMetrics` **nur bei echtem Delta** (keine No-Op-Writes).
  3. Wenn eine Bearbeitung kein Load/TSS-relevantes Feld verändert hat (z. B. Titel, Notiz, Wahrnehmung), `dailyMetrics`-Neuberechnung komplett überspringen.
- **Pflicht-Test:** Emulator-/Unit-Zähltest (Seed mit 30+ Tagen Historie): 1 neuer heutiger Upload erzeugt nur minimale Writes (Vorher→Nachher-Zahl in Commit-Message dokumentieren); Titel-Edit erzeugt `0` `dailyMetrics`-Writes.
- **Commit:** `perf(functions): make updateAggregates incremental and skip noop writes`

### Block 2.2 — Doppelte Trigger entfernen & Duplikat-Early-Return
- Prüfe und entferne doppelte Ausführungspfade:
  - veralteten/doppelten `processActivityUpload` in `functions/src/index.ts`
  - doppelten Dashboard-Trigger in `functions/src/dashboard.ts`
- Ergänze in `functions/src/import/activityParser.ts` einen sauberen Early-Return, sobald `isDuplicate === true` erkannt wird (keine Folge-Writes/Streams/Aggregat-Trigger).
- **Pflicht-Test:** Zweifacher Upload derselben `.fit`-Datei löst Early-Return aus, ohne doppelte Dokumente oder Trigger-Kaskaden.
- **Commit:** `perf(functions): remove duplicate triggers and add duplicate early-return`

### Block 2.3 — Kanonische Activity-Collection & Client-Stream-Limits
- Löse den veraltenden Doppel-Spiegel `users/{uid}/activities/{id}` (siehe `activityParser.ts`) sauber auf die kanonische Collection auf — prüfe per Live-Suche alle Flutter- & Function-Lesestellen, damit nichts bricht.
- Durchsuche `lib/` nach allen unbegrenzten Firestore-`.snapshots()`-Streams (insbesondere `activities_provider.dart`, `analysis_repository.dart` und alle weiteren Treffer) und ergänze saubere `.limit(...)`- oder Datumsfenster-Grenzen (mit kontrollierter Pagination bei Bedarf).
- **Pflicht-Test:** Bestehende Repository-/Provider-Tests + neue Unit-Tests für gesetzte Query-Limits.
- **Commit:** `refactor(data): unify canonical activities collection and bound client streams`

### Block 2.4 — Functions-RAM/Timeouts, Bulk-Upload & Cron-Paginierung
- Setze realistische `memory` (`512MiB`) und `timeoutSeconds` (`120`) für schwere Import-/Parser-/Aggregat-Functions.
- Stelle `functions/src/import/bulkImport.ts` (und zugehörigen Client-Aufruf) weg vom 10-MB-Base64-Callable auf **Signed Storage Upload URLs** (oder direkten geschützten Storage-Upload + Trigger) um.
- Paginiere `sendMorningRecoveryBriefing` und `sendWeeklySummaryNotification` (Cursor/Batch-Schleife statt unbegrenztem `.get()`).
- Ergänze `expiresAt`-Feld + Doku/Config für Firestore-TTL-Policy auf `webhookEvents`.
- **Pflicht-Test:** Unit-Test für Cron-Paginierung (> 300 simulierte User in Batches) & `expiresAt`-Erzeugung bei `webhookEvents`.
- **Commit:** `perf(functions): tune resources paginate crons and move bulk import to storage`

## Verifikation (Definition of Done)
- [x] `npm run build` + `npm run lint` + `npm test` grün.
- [x] `flutter analyze` (`0/0/0`) + `flutter test` grün.
- [x] Gemessene Vorher→Nachher Read-/Write-Counts für `updateAggregates` dokumentiert.
- [x] Tag setzen: `git tag phase-a2-cost-done`.
- [x] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht aus und **stoppe**. Warte auf meine Freigabe für `PHASE_03_SPORTWISSENSCHAFT_P0.md`.
