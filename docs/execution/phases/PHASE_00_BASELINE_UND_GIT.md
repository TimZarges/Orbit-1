# PHASE 00 — Baseline, Git-Setup & Ist-Abgleich

**Gate-In:** Aktueller sauberer Repo-Stand auf `main`.
**Ziel:** Sicheres Arbeits-Setup ohne Risiko für `main` oder `release/v1.0.0` sowie reproduzierbare grüne Test-Baseline.
**Out of Scope:** Noch keine produktiven Code-, UI- oder Rules-Änderungen.

## Aufgaben

### Block 0.1 — Branch & Backup-Tag
1. Prüfe `git status`, aktuellen Branch und `git rev-parse --short HEAD`.
2. Vergewissere dich, dass `release/v1.0.0` unverändert existiert und nicht ausgecheckt ist.
3. Setze das Backup-Tag `pre-phase-a-hardening` auf dem aktuellen `main`-Stand (falls noch nicht vorhanden).
4. Erstelle und checke den Arbeits-Branch `fix/phase-a-hardening` aus.
5. Prüfe, ob `docs/execution/phases/` sauber getrackt ist und ob temporäre Ordner (`.tmp/`) in `.gitignore` stehen.
- **Commit:** `chore(git): setup phase-a hardening branch and execution docs` (nur falls Dateien hinzugefügt wurden).

### Block 0.2 — Baseline-Verifikation (Emulator & Tests)
1. Starte bzw. prüfe die Firebase Emulator Suite (`auth:9099`, `functions:5001`, `firestore:8081`, `storage:9199`, `hosting:5000`).
2. Führe alle Baseline-Checks aus und protokolliere die exakten Zahlen:
   - `flutter analyze` (Erwartung: `0` Errors / `0` Warnings / `0` Infos)
   - `flutter test` (Baseline: ~349 Tests)
   - In `functions/`: `npm run build`, `npm run lint`, `npm test` (Baseline: ~166 Backend-Tests inkl. 51 Rules-Tests)
3. Prüfe zusätzlich, ob `./orbit-brand-kit-v2/` bereits vorhanden ist und welches SVG-Raster-Tool lokal installiert ist (`rsvg-convert`, `inkscape`, `resvg`, `sharp`/`node`, `magick`), damit Phase 5A später reibungslos läuft.

## Definition of Done
- [x] Branch `fix/phase-a-hardening` aktiv, Tag `pre-phase-a-hardening` gesetzt.
- [x] Alle Baseline-Tests grün (oder reale vorbestehende Fehler glasklar dokumentiert).
- [x] Checkliste in `00_RUNBOOK_ORCHESTRATOR.md` für Phase 00 aktualisiert.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht laut `00_RUNBOOK_ORCHESTRATOR.md` aus und **stoppe**. Warte auf meine Freigabe für `PHASE_01_SECURITY_P0.md`.
