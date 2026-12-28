# PHASE 04 — Recht, Impressum (§ 5 DDG) & DSGVO Art. 17/20 (P0)

**Gate-In:** Freigabe von Phase 03 (`phase-a3-metrics-done`).
**Ziel:** Abmahnfähige Impressums- & Datenschutz-Lücken schließen, Lösch- und Export-Functions vollständig & skalierbar machen und HTML-Duplikate aufräumen (`02_Audit_und_Tech_Architektur.md`).
**Out of Scope:** Visuelles Landingpage-Redesign `public/index.html` (kommt sauber in Phase 5C danach).

## Wichtiger Hinweis vorab
Falls finale GmbH-Handelsregisterdaten / ladungsfähige Adresse / Zweitkontakt noch nicht im Repo hinterlegt sind, verwende **klar markierte `TODO(LEGAL_BEFORE_DEPLOY)`-Platzhalter** und melde sie im Abschlussbericht prominent — erfinde **niemals** eine falsche Adresse oder Registernummer!

## Aufgaben & Atomare Commits

### Block 4.1 — Impressum (§ 5 DDG) & Datenschutzhinweis aktualisieren
- Prüfe `public/imprint.html` und `lib/.../contact_config.dart`: Struktur für § 5 DDG (Firma/GmbH, Vertretungsberechtigter, ladungsfähige Anschrift, schneller elektronischer Zweitkontakt, Register/USt-ID-Block) konsistent synchronisieren.
- Prüfe `public/privacy.html` und `legal_documents_sheet.dart`: Vollständige, ehrliche Angaben zu:
  - Google LLC / Firebase (`europe-west3`), ggf. lokale Fonts (kein Google-Fonts-CDN nach Phase 5A), FCM-Hinweis (sofern genutzt)
  - Garmin International (USA/CH) inkl. OAuth 2.0 PKCE
  - OpenTopoMap / OpenStreetMap (nur nach aktivem Nutzer-Opt-in)
  - Korrekte Rechtsgrundlagen (inkl. Art. 9 DSGVO für Gesundheitsdaten — **in den Rechtsdokumenten ausdrücklich erforderlich!**).
- **Commit:** `fix(legal): update imprint and privacy policy disclosures`

### Block 4.2 — `deleteAccount` (Art. 17) & `exportAccount` (Art. 20) vervollständigen
- `functions/src/auth.ts` (`deleteAccount`):
  - Alle fehlenden Collections/Dokumente einbeziehen: `webhookEvents`, `mail`, E-Mail-basierte `coachInvites`, `contactRequests` (plus alle Nutzer-Subcollections & Storage-Dateien prüfen).
  - Batch-Löschung in **400er-Chunks** (sicher unter dem 500-Ops-Firestore-Limit, auch bei großen Coach-Kadern).
- `functions/src/auth.ts` (`exportAccount`):
  - Alle fehlenden Collections ergänzen: `races`, `aggregates`, `bests`, `thresholdProposals`, `devices`, `betaFeedback`.
  - Paginiert/gechunked auslesen, damit große Konten nicht am Memory-/Timeout-Limit abbrechen.
- **Pflicht-Test:** Emulator-E2E-Test für `deleteAccount` (> 450 Dokumente / großer Kader, 0 Rest-Daten in geprüften Collections) und `exportAccount` (Vollständigkeit aller genannten Collections).
- **Commit:** `fix(dsgvo): complete chunked account deletion and full data export`

### Block 4.3 — HTML-Duplikate aufräumen & `mailto:`-Löschformular ersetzen
- `firebase.json`: Rewrites so bereinigen, dass jede Rechtsseite genau **eine** kanonische Quelle hat (`public/privacy.html`, `public/imprint.html`, `public/delete-account.html`).
- Veraltete Doppel-Dateien (z. B. `public/app/delete-account.html`, redundante Unterordner-Kopien wie `impressum/index.html` oder `privacy/index.html` — per Rewrite ersetzen!) aufräumen, damit alle bestehenden URLs weiter `200 OK` liefern.
- `public/delete-account.html`: `mailto:`-Formular durch sauberen In-App-Link (`/app/#/settings`) bzw. echten HTTPS-Hinweis/Flow ersetzen.
- **Pflicht-Check:** Hosting-Emulator testen — alle Routen (`/imprint`, `/impressum`, `/privacy`, `/datenschutz`, `/delete-account`) liefern `200 OK` aus jeweils genau einer Datei; `grep mailto:` im Löschformular ergibt `0` Treffer.
- **Commit:** `fix(legal): deduplicate legal html pages and replace mailto delete flow`

## Verifikation (Definition of Done)
- [ ] `npm run build` + `npm run lint` + `npm test` (inkl. neuer Art.-17/20-Tests) grün.
- [ ] `flutter analyze` (`0/0/0`) + `flutter test` grün.
- [ ] Alle `TODO(LEGAL_BEFORE_DEPLOY)`-Stellen explizit aufgelistet.
- [ ] Tag setzen: `git tag phase-a4-legal-done`.
- [ ] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht aus und **stoppe**. Warte auf meine Freigabe für `PHASE_05A_BRAND_KIT_SVG_INTER_UND_CHART_FIX.md`.
