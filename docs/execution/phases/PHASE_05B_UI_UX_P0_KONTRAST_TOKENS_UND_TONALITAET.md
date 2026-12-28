# PHASE 05B — UI/UX P0: Kontraste, Design-Tokens, `11.5 pt`, `1280 px` & Tonalität

**Gate-In:** Freigabe von Phase 05A (`phase-a5a-brand-done`).
**Ziel:** Alle P0-Kontrast-, Typografie-, Layout- und Tonalitäts-Mängel in der App beheben — fokussiert auf aktive V2-Screens (keine unnötige Politur von toten/V1-Legacy-Dateien, die in V2.1 entfallen).
**Out of Scope:** `cpWatts: 280` (bereits in Phase 3 erledigt), `public/index.html` Redesign (Phase 5C), P1-Features wie Share-Card / 2-Kanal-1Hz / 2-Spalten-Analyse (Phase 6).

## Verbindliche Regeln
- **Farben:** Light = Navy (`#001F47` / `#003B82`), **Volt (`#CDFB17`) im Light Mode verboten** (Ausnahme: GPX-Spur mit `#001F47`-Halo). Power Light = **`#A15C00`** (`5,19:1`), Power Dark = `#F6C453`.
- **Geometrie:** Exakt **3 Radii** (`16.0`, `10.0`, `999.0`), **0 Card-Drop-Shadows** (`elevation: 0` + `1 px` Border), Mindest-Schriftgröße **`11.5 pt`**.
- **Desktop-Studio-Ausnahme:** `ResponsiveContentFrame` (`1280 px`) deckelt **Profile, Formulare, Diagnostik & Detail-Ansichten** — **NICHT** Kalender-Board und Workout-Builder (diese bleiben full-width!).
- **Legal-Ausnahme beim Jargon-Guard:** Rechtsdokumente (`legal_documents_sheet.dart`, Einwilligungstexte, `/privacy.html`, `/imprint.html`, `/delete-account.html`) dürfen und müssen DSGVO-Artikel nennen.

## Aufgaben & Atomare Commits

### Block 5B.1 — Farbsystem V2 (`#A15C00`) & Light-Mode-Volt-Brüche bereinigen
1. In `lib/core/design/app_colors.dart`:
   - `static const Color channelPowerLight = Color(0xFFA15C00);` + Brightness-Resolver `AppColors.channelPowerFor({required bool isDark})` ergänzen und an allen Power-Chart-/Chip-Stellen (Live-Suche nach `0xFFF6C453`) verwenden.
   - Dunkle Legacy-Aliase als `@Deprecated` markieren und aktive Referenzen auf Brightness-Resolver (`Theme.of(context).colorScheme.primary` / `AppColors.primaryAccent(isDark: isDark)`) migrieren.
2. Alle unzulässigen Light-Mode-Volt-Stellen laut Live-Suche bereinigen — insbesondere:
   - Chat-Banner auf `today_tab_screen.dart` (*„neue Nachrichten von deinem Trainer“* → ruhiges `#EEF2F7` + `1 px` Border + Navy-CTA).
   - `form_traffic_light.dart`, `form_traffic_light_card.dart`, `home_action_banner.dart`, `race_countdown_card.dart`, `edit_race_goal_sheet.dart` vollständig theme-aware (WCAG AA in Light & Dark).
   - `aerobic_efficiency_badge.dart`, `interval_table_widget.dart`, `telemetry_chart_widget.dart`, `app_config.dart` (tote V1-Dateien nur anfassen, wenn sie noch erreichbar/aktiv verlinkt sind; sonst dokumentieren).
- **Commit:** `fix(ui): add light power color and eliminate light-mode volt contrast issues`

### Block 5B.2 — Token-Diät: 3 Radii, 0 Shadows, FAB-Fix & `fontSize >= 11.5 pt`
1. `app_spacing.dart` & `orbit_professional_theme.dart`: Genau 3 Radius-Konstanten (`radiusCard = 16.0`, `radiusControl = 10.0`, `radiusPill = 999.0`), alle `BorderRadius.circular`-Werte unter `lib/` darauf vereinheitlichen (auch `DialogTheme` = `16`, Buttons/Inputs = `10`).
2. Alle Card-Drop-Shadows entfernen (`elevation: 0` + `1 px` `borderSubtle`).
3. **FAB-Doppelrand fixen:** `floatingActionButtonTheme` auf `elevation: 0`, `RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))`, ohne schwarzen Outline-Halo; auf Desktop prüfen, ob FAB über rechter Sidebar überlappt und sauber positionieren/vermeiden.
4. **Mindest-Schriftgröße `11.5 pt`:** Alle Live-Treffer mit `fontSize` unter `11.5` unter `lib/` auf mindestens `11.5` anheben. Achte bei engen Badges/Kalender-Zellen auf `overflow: TextOverflow.ellipsis` / `maxLines` / `Flexible`, damit keine `RenderFlex`-Overflows entstehen.
- **Pflicht-Tests:** Widget-Tests bei `390×844` (Mobile) und `1440×900` (Desktop) in Light & Dark ohne `RenderFlex overflow`-Exceptions.
- **Commit:** `fix(ui): unify 3 radii remove card shadows fix fab and enforce min 11.5pt font`

### Block 5B.3 — `1280 px`-Desktop-Frame, Profil-Tonalität, Mobile-Sackgassen & toter Code
1. `lib/core/widgets/responsive_content_frame.dart`: Default/Formular-/Profil-/Diagnostik-Modus auf `maxWidth = 1280.0` (zentriert) begrenzen — **Kalender-Board und Workout-Builder explizit full-width belassen**. Leistungsdiagnostik-Buttons (`Schwellenwerte`, `Zonen speichern`) rechtsbündig mit vernünftiger Breite statt 50/50-Monitor-Streckung.
2. **Topbar & Profil (`v2_advanced_profile_view.dart`):**
   - Entwickler-Käfer-Icon (Bug) aus regulären Nutzer-Topbars entfernen und ruhig ins Profil-/Hilfe-Menü legen.
   - `(Datenminimierung)` → *„Alle Angaben sind freiwillig — du entscheidest, was du hinterlegst.“*
   - Gestapelte `ⓘ ⓘ` / `ⓘ ⓘ ⓘ`-Icons auflösen: maximal **ein** `ⓘ` pro Feld-Label über ein einheitliches Glossar-Widget.
   - Abgeschnittene Floating-Labels kürzen (`LTHR (bpm)`, `Lauf-Schwelle (min/km)`, `Schwimm-CSS (min/100m)`).
3. **Mobile-Sackgassen & toter Code:**
   - Workout Builder unter `900 px` im Menü ausblenden (`dashboard_screen.dart`).
   - `today_tab_screen.dart`: Dummy-SnackBar durch echte Navigation ersetzen.
   - Desktop-`NavigationRail` auch auf `/profile` konsistent halten.
   - Toten Backend-Code entfernen: `fitParser.ts` (Alt-Duplikat) & `configureGarminDeveloperPortal` in `backfill.ts` (vorher per Live-Suche prüfen, dass unbenutzt).
- **Commit:** `fix(ui): cap desktop forms clean profile tooltips and remove mobile dead-ends`

## Verifikation (Definition of Done)
- [ ] `flutter analyze` (`0/0/0`) + `flutter test` grün + `functions/`-Build & Tests grün.
- [ ] **Automatische Guards (echte Live-Zahlen melden):**
  - `fontSize` unter `11.5` in `lib/` → `0`
  - Hartes `0xFFF6C453` im Light Mode → `0`
  - Unterschiedliche `BorderRadius.circular`-Werte in `lib/` → exakt `3` (`16`, `10`, `999`)
  - `Datenminimierung` / `Art. 9 DSGVO` / `Art. 17 DSGVO` in Nutzer-UI (exkl. `legal_documents_sheet.dart` & Consent-Texten) → `0`
- [ ] Tag setzen: `git tag phase-a5b-ui-done`.
- [ ] `00_RUNBOOK_ORCHESTRATOR.md` aktualisieren.

## Abschluss & STOP
Gib den Pflicht-Abschlussbericht aus (inkl. konkreter Prüfliste für meinen Browser-Check bei `390 px` & `1440 px` Light/Dark) und **stoppe**. Warte auf meine Freigabe für `PHASE_05C_WEBSEITE_UND_HELP_P0.md`.
