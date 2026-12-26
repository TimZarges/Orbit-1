/// Datei-Header: `lib/features/workout_builder/data/orbit_pdf_workout_catalog.dart`
/// Zweck: Vollständiger, strukturierter ORBIT-Standard-Workout-Katalog mit allen **52 Einheiten**
/// aus den offiziellen Vereins-Trainings-PDFs:
/// - **30 Rad-Einheiten (`R 01` bis `R 41`)** mit exakten `% FTP`-Bereichen, Kadenzvorgaben (`rpm`) und Pausen.
/// - **22 Lauf-Einheiten (`L 01` bis `L 32`, ohne die im Quell-PDF leere Kopfzeile `L 05`)** mit
///   exakten `% vVO2max`- und `% HRmax`-Vorgaben, Distanz- und Zeitintervallen sowie Trabpausen.
/// Architektur-Einordnung: Datenschicht (`lib/features/workout_builder/data/`).
library;

import '../models/workout_builder_models.dart';
import '../models/workout_nutrition.dart';
import '../models/workout_template.dart';

/// Stellt alle 52 offiziellen Rad- und Lauf-Trainingsvorlagen als typsichere, validierte
/// [WorkoutTemplate]-Objekte für die ORBIT-Workout-Datenbank bereit.
class OrbitPdfWorkoutCatalog {
  const OrbitPdfWorkoutCatalog._();

  /// Feste Besitzer-Kennung für systemweite ORBIT-Katalogvorlagen.
  static const String catalogOwnerId = 'orbit_catalog';

  // ---------------------------------------------------------------------------
  // Kompakte Hilfs-Builder für lesbare, 100 % Schema-v1-konforme Blöcke
  // ---------------------------------------------------------------------------

  static StepBlock _bikeStep({
    required WorkoutRole role,
    required int sec,
    required int ftpLow,
    int? ftpHigh,
    int? cadLow,
    int? cadHigh,
    String? note,
  }) {
    return StepBlock(
      role: role,
      target: WorkoutTarget.duration(sec),
      intensity: PctFtpIntensity(low: ftpLow, high: ftpHigh ?? ftpLow),
      cadence: (cadLow != null && cadHigh != null)
          ? WorkoutCadence(low: cadLow, high: cadHigh)
          : null,
      note: note,
    );
  }

  static StepBlock _bikeWarmup([
    int min = 10,
    String note = 'Lockeres Fahren Cad. > 85',
  ]) {
    return _bikeStep(
      role: WorkoutRole.warmup,
      sec: min * 60,
      ftpLow: 55,
      ftpHigh: 75,
      cadLow: 85,
      cadHigh: 100,
      note: note,
    );
  }

  static StepBlock _bikeCooldown([
    int min = 10,
    String note = 'Lockeres Ausfahren Cad. > 85',
  ]) {
    return _bikeStep(
      role: WorkoutRole.cooldown,
      sec: min * 60,
      ftpLow: 55,
      ftpHigh: 75,
      cadLow: 85,
      cadHigh: 100,
      note: note,
    );
  }

  static StepBlock _bikeEasy(int sec, [String note = 'Lockeres Fahren Cad. > 85']) {
    return _bikeStep(
      role: WorkoutRole.rest,
      sec: sec,
      ftpLow: 55,
      ftpHigh: 75,
      cadLow: 85,
      cadHigh: 100,
      note: note,
    );
  }

  /// Baut eine Serie aus `count` Belastungen + `(count - 1)` Pausen (exakt ohne überzählige Schlusspause,
  /// wenn die PDF-Gesamtdauer z. B. `4x8' + 3' Pause = 41'` vorgibt) oder als `RepeatBlock` bei `includeTrailingRest`.
  static List<WorkoutBlock> _bikeIntervals({
    required int count,
    required StepBlock work,
    required StepBlock rest,
    bool includeTrailingRest = false,
  }) {
    if (includeTrailingRest) {
      if (count <= 1) return [work, rest];
      return [
        RepeatBlock(count: count, blocks: [work, rest]),
      ];
    }
    if (count <= 1) return [work];
    // Bei genau 2 Intervallen ohne Schlusspause direkt als flache Sequenz abbilden,
    // da RepeatBlock mindestens count >= 2 verlangt.
    if (count == 2) return [work, rest, work];
    return [
      RepeatBlock(count: count - 1, blocks: [work, rest]),
      work,
    ];
  }

  static StepBlock _runTime({
    required WorkoutRole role,
    required int sec,
    required int vvo2Low,
    int? vvo2High,
    String? note,
  }) {
    return StepBlock(
      role: role,
      target: WorkoutTarget.duration(sec),
      intensity: PctVvo2maxIntensity(low: vvo2Low, high: vvo2High ?? vvo2Low),
      note: note,
    );
  }

  static StepBlock _runDist({
    required WorkoutRole role,
    required int meters,
    required int vvo2Low,
    int? vvo2High,
    String? note,
  }) {
    return StepBlock(
      role: role,
      target: WorkoutTarget.distance(meters),
      intensity: PctVvo2maxIntensity(low: vvo2Low, high: vvo2High ?? vvo2Low),
      note: note,
    );
  }

  static StepBlock _runWarmup({bool withDrills = false}) {
    return _runTime(
      role: WorkoutRole.warmup,
      sec: 600,
      vvo2Low: 50,
      vvo2High: 55,
      note: withDrills
          ? 'Einlaufen mit Mobilisation + Technikdrills (< 75 % HFmax)'
          : 'Einlaufen mit Mobilisation (< 75 % HFmax)',
    );
  }

  static StepBlock _runCooldown([int min = 10]) {
    return _runTime(
      role: WorkoutRole.cooldown,
      sec: min * 60,
      vvo2Low: 50,
      vvo2High: 55,
      note: 'Lockeres Auslaufen (< 75 % HFmax)',
    );
  }

  /// Erzeugt eine kompakte, praxistaugliche Verpflegungs- und Material-Empfehlung
  /// anhand Sportart, Dauer und Trainingsfokus (Tags).
  static ({WorkoutNutrition nutrition, String nutritionText, String gearText})
      _buildGuidance({
    required String sport,
    required int durationSec,
    required List<String> tags,
  }) {
    final tagLower = tags.map((t) => t.toLowerCase()).join(' ');
    final isHighIntensity = tagLower.contains('vo2') ||
        tagLower.contains('hit') ||
        tagLower.contains('schwelle') ||
        tagLower.contains('ftp') ||
        tagLower.contains('sprint') ||
        tagLower.contains('anaerob') ||
        tagLower.contains('tempo');
    final isLong = durationSec >= 5400; // >= 90 min

    final int carbs;
    final int fluids;
    final String nutritionNote;
    if (sport == 'BIKE') {
      if (isLong) {
        carbs = 70;
        fluids = 750;
        nutritionNote =
            '60–80 g KH/h (Iso-Getränk, Riegel/Gel), ca. 750 ml/h Flüssigkeit.';
      } else if (isHighIntensity) {
        carbs = 60;
        fluids = 700;
        nutritionNote =
            'Vorab leicht verdauliche KH, während der Intervalle 50–60 g KH/h & 600–750 ml/h.';
      } else {
        carbs = 30;
        fluids = 550;
        nutritionNote =
            'Wasser oder leichtes Elektrolytgetränk (500–600 ml/h), optional 20–30 g KH/h.';
      }
    } else {
      if (isLong) {
        carbs = 60;
        fluids = 600;
        nutritionNote =
            '50–60 g KH/h (Gel/Iso-Drink) ab Min. 40, ca. 500–600 ml/h Flüssigkeit.';
      } else if (isHighIntensity) {
        carbs = 40;
        fluids = 500;
        nutritionNote =
            'Gut gefüllte Speicher vor dem Start, danach zügig KH + Elektrolyte auffüllen.';
      } else {
        carbs = 0;
        fluids = 400;
        nutritionNote =
            'Bei unter 60 min reicht Wasser/Elektrolyte nach der Einheit.';
      }
    }

    final String gearText;
    if (sport == 'BIKE') {
      if (tagLower.contains('kraft') || tagLower.contains('cad')) {
        gearText =
            'Rennrad oder Smart-Trainer (ERG/freier Modus) mit Powermeter & Trittfrequenzsensor; gleichmäßige Steigung (4–7 %) oder Rolle.';
      } else if (isHighIntensity) {
        gearText =
            'Rennrad/TT-Rad oder Rolle mit Powermeter, 2 Trinkflaschen und gut belüftetem Setup (Ventilator indoor).';
      } else {
        gearText =
            'Rennrad oder Gravelbike, 2 Flaschen, windgeschützte Kleidung nach Wetterlage.';
      }
    } else {
      if (isHighIntensity || tagLower.contains('intervall') || tagLower.contains('bahn')) {
        gearText =
            'Leichte, reaktive Temposchuhe; Laufbahn oder flache, exakt vermessene Asphaltstrecke.';
      } else if (tagLower.contains('berg') || tagLower.contains('kraft')) {
        gearText =
            'Griffige Laufschuhe, gleichmäßiger Anstieg (4–8 %) mit sauberem Untergrund.';
      } else {
        gearText =
            'Gut gedämpfte Alltags-Laufschuhe, flache bis leicht wellige Strecke (Asphalt/Waldweg).';
      }
    }

    return (
      nutrition: WorkoutNutrition(
        carbsGramsPerHour: carbs > 0 ? carbs : null,
        fluidsMlPerHour: fluids,
        notes: nutritionNote,
      ),
      nutritionText: nutritionNote,
      gearText: gearText,
    );
  }

  static WorkoutTemplate _makeBike({
    required String code,
    required String title,
    required String description,
    required List<WorkoutBlock> blocks,
    required List<String> tags,
  }) {
    final normId = 'pdf_${code.toLowerCase().replaceAll(' ', '_')}';
    final estSec = WorkoutTemplate.estimateBlocksDurationSec(
      blocks,
      sport: 'BIKE',
    );
    final guidance = _buildGuidance(
      sport: 'BIKE',
      durationSec: estSec,
      tags: tags,
    );
    final fullDescription = 'Nutzen & Fokus: $title\n'
        'Ablauf: $description\n'
        'Verpflegung: ${guidance.nutritionText}\n'
        'Materialwahl: ${guidance.gearText}';
    return WorkoutTemplate(
      id: normId,
      code: code,
      ownerId: catalogOwnerId,
      visibility: 'PUBLIC',
      sport: 'BIKE',
      title: code,
      description: fullDescription,
      structure: WorkoutStructure(sport: 'BIKE', blocks: blocks),
      nutrition: guidance.nutrition,
      estimatedDurationSec: estSec,
      tags: [code, 'ORBIT Katalog', ...tags],
      isSystemTemplate: true,
    );
  }

  static WorkoutTemplate _makeRun({
    required String code,
    required String title,
    required String description,
    required List<WorkoutBlock> blocks,
    required List<String> tags,
  }) {
    final normId = 'pdf_${code.toLowerCase().replaceAll(' ', '_')}';
    final estSec = WorkoutTemplate.estimateBlocksDurationSec(
      blocks,
      sport: 'RUN',
    );
    final guidance = _buildGuidance(
      sport: 'RUN',
      durationSec: estSec,
      tags: tags,
    );
    final fullDescription = 'Nutzen & Fokus: $title\n'
        'Ablauf: $description\n'
        'Verpflegung: ${guidance.nutritionText}\n'
        'Materialwahl: ${guidance.gearText}';
    return WorkoutTemplate(
      id: normId,
      code: code,
      ownerId: catalogOwnerId,
      visibility: 'PUBLIC',
      sport: 'RUN',
      title: code,
      description: fullDescription,
      structure: WorkoutStructure(sport: 'RUN', blocks: blocks),
      nutrition: guidance.nutrition,
      estimatedDurationSec: estSec,
      tags: [code, 'ORBIT Katalog', ...tags],
      isSystemTemplate: true,
    );
  }

  /// Liefert alle **52 offiziellen Trainingsvorlagen** (`30 Rad + 22 Lauf`) in kanonischer Reihenfolge.
  static List<WorkoutTemplate> getAllTemplates() => [
        ...getCyclingTemplates(),
        ...getRunningTemplates(),
      ];

  // ===========================================================================
  // TEIL 1: 30 RAD-EINHEITEN (R 01 – R 41) AUS PDF 1
  // ===========================================================================

  /// Liefert alle 30 strukturierten Rad-Einheiten (`R 01` bis `R 41`).
  static List<WorkoutTemplate> getCyclingTemplates() => [
        // R 01
        _makeBike(
          code: 'R 01',
          title: 'Grundlage lockeres Fahren (GA1)',
          description:
              'Warm up 10\' Cad. > 85 (55–75 % FTP) · Hauptteil lockeres Fahren Cad. > 70 (55–75 % FTP, Dauer frei nach Trainingsplan) · Cool down 10\' Cad. > 85.',
          tags: ['GA1', 'Grundlage', 'Ausdauer'],
          blocks: [
            _bikeWarmup(10),
            _bikeStep(
              role: WorkoutRole.main,
              sec: 60 * 60,
              ftpLow: 55,
              ftpHigh: 75,
              cadLow: 70,
              cadHigh: 95,
              note: 'Lockeres Fahren Cad. > 70 (Dauer offen nach Plan)',
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 02
        _makeBike(
          code: 'R 02',
          title: 'Grundlage + Frequenz-Sprints (6–10 x 6")',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil lockeres Fahren Cad. > 70 (55–75 % FTP); zum Ende 6–10 Sprints über 6" mit max. Kadenz im leichten Gang · Cool down 10\' Cad. > 85.',
          tags: ['GA1', 'Frequenz', 'Sprints'],
          blocks: [
            _bikeWarmup(10),
            _bikeStep(
              role: WorkoutRole.main,
              sec: 45 * 60,
              ftpLow: 55,
              ftpHigh: 75,
              cadLow: 70,
              cadHigh: 95,
              note: 'Lockeres Fahren Cad. > 70',
            ),
            RepeatBlock(
              count: 8,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 6,
                  ftpLow: 110,
                  ftpHigh: 140,
                  cadLow: 115,
                  cadHigh: 135,
                  note: '6" Frequenz-Sprint max. Cad. im leichten Gang',
                ),
                _bikeEasy(114, 'Locker weiterrollen (55–75 % FTP)'),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 03
        _makeBike(
          code: 'R 03',
          title: 'FatMax Dauerfahrt 60 min',
          description:
              'Warm up 10\' Cad. > 85 (55–75 % FTP) · Hauptteil 60\' FatMax mit Cad. 80–100 bei 75–80 % FTP · Cool down 10\' Cad. > 85.',
          tags: ['FatMax', 'Fettstoffwechsel', 'GA1/GA2'],
          blocks: [
            _bikeWarmup(10),
            _bikeStep(
              role: WorkoutRole.main,
              sec: 60 * 60,
              ftpLow: 75,
              ftpHigh: 80,
              cadLow: 80,
              cadHigh: 100,
              note: 'FatMax Cad. 80–100',
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 04
        _makeBike(
          code: 'R 04',
          title: 'FatMax + Allout-Sprints (je Stunde 4 x 15")',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 60–120\': je Stunde 4 x 15" Allout-Sprint (Max.) mit mind. 2\' Erholung im FatMax-Bereich (75–80 % FTP) · Cool down 10\' Cad. > 85.',
          tags: ['FatMax', 'Allout', 'Sprint'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 4,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 15,
                  ftpLow: 180,
                  ftpHigh: 220,
                  cadLow: 100,
                  cadHigh: 125,
                  note: '15" Allout-Sprint (Max.)',
                ),
                _bikeStep(
                  role: WorkoutRole.main,
                  sec: 14 * 60 + 45,
                  ftpLow: 75,
                  ftpHigh: 80,
                  cadLow: 85,
                  cadHigh: 95,
                  note: 'FatMax Weiterfahrt (mind. 2\' locker nach Sprint)',
                ),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 05
        _makeBike(
          code: 'R 05',
          title: '3 x 15\' FatMax mit 2 x 30" Allout-Sprint',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 55\': 3 x (15\' FatMax @ 75–80 % FTP mit 2 x 30" Allout-Sprint Max.) + 5\' Rec. · Cool down 10\' Cad. > 85.',
          tags: ['FatMax', 'Sprint', 'Laktatabbau'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 2,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 4 * 60 + 30,
                  ftpLow: 75,
                  ftpHigh: 80,
                  cadLow: 85,
                  cadHigh: 95,
                  note: 'FatMax Block',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 180,
                  ftpHigh: 220,
                  note: '30" Allout-Sprint 1/2',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 4 * 60 + 30,
                  ftpLow: 75,
                  ftpHigh: 80,
                  cadLow: 85,
                  cadHigh: 95,
                  note: 'FatMax Block',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 180,
                  ftpHigh: 220,
                  note: '30" Allout-Sprint 2/2',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 5 * 60,
                  ftpLow: 75,
                  ftpHigh: 80,
                  cadLow: 85,
                  cadHigh: 95,
                  note: 'FatMax Abschluss',
                ),
                _bikeEasy(5 * 60, '5\' Recovery locker Treten'),
              ],
            ),
            // 3. Serie (15' ohne anschließende 5' Pause -> exakt 55' Hauptteil)
            _bikeStep(
              role: WorkoutRole.work,
              sec: 4 * 60 + 30,
              ftpLow: 75,
              ftpHigh: 80,
              cadLow: 85,
              cadHigh: 95,
              note: 'FatMax Block (Serie 3)',
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 30,
              ftpLow: 180,
              ftpHigh: 220,
              note: '30" Allout-Sprint 1/2',
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 4 * 60 + 30,
              ftpLow: 75,
              ftpHigh: 80,
              cadLow: 85,
              cadHigh: 95,
              note: 'FatMax Block (Serie 3)',
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 30,
              ftpLow: 180,
              ftpHigh: 220,
              note: '30" Allout-Sprint 2/2',
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 5 * 60,
              ftpLow: 75,
              ftpHigh: 80,
              cadLow: 85,
              cadHigh: 95,
              note: 'FatMax Abschluss (Serie 3)',
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 11
        _makeBike(
          code: 'R 11',
          title: 'Kraftausdauer 4–6 x 10\' (Cad. 60 / Sweet Spot)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 70–90\': 4–6 x 10\' mit Cad. 60 bei 88–94 % FTP; 10\' aktive Pause · Cool down 10\' Cad. > 85.',
          tags: ['Kraftausdauer', 'Sweet Spot', 'Cad. 60'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 5,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 10 * 60,
                ftpLow: 88,
                ftpHigh: 94,
                cadLow: 58,
                cadHigh: 62,
                note: '10\' Kraftausdauer mit Cad. 60',
              ),
              rest: _bikeEasy(10 * 60, '10\' aktive Pause lockeres Treten'),
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 12
        _makeBike(
          code: 'R 12',
          title: 'Wettkampftempo 4 x 10\' (90–100 % FTP)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 60\': 4 x 10\' WK-Tempo und WK-Kadenz bei 90–100 % FTP; 5\' Pause locker Treten · Cool down 10\' Cad. > 85.',
          tags: ['WK-Tempo', 'Schwelle', 'Intervalle'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 4,
              includeTrailingRest: true,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 10 * 60,
                ftpLow: 90,
                ftpHigh: 100,
                cadLow: 85,
                cadHigh: 95,
                note: '10\' WK-Tempo und Wettkampf-Kadenz',
              ),
              rest: _bikeEasy(5 * 60, '5\' Pause locker Treten'),
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 13
        _makeBike(
          code: 'R 13',
          title: 'FatMax-Intervalle 4 x 8\' (75–85 % FTP)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 41\': 4 x 8\' FatMax Cad. > 75 bei 75–85 % FTP; 3\' Pause locker Treten · Cool down 9\' Cad. > 85.',
          tags: ['FatMax', 'GA2', 'Intervalle'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 4,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 8 * 60,
                ftpLow: 75,
                ftpHigh: 85,
                cadLow: 75,
                cadHigh: 95,
                note: '8\' FatMax Cad. > 75',
              ),
              rest: _bikeEasy(3 * 60, '3\' Pause locker Treten'),
            ),
            _bikeCooldown(9),
          ],
        ),

        // R 14
        _makeBike(
          code: 'R 14',
          title: 'Kraft-Antritte stehend 8 x 1\'30" (Cad. 60)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 40\': 8 x (1\'30" stehend Cad. 60 @ 100–110 % FTP + 3\'30" Rec.) · Cool down 10\' Cad. > 85.',
          tags: ['Stehend', 'Cad. 60', 'Schwelle'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 8,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 90,
                  ftpLow: 100,
                  ftpHigh: 110,
                  cadLow: 58,
                  cadHigh: 64,
                  note: '1\'30" stehend im Wiegetritt Cad. 60',
                ),
                _bikeEasy(210, '3\'30" Recovery locker sitzen'),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 15
        _makeBike(
          code: 'R 15',
          title: '10 x (30" Allout-Sprint + 4\'30" FatMax)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil: 10 x (30" All out Sprint Max. + 4\'30" FatMax @ 75–85 % FTP) · Cool down 10\' Cad. > 85.',
          tags: ['Allout', 'FatMax', 'Laktat-Clearance'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 10,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 180,
                  ftpHigh: 220,
                  cadLow: 100,
                  cadHigh: 125,
                  note: '30" All out Sprint (Max.)',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 270,
                  ftpLow: 75,
                  ftpHigh: 85,
                  cadLow: 85,
                  cadHigh: 95,
                  note: '4\'30" FatMax (75–85 % FTP)',
                ),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 16
        _makeBike(
          code: 'R 16',
          title: 'Kombi-Einheit: Allout + Over/Under + FatMax',
          description:
              'Warm up 10\' · Hauptteil: 16\' (4 x 30" All out + 3\'30" Rec. < 60 % FTP) + 5\' locker + 10\' (1\' Schwelle 100 % + 1\' Sweet Spot 90 % im Wechsel) + 5\' locker + 10\' FatMax Cad. 80–100 (75–85 % FTP) · Cool down 5\'.',
          tags: ['Kombi', 'Over-Under', 'FatMax', 'Allout'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 4,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 180,
                  ftpHigh: 220,
                  note: '30" All out Sprint',
                ),
                _bikeStep(
                  role: WorkoutRole.rest,
                  sec: 210,
                  ftpLow: 50,
                  ftpHigh: 60,
                  cadLow: 85,
                  cadHigh: 95,
                  note: '3\'30" Recovery (< 60 % FTP)',
                ),
              ],
            ),
            _bikeEasy(5 * 60),
            RepeatBlock(
              count: 5,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 60,
                  ftpLow: 100,
                  ftpHigh: 100,
                  cadLow: 88,
                  cadHigh: 96,
                  note: '1\' Schwelle (100 % FTP)',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 60,
                  ftpLow: 90,
                  ftpHigh: 90,
                  cadLow: 88,
                  cadHigh: 96,
                  note: '1\' Sweet Spot (90 % FTP)',
                ),
              ],
            ),
            _bikeEasy(5 * 60),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 10 * 60,
              ftpLow: 75,
              ftpHigh: 85,
              cadLow: 80,
              cadHigh: 100,
              note: '10\' FatMax Cad. 80–100',
            ),
            _bikeCooldown(5),
          ],
        ),

        // R 17
        _makeBike(
          code: 'R 17',
          title: 'Schwellenkombination 5\' (100–105 %) + 2 x 10\' (95–100 %)',
          description:
              'Warm up 15\' mit Steigerung bis Schwelle · Hauptteil: 5\' Intervall Cad. > 90 @ 100–105 % FTP + 5\' Rec. + 2 x 10\' Intervall Cad. > 90 @ 95–100 % FTP (+ 5\' Rec.) · Cool down 15\'.',
          tags: ['Schwelle', 'FTP', 'Cad. > 90'],
          blocks: [
            _bikeWarmup(15, 'Lockeres Fahren mit Steigerung bis Schwelle'),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 5 * 60,
              ftpLow: 100,
              ftpHigh: 105,
              cadLow: 90,
              cadHigh: 100,
              note: '5\' Vorbelastung Cad. > 90 (100–105 % FTP)',
            ),
            _bikeEasy(5 * 60, '5\' Recovery'),
            ..._bikeIntervals(
              count: 2,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 10 * 60,
                ftpLow: 95,
                ftpHigh: 100,
                cadLow: 90,
                cadHigh: 100,
                note: '10\' Schwellenintervall Cad. > 90',
              ),
              rest: _bikeEasy(5 * 60, '5\' Recovery'),
            ),
            _bikeCooldown(15),
          ],
        ),

        // R 18
        _makeBike(
          code: 'R 18',
          title: 'Trittfrequenz 10 x 1\' (Cad. 100+) + 2 x 15\' Schwelle',
          description:
              'Warm up 10\' · Hauptteil: 10 x (1\' schnelles Treten Cad. 100+ @ < 80 % FTP + 1\' Rec.) + 10\' locker + 2 x 15\' Schwelle @ 100 % FTP (+ 5\' Rec.) · Cool down 10\'.',
          tags: ['Kadenz', 'Schwelle', '2x15'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 10,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 60,
                  ftpLow: 65,
                  ftpHigh: 78,
                  cadLow: 100,
                  cadHigh: 115,
                  note: '1\' schnelles Treten Cad. 100+ (< 80 % FTP)',
                ),
                _bikeEasy(60, '1\' Recovery'),
              ],
            ),
            _bikeEasy(10 * 60, '10\' lockeres Fahren Cad. > 85'),
            ..._bikeIntervals(
              count: 2,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 15 * 60,
                ftpLow: 98,
                ftpHigh: 100,
                cadLow: 85,
                cadHigh: 95,
                note: '15\' Schwellenintervall (100 % FTP)',
              ),
              rest: _bikeEasy(5 * 60, '5\' Recovery'),
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 19
        _makeBike(
          code: 'R 19',
          title: 'Schwellenblock 3 x 10\' + 6 x 5\' (95–100 % FTP)',
          description:
              'Warm up 20\' mit Steigerung bis Schwelle · Hauptteil: 3 x 10\' @ 95–100 % FTP (90" Rec.) + 5\' locker + 6 x 5\' @ 95–100 % FTP (60" Rec.) · Cool down 10\'.',
          tags: ['Schwelle', '60min TiZ', 'FTP'],
          blocks: [
            _bikeWarmup(20, 'Lockeres Fahren mit Steigerung bis Schwelle'),
            ..._bikeIntervals(
              count: 3,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 10 * 60,
                ftpLow: 95,
                ftpHigh: 100,
                cadLow: 85,
                cadHigh: 95,
                note: '10\' Schwellenintervall (95–100 % FTP)',
              ),
              rest: _bikeEasy(90, '90" kurze Pause'),
            ),
            _bikeEasy(5 * 60, '5\' Serienpause lockeres Fahren Cad. > 85'),
            ..._bikeIntervals(
              count: 6,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 5 * 60,
                ftpLow: 95,
                ftpHigh: 100,
                cadLow: 85,
                cadHigh: 95,
                note: '5\' Schwellenintervall (95–100 % FTP)',
              ),
              rest: _bikeEasy(60, '60" kurze Pause'),
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 21
        _makeBike(
          code: 'R 21',
          title: 'VO2max Klassiker 4 x 4\' (110 % FTP)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 28\': 4 x 4\' mit Cad. > 90 bei 110 % FTP; 4\' Pause locker Treten · Cool down 10\' Cad. > 85.',
          tags: ['VO2max', '4x4', '110% FTP'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 4,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 4 * 60,
                ftpLow: 110,
                ftpHigh: 110,
                cadLow: 90,
                cadHigh: 102,
                note: '4\' VO2max Intervall Cad. > 90 (110 % FTP)',
              ),
              rest: _bikeEasy(4 * 60, '4\' Pause locker Treten'),
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 22
        _makeBike(
          code: 'R 22',
          title: 'VO2max Mikro-Intervalle 8 x (40" Vollgas / 20" locker)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil: 2 Sätze mit je 8 x (40" Vollgas @ 150 % FTP + 20" locker Treten); 5\' Satzpause lockeres Treten · Cool down 10\' Cad. > 85.',
          tags: ['40/20', 'VO2max', '150% FTP', 'Mikro-Intervalle'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 8,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 40,
                  ftpLow: 150,
                  ftpHigh: 150,
                  cadLow: 95,
                  cadHigh: 110,
                  note: '40" Vollgas (150 % FTP)',
                ),
                _bikeEasy(20, '20" locker Treten'),
              ],
            ),
            _bikeEasy(5 * 60, '5\' Satzpause lockeres Treten'),
            RepeatBlock(
              count: 8,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 40,
                  ftpLow: 150,
                  ftpHigh: 150,
                  cadLow: 95,
                  cadHigh: 110,
                  note: '40" Vollgas (150 % FTP, Satz 2)',
                ),
                _bikeEasy(20, '20" locker Treten'),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 23
        _makeBike(
          code: 'R 23',
          title: 'VO2max Mikro-Intervalle 10 x (30" Vollgas / 30" locker)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil: 2 Sätze mit je 10 x (30" Vollgas @ 150 % FTP + 30" locker Treten); 5\' Satzpause lockeres Treten · Cool down 10\' Cad. > 85.',
          tags: ['30/30', 'VO2max', '150% FTP', 'Mikro-Intervalle'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 10,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 150,
                  ftpHigh: 150,
                  cadLow: 95,
                  cadHigh: 110,
                  note: '30" Vollgas (150 % FTP)',
                ),
                _bikeEasy(30, '30" locker Treten'),
              ],
            ),
            _bikeEasy(5 * 60, '5\' Satzpause lockeres Treten'),
            RepeatBlock(
              count: 10,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 150,
                  ftpHigh: 150,
                  cadLow: 95,
                  cadHigh: 110,
                  note: '30" Vollgas (150 % FTP, Satz 2)',
                ),
                _bikeEasy(30, '30" locker Treten'),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 24
        _makeBike(
          code: 'R 24',
          title: 'VO2max 6 x 3\' (120 % FTP)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 28\': 6 x 3\' mit Cad. > 90 bei 120 % FTP; 2\' Pause locker treten · Cool down 20\' Cad. > 85.',
          tags: ['VO2max', '6x3', '120% FTP'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 6,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 3 * 60,
                ftpLow: 120,
                ftpHigh: 120,
                cadLow: 90,
                cadHigh: 105,
                note: '3\' VO2max Intervall Cad. > 90 (120 % FTP)',
              ),
              rest: _bikeEasy(2 * 60, '2\' Pause locker treten'),
            ),
            _bikeCooldown(20),
          ],
        ),

        // R 25
        _makeBike(
          code: 'R 25',
          title: 'Fast-Start VO2max 5 x (30" Sprint + 4,5\' @ 100–110 %)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 45\': 5 x 5\' (30" Sprint max. Cad. @ 200+ % FTP + 4,5\' Cad. > 90 @ 100–110 % FTP); 5\' Pause locker treten · Cool down 20\'.',
          tags: ['Fast-Start', 'VO2max', 'Sprint', 'Laktattoleranz'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 4,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 200,
                  ftpHigh: 220,
                  cadLow: 105,
                  cadHigh: 125,
                  note: '30" Start-Sprint max. Cad. (200+ % FTP)',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 270,
                  ftpLow: 100,
                  ftpHigh: 110,
                  cadLow: 90,
                  cadHigh: 100,
                  note: '4,5\' Halten mit Cad. > 90 (100–110 % FTP)',
                ),
                _bikeEasy(5 * 60, '5\' Pause locker treten'),
              ],
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 30,
              ftpLow: 200,
              ftpHigh: 220,
              cadLow: 105,
              cadHigh: 125,
              note: '30" Start-Sprint max. Cad. (Intervall 5/5)',
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 270,
              ftpLow: 100,
              ftpHigh: 110,
              cadLow: 90,
              cadHigh: 100,
              note: '4,5\' Halten mit Cad. > 90 (Intervall 5/5)',
            ),
            _bikeCooldown(20),
          ],
        ),

        // R 26
        _makeBike(
          code: 'R 26',
          title: 'Anaerober Block: 4 x 1\' (135 %) + 6 x 2\' (120–130 %)',
          description:
              'Warm up 10\' · Hauptteil: 7\' (4 x 1\' Cad. 100+ @ 135 % FTP; 1\' Pause) + 5\' Pause Cad. > 80 (70–80 % FTP) + 17\' (6 x 2\' Cad. > 90 @ 120–130 % FTP; 1\' Pause) · Cool down 20\'.',
          tags: ['Anaerob', 'VO2max', '135% FTP'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 4,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 60,
                ftpLow: 135,
                ftpHigh: 135,
                cadLow: 100,
                cadHigh: 115,
                note: '1\' Anaerob mit Cad. 100+ (135 % FTP)',
              ),
              rest: _bikeEasy(60, '1\' Pause locker Treten'),
            ),
            _bikeStep(
              role: WorkoutRole.rest,
              sec: 5 * 60,
              ftpLow: 70,
              ftpHigh: 80,
              cadLow: 80,
              cadHigh: 95,
              note: '5\' Serienpause Cad. > 80 (70–80 % FTP)',
            ),
            ..._bikeIntervals(
              count: 6,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 2 * 60,
                ftpLow: 120,
                ftpHigh: 130,
                cadLow: 90,
                cadHigh: 102,
                note: '2\' VO2max mit Cad. > 90 (120–130 % FTP)',
              ),
              rest: _bikeEasy(60, '1\' Pause locker treten'),
            ),
            _bikeCooldown(20),
          ],
        ),

        // R 27
        _makeBike(
          code: 'R 27',
          title: 'Überschwellig 4 x 6\' (105–110 % FTP)',
          description:
              'Warm up 15\' Cad. > 85 · Hauptteil 33\': 4 x 6\' mit Cad. > 80 bei 105–110 % FTP; Pause 3\' locker Treten · Cool down 15\' Cad. > 85.',
          tags: ['Schwelle+', '4x6', '105-110% FTP'],
          blocks: [
            _bikeWarmup(15),
            ..._bikeIntervals(
              count: 4,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 6 * 60,
                ftpLow: 105,
                ftpHigh: 110,
                cadLow: 80,
                cadHigh: 95,
                note: '6\' Überschwellig Cad. > 80 (105–110 % FTP)',
              ),
              rest: _bikeEasy(3 * 60, '3\' Pause locker Treten'),
            ),
            _bikeCooldown(15),
          ],
        ),

        // R 28
        _makeBike(
          code: 'R 28',
          title: 'Überschwellig 3 x 8\' (105 % FTP)',
          description:
              'Warm up 15\' Cad. > 85 · Hauptteil 32\': 3 x 8\' mit Cad. > 80 bei 105 % FTP; Pause 4\' locker Treten · Cool down 15\' Cad. > 85.',
          tags: ['Schwelle+', '3x8', '105% FTP'],
          blocks: [
            _bikeWarmup(15),
            ..._bikeIntervals(
              count: 3,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 8 * 60,
                ftpLow: 105,
                ftpHigh: 105,
                cadLow: 80,
                cadHigh: 95,
                note: '8\' Überschwellig Cad. > 80 (105 % FTP)',
              ),
              rest: _bikeEasy(4 * 60, '4\' Pause locker Treten'),
            ),
            _bikeCooldown(15),
          ],
        ),

        // R 29
        _makeBike(
          code: 'R 29',
          title: 'Maximale Kraft am Berg 3 x 5\' (Cad. 50–60)',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 35\': 3 x 5\' mit Cad. 50–60 bei 106–120 % FTP; Pause 10\' locker Treten · Cool down 10\' Cad. > 85.',
          tags: ['Kraft', 'Berg', 'Cad. 50-60', 'VO2max'],
          blocks: [
            _bikeWarmup(10),
            ..._bikeIntervals(
              count: 3,
              work: _bikeStep(
                role: WorkoutRole.work,
                sec: 5 * 60,
                ftpLow: 106,
                ftpHigh: 120,
                cadLow: 50,
                cadHigh: 60,
                note: '5\' Kraftintervall mit Cad. 50–60 (106–120 % FTP)',
              ),
              rest: _bikeEasy(10 * 60, '10\' Pause locker Treten'),
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 31
        _makeBike(
          code: 'R 31',
          title: 'Neuromuskuläre Sprints: 40\' mit 8"-Sprint alle 4\'',
          description:
              'Warm up 10\' Cad. > 85 · Hauptteil 40\': locker Rollen (55–75 % FTP); alle 4\' einen 8"-Sprint mit maximaler Trittfrequenz · Cool down 10\' Cad. > 85.',
          tags: ['Technik', 'Frequenz', '8s Sprint'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 10,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.main,
                  sec: 232,
                  ftpLow: 55,
                  ftpHigh: 75,
                  cadLow: 85,
                  cadHigh: 95,
                  note: '3\'52" locker Rollen (55–75 % FTP)',
                ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 8,
                  ftpLow: 150,
                  ftpHigh: 190,
                  cadLow: 115,
                  cadHigh: 135,
                  note: '8" Sprint mit maximaler Kadenz',
                ),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 32
        _makeBike(
          code: 'R 32',
          title: 'Trittfrequenz-Wechsel 6 x 2\' + 2 x 2\' (Cad. 100+ / 80)',
          description:
              'Warm up 10\' · Hauptteil: 12\' (6 x 2\' mit je 1\' Cad. 100+ und 1\' Cad. 80) + 10\' locker Cad. > 85 + 4\' (2 x 2\' mit je 1\' Cad. 100+ und 1\' Cad. 80) · Cool down 10\'.',
          tags: ['Technik', 'Kadenz', 'Motorik'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 6,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 60,
                  ftpLow: 60,
                  ftpHigh: 75,
                  cadLow: 100,
                  cadHigh: 115,
                  note: '1\' hohe Frequenz Cad. 100+',
                ),
                _bikeStep(
                  role: WorkoutRole.main,
                  sec: 60,
                  ftpLow: 60,
                  ftpHigh: 75,
                  cadLow: 78,
                  cadHigh: 82,
                  note: '1\' ruhige Frequenz Cad. 80',
                ),
              ],
            ),
            _bikeEasy(10 * 60, '10\' lockeres Fahren Cad. > 85'),
            RepeatBlock(
              count: 2,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 60,
                  ftpLow: 60,
                  ftpHigh: 75,
                  cadLow: 100,
                  cadHigh: 115,
                  note: '1\' hohe Frequenz Cad. 100+',
                ),
                _bikeStep(
                  role: WorkoutRole.main,
                  sec: 60,
                  ftpLow: 60,
                  ftpHigh: 75,
                  cadLow: 78,
                  cadHigh: 82,
                  note: '1\' ruhige Frequenz Cad. 80',
                ),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 33
        _makeBike(
          code: 'R 33',
          title: 'Kadenz-Treppe 2 x (2\' Cad. 80 / 90 / 100 / 110 / 120)',
          description:
              'Warm up 10\' · Hauptteil: 10\' Kadenz-Treppe (je 2\' Cad. 80/90/100/110/120) + 5\' locker Cad. > 85 + 10\' Kadenz-Treppe (je 2\' Cad. 80/90/100/110/120) · Cool down 10\'.',
          tags: ['Technik', 'Kadenz-Treppe', 'GA1'],
          blocks: [
            _bikeWarmup(10),
            for (final cad in [80, 90, 100, 110, 120])
              _bikeStep(
                role: WorkoutRole.work,
                sec: 120,
                ftpLow: 55,
                ftpHigh: 75,
                cadLow: cad,
                cadHigh: cad,
                note: '2\' Trittfrequenz $cad rpm',
              ),
            _bikeEasy(5 * 60, '5\' lockeres Fahren Cad. > 85'),
            for (final cad in [80, 90, 100, 110, 120])
              _bikeStep(
                role: WorkoutRole.work,
                sec: 120,
                ftpLow: 55,
                ftpHigh: 75,
                cadLow: cad,
                cadHigh: cad,
                note: '2\' Trittfrequenz $cad rpm (Durchgang 2)',
              ),
            _bikeCooldown(10),
          ],
        ),

        // R 34
        _makeBike(
          code: 'R 34',
          title: 'Runder Tritt: 3 x (3 x 90" einbeinig fahren)',
          description:
              'Warm up 10\' · Hauptteil: 3 Serien à 4,5\' [3 x 90" einbeinig fahren (30" links, 30" beide, 30" rechts) Cad. 90+] mit je 5\' lockerem Fahren dazwischen · Cool down 10\'.',
          tags: ['Technik', 'Einbeinig', 'Runder Tritt'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 3,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 90,
                  ftpLow: 55,
                  ftpHigh: 70,
                  cadLow: 90,
                  cadHigh: 100,
                  note: '30" links · 30" beide · 30" rechts (Cad. 90+)',
                ),
              ],
            ),
            _bikeEasy(5 * 60),
            RepeatBlock(
              count: 3,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 90,
                  ftpLow: 55,
                  ftpHigh: 70,
                  cadLow: 90,
                  cadHigh: 100,
                  note: '30" links · 30" beide · 30" rechts (Serie 2)',
                ),
              ],
            ),
            _bikeEasy(5 * 60),
            RepeatBlock(
              count: 3,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 90,
                  ftpLow: 55,
                  ftpHigh: 70,
                  cadLow: 90,
                  cadHigh: 100,
                  note: '30" links · 30" beide · 30" rechts (Serie 3)',
                ),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 35
        _makeBike(
          code: 'R 35',
          title: '3 x (5\' Kadenz-Pyramide + 10\' FatMax)',
          description:
              'Warm up 10\' · Hauptteil: 3 x [5\' je 1\' Cad. 90/100/110/100/90 (55–75 % FTP) + 10\' FatMax Cad. 80–100 (75–85 % FTP)] · Cool down 5\'.',
          tags: ['Kadenz', 'FatMax', 'Pyramide'],
          blocks: [
            _bikeWarmup(10),
            RepeatBlock(
              count: 3,
              blocks: [
                for (final cad in [90, 100, 110, 100, 90])
                  _bikeStep(
                    role: WorkoutRole.main,
                    sec: 60,
                    ftpLow: 55,
                    ftpHigh: 75,
                    cadLow: cad,
                    cadHigh: cad,
                    note: '1\' Frequenzstufe $cad rpm',
                  ),
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 10 * 60,
                  ftpLow: 75,
                  ftpHigh: 85,
                  cadLow: 80,
                  cadHigh: 100,
                  note: '10\' FatMax Cad. 80–100 (75–85 % FTP)',
                ),
              ],
            ),
            _bikeCooldown(5),
          ],
        ),

        // R 40
        _makeBike(
          code: 'R 40',
          title: '23\' Intensitäts-Pyramide (5"–60"–5") + 20\' Zeitfahren',
          description:
              'Warm up 10–20\' · Hauptteil: 23\' Pyramide (5"/55", 10"/50", 15"/45" Max. · 20"/40", 25"/35" @ 150 % · 30"/30" bis 50"/10" @ 120 % · 55"/5", 60"/60", 55"/5" @ 100 % und symmetrisch zurück) + 10\' locker + 20\' Zeitfahren @ 90 % FTP · Cool down 10\'.',
          tags: ['Pyramide', 'Zeitfahren', 'Anaerob', 'Härtetest'],
          blocks: [
            _bikeWarmup(15, '10–20\' lockeres Fahren Cad. > 85'),
            // Aufsteigende Pyramidenhälfte
            for (final s in [5, 10, 15]) ...[
              _bikeStep(
                role: WorkoutRole.work,
                sec: s,
                ftpLow: 180,
                ftpHigh: 220,
                note: '$s" Allout-Sprint (Max.)',
              ),
              _bikeEasy(60 - s, '${60 - s}" Rec.'),
            ],
            for (final s in [20, 25]) ...[
              _bikeStep(
                role: WorkoutRole.work,
                sec: s,
                ftpLow: 150,
                ftpHigh: 150,
                note: '$s" bei 1\'-Leistung (150 % FTP)',
              ),
              _bikeEasy(60 - s, '${60 - s}" Rec.'),
            ],
            for (final s in [30, 35, 40, 45, 50]) ...[
              _bikeStep(
                role: WorkoutRole.work,
                sec: s,
                ftpLow: 120,
                ftpHigh: 120,
                note: '$s" bei VO2max-Leistung (120 % FTP)',
              ),
              _bikeEasy(60 - s, '${60 - s}" Rec.'),
            ],
            _bikeStep(
              role: WorkoutRole.work,
              sec: 55,
              ftpLow: 100,
              ftpHigh: 100,
              note: '55" bei 100 % FTP',
            ),
            _bikeEasy(5, '5" Rec.'),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 60,
              ftpLow: 100,
              ftpHigh: 100,
              note: '60" Pyramidenspitze bei 100 % FTP',
            ),
            _bikeEasy(60, '60" Rec.'),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 55,
              ftpLow: 100,
              ftpHigh: 100,
              note: '55" bei 100 % FTP',
            ),
            _bikeEasy(5, '5" Rec.'),
            // Absteigende Pyramidenhälfte
            for (final s in [50, 45, 40, 35, 30]) ...[
              _bikeStep(
                role: WorkoutRole.work,
                sec: s,
                ftpLow: 120,
                ftpHigh: 120,
                note: '$s" bei VO2max-Leistung (120 % FTP)',
              ),
              _bikeEasy(60 - s, '${60 - s}" Rec.'),
            ],
            for (final s in [25, 20]) ...[
              _bikeStep(
                role: WorkoutRole.work,
                sec: s,
                ftpLow: 150,
                ftpHigh: 150,
                note: '$s" bei 1\'-Leistung (150 % FTP)',
              ),
              _bikeEasy(60 - s, '${60 - s}" Rec.'),
            ],
            for (final s in [15, 10, 5]) ...[
              _bikeStep(
                role: WorkoutRole.work,
                sec: s,
                ftpLow: 180,
                ftpHigh: 220,
                note: '$s" Allout-Sprint (Max.)',
              ),
              _bikeEasy(60 - s, '${60 - s}" Rec.'),
            ],
            _bikeEasy(10 * 60, '10\' lockeres Fahren Cad. > 85'),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 20 * 60,
              ftpLow: 90,
              ftpHigh: 90,
              cadLow: 85,
              cadHigh: 95,
              note: '20\' Zeitfahren (90 % FTP)',
            ),
            _bikeCooldown(10),
          ],
        ),

        // R 41
        _makeBike(
          code: 'R 41',
          title: '2 x (6 x 30/30 @ 120 % + 10\' Zeitfahren @ 95 % + 6 x 30/30)',
          description:
              'Warm up 15\' mit 3 kurzen Antritten · Hauptteil: [6\' (6 x 30" @ 120 % / 30" @ 70 % FTP) + 10\' Zeitfahren @ 95 % FTP + 6\' (6 x 30" @ 120 % / 30" @ 70 %)] + 5\' locker + zweiter identischer Block · Cool down 10\'.',
          tags: ['Wettkampf', '30/30', 'Zeitfahren', '95% FTP'],
          blocks: [
            _bikeWarmup(15, 'Lockeres Fahren Cad. > 85 mit 3 kurzen Antritten'),
            RepeatBlock(
              count: 6,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 120,
                  ftpHigh: 120,
                  note: '30" mit 120 % FTP',
                ),
                _bikeStep(
                  role: WorkoutRole.rest,
                  sec: 30,
                  ftpLow: 70,
                  ftpHigh: 70,
                  note: '30" Rec. @ 70 % FTP',
                ),
              ],
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 10 * 60,
              ftpLow: 95,
              ftpHigh: 95,
              cadLow: 85,
              cadHigh: 95,
              note: '10\' Zeitfahren (95 % FTP)',
            ),
            RepeatBlock(
              count: 6,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 120,
                  ftpHigh: 120,
                  note: '30" mit 120 % FTP',
                ),
                _bikeStep(
                  role: WorkoutRole.rest,
                  sec: 30,
                  ftpLow: 70,
                  ftpHigh: 70,
                  note: '30" Rec. @ 70 % FTP',
                ),
              ],
            ),
            _bikeEasy(5 * 60, '5\' Serienpause lockeres Fahren Cad. > 85'),
            RepeatBlock(
              count: 6,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 120,
                  ftpHigh: 120,
                  note: '30" mit 120 % FTP (Block 2)',
                ),
                _bikeStep(
                  role: WorkoutRole.rest,
                  sec: 30,
                  ftpLow: 70,
                  ftpHigh: 70,
                  note: '30" Rec. @ 70 % FTP',
                ),
              ],
            ),
            _bikeStep(
              role: WorkoutRole.work,
              sec: 10 * 60,
              ftpLow: 95,
              ftpHigh: 95,
              cadLow: 85,
              cadHigh: 95,
              note: '10\' Zeitfahren (95 % FTP, Block 2)',
            ),
            RepeatBlock(
              count: 6,
              blocks: [
                _bikeStep(
                  role: WorkoutRole.work,
                  sec: 30,
                  ftpLow: 120,
                  ftpHigh: 120,
                  note: '30" mit 120 % FTP (Block 2)',
                ),
                _bikeStep(
                  role: WorkoutRole.rest,
                  sec: 30,
                  ftpLow: 70,
                  ftpHigh: 70,
                  note: '30" Rec. @ 70 % FTP',
                ),
              ],
            ),
            _bikeCooldown(10),
          ],
        ),
      ];

  // ===========================================================================
  // TEIL 2: 22 LAUF-EINHEITEN (L 01 – L 32) AUS PDF 2
  // (Hinweis: L 05 ist im Original-PDF eine leere Tabellenüberschrift ohne Zeilen.)
  // ===========================================================================

  /// Liefert alle 22 strukturierten Lauf-Einheiten (`L 01` bis `L 32`).
  static List<WorkoutTemplate> getRunningTemplates() => [
        // L 01
        _makeRun(
          code: 'L 01',
          title: 'Lockeres Laufen (GA1)',
          description:
              'Hauptteil: Lockeres Laufen bei < 60 % vVO2max und < 75 % HFmax (Dauer frei nach Trainingsplan).',
          tags: ['GA1', 'Dauerlauf', 'Grundlage'],
          blocks: [
            _runTime(
              role: WorkoutRole.main,
              sec: 45 * 60,
              vvo2Low: 52,
              vvo2High: 60,
              note: 'Lockeres Laufen (< 60 % vVO2max · < 75 % HFmax)',
            ),
          ],
        ),

        // L 02
        _makeRun(
          code: 'L 02',
          title: 'Langer Dauerlauf 90–120\' + 6–8 fliegende 6"-Sprints',
          description:
              'Hauptteil 90–120\' (< 60 % vVO2max, < 75 % HFmax): im letzten Drittel 6–8 fliegende Sprints von 6" Länge einbauen, um die motorische Ansteuerung hoch zu halten.',
          tags: ['Long Run', 'GA1', 'Motorik', 'Sprints'],
          blocks: [
            _runTime(
              role: WorkoutRole.main,
              sec: 70 * 60,
              vvo2Low: 52,
              vvo2High: 60,
              note: 'Erste zwei Drittel lockeres Laufen (< 75 % HFmax)',
            ),
            RepeatBlock(
              count: 7,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 6,
                  vvo2Low: 115,
                  vvo2High: 130,
                  note: '6" fliegender Sprint (hohe motorische Ansteuerung)',
                ),
                _runTime(
                  role: WorkoutRole.main,
                  sec: 4 * 60 + 54,
                  vvo2Low: 52,
                  vvo2High: 60,
                  note: 'Locker weiterlaufen (< 75 % HFmax)',
                ),
              ],
            ),
          ],
        ),

        // L 03
        _makeRun(
          code: 'L 03',
          title: 'Lockeres Laufen mit 6 Strides à 30 m',
          description:
              'Hauptteil: Lockeres Laufen (< 60 % vVO2max, < 75 % HFmax) mit 6 lockeren Steigerungen (Strides) à 30 m.',
          tags: ['GA1', 'Strides', '30m', 'Lauftechnik'],
          blocks: [
            _runTime(
              role: WorkoutRole.main,
              sec: 35 * 60,
              vvo2Low: 52,
              vvo2High: 60,
              note: 'Lockeres Laufen (< 60 % vVO2max · < 75 % HFmax)',
            ),
            RepeatBlock(
              count: 6,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 30,
                  vvo2Low: 105,
                  vvo2High: 115,
                  note: '30 m Stride (saubere Lauftechnik, kein Verkrampfen)',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 60,
                  vvo2Low: 50,
                  vvo2High: 58,
                  note: '60" locker traben',
                ),
              ],
            ),
            _runCooldown(5),
          ],
        ),

        // L 04
        _makeRun(
          code: 'L 04',
          title: 'Lockeres Laufen mit 6 Strides à 100 m',
          description:
              'Hauptteil: Lockeres Laufen (< 60 % vVO2max, < 75 % HFmax) mit 6 Steigerungen (Strides) à 100 m.',
          tags: ['GA1', 'Strides', '100m', 'Lauftechnik'],
          blocks: [
            _runTime(
              role: WorkoutRole.main,
              sec: 35 * 60,
              vvo2Low: 52,
              vvo2High: 60,
              note: 'Lockeres Laufen (< 60 % vVO2max · < 75 % HFmax)',
            ),
            RepeatBlock(
              count: 6,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 100,
                  vvo2Low: 100,
                  vvo2High: 110,
                  note: '100 m Stride flüssig gesteigert',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 90,
                  vvo2Low: 50,
                  vvo2High: 58,
                  note: '90" locker traben',
                ),
              ],
            ),
            _runCooldown(5),
          ],
        ),

        // L 11
        _makeRun(
          code: 'L 11',
          title: '1000 m Schwellen-/VO2max-Intervalle (85–90 % vVO2max)',
          description:
              'Warm up 10\' Einlaufen mit Mobilisation · Hauptteil: 1000 m Intervalle @ 85–90 % vVO2max (90–95 % HFmax); Pause 4–5\' · Cool down 10\' lockeres Laufen.',
          tags: ['1000m', 'Schwelle', '85-90% vVO2max'],
          blocks: [
            _runWarmup(),
            RepeatBlock(
              count: 5,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 1000,
                  vvo2Low: 85,
                  vvo2High: 90,
                  note: '1000 m Intervall (85–90 % vVO2max · 90–95 % HFmax)',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 270,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '4–5\' aktive Erholungspause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 12
        _makeRun(
          code: 'L 12',
          title: 'Steigerungs-Tempolauf in Dritteln (±10"/km um WK-Schnitt)',
          description:
              'Warm up 10\' Einlaufen mit Mobilisation · Hauptteil (85–95 % HFmax): 1. Drittel 10"/km langsamer als WK-Schnitt, 2. Drittel im WK-Schnitt, 3. Drittel 10"/km schneller · Cool down 10\'.',
          tags: ['Progression', 'WK-Tempo', 'Pacing'],
          blocks: [
            _runWarmup(),
            _runTime(
              role: WorkoutRole.work,
              sec: 12 * 60,
              vvo2Low: 78,
              vvo2High: 83,
              note: '1. Drittel: WK-Schnitt + 10"/km (~85 % HFmax)',
            ),
            _runTime(
              role: WorkoutRole.work,
              sec: 12 * 60,
              vvo2Low: 85,
              vvo2High: 89,
              note: '2. Drittel: exakt im WK-Schnitt (~90 % HFmax)',
            ),
            _runTime(
              role: WorkoutRole.work,
              sec: 12 * 60,
              vvo2Low: 90,
              vvo2High: 95,
              note: '3. Drittel: WK-Schnitt − 10"/km (bis 95 % HFmax)',
            ),
            _runCooldown(10),
          ],
        ),

        // L 13
        _makeRun(
          code: 'L 13',
          title: 'Tempowechsel 6 x (1 km @ 90 % / 1 km @ 70 % vVO2max)',
          description:
              'Warm up 10\' Einlaufen mit Mobilisation · Hauptteil: 6 x abwechselnd 1 km schnell (90 % vVO2max) / 1 km flotter Dauerlauf (70 % vVO2max) · Cool down 10\'.',
          tags: ['Tempowechsel', '12km Hauptteil', 'Laktat-Clearance'],
          blocks: [
            _runWarmup(),
            RepeatBlock(
              count: 6,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 1000,
                  vvo2Low: 90,
                  vvo2High: 90,
                  note: '1 km schnell @ 90 % vVO2max',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 1000,
                  vvo2Low: 70,
                  vvo2High: 70,
                  note: '1 km flott-locker @ 70 % vVO2max',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 14
        _makeRun(
          code: 'L 14',
          title: '4 x (1600 m @ 80 % + 800 m @ 90 %) + 6 x 200 m schnell',
          description:
              'Warm up 10\' · Hauptteil: 4 x (1600 m @ 80 % vVO2max + 800 m @ 90 % vVO2max) + 6 x 200 m schnell, jeweils 100 m Trabpause · Cool down 10\'.',
          tags: ['Kombi', '1600m', '800m', '200m'],
          blocks: [
            _runWarmup(),
            RepeatBlock(
              count: 4,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 1600,
                  vvo2Low: 80,
                  vvo2High: 80,
                  note: '1600 m @ 80 % vVO2max',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 100,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '100 m Trabpause',
                ),
                _runDist(
                  role: WorkoutRole.work,
                  meters: 800,
                  vvo2Low: 90,
                  vvo2High: 90,
                  note: '800 m @ 90 % vVO2max',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 100,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '100 m Trabpause',
                ),
              ],
            ),
            RepeatBlock(
              count: 6,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 200,
                  vvo2Low: 105,
                  vvo2High: 110,
                  note: '200 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 100,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '100 m Trabpause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 15
        _makeRun(
          code: 'L 15',
          title: '3 x (2 km @ 90 % + 1 km @ 90 % − 5"/km) mit 400 m Trabpause',
          description:
              'Warm up 10\' Einlaufen mit Mobilisation · Hauptteil: 3 x (2 km @ 90 % vVO2max + 1 km @ 90 % vVO2max − 5"/km) mit 400 m Trabpause · Cool down 10\'.',
          tags: ['Schwelle', '2km+1km', 'Wettkampf'],
          blocks: [
            _runWarmup(),
            RepeatBlock(
              count: 3,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 2000,
                  vvo2Low: 90,
                  vvo2High: 90,
                  note: '2 km @ 90 % vVO2max',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 400,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '400 m Trabpause',
                ),
                _runDist(
                  role: WorkoutRole.work,
                  meters: 1000,
                  vvo2Low: 92,
                  vvo2High: 94,
                  note: '1 km @ 90 % vVO2max − 5"/km (etwas schneller)',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 400,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '400 m Trabpause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 16
        _makeRun(
          code: 'L 16',
          title: 'Tempotreppe 4 km – 3 km – 2 km – 1 km (mit je 1 km locker)',
          description:
              'Warm up 10\' · Hauptteil: 4 km @ 85–90 % (−15") + 1 km locker + 3 km @ 85–90 % (−10") + 1 km locker + 2 km @ 85–90 % (−5") + 1 km locker + 1 km @ 85–90 % vVO2max · Cool down 10\'.',
          tags: ['Treppe', '13km Hauptteil', 'Halbmarathon/10km'],
          blocks: [
            _runWarmup(),
            _runDist(
              role: WorkoutRole.work,
              meters: 4000,
              vvo2Low: 82,
              vvo2High: 85,
              note: '4 km @ 85–90 % vVO2max − 15"/km',
            ),
            _runDist(
              role: WorkoutRole.rest,
              meters: 1000,
              vvo2Low: 55,
              vvo2High: 62,
              note: '1 km locker',
            ),
            _runDist(
              role: WorkoutRole.work,
              meters: 3000,
              vvo2Low: 84,
              vvo2High: 87,
              note: '3 km @ 85–90 % vVO2max − 10"/km',
            ),
            _runDist(
              role: WorkoutRole.rest,
              meters: 1000,
              vvo2Low: 55,
              vvo2High: 62,
              note: '1 km locker',
            ),
            _runDist(
              role: WorkoutRole.work,
              meters: 2000,
              vvo2Low: 86,
              vvo2High: 89,
              note: '2 km @ 85–90 % vVO2max − 5"/km',
            ),
            _runDist(
              role: WorkoutRole.rest,
              meters: 1000,
              vvo2Low: 55,
              vvo2High: 62,
              note: '1 km locker',
            ),
            _runDist(
              role: WorkoutRole.work,
              meters: 1000,
              vvo2Low: 88,
              vvo2High: 92,
              note: '1 km @ volle 85–90 % vVO2max',
            ),
            _runCooldown(10),
          ],
        ),

        // L 21
        _makeRun(
          code: 'L 21',
          title: 'Schnelligkeitsausdauer 10 x 200 m (110 % vVO2max)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 10 x 200 m @ 110 % vVO2max (bis 100 % HFmax); Pause 100 m Trabpause · Cool down 10\' lockeres Laufen.',
          tags: ['200m', '110% vVO2max', 'Bahn'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 10,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 200,
                  vvo2Low: 110,
                  vvo2High: 110,
                  note: '200 m @ 110 % vVO2max',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 100,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '100 m Trabpause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 22
        _makeRun(
          code: 'L 22',
          title: 'VO2max-Serie 10 x 400 m (100 % vVO2max)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 10 x 400 m @ 100 % vVO2max (bis 100 % HFmax); Pause 200 m Trabpause · Cool down 10\' lockeres Laufen.',
          tags: ['400m', '100% vVO2max', 'VO2max', 'Bahn'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 10,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 400,
                  vvo2Low: 100,
                  vvo2High: 100,
                  note: '400 m @ 100 % vVO2max',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 200,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '200 m Trabpause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 23
        _makeRun(
          code: 'L 23',
          title: 'Bergsprints 8–12 x 50–80 m (105 % vVO2max)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 8–12 Bergsprints à 50–80 m @ 105 % vVO2max; Pause lockerer Rückweg bergab · Cool down 10\' lockeres Laufen.',
          tags: ['Bergsprints', 'Kraft', '105% vVO2max'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 10,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 70,
                  vvo2Low: 105,
                  vvo2High: 110,
                  note: '50–80 m Bergsprint druckvoll (@ 105 % vVO2max)',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 70,
                  vvo2Low: 48,
                  vvo2High: 55,
                  note: 'Lockerer Rückweg bergab',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 24
        _makeRun(
          code: 'L 24',
          title: 'VO2max-Serien 3 x (2 x 2\' @ 100 % vVO2max)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 3 x (2 x 2\' @ 100 % vVO2max mit 2\' Trabpause) · Cool down 10\' lockeres Laufen.',
          tags: ['VO2max', '2min', '100% vVO2max'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 3,
              blocks: [
                RepeatBlock(
                  count: 2,
                  blocks: [
                    _runTime(
                      role: WorkoutRole.work,
                      sec: 120,
                      vvo2Low: 100,
                      vvo2High: 100,
                      note: '2\' @ 100 % vVO2max',
                    ),
                    _runTime(
                      role: WorkoutRole.rest,
                      sec: 120,
                      vvo2Low: 50,
                      vvo2High: 56,
                      note: '2\' Trabpause',
                    ),
                  ],
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 25
        _makeRun(
          code: 'L 25',
          title: '5 x 3\' @ 90 % vVO2max (90" Pause passiv)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 5 x 3\' @ 90 % vVO2max mit 90" passiver Pause · Cool down 10\' lockeres Laufen.',
          tags: ['5x3', '90% vVO2max', 'VO2max'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 5,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 180,
                  vvo2Low: 90,
                  vvo2High: 90,
                  note: '3\' @ 90 % vVO2max',
                ),
                const StepBlock(
                  role: WorkoutRole.rest,
                  target: WorkoutTarget.duration(90),
                  intensity: FreeIntensity(),
                  note: '90" Pause passiv (Gehen / Stehen)',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 26
        _makeRun(
          code: 'L 26',
          title: '5 x 5\' @ 92 % vVO2max (2,5\' Trabpause)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 5 x 5\' @ 92 % vVO2max mit 2,5\' Trabpause · Cool down 10\' lockeres Laufen.',
          tags: ['5x5', '92% vVO2max', 'Schwelle/VO2max'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 5,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 300,
                  vvo2Low: 92,
                  vvo2High: 92,
                  note: '5\' @ 92 % vVO2max',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 150,
                  vvo2Low: 50,
                  vvo2High: 56,
                  note: '2,5\' Trabpause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 27
        _makeRun(
          code: 'L 27',
          title: 'Fast-Start 4 x 4\' (15–30" Sprint @ 120 % + Rest @ 90–100 %)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 4 x 4\' (erste 15–30" / 100–200 m Sprint @ 120 % vVO2max + Rest @ 90–100 % vVO2max) mit 4\' Trabpause · Cool down 10\'.',
          tags: ['4x4', 'Fast-Start', 'VO2max', '120/100%'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 4,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 25,
                  vvo2Low: 118,
                  vvo2High: 122,
                  note: '15–30" (100–200 m) Antritt @ 120 % vVO2max',
                ),
                _runTime(
                  role: WorkoutRole.work,
                  sec: 215,
                  vvo2Low: 90,
                  vvo2High: 100,
                  note: '3\'35" Halten @ 90–100 % vVO2max',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 240,
                  vvo2Low: 50,
                  vvo2High: 56,
                  note: '4\' Trabpause',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 28
        _makeRun(
          code: 'L 28',
          title: '2 x (6 x 200 m ALLOUT + 600 m locker)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 2 x (6 x [200 m ALLOUT Max. + 600 m locker @ 60 % vVO2max]) · Cool down 10\' lockeres Laufen.',
          tags: ['Allout', '200m', 'Laktattoleranz'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 2,
              blocks: [
                RepeatBlock(
                  count: 6,
                  blocks: [
                    _runDist(
                      role: WorkoutRole.work,
                      meters: 200,
                      vvo2Low: 120,
                      vvo2High: 135,
                      note: '200 m ALLOUT (Max.)',
                    ),
                    _runDist(
                      role: WorkoutRole.rest,
                      meters: 600,
                      vvo2Low: 58,
                      vvo2High: 62,
                      note: '600 m locker @ 60 % vVO2max',
                    ),
                  ],
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 29
        _makeRun(
          code: 'L 29',
          title: 'Hügelläufe 3–4 x (4 x 30" zügig bergauf)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 3–4 x (4 x 30" Hügellauf zügig, Rec. locker bergab laufen) mit 3\' Serienpause locker laufen · Cool down 20–30\'.',
          tags: ['Hügellauf', 'Kraftausdauer', '30s'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 4,
              blocks: [
                RepeatBlock(
                  count: 4,
                  blocks: [
                    _runTime(
                      role: WorkoutRole.work,
                      sec: 30,
                      vvo2Low: 102,
                      vvo2High: 110,
                      note: '30" Hügellauf zügig bergauf',
                    ),
                    _runTime(
                      role: WorkoutRole.rest,
                      sec: 45,
                      vvo2Low: 50,
                      vvo2High: 56,
                      note: 'Rec. locker bergab traben',
                    ),
                  ],
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 180,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '3\' Serienpause locker laufen',
                ),
              ],
            ),
            _runCooldown(25),
          ],
        ),

        // L 30
        _makeRun(
          code: 'L 30',
          title: 'Bahn-Wechsel 4 x 200 m + 2 x 400 m + 4 x 200 m',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 4 x (200 m schnell / 200 m locker) + 2 x (400 m schnell / 200 m locker) + 4 x (200 m schnell / 200 m locker) · Cool down 10\'.',
          tags: ['Bahn', '200m', '400m', 'Fahrtspiel'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 4,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 200,
                  vvo2Low: 105,
                  vvo2High: 110,
                  note: '200 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 200,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '200 m locker',
                ),
              ],
            ),
            RepeatBlock(
              count: 2,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 400,
                  vvo2Low: 100,
                  vvo2High: 104,
                  note: '400 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 200,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '200 m locker',
                ),
              ],
            ),
            RepeatBlock(
              count: 4,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 200,
                  vvo2Low: 105,
                  vvo2High: 110,
                  note: '200 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 200,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '200 m locker',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 31
        _makeRun(
          code: 'L 31',
          title: 'Absteigende Bahn-Leiter 3 x (400 – 300 – 200 – 100 m)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 3 x (400 m schnell / 400 m locker + 300 m schnell / 300 m locker + 200 m schnell / 200 m locker + 100 m schnell / 100 m locker + 5\' Trabpause) · Cool down 10\'.',
          tags: ['Leiter', '400-300-200-100', 'Bahn'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 3,
              blocks: [
                _runDist(
                  role: WorkoutRole.work,
                  meters: 400,
                  vvo2Low: 98,
                  vvo2High: 102,
                  note: '400 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 400,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '400 m locker',
                ),
                _runDist(
                  role: WorkoutRole.work,
                  meters: 300,
                  vvo2Low: 102,
                  vvo2High: 106,
                  note: '300 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 300,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '300 m locker',
                ),
                _runDist(
                  role: WorkoutRole.work,
                  meters: 200,
                  vvo2Low: 106,
                  vvo2High: 112,
                  note: '200 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 200,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '200 m locker',
                ),
                _runDist(
                  role: WorkoutRole.work,
                  meters: 100,
                  vvo2Low: 112,
                  vvo2High: 118,
                  note: '100 m schnell',
                ),
                _runDist(
                  role: WorkoutRole.rest,
                  meters: 100,
                  vvo2Low: 52,
                  vvo2High: 58,
                  note: '100 m locker',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 300,
                  vvo2Low: 50,
                  vvo2High: 56,
                  note: '5\' Trabpause zwischen den Serien',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),

        // L 32
        _makeRun(
          code: 'L 32',
          title: '20"/10" Sprint-Leiter (8x – 6x – 4x – 2x mit je 5\' locker)',
          description:
              'Warm up 10\' + Technikdrills · Hauptteil: 8 x (20" Sprint + 10" locker) + 5\' locker + 6 x (20" Sprint + 10" locker) + 5\' locker + 4 x (20" Sprint + 10" locker) + 5\' locker + 2 x (20" Sprint + 10" locker) · Cool down 10\'.',
          tags: ['20/10', 'Tabata-Leiter', 'Sprint', 'VO2max'],
          blocks: [
            _runWarmup(withDrills: true),
            RepeatBlock(
              count: 8,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 20,
                  vvo2Low: 115,
                  vvo2High: 125,
                  note: '20" Sprint',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 10,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '10" locker',
                ),
              ],
            ),
            _runTime(
              role: WorkoutRole.rest,
              sec: 300,
              vvo2Low: 52,
              vvo2High: 58,
              note: '5\' locker laufen',
            ),
            RepeatBlock(
              count: 6,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 20,
                  vvo2Low: 115,
                  vvo2High: 125,
                  note: '20" Sprint',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 10,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '10" locker',
                ),
              ],
            ),
            _runTime(
              role: WorkoutRole.rest,
              sec: 300,
              vvo2Low: 52,
              vvo2High: 58,
              note: '5\' locker laufen',
            ),
            RepeatBlock(
              count: 4,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 20,
                  vvo2Low: 115,
                  vvo2High: 125,
                  note: '20" Sprint',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 10,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '10" locker',
                ),
              ],
            ),
            _runTime(
              role: WorkoutRole.rest,
              sec: 300,
              vvo2Low: 52,
              vvo2High: 58,
              note: '5\' locker laufen',
            ),
            RepeatBlock(
              count: 2,
              blocks: [
                _runTime(
                  role: WorkoutRole.work,
                  sec: 20,
                  vvo2Low: 115,
                  vvo2High: 125,
                  note: '20" Sprint',
                ),
                _runTime(
                  role: WorkoutRole.rest,
                  sec: 10,
                  vvo2Low: 50,
                  vvo2High: 55,
                  note: '10" locker',
                ),
              ],
            ),
            _runCooldown(10),
          ],
        ),
      ];
}
