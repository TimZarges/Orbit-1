/// Datei-Header: `lib/core/widgets/term_info_icon.dart`
/// Zweck: Ruhiges, wiederverwendbares Info-Icon (`ⓘ`) zur verständlichen Erklärung
/// von sportwissenschaftlichen Fachbegriffen (TRIMPexp, GAP, LTHR, VDOT, FTP,
/// LIT/MIT/HIT, RPE, Belastung, Ruhepuls, HFmax, Schwelle, CTL/ATL/TSB, CSS)
/// in Alltagssprache (DE & EN), strikt nach `docs/design/COLOR_SYSTEM_V1.md`.
/// Architektur-Einordnung: Core-UI-Komponente (`lib/core/widgets/`).
library;

import 'package:flutter/material.dart';
import '../design/app_colors.dart';

/// Schlüssel für alle in ORBIT erklärten sportwissenschaftlichen Fachbegriffe.
enum OrbitTermKey {
  /// Exponentieller Trainingsimpuls (1-Hz Herzfrequenzbelastung).
  trimpExp,

  /// Steigungsbereinigtes Lauftempo (Grade Adjusted Pace).
  gap,

  /// Laktatschwellen-Herzfrequenz.
  lthr,

  /// Lauf-Leistungsindex nach Jack Daniels.
  vdot,

  /// Funktionelle Schwellenleistung auf dem Rad (Watt).
  ftp,

  /// Polarisiertes 3-Zonen-Modell (Locker / Mittel / Intensiv).
  litMitHit,

  /// Subjektives Belastungsempfinden (Rating of Perceived Exertion).
  rpe,

  /// ORBIT Belastungswert einer Einheit (früher oft TSS genannt).
  orbitLoad,

  /// Ruhepuls morgens in Ruhe.
  restingHr,

  /// Persönliche maximale Herzfrequenz.
  maxHr,

  /// Trainings- bzw. Laktatschwelle.
  threshold,

  /// Langfristige Fitness (42-Tage-Durchschnitt / CTL).
  ctl,

  /// Kurzfristige Ermüdung (7-Tage-Durchschnitt / ATL).
  atl,

  /// Aktuelle Tagesform / Frische (TSB = Fitness − Ermüdung).
  tsb,

  /// Kritische Schwimmgeschwindigkeit (Critical Swim Speed).
  css,
}

/// Zweisprachiger Glossar-Eintrag in verständlicher Alltagssprache.
class OrbitTermExplanation {
  /// Kurzer Titel (DE).
  final String titleDe;

  /// Kurzer Titel (EN).
  final String titleEn;

  /// Verständliche Erklärung in Alltagssprache (DE).
  final String bodyDe;

  /// Verständliche Erklärung in Alltagssprache (EN).
  final String bodyEn;

  /// Erstellt einen [OrbitTermExplanation].
  const OrbitTermExplanation({
    required this.titleDe,
    required this.titleEn,
    required this.bodyDe,
    required this.bodyEn,
  });

  /// Liefert den lokalisierten Titel.
  String title({required bool isEn}) => isEn ? titleEn : titleDe;

  /// Liefert die lokalisierte Erklärung.
  String body({required bool isEn}) => isEn ? bodyEn : bodyDe;
}

/// Ruhiges `ⓘ`-Symbol direkt hinter Fachbegriffen, das auf Tipp eine kurze,
/// alltagstaugliche Erklärung (DE & EN) im Light- & Dark-Mode öffnet.
class TermInfoIcon extends StatelessWidget {
  /// Schlüssel des zu erklärenden Fachbegriffs.
  final OrbitTermKey term;

  /// Englische Oberfläche (`true`) oder Deutsch (`false`).
  final bool isEn;

  /// Optionale Icon-Größe (Standard: `16.0`).
  final double size;

  /// Erstellt ein [TermInfoIcon].
  const TermInfoIcon({
    super.key,
    required this.term,
    this.isEn = false,
    this.size = 16.0,
  });

  /// Liefert die zugehörige Erklärung in Alltagssprache für [term].
  static OrbitTermExplanation explain(OrbitTermKey term) {
    switch (term) {
      case OrbitTermKey.trimpExp:
        return const OrbitTermExplanation(
          titleDe: 'TRIMPexp (Herzfrequenz-Belastung)',
          titleEn: 'TRIMPexp (Heart-Rate Load)',
          bodyDe:
              'Zeigt, wie stark dein Herz-Kreislauf-System in der Einheit gefordert war. '
              'Harte Minuten zählen dabei deutlich stärker als lockere Minuten – '
              'so lassen sich kurze intensive und lange ruhige Einheiten fair vergleichen.',
          bodyEn:
              'Measures how hard your cardiovascular system worked during a session. '
              'High-intensity minutes weigh much more than easy minutes, making short '
              'hard workouts and long easy sessions fairly comparable.',
        );
      case OrbitTermKey.gap:
        return const OrbitTermExplanation(
          titleDe: 'GAP (Steigungsbereinigtes Tempo)',
          titleEn: 'GAP (Grade Adjusted Pace)',
          bodyDe:
              'Rechnet dein Lauftempo am Berg so um, als wärst du auf komplett flacher Strecke '
              'gelaufen. So erkennst du sofort, wie hoch dein tatsächlicher Einsatz bei '
              'Anstiegen und Abfahrten war.',
          bodyEn:
              'Converts your uphill and downhill running pace into the equivalent flat-ground '
              'pace, showing your true effort regardless of terrain.',
        );
      case OrbitTermKey.lthr:
        return const OrbitTermExplanation(
          titleDe: 'LTHR (Schwellenpuls)',
          titleEn: 'LTHR (Lactate Threshold Heart Rate)',
          bodyDe:
              'Der höchste Puls, den du bei gleichmäßigem, hartem Tempo rund 45–60 Minuten '
              'durchhalten kannst. Er ist der genaueste Anker für deine persönlichen Herzfrequenz-Zonen.',
          bodyEn:
              'The highest average heart rate you can sustain for roughly 45–60 minutes of '
              'steady hard effort. It is the most reliable anchor for your HR training zones.',
        );
      case OrbitTermKey.vdot:
        return const OrbitTermExplanation(
          titleDe: 'VDOT (Lauf-Leistungsindex)',
          titleEn: 'VDOT (Running Fitness Index)',
          bodyDe:
              'Ein von Lauftrainer Jack Daniels entwickelter Fitnesswert aus deinen besten '
              'Wettkampfzeiten. Aus ihm leitet ORBIT realistische Trainingsgeschwindigkeiten '
              'für lockere Läufe, Tempo- und Intervalltraining ab.',
          bodyEn:
              'A running fitness score developed by coach Jack Daniels from your best race '
              'performances. ORBIT uses it to derive realistic training paces.',
        );
      case OrbitTermKey.ftp:
        return const OrbitTermExplanation(
          titleDe: 'FTP (Schwellenleistung Rad)',
          titleEn: 'FTP (Functional Threshold Power)',
          bodyDe:
              'Die durchschnittliche Wattleistung, die du auf dem Rad ungefähr eine Stunde '
              'lang maximal konstant treten kannst. Sie bildet die Basis für deine Rad-Zonen (Z1–Z7).',
          bodyEn:
              'The highest average power (watts) you can sustain steadily on the bike for '
              'about one hour. It anchors your cycling power zones (Z1–Z7).',
        );
      case OrbitTermKey.litMitHit:
        return const OrbitTermExplanation(
          titleDe: 'LIT / MIT / HIT (3-Zonen-Verteilung)',
          titleEn: 'LIT / MIT / HIT (3-Zone Distribution)',
          bodyDe:
              'Teilt dein Training übersichtlich in drei Intensitätsbereiche: '
              'LIT = lockeres Grundlagentraining, MIT = mittleres Tempo/Schwelle, '
              'HIT = hochintensive Intervalle. Die meisten erfolgreichen Ausdauerpläne setzen auf viel LIT und gezieltes HIT.',
          bodyEn:
              'Groups your training into three clear intensities: LIT = easy aerobic base, '
              'MIT = moderate/threshold effort, HIT = high-intensity intervals.',
        );
      case OrbitTermKey.rpe:
        return const OrbitTermExplanation(
          titleDe: 'RPE (Gefühlte Anstrengung)',
          titleEn: 'RPE (Perceived Exertion)',
          bodyDe:
              'Deine persönliche Einschätzung, wie anstrengend sich die Einheit angefühlt hat '
              '(von sehr leicht bis maximal). Zusammen mit Puls oder Watt erkennt dein Trainer '
              'so frühzeitig Müdigkeit oder gute Form.',
          bodyEn:
              'Your personal rating of how hard the workout felt. Combined with heart rate '
              'or power, it helps spot fatigue or peak freshness early.',
        );
      case OrbitTermKey.orbitLoad:
        return const OrbitTermExplanation(
          titleDe: 'ORBIT Belastung (Trainingslast)',
          titleEn: 'ORBIT Load (Training Stress)',
          bodyDe:
              'Fasst Dauer und Intensität einer Einheit in einer einzigen Zahl zusammen. '
              'Eine Stunde genau an deiner Schwelle entspricht etwa 100 Punkten – '
              'längere oder härtere Einheiten liegen darüber, lockere darunter.',
          bodyEn:
              'Combines duration and intensity into a single load score. One hour right at '
              'your threshold equals roughly 100 points.',
        );
      case OrbitTermKey.restingHr:
        return const OrbitTermExplanation(
          titleDe: 'Ruhepuls',
          titleEn: 'Resting Heart Rate',
          bodyDe:
              'Dein niedrigster Puls morgens direkt nach dem Aufwachen. Ein dauerhaft '
              'niedriger Wert spricht für gute Ausdauer; ein plötzlich deutlich erhöhter '
              'Ruhepuls kann auf Stress, Schlafmangel oder einen Infekt hinweisen.',
          bodyEn:
              'Your lowest heart rate right after waking up. A sudden jump can signal '
              'fatigue, stress, poor sleep, or an upcoming illness.',
        );
      case OrbitTermKey.maxHr:
        return const OrbitTermExplanation(
          titleDe: 'HFmax (Maximalpuls)',
          titleEn: 'Max HR (Maximum Heart Rate)',
          bodyDe:
              'Die höchste Herzfrequenz, die dein Herz bei maximaler Ausbelastung erreicht. '
              'Sie ist individuell sehr verschieden – deshalb nutzt ORBIT echte Messwerte '
              'statt der ungenauen Faustformel „220 minus Alter“.',
          bodyEn:
              'The highest heart rate your heart can reach under all-out effort. Because it '
              'varies widely between individuals, ORBIT prefers real measurements over "220 − age".',
        );
      case OrbitTermKey.threshold:
        return const OrbitTermExplanation(
          titleDe: 'Schwelle (Laktatschwelle)',
          titleEn: 'Threshold (Lactate Threshold)',
          bodyDe:
              'Die Intensitätsgrenze, bis zu der dein Körper anfallendes Laktat noch im '
              'Gleichgewicht abbauen kann. Knapp darunter kannst du lange konstant schnell bleiben; '
              'darüber steigt die Ermüdung rasch an.',
          bodyEn:
              'The intensity limit where lactate production and clearance stay balanced. '
              'Above this point, fatigue builds rapidly.',
        );
      case OrbitTermKey.ctl:
        return const OrbitTermExplanation(
          titleDe: 'Fitness (Langzeit-Belastung / CTL)',
          titleEn: 'Fitness (Long-Term Load / CTL)',
          bodyDe:
              'Zeigt dein aufgebautes Trainingsniveau der letzten rund 6 Wochen (42 Tage). '
              'Ein gleichmäßiger Anstieg steht für nachhaltigen Formaufbau.',
          bodyEn:
              'Reflects your accumulated training base over the past ~6 weeks (42 days).',
        );
      case OrbitTermKey.atl:
        return const OrbitTermExplanation(
          titleDe: 'Ermüdung (Kurzzeit-Belastung / ATL)',
          titleEn: 'Fatigue (Short-Term Load / ATL)',
          bodyDe:
              'Spiegelt die Trainingsbelastung der letzten 7 Tage wider. Nach harten '
              'Trainingsblöcken steigt dieser Wert spürbar an und sinkt in Ruhewochen wieder.',
          bodyEn:
              'Reflects your recent training load over the past 7 days.',
        );
      case OrbitTermKey.tsb:
        return const OrbitTermExplanation(
          titleDe: 'Form / Frische (TSB)',
          titleEn: 'Form / Freshness (TSB)',
          bodyDe:
              'Der Unterschied zwischen langfristiger Fitness und kurzfristiger Ermüdung. '
              'Leicht negative Werte sind im normalen Aufbautraining üblich; leicht positive '
              'Werte kurz vor dem Wettkampf zeigen gute Frische.',
          bodyEn:
              'The balance between long-term fitness and short-term fatigue. Slightly positive '
              'values before race day indicate good freshness.',
        );
      case OrbitTermKey.css:
        return const OrbitTermExplanation(
          titleDe: 'CSS (Schwimm-Schwellentempo)',
          titleEn: 'CSS (Critical Swim Speed)',
          bodyDe:
              'Dein theoretisches Schwellentempo im Schwimmen (pro 100 m), das sich aus '
              'einem 400m- und 200m-Test errechnet und als Anker für Schwimm-Intervalle dient.',
          bodyEn:
              'Your threshold swim pace per 100 m, derived from a 400 m and 200 m time trial.',
        );
    }
  }

  /// Öffnet das kompakte, gut lesbare Erklärungs-Sheet im Clean Professional Design.
  void _openExplanation(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = AppColors.primaryAccent(isDark: isDark);
    final onAccent = isDark ? AppColors.navy : AppColors.white;
    final cardBg = AppColors.cardBg(isDark: isDark);
    final primaryText = AppColors.primaryText(isDark: isDark);
    final secondaryText = AppColors.secondaryText(isDark: isDark);
    final borderColor = AppColors.cardBorderFor(isDark: isDark);
    final info = explain(term);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: isDark ? 0.2 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.info_outline, size: 18, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      info.title(isEn: isEn),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: primaryText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: borderColor),
              const SizedBox(height: 12),
              Text(
                info.body(isEn: isEn),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.45,
                  color: secondaryText,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    isEn ? 'Got it' : 'Verstanden',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final info = explain(term);
    return Tooltip(
      message: info.title(isEn: isEn),
      child: InkWell(
        key: Key('term_info_icon_${term.name}'),
        onTap: () => _openExplanation(context),
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(
            Icons.info_outline,
            size: size,
            color: AppColors.secondaryText(isDark: isDark),
          ),
        ),
      ),
    );
  }
}
