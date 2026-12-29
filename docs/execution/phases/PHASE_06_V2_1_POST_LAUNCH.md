# PHASE 06 — V2.1 Post-Launch (UI/UX P1, FCM-Push, Newsletter, Cleanup, V2.1-Metriken & Verfügbarkeit V2)

**Gate-In:** **Erst NACH abgeschlossenem V2.0.0-Launch** und meiner expliziten Freigabe starten!
**Branch-Strategie:** Nicht mehr auf `fix/phase-a-hardening` arbeiten — für jeden Block einen eigenen Feature-Branch ab `main` anlegen (`feat/ui-p1`, `feat/fcm-push`, `feat/newsletter`, `refactor/v1-cleanup`, `feat/v21-metrics`, `feat/v21-availability`).

---

## Track 6.1 — UI/UX P1 (Coach-Produktivität, Cockpit & Shareability) — `feat/ui-p1`
1. **DSGVO-Karten-Hinweis (`v2_gpx_track_card.dart`):** Opt-in-Leiste (*„Offline-Vorschau ohne externe Karten · Topografie-Karte laden“*) als schlanke Fußzeile **unterhalb** der Karte statt als Overlay auf der GPX-Spur.
2. **Volt-Diät im Dark-Mode Workout-Builder (`workout_builder_screen.dart` & Inspector):** Maximal 3 Volt-Foki gleichzeitig (Haupt-CTA `Einplanen`, aktive Sportart/Tab, selektierter Block-Rand); sekundäre Chips auf `#1B2230` mit `#F8FAFC`-Rand/Text.
3. **Konsistenz, Lokalisierung & Detail-Politur:**
   - Doppelte Workout-Codes (`[R 01] [BIKE] R 01`) bereinigen → Badge `R 01` + lokalisiertes Sport-Label + Titel.
   - 100 % DE/EN-Lokalisierung für `BIKE`/`RUN`/`SWIM` in Kader, Datenbank & Kalender; Sport-Icon + Farbe im Kalender statt nackter Farbpunkte.
   - Doppelte Kontur am Chat-Eingabefeld (`Nachricht schreiben...`) bereinigen.
   - `C(i) = 155.4i⁵ ...` (`v2_activity_detail_cockpit_screen.dart`) in aufklappbares „Methodik“-Bottom-Sheet auslagern; `🏁`-Emoji in `fitness_fatigue_trend_chart.dart` durch Material-Flaggen-Icon ersetzen.
   - Mobile Heute-Screen: kompakte kontraststarke Form-Leiste + 1-Blick-Fokus auf heutige Einheit.
4. **Pro-Analyse & 1-Tap 9:16-Share-Card:**
   - 2-Spalten-Analyse-Grid auf Desktop (ab `1100 px`) statt 14 gestapelter Karten; Mobile Sub-Tabs (*Übersicht · Verlauf · Bestleistungen*).
   - PMC-Chart (`fitness_fatigue_trend_chart.dart`): Höhe `220–240 px`, echte Y-/X-Achsen (`11.5 pt`, `tabularFigures`).
   - 1-Hz-2-Kanal-Overlay (`v2_one_hz_charts_widget.dart`): optional 2 Kanäle gleichzeitig (z. B. Leistung + Puls, linke/rechte Y-Achse, fixierte Crosshair-Zeile).
   - **1-Tap 9:16-Share-Card-Generator** im Aktivitäts-Header: (a) transparentes GPX-Overlay-PNG (Volt-Spur + Navy-Halo + 3 Hero-KPIs + `orbit-logo-mono-white.svg` / `orbit-logo-horizontal-dark.svg`) oder (b) 9:16-Dark-Story-Card (`#0B0E14`) für Instagram/Strava.

## Track 6.2 — Echter FCM-Push-Stack End-to-End — `feat/fcm-push`
- `firebase_messaging` + `flutter_local_notifications`, Android Channels, iOS APNs, `web/firebase-messaging-sw.js`.
- Kategorie-Schalter, Ruhezeit `22:00–07:00`, Digesting, **Goldene Lockscreen-Regel** (keine Gesundheits-/Rohwerte auf dem Sperrbildschirm), exakte Deep-Links (`05_Go_To_Market_Newsletter_und_Push.md`).

## Track 6.3 — Newsletter *ORBIT Telemetry* — `feat/newsletter`
- Brevo oder Resend EU (API-Key im Secret Manager), SPF/DKIM/DMARC, striktes Double-Opt-In + unveränderliches `newsletterAuditLog`, RFC-8058 1-Klick-Abmeldung, AVV & Datenschutz-Update vor erstem Versand.

## Track 6.4 — Hardening II & Code-Entschlackung — `refactor/v1-cleanup`
- `enforceAppCheck: true`, KMS-Verschlüsselung für Garmin-Tokens, gezielter Rückbau der ~20k LOC V1-Altpfade und Zerlegung der Top-Monolithen (Ziel: unter `400 LOC` pro Datei).

## Track 6.5 — Sportwissenschaft V2.1 & 2. Hardware-Konnektor — `feat/v21-metrics`
- Echter 90–180d-P95-TRIMP-Anker, `TRIMPexp`- & GAP/NGP-Fallbacks im PMC, Pausen aus NP/sTSS ausklammern, lokaler 1-Hz-Stream-Cache.
- Zweiter Hardware-Konnektor (Wahoo, COROS oder Strava-Import) zur Reduktion der 100-%-Garmin-Abhängigkeit.

## Track 6.6 — Trainings-Verfügbarkeit V2 (Hybrid Profil + Kalender & Level-Staffelung) — `feat/v21-availability`
1. **Hybrid-Architektur (Profil + Kalender):**
   - **Profil (Standard-Wochenplan):** Athlet legt einmalig seinen grundsätzlichen Wochenrhythmus an (Standard-Verfügbarkeit Mo–So).
   - **Kalender (Tages-Overrides):** Einzelne Tage können direkt im Kalender individuell überschrieben werden (z. B. Urlaub, Dienstreise, früher Feierabend, Ruhetag), ohne den Wochen-Standard im Profil zu verändern.
2. **Flexible Zeit-Granularität:**
   - Auswahl von **„Ganzer Tag“**, **Tageszeit-Blöcken** (Morgens / Mittags / Abends / Keine Zeit), **mehreren Zeitpunkten pro Tag** (z. B. morgens + abends) sowie **konkreten Uhrzeit-Fenstern** (z. B. `06:30–08:00`, `18:00–20:00`).
3. **Integration in `ViewLevelConfig` (Level-Staffelung):**
   - **Basis-Level (`beginner`):** Einfache, ruhige Kachel-Auswahl (Ganzer Tag / Morgens / Mittags / Abends / Keine Zeit) ohne Uhrzeit-Fummelei.
   - **Fortgeschritten & Experte (`advanced` / `expert`):** Mehrfach-Slots pro Tag + konkrete Uhrzeit-Fenster (`von–bis`) sowie Tages-Overrides direkt im Kalender.
   - **Coach-Sicht:** Verfügbarkeiten (inkl. Tages-Overrides) direkt als dezenter Indikator in den Tageszellen des Coach-Kalender-Boards sichtbar, damit der Trainer sofort sieht, wie viel Zeit am Tag realistisch zur Verfügung steht.
4. **Verknüpfung mit bestehenden V2.0-/V2.1-Bausteinen:**
   - Nutzt die in V2.0.0 geschaffene zentrale `ViewLevelConfig` (`lib/core/view_level/view_level_config.dart`).
   - Harmonisiert mit den strukturierten `postalCode` + `countryCode`-Aufenthaltsorten (Vorbereitung für eine spätere kompakte Wetter-Integration in V3+).
   - **Gate-In & STOP-Regel:** Strikt Post-Launch (V2.1) — erst nach V2.0.0-Release und expliziter Einzel-Freigabe starten.

## STOP-Regel
Jeder Track (`6.1` bis `6.6`) wird einzeln freigegeben, getestet und gemerged — niemals mehrere Tracks gleichzeitig vermischen.
