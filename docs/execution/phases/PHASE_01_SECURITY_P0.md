# PHASE 01 — Security & Zugriffsschutz (P0-Blocker)

**Gate-In:** Freigabe von Phase 00, grüne Baseline auf `fix/phase-a-hardening`.
**Ziel:** Alle Critical- und High-Sicherheitslücken aus `02_Audit_und_Tech_Architektur.md` schließen und jede einzelne Lücke mit einem negativen Test beweisen.
**Out of Scope:** Performance-Umbauten (Phase 2), Sportwissenschaft (Phase 3), Impressum/Datenschutz-Texte (Phase 4), UI/Branding (Phase 5).

## Aufgaben & Atomare Commits

### Block 1.1 — Garmin-Webhook SSRF & Token-Diebstahl schließen
- Prüfe `functions/src/import/garmin/webhook.ts` (u. a. `callbackURL`-Handling, Token-Header, Auth).
- Implementiere:
  1. Strikte URL-Allowlist (`https://apis.garmin.com/...`, kein HTTP, keine internen IPs/Metadata-Hosts, Redirects blockiert: `redirect: 'error'` / `manual`).
  2. Authentifizierung / Webhook-Signatur bzw. Secret-Verifikation nach Garmin-Doku.
  3. Payload-Größenlimit und Rate-Limiting pro Quelle/User.
- **Pflicht-Test:** Negativ-Tests, die eine gefälschte `callbackURL` (z. B. `https://evil.example/steal`, `http://169.254.169.254/...`, Redirect) ablehnen (`400`/`403`), **ohne** einen OAuth2-Token nach außen zu senden.
- **Commit:** `fix(security): harden garmin webhook against ssrf and token theft`

### Block 1.2 — `activities`-Rules, Storage-IDOR & Activity-Hijacking schließen
- `firestore.rules` (Bereich `activities`): Ersetze pauschales Update durch strikte Feld-Whitelist. Unveränderlich für Clients: `rawFilePath`, `streamsPath`, `metrics`, `coachId`, `athleteId`/`userId`, servergenerierte Metadaten.
- `functions/src/coach.ts` (`downloadActivityFit` o. ä.) & `functions/src/activities/deleteActivity.ts`: Strikten Präfix-Check `users/${athleteId}/...` plus Path-Traversal-Schutz (`..`, URL-Encoding) erzwingen.
- `functions/src/import/index.ts`: Ownership-Check vor dem Überschreiben/Upsert einer bestehenden `activityId`.
- **Pflicht-Tests:** Rules- und Function-Negativ-Tests für fremden `rawFilePath`, Manipulation von `metrics`/`coachId` und Activity-ID-Hijacking.
- **Commit:** `fix(security): restrict activity updates and close storage idor`

### Block 1.3 — DSGVO-Consents unveränderlich & Coach-/Enumeration-Lücken schließen
- `firestore.rules`: `consents` auf `allow update: if false;` (Nachweispflicht Art. 7 DSGVO — neue Zustimmung/Widerruf nur als neues Dokument).
- `firestore.rules`: Bei `coachInvites` zusätzlich `request.auth.token.email_verified == true` prüfen.
- `functions/src/coach.ts`: `ensureStorageCors` strikt auf `isAdmin` beschränken.
- `functions/src/coach.ts`: `requestAthleteLinkByEmail` so umbauen, dass keine Account-Enumeration möglich ist (einheitliche neutrale Antwort + Rate-Limit).
- **Pflicht-Tests:** Rules-Negativ-Tests für `consents`-Update, unverified `coachInvite`, Non-Admin-`ensureStorageCors` und Enumeration-Schutz.
- **Commit:** `fix(security): make consents immutable and harden coach invites`

### Block 1.4 — Daten-Leaks, Storage-Leserechte & DoS-Vektoren abdichten
- `firestore.rules` (`users/{uid}`): Keine Freigabe sensibler Felder (`awayLocations`, Körpergewicht/Gesundheitsdaten) an Coaches ohne explizite `health`-Freigabe.
- `functions/src/dashboard.ts`: Permissions sauber prüfen, bevor Coach-Aggregatdaten gelesen/geliefert werden.
- `storage.rules`: Avatar-Leserechte nicht pauschal für jeden beliebigen eingeloggten Nutzer öffnen (nur Eigentümer + verbundener Coach/Kader).
- `firestore.rules` (Kader-/Chat-/Subcollection-Regeln um Zeile ~1027): `hasOnly` statt unbegrenzter Feld-Writes prüfen.
- `functions/src/import/activityParser.ts`: `gunzipSync` mit `maxOutputLength`-Cap gegen Gzip-Bomben, 1-Hz-Stream-Limit (max. 48 h), XML-Parser mit `processEntities: false` gegen XXE/Billion-Laughs.
- **Pflicht-Tests:** Gzip-Bomben-/XXE-Unit-Test + Emulator-Rules-Tests für Storage-Avatare & `users/{uid}`-Feldschutz.
- **Commit:** `fix(security): tighten data access rules and parser dos limits`

### Block 1.5 — HTTP-Security-Header & Garmin-Callback bereinigen
- `firebase.json`: Security-Header (`Content-Security-Policy` kompatibel mit Flutter Web & OpenTopoMap-Opt-in, `Strict-Transport-Security`, `X-Frame-Options`, `X-Content-Type-Options: nosniff`, `Referrer-Policy`) ergänzen.
- `public/callback/garmin/index.html`: Alle `localhost`-Verweise/Fallbacks für Produktion entfernen.
- **Pflicht-Check:** Hosting-Emulator starten + `curl -I` auf `/` und `/app/` prüfen; Flutter Web im Emulator ohne CSP-Konsolenfehler laden.
- **Commit:** `fix(security): add hosting security headers and clean garmin callback`

## Verifikation (Definition of Done)
- [x] `npm run build` + `npm run lint` + `npm test` (inkl. aller neuen Negativ- & Rules-Tests) grün.
- [x] `flutter analyze` (`0/0/0`) + `flutter test` grün.
- [x] Tag setzen: `git tag phase-a1-security-done`.
- [x] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht aus (inkl. Liste aller neuen rot→grün bewiesenen Negativ-Tests) und **stoppe**. Warte auf meine Freigabe für `PHASE_02_KOSTEN_UND_STABILITAET_P0.md`.
