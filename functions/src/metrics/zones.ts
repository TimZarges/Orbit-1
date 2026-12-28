/**
 * @file zones.ts
 * @description Maßgebliche serverseitige Zonen- und Leistungsdiagnostik-Formeln für ORBIT V2.0.0
 * (Phase 2.2, gemäß `.agents/rules/metrics.md`).
 * Implementiert:
 * 1. Zonenverteilung aus 1-Hz-Zeitreihen (`calculateZoneDistribution`).
 * 2. Herzfrequenzzonen Z1–Z5:
 *    - Anker 1 (bevorzugt): LTHR-Prozente (`<85%`, `85–89%`, `90–94%`, `95–99%`, `≥100%`).
 *    - Anker 2 (Fallback): `% HFmax` aus gemessenem 10s-Maximum oder Profil-HFmax
 *      (niemals blindes `220 - Alter`), inkl. Plausibilitätsabgleich Profil-HFmax vs. 10s-Max.
 * 3. Lauf-Tempozonen (Locker, Marathon, Schwelle, Intervall, Wiederholung) nach
 *    Jack Daniels VDOT (inkl. 18-Monate-Aktualitätsprüfung) oder Schwellentempo.
 * 4. Rad-Leistungszonen Z1–Z7 nach Coggan aus FTP (Watt) inkl. Messdatum.
 * 5. 3-Zonen-Modell (LIT / MIT / HIT) nach Seiler abgeleitet aus Schwelle/Zonen.
 */

/** Maximales Alter einer Bestleistung in Tagen für aktuelle VDOT-Berechnung (18 Monate ≈ 548 Tage). */
export const VDOT_MAX_BEST_AGE_DAYS = 548;

/** Quellen-Kennzeichnung für Herzfrequenzzonen. */
export type HrZoneAnchorSource =
  | "MEASURED_THRESHOLD"
  | "DERIVED_MAX_HR_PROFILE"
  | "DERIVED_MAX_HR_10S_LOWER_BOUND"
  | "UNAVAILABLE";

/** Plausibilitätsstatus beim Vergleich von Profil-HFmax und gemessenem 10s-Maximum. */
export type MaxHrPlausibilityStatus =
  | "PLAUSIBLE"
  | "MEASURED_HIGHER_THAN_PROFILE"
  | "SIGNIFICANTLY_BELOW_PROFILE"
  | "INSUFFICIENT_DATA";

/** Ergebnis des Plausibilitätsabgleichs Profil-HFmax vs. gemessenes 10s-Maximum. */
export interface MaxHrPlausibilityReport {
  status: MaxHrPlausibilityStatus;
  profileMaxHrBpm?: number;
  measured10sMaxHrBpm?: number;
  /** Differenz = `measured10sMaxHrBpm - profileMaxHrBpm` in bpm. */
  diffBpm?: number;
  /** Prozentuale Differenz relativ zu `profileMaxHrBpm` (1 Nachkommastelle). */
  diffPercent?: number;
}

/** Einzelner Zonenbereich (z. B. bpm, Watt oder Pace in s/km). */
export interface ZoneBand {
  zone: number;
  code: string;
  labelDe: string;
  labelEn: string;
  minPercent: number;
  maxPercent: number | null;
  minValue: number;
  maxValue: number | null;
  unit: "bpm" | "W" | "secPerKm";
}

/** Ergebnis der Herzfrequenzzonen-Berechnung (Z1–Z5). */
export interface HeartRateZonesResult {
  anchorSource: HrZoneAnchorSource;
  anchorValueBpm?: number;
  lthrMeasuredAt?: string;
  plausibility: MaxHrPlausibilityReport;
  zones: ZoneBand[];
}

/** Quelle der berechneten Lauf-Tempozonen. */
export type RunPaceZoneSource =
  | "VDOT_CURRENT"
  | "VDOT_OUTDATED_WARNING"
  | "THRESHOLD_PACE"
  | "UNAVAILABLE";

/** Ergebnis der Lauf-Tempozonen-Berechnung (5 Bereiche). */
export interface RunPaceZonesResult {
  source: RunPaceZoneSource;
  vdot?: number;
  bestDistanceKey?: string;
  bestAchievedAt?: string;
  bestAgeDays?: number;
  isBestOutdated: boolean;
  thresholdPaceSecPerKm?: number;
  zones: ZoneBand[];
}

/** Ergebnis der Rad-Leistungszonen-Berechnung (Coggan Z1–Z7). */
export interface PowerZonesResult {
  available: boolean;
  ftpWatts?: number;
  ftpMeasuredAt?: string;
  zones: ZoneBand[];
}

/** Einzelner Bereich des 3-Zonen-Modells (LIT / MIT / HIT). */
export interface ThreeZoneBand {
  code: "LIT" | "MIT" | "HIT";
  labelDe: string;
  labelEn: string;
  hrRangeBpm?: { min: number; max: number | null };
  powerRangeW?: { min: number; max: number | null };
  runPaceRangeSecPerKm?: { slowSec: number | null; fastSec: number | null };
}

/**
 * Berechnet die prozentuale Verteilung der Werte in vordefinierten Zonen (z. B. HF oder Leistung).
 *
 * @param values - Messwerte (z. B. 1-Hz-Puls- oder Leistungsreihe).
 * @param zoneLimits - Aufsteigende Zonengrenzen (n Grenzen erzeugen n+1 Zonen).
 * @returns Prozentuale Verteilung je Zone (Summe = 100 % bei nicht-leerer Eingabe).
 */
export function calculateZoneDistribution(values: number[], zoneLimits: number[]): number[] {
  // zoneLimits = [140, 155, 170, 185] entspricht 5 Zonen (Z1..Z5)
  const distribution = new Array(zoneLimits.length + 1).fill(0);
  if (values.length === 0) return distribution;

  for (const v of values) {
    let placed = false;
    for (let i = 0; i < zoneLimits.length; i++) {
      if (v < zoneLimits[i]) {
        distribution[i]++;
        placed = true;
        break;
      }
    }
    if (!placed) {
      distribution[zoneLimits.length]++;
    }
  }

  // Prozentuale Normierung
  const total = values.length;
  for (let i = 0; i < distribution.length; i++) {
    distribution[i] = (distribution[i] / total) * 100;
  }
  return distribution;
}

/**
 * Vergleicht den im Profil hinterlegten Maximalpuls mit dem real gemessenen 10-Sekunden-Maximum.
 *
 * Formel:
 *   diffBpm = measured10sMaxHrBpm - profileMaxHrBpm
 *   diffPercent = (diffBpm / profileMaxHrBpm) * 100
 *
 * Warum: Vermeidet blinde Altersformeln (`220 - Alter`) und macht sichtbare Abweichungen
 * zwischen Profilangabe und realer Ausbelastung sofort transparent.
 */
export function evaluateMaxHrPlausibility(
  profileMaxHrBpm?: number,
  measured10sMaxHrBpm?: number
): MaxHrPlausibilityReport {
  const hasProfile = typeof profileMaxHrBpm === "number" && profileMaxHrBpm > 0;
  const hasMeasured = typeof measured10sMaxHrBpm === "number" && measured10sMaxHrBpm > 0;

  if (!hasProfile || !hasMeasured) {
    return {
      status: "INSUFFICIENT_DATA",
      profileMaxHrBpm: hasProfile ? Math.round(profileMaxHrBpm!) : undefined,
      measured10sMaxHrBpm: hasMeasured ? Math.round(measured10sMaxHrBpm!) : undefined,
    };
  }

  const prof = Math.round(profileMaxHrBpm!);
  const meas = Math.round(measured10sMaxHrBpm!);
  const diffBpm = meas - prof;
  const diffPercent = Number(((diffBpm / prof) * 100).toFixed(1));

  let status: MaxHrPlausibilityStatus = "PLAUSIBLE";
  if (diffBpm > 0) {
    // Im Training höherer 10s-Wert gemessen als im Profil eingetragen
    status = "MEASURED_HIGHER_THAN_PROFILE";
  } else if (Math.abs(diffPercent) >= 5.0) {
    // 10s-Trainingsmaximum liegt >= 5 % unter dem Profilwert
    status = "SIGNIFICANTLY_BELOW_PROFILE";
  }

  return {
    status,
    profileMaxHrBpm: prof,
    measured10sMaxHrBpm: meas,
    diffBpm,
    diffPercent,
  };
}

/**
 * Berechnet Herzfrequenzzonen (Z1–Z5) nach der zweistufigen ORBIT-Anker-Logik:
 * - Anker 1 (bevorzugt, wenn LTHR vorhanden):
 *   Z1 < 85 %, Z2 85–89 %, Z3 90–94 %, Z4 95–99 %, Z5 ≥ 100 % der LTHR.
 * - Anker 2 (Fallback ohne LTHR):
 *   Prozente vom hinterlegten Profil-HFmax bzw. gemessenen 10s-Maximum
 *   (Z1 50–59 %, Z2 60–69 %, Z3 70–79 %, Z4 80–89 %, Z5 ≥ 90 % HFmax).
 * - Niemals blindes `220 - Alter`.
 */
export function calculateHeartRateZones(params: {
  lthrBpm?: number;
  lthrMeasuredAt?: string;
  profileMaxHrBpm?: number;
  measured10sMaxHrBpm?: number;
  maxHrSource?: "PROFILE" | "MEASURED_10S";
}): HeartRateZonesResult {
  const plausibility = evaluateMaxHrPlausibility(
    params.profileMaxHrBpm,
    params.measured10sMaxHrBpm
  );

  // Anker 1: Schwellenpuls (LTHR) bevorzugt
  if (typeof params.lthrBpm === "number" && params.lthrBpm > 0) {
    const lthr = Math.round(params.lthrBpm);
    const z2Min = Math.round(lthr * 0.85);
    const z3Min = Math.round(lthr * 0.90);
    const z4Min = Math.round(lthr * 0.95);
    const z5Min = lthr;
    const ceiling =
      typeof params.profileMaxHrBpm === "number" && params.profileMaxHrBpm > lthr
        ? Math.round(params.profileMaxHrBpm)
        : typeof params.measured10sMaxHrBpm === "number" && params.measured10sMaxHrBpm > lthr
          ? Math.round(params.measured10sMaxHrBpm)
          : null;

    return {
      anchorSource: "MEASURED_THRESHOLD",
      anchorValueBpm: lthr,
      lthrMeasuredAt: params.lthrMeasuredAt,
      plausibility,
      zones: [
        { zone: 1, code: "Z1", labelDe: "Erholung", labelEn: "Recovery", minPercent: 0, maxPercent: 84, minValue: 0, maxValue: z2Min - 1, unit: "bpm" },
        { zone: 2, code: "Z2", labelDe: "Grundlage", labelEn: "Endurance", minPercent: 85, maxPercent: 89, minValue: z2Min, maxValue: z3Min - 1, unit: "bpm" },
        { zone: 3, code: "Z3", labelDe: "Tempo", labelEn: "Tempo", minPercent: 90, maxPercent: 94, minValue: z3Min, maxValue: z4Min - 1, unit: "bpm" },
        { zone: 4, code: "Z4", labelDe: "Schwelle", labelEn: "Threshold", minPercent: 95, maxPercent: 99, minValue: z4Min, maxValue: z5Min - 1, unit: "bpm" },
        { zone: 5, code: "Z5", labelDe: "VO₂max / Maximal", labelEn: "VO₂max / Peak", minPercent: 100, maxPercent: null, minValue: z5Min, maxValue: ceiling, unit: "bpm" },
      ],
    };
  }

  // Anker 2: Fallback über gemessenes 10s-Maximum oder Profil-HFmax
  const hasProfileMax = typeof params.profileMaxHrBpm === "number" && params.profileMaxHrBpm > 0;
  const has10sMax = typeof params.measured10sMaxHrBpm === "number" && params.measured10sMaxHrBpm > 0;

  let effectiveMaxHr: number | undefined;
  let source: HrZoneAnchorSource = "UNAVAILABLE";

  if (params.maxHrSource === "MEASURED_10S" && has10sMax) {
    effectiveMaxHr = Math.round(params.measured10sMaxHrBpm!);
    source = "DERIVED_MAX_HR_10S_LOWER_BOUND";
  } else if (hasProfileMax) {
    effectiveMaxHr = Math.round(params.profileMaxHrBpm!);
    source = "DERIVED_MAX_HR_PROFILE";
  } else if (has10sMax) {
    effectiveMaxHr = Math.round(params.measured10sMaxHrBpm!);
    source = "DERIVED_MAX_HR_10S_LOWER_BOUND";
  }

  if (!effectiveMaxHr) {
    return {
      anchorSource: "UNAVAILABLE",
      plausibility,
      zones: [],
    };
  }

  const z1Min = Math.round(effectiveMaxHr * 0.50);
  const z2Min = Math.round(effectiveMaxHr * 0.60);
  const z3Min = Math.round(effectiveMaxHr * 0.70);
  const z4Min = Math.round(effectiveMaxHr * 0.80);
  const z5Min = Math.round(effectiveMaxHr * 0.90);

  return {
    anchorSource: source,
    anchorValueBpm: effectiveMaxHr,
    plausibility,
    zones: [
      { zone: 1, code: "Z1", labelDe: "Erholung", labelEn: "Recovery", minPercent: 50, maxPercent: 59, minValue: z1Min, maxValue: z2Min - 1, unit: "bpm" },
      { zone: 2, code: "Z2", labelDe: "Grundlage", labelEn: "Endurance", minPercent: 60, maxPercent: 69, minValue: z2Min, maxValue: z3Min - 1, unit: "bpm" },
      { zone: 3, code: "Z3", labelDe: "Tempo", labelEn: "Tempo", minPercent: 70, maxPercent: 79, minValue: z3Min, maxValue: z4Min - 1, unit: "bpm" },
      { zone: 4, code: "Z4", labelDe: "Schwelle", labelEn: "Threshold", minPercent: 80, maxPercent: 89, minValue: z4Min, maxValue: z5Min - 1, unit: "bpm" },
      { zone: 5, code: "Z5", labelDe: "VO₂max / Maximal", labelEn: "VO₂max / Peak", minPercent: 90, maxPercent: 100, minValue: z5Min, maxValue: effectiveMaxHr, unit: "bpm" },
    ],
  };
}

/** Distanz-Mapping in Metern für unterstützte PR-Schlüssel. */
const PR_DISTANCE_METERS: Record<string, number> = {
  "400m": 400,
  "1km": 1000,
  "5km": 5000,
  "10km": 10000,
  "10mi": 16093.44,
  halfMarathon: 21097.5,
  marathon: 42195,
};

/**
 * Berechnet den Jack-Daniels-VDOT-Wert aus Distanz (m) und Zeit (Sekunden).
 *
 * Öffentliche Formel (Daniels & Gilbert 1979):
 *   t = timeSec / 60 (Minuten), v = distanceM / t (m/min)
 *   VO2(v) = -4.60 + 0.182258 * v + 0.000104 * v^2
 *   %VO2max(t) = 0.8 + 0.1894393 * exp(-0.012778 * t) + 0.2989558 * exp(-0.1932605 * t)
 *   VDOT = VO2(v) / %VO2max(t)
 */
export function calculateRunVdot(distanceM: number, timeSec: number): number {
  if (distanceM <= 0 || timeSec <= 0) return 0;
  const tMin = timeSec / 60.0;
  const vMPerMin = distanceM / tMin;
  const vo2 = -4.6 + 0.182258 * vMPerMin + 0.000104 * vMPerMin * vMPerMin;
  const pctMax =
    0.8 +
    0.1894393 * Math.exp(-0.012778 * tMin) +
    0.2989558 * Math.exp(-0.1932605 * tMin);
  if (pctMax <= 0 || vo2 <= 0) return 0;
  return Number((vo2 / pctMax).toFixed(1));
}

/**
 * Rechnet einen Ziel-Anteil von VDOT (`fraction`, z. B. 0.88 für Schwelle) in Pace (s/km) um.
 * Invertiert die quadratische Sauerstoffkosten-Gleichung nach Geschwindigkeit `v` (m/min).
 */
export function paceSecPerKmFromVdotFraction(vdot: number, fraction: number): number {
  const targetVo2 = vdot * fraction;
  const a = 0.000104;
  const b = 0.182258;
  const c = -(4.6 + targetVo2);
  const disc = b * b - 4 * a * c;
  if (disc <= 0) return 0;
  const vMPerMin = (-b + Math.sqrt(disc)) / (2 * a);
  if (vMPerMin <= 0) return 0;
  return Math.round(60000 / vMPerMin);
}

/**
 * Berechnet die 5 lückenlosen Lauf-Tempobereiche (Locker, Marathon, Schwelle, Intervall, Wiederholung)
 * aus der stärksten aktuellen aeroben Bestleistung (≤ 18 Monate, ≥ 5 km, Daniels-VDOT) oder aus dem
 * Schwellentempo.
 *
 * Fachliche Regeln (Phase 03 Block 3.1):
 * - Anaerob dominierte Kurzdistanzen (`1km`, `400m`) werden nicht für Daniels-VDOT herangezogen,
 *   da sie die aerobe VDOT systematisch überschätzen.
 * - Bei mehreren aktuellen aeroben PRs (`5km`, `10km`, `10mi`, `halfMarathon`, `marathon`) gewinnt
 *   die Bestleistung mit dem höchsten berechneten VDOT.
 * - Die 5 VDOT-Tempobänder schließen nahtlos aneinander an (keine toten Lücken bei 88–95 % / 100–105 %):
 *   `E: 59–74 %`, `M: 74–84 %`, `T: 84–94 %`, `I: 94–100 %`, `R: 100–112 %`.
 */
export function calculateRunPaceZones(params: {
  personalBests?: Record<string, { timeSec: number; achievedAt?: string }>;
  thresholdPaceSecPerKm?: number;
  referenceDateIso?: string;
}): RunPaceZonesResult {
  const refDate = params.referenceDateIso ? new Date(params.referenceDateIso) : new Date();
  // Ausschließlich aerobe Distanzen >= 5 km für belastbare Daniels-VDOT-Ableitung (kein 1km-Sonderfall)
  const aerobicKeys = ["5km", "10km", "10mi", "halfMarathon", "marathon"];

  let selectedFresh: { key: string; distM: number; timeSec: number; vdot: number; achievedAt?: string; ageDays?: number } | null = null;
  let selectedOutdated: { key: string; distM: number; timeSec: number; vdot: number; achievedAt?: string; ageDays: number } | null = null;

  if (params.personalBests) {
    for (const key of aerobicKeys) {
      const entry = params.personalBests[key];
      const distM = PR_DISTANCE_METERS[key];
      if (!entry || !distM || typeof entry.timeSec !== "number" || entry.timeSec <= 0) {
        continue;
      }
      const vdot = calculateRunVdot(distM, entry.timeSec);
      if (vdot <= 0) continue;

      let ageDays: number | undefined;
      if (entry.achievedAt) {
        const parsed = new Date(entry.achievedAt);
        if (!Number.isNaN(parsed.getTime())) {
          ageDays = Math.max(0, Math.floor((refDate.getTime() - parsed.getTime()) / (1000 * 60 * 60 * 24)));
        }
      }
      const isOutdated = typeof ageDays === "number" && ageDays > VDOT_MAX_BEST_AGE_DAYS;
      if (!isOutdated) {
        if (!selectedFresh || vdot > selectedFresh.vdot) {
          selectedFresh = { key, distM, timeSec: entry.timeSec, vdot, achievedAt: entry.achievedAt, ageDays };
        }
      } else if (!selectedOutdated || vdot > selectedOutdated.vdot) {
        selectedOutdated = { key, distM, timeSec: entry.timeSec, vdot, achievedAt: entry.achievedAt, ageDays: ageDays! };
      }
    }
  }

  // Hilfsfunktion: Erzeugt die 5 lückenlosen Daniels-Tempobereiche aus einem VDOT-Wert
  const buildFromVdot = (vdot: number): ZoneBand[] => [
    {
      zone: 1,
      code: "E",
      labelDe: "Locker",
      labelEn: "Easy",
      minPercent: 59,
      maxPercent: 74,
      minValue: paceSecPerKmFromVdotFraction(vdot, 0.74), // schnelleres Ende (niedrigere s/km)
      maxValue: paceSecPerKmFromVdotFraction(vdot, 0.59), // langsameres Ende (höhere s/km)
      unit: "secPerKm",
    },
    {
      zone: 2,
      code: "M",
      labelDe: "Marathon",
      labelEn: "Marathon",
      minPercent: 74,
      maxPercent: 84,
      minValue: paceSecPerKmFromVdotFraction(vdot, 0.84),
      maxValue: paceSecPerKmFromVdotFraction(vdot, 0.74),
      unit: "secPerKm",
    },
    {
      zone: 3,
      code: "T",
      labelDe: "Schwelle",
      labelEn: "Threshold",
      minPercent: 84,
      maxPercent: 94,
      minValue: paceSecPerKmFromVdotFraction(vdot, 0.94),
      maxValue: paceSecPerKmFromVdotFraction(vdot, 0.84),
      unit: "secPerKm",
    },
    {
      zone: 4,
      code: "I",
      labelDe: "Intervall",
      labelEn: "Interval",
      minPercent: 94,
      maxPercent: 100,
      minValue: paceSecPerKmFromVdotFraction(vdot, 1.0),
      maxValue: paceSecPerKmFromVdotFraction(vdot, 0.94),
      unit: "secPerKm",
    },
    {
      zone: 5,
      code: "R",
      labelDe: "Wiederholung",
      labelEn: "Repetition",
      minPercent: 100,
      maxPercent: 112,
      minValue: paceSecPerKmFromVdotFraction(vdot, 1.12),
      maxValue: paceSecPerKmFromVdotFraction(vdot, 1.0),
      unit: "secPerKm",
    },
  ];

  // 1. Aktuelle aerobe Bestleistung (≤ 18 Monate) -> VDOT-Berechnung
  if (selectedFresh) {
    return {
      source: "VDOT_CURRENT",
      vdot: selectedFresh.vdot,
      bestDistanceKey: selectedFresh.key,
      bestAchievedAt: selectedFresh.achievedAt,
      bestAgeDays: selectedFresh.ageDays,
      isBestOutdated: false,
      thresholdPaceSecPerKm: params.thresholdPaceSecPerKm,
      zones: buildFromVdot(selectedFresh.vdot),
    };
  }

  // 2. Schwellentempo als Fallback (lückenlose Bänder inkl. Warnhinweis bei veralteter PR)
  if (typeof params.thresholdPaceSecPerKm === "number" && params.thresholdPaceSecPerKm > 0) {
    const tPace = Math.round(params.thresholdPaceSecPerKm);
    const paceAtSpeedRatio = (ratio: number) => Math.round(tPace / ratio);
    return {
      source: "THRESHOLD_PACE",
      bestDistanceKey: selectedOutdated?.key,
      bestAchievedAt: selectedOutdated?.achievedAt,
      bestAgeDays: selectedOutdated?.ageDays,
      isBestOutdated: selectedOutdated !== null,
      thresholdPaceSecPerKm: tPace,
      zones: [
        { zone: 1, code: "E", labelDe: "Locker", labelEn: "Easy", minPercent: 72, maxPercent: 84, minValue: paceAtSpeedRatio(0.84), maxValue: paceAtSpeedRatio(0.72), unit: "secPerKm" },
        { zone: 2, code: "M", labelDe: "Marathon", labelEn: "Marathon", minPercent: 84, maxPercent: 94, minValue: paceAtSpeedRatio(0.94), maxValue: paceAtSpeedRatio(0.84), unit: "secPerKm" },
        { zone: 3, code: "T", labelDe: "Schwelle", labelEn: "Threshold", minPercent: 94, maxPercent: 102, minValue: paceAtSpeedRatio(1.02), maxValue: paceAtSpeedRatio(0.94), unit: "secPerKm" },
        { zone: 4, code: "I", labelDe: "Intervall", labelEn: "Interval", minPercent: 102, maxPercent: 112, minValue: paceAtSpeedRatio(1.12), maxValue: paceAtSpeedRatio(1.02), unit: "secPerKm" },
        { zone: 5, code: "R", labelDe: "Wiederholung", labelEn: "Repetition", minPercent: 112, maxPercent: 122, minValue: paceAtSpeedRatio(1.22), maxValue: paceAtSpeedRatio(1.12), unit: "secPerKm" },
      ],
    };
  }

  // 3. Nur veraltete aerobe Bestleistung (> 18 Monate) vorhanden -> VDOT mit deutlicher Alters-Warnung
  if (selectedOutdated) {
    return {
      source: "VDOT_OUTDATED_WARNING",
      vdot: selectedOutdated.vdot,
      bestDistanceKey: selectedOutdated.key,
      bestAchievedAt: selectedOutdated.achievedAt,
      bestAgeDays: selectedOutdated.ageDays,
      isBestOutdated: true,
      zones: buildFromVdot(selectedOutdated.vdot),
    };
  }

  return {
    source: "UNAVAILABLE",
    isBestOutdated: false,
    zones: [],
  };
}

/**
 * Berechnet die 7 Rad-Leistungszonen nach Coggan (Z1–Z7) aus der FTP in Watt.
 *
 * Bereiche:
 *   Z1 < 55 %, Z2 56–75 %, Z3 76–90 %, Z4 91–105 %, Z5 106–120 %, Z6 121–150 %, Z7 > 150 % FTP.
 */
export function calculatePowerZonesCoggan(
  ftpWatts?: number,
  ftpMeasuredAt?: string
): PowerZonesResult {
  if (typeof ftpWatts !== "number" || ftpWatts <= 0) {
    return { available: false, zones: [] };
  }
  const ftp = Math.round(ftpWatts);
  const z1Max = Math.round(ftp * 0.55);
  const z2Max = Math.round(ftp * 0.75);
  const z3Max = Math.round(ftp * 0.90);
  const z4Max = Math.round(ftp * 1.05);
  const z5Max = Math.round(ftp * 1.20);
  const z6Max = Math.round(ftp * 1.50);

  return {
    available: true,
    ftpWatts: ftp,
    ftpMeasuredAt,
    zones: [
      { zone: 1, code: "Z1", labelDe: "Aktive Erholung", labelEn: "Active Recovery", minPercent: 0, maxPercent: 55, minValue: 0, maxValue: z1Max, unit: "W" },
      { zone: 2, code: "Z2", labelDe: "Grundlage", labelEn: "Endurance", minPercent: 56, maxPercent: 75, minValue: z1Max + 1, maxValue: z2Max, unit: "W" },
      { zone: 3, code: "Z3", labelDe: "Tempo", labelEn: "Tempo", minPercent: 76, maxPercent: 90, minValue: z2Max + 1, maxValue: z3Max, unit: "W" },
      { zone: 4, code: "Z4", labelDe: "Schwelle", labelEn: "Lactate Threshold", minPercent: 91, maxPercent: 105, minValue: z3Max + 1, maxValue: z4Max, unit: "W" },
      { zone: 5, code: "Z5", labelDe: "VO₂max", labelEn: "VO₂max", minPercent: 106, maxPercent: 120, minValue: z4Max + 1, maxValue: z5Max, unit: "W" },
      { zone: 6, code: "Z6", labelDe: "Anaerobe Kapazität", labelEn: "Anaerobic Capacity", minPercent: 121, maxPercent: 150, minValue: z5Max + 1, maxValue: z6Max, unit: "W" },
      { zone: 7, code: "Z7", labelDe: "Neuromuskulär", labelEn: "Neuromuscular", minPercent: 151, maxPercent: null, minValue: z6Max + 1, maxValue: null, unit: "W" },
    ],
  };
}

/**
 * Leitet automatisch das polarisierte 3-Zonen-Modell (LIT / MIT / HIT nach Seiler)
 * aus den berechneten Herzfrequenz-, Lauf- und Leistungszonen ab:
 * - LIT (unter LT1): HF Z1–Z2 | Laufen Locker | Rad Z1–Z2
 * - MIT (LT1 bis LT2): HF Z3–Z4 | Laufen Marathon–Schwelle | Rad Z3–Z4
 * - HIT (über LT2): HF Z5 | Laufen Intervall–Wiederholung | Rad Z5–Z7
 */
export function deriveThreeZoneModel(params: {
  hrZones?: ZoneBand[];
  runPaceZones?: ZoneBand[];
  powerZones?: ZoneBand[];
}): ThreeZoneBand[] {
  const hr = params.hrZones && params.hrZones.length >= 5 ? params.hrZones : undefined;
  const run = params.runPaceZones && params.runPaceZones.length >= 5 ? params.runPaceZones : undefined;
  const pwr = params.powerZones && params.powerZones.length >= 7 ? params.powerZones : undefined;

  return [
    {
      code: "LIT",
      labelDe: "LIT · Niedrige Intensität (unter LT1)",
      labelEn: "LIT · Low Intensity (below LT1)",
      hrRangeBpm: hr ? { min: hr[0].minValue, max: hr[1].maxValue } : undefined,
      powerRangeW: pwr ? { min: pwr[0].minValue, max: pwr[1].maxValue } : undefined,
      runPaceRangeSecPerKm: run ? { slowSec: run[0].maxValue, fastSec: run[0].minValue } : undefined,
    },
    {
      code: "MIT",
      labelDe: "MIT · Mittlere Intensität (LT1–LT2)",
      labelEn: "MIT · Moderate Intensity (LT1–LT2)",
      hrRangeBpm: hr ? { min: hr[2].minValue, max: hr[3].maxValue } : undefined,
      powerRangeW: pwr ? { min: pwr[2].minValue, max: pwr[3].maxValue } : undefined,
      runPaceRangeSecPerKm: run ? { slowSec: run[1].maxValue, fastSec: run[2].minValue } : undefined,
    },
    {
      code: "HIT",
      labelDe: "HIT · Hohe Intensität (über LT2)",
      labelEn: "HIT · High Intensity (above LT2)",
      hrRangeBpm: hr ? { min: hr[4].minValue, max: hr[4].maxValue } : undefined,
      powerRangeW: pwr ? { min: pwr[4].minValue, max: pwr[6].maxValue } : undefined,
      runPaceRangeSecPerKm: run ? { slowSec: run[3].maxValue, fastSec: run[4].minValue } : undefined,
    },
  ];
}
