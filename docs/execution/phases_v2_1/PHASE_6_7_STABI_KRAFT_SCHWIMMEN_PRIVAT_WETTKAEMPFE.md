# PHASE 6 — Track 6.7: Stabi/Kraft/Schwimmen-Workflows, Privat/Löschen & Wettkampf-Liste (A–C)

**Branch:** `feat/v21-track-6-7-workouts-privacy-races` (ab `main`)  
**Ziel:** Vollständige Alltagstauglichkeit für Einheiten ohne Uhr, volle Athleten-Datenkontrolle und Vorbau für die Jahresplanung.

## Aufgaben (atomare Commits)

### 1. Stabi-, Kraft- & Schwimm-Kategorien in der Workout-Datenbank vorbereiten (ohne Dummy-Vorlagen)
- Bereite die **Kategorien und Filter** für **Stabi-**, **Kraft-** und **Schwimmtrainings** sauber in der Workout-Datenbank vor (DE/EN konsistent, saubere Titel-Darstellung).
- **WICHTIG:** Keine generischen Dummy-/Seed-Vorlagen erfinden! Die konkreten Trainingsvorlagen für Stabi, Kraft und Schwimmen werden ausschließlich aus den von Tim bereitgestellten eigenen Dateien eingepflegt.
- **Commit:** `feat(workouts): prepare core, strength, and swim database categories without dummy templates`

### 2. Manuelles Abhaken & Feedback für Stabi, Kraft & Schwimmen (ohne Uhr)
- Für geplante **Stabi-**, **Kraft-** und **Schwimm-Einheiten** erhalten Athleten einen schnellen Quittierungs-Dialog:
  - Status-Auswahl: **„Wie geplant absolviert“** (`completed_as_planned`), **„Anders gelaufen / angepasst“** (`modified`), **„Ausgefallen“** (`skipped`).
  - **Freitext-Bemerkung:** Optionaler Kommentar (z. B. warum es anders lief oder ausgefallen ist) — direkt für den Coach sichtbar.
  - **Zusatzfelder beim Schwimmen:** Wenn nicht mit Uhr aufgezeichnet, können zusätzlich **Distanz (m)** und **Dauer (Min./Sek.)** manuell eingetragen werden.
- Sauberer Umgang mit PMC/Statistiken (keine Fake-HF oder Fake-Watt erfinden; manuelle Distanz/Dauer sauber kennzeichnen).
- **Commit:** `feat(workouts): allow athletes to check off core, strength, and swim sessions with notes and manual swim metrics`

### 3. Athleten-Kontrolle: Absolvierte Einheiten löschen oder privat stellen
- **Löschen:** Athlet kann eigene absolvierte Einheiten (nach Bestätigungsdialog) löschen → zugehörige Storage-Rohdaten ggf. aufräumen und **`updateAggregates`** (Wochenumfang/PMC) sauber neu berechnen.
- **Privat stellen (`isPrivate: true`):**
  - Toggle im Aktivitäts-Detail / Menü für den Athleten.
  - **Sicherheits- & Rules-Pflicht:** Private Einheiten dürfen in **`firestore.rules`**, in Coach-Queries (`dashboard.ts` / Kader-Ansicht) und im Coach-Kalender **nicht** für den Trainer sichtbar sein (nur für den Athleten selbst).
  - Unit-/Emulator-Test in `functions/src/__tests__/rules.test.ts` (bzw. `coachLink.test.ts`) zwingend ergänzen!
- **Commit:** `feat(activities): allow athletes to delete or mark completed activities as private with rules enforcement`

### 4. Wettkampf-Liste (A-, B-, C-Ziele) als Vorbereitung für die Jahresplanung
- Erstelle eine übersichtliche **Wettkampf-Liste**, die **alle geplanten Wettkämpfe** eines Athleten chronologisch ausgibt — unabhängig von der Priorität (**A-, B- und C-Ziele** klar mit Badge/Filter erkennbar, inkl. Datum, Distanz/Sportart, Countdown).
- Architektur so auslegen, dass eine spätere **Jahresplanung (Makro-/Mesozyklen in V2.2/V3.0)** direkt auf derselben Wettkampf-Collection aufbauen kann.
- **Commit:** `feat(races): add unified A-C race list view as foundation for annual planning`

## Abschluss & STOP
- `flutter analyze`, `flutter test`, `npm --prefix functions test` (inkl. Rules-Emulator-Tests für `isPrivate`), Option-A+-Guards, `./scripts/build_web_hosting.sh`.
- Branch pushen, grüne GitHub Actions abwarten und **STOP**.
