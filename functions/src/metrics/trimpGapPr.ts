/**
 * @file trimpGapPr.ts
 * @description Kanonische sportwissenschaftliche Berechnungen für ORBIT V2.0.0 Phase 2.4:
 * 1. Exponentieller Banister-TRIMP (`TRIMPexp`) auf realen 1-Hz-Herzfrequenz-Rohdaten
 *    mit persönlichem 95.-Perzentil-Anker (min. 40, NICHT bei 100 gedeckelt) sowie
 *    strikter `NO_HR`-Behandlung (niemals Belastung 0 vortäuschen).
 * 2. Grade-Adjusted Pace (`GAP`) nach Minetti et al. (2002) auf 1-Hz-Höhen- und
 *    Geschwindigkeits-Streams (bei fehlendem Höhen-Stream strikt `null`, niemals
 *    normale Pace als GAP ausgeben).
 * 3. Automatische PR-Erkennung per gleitendem Distanzfenster (verstrichene Zeit /
 *    Elapsed Time) für 400m, 1km, 5km, 10km, 10mi, Halbmarathon und Marathon inkl.
 *    ehrlichem Vergleich gegen hinterlegte Geräte-Bestzeiten.
 *
 * Hinweis zur Lizenz- & Methoden-Reinheit: Ausschließlich öffentlich publizierte
 * sportwissenschaftliche Formeln (Banister 1991, Minetti et al. 2002), komplett
 * eigenständig implementiert ohne GPL-Fremdcode.
 */

/** Geschlechtsspezifischer Banister-Exponent `k` für TRIMPexp. */
export type TrimpGender = "male" | "female" | "other";

/** Status der TRIMPexp-Berechnung. */
export type TrimpHrStatus = "COMPLETE" | "DROPOUT_WARNING" | "NO_HR";

/** Ergebnis der 1-Hz-TRIMPexp-Berechnung. */
export interface TrimpExpResult {
  /** Roh-TRIMP-Punkte (Summe über alle gültigen 1-Hz-Sekunden); `null` bei `NO_HR`. */
  rawTrimp: number | null;
  /** Persönlicher Anker = 95. Perzentil der täglichen TRIMP-Werte (mindestens 40). */
  personalAnchor: number;
  /**
   * Auf den persönlichen Anker skalierte ORBIT-Belastung (`(rawTrimp / anchor) * 100`).
   * Bewusst NICHT bei 100 gedeckelt (Werte > 100 kennzeichnen besonders harte Tage).
   * Bei fehlendem Puls (`NO_HR`) strikt `null` — niemals `0`.
   */
  normalizedLoad: number | null;
  /** Verwendeter Banister-Exponent (`1.92` männlich, `1.67` weiblich, `1.80` neutral). */
  exponentK: number;
  /** Anzahl gültiger 1-Hz-Herzfrequenz-Samples (> 0 bpm). */
  validHrSamples: number;
  /** Gesamtanzahl der betrachteten 1-Hz-Samples. */
  totalSamples: number;
  /** Anteil fehlender Herzfrequenz-Samples in Prozent (0..100). */
  hrMissingPercent: number;
  /** `true`, wenn > 5 % der 1-Hz-Herzfrequenzwerte fehlen (und Puls grundsätzlich vorhanden ist). */
  hasHrDropoutWarning: boolean;
  /** Klassifikation der Herzfrequenz-Verfügbarkeit. */
  hrStatus: TrimpHrStatus;
  /** Kennzeichnung der Datenquelle (`CALCULATED` = ORBIT berechnet). */
  source: "CALCULATED";
}

/** Ergebnis der Minetti-2002-GAP-Berechnung auf 1-Hz-Rohdaten. */
export interface GapMinettiResult {
  /** Mittlere steigungskorrigierte Pace in Sekunden pro Kilometer (s/km). */
  avgGapSecPerKm: number;
  /** Mittlere flachlauf-äquivalente Geschwindigkeit in m/s. */
  avgGapSpeedMps: number;
  /** Mittlere unkorrigierte Pace in s/km über dieselben gültigen 1-Hz-Punkte. */
  avgRawPaceSecPerKm: number;
  /** Mittlere Steigung in Prozent (z. B. `+2.4` für 2,4 % bergauf). */
  avgGradePercent: number;
  /** Anzahl der in die GAP-Berechnung eingeflossenen 1-Hz-Sekunden. */
  validSamples: number;
  /** 1-Hz-Zeitreihe der äquivalenten Flachlauf-Pace (s/km) oder `null` bei Stillstand. */
  gapPaceSeriesSecPerKm: (number | null)[];
  /** Kennzeichnung der Datenquelle (`CALCULATED` = ORBIT berechnet). */
  source: "CALCULATED";
}

/** Standard-Distanzdefinition für automatische Bestzeit-Erkennung. */
export interface PrDistanceSpec {
  /** Stabiler Schlüssel (z. B. `400m`, `1km`, `5km`, `10km`, `10mi`, `halfMarathon`, `marathon`). */
  key: string;
  /** Deutsche Bezeichnung. */
  labelDe: string;
  /** Englische Bezeichnung. */
  labelEn: string;
  /** Zieldistanz in Metern. */
  distanceM: number;
}

/** Automatisch erkannte Bestzeit im gleitenden Distanzfenster mit optionalem Geräte-Vergleich. */
export interface SlidingWindowPrResult {
  /** Distanzschlüssel (z. B. `5km`). */
  key: string;
  /** Deutsche Bezeichnung. */
  labelDe: string;
  /** Englische Bezeichnung. */
  labelEn: string;
  /** Zieldistanz in Metern. */
  distanceM: number;
  /** Schnellste verstrichene Zeit (Elapsed Time) innerhalb des Distanzfensters in Sekunden. */
  elapsedTimeSec: number;
  /** Start-Sekunde im 1-Hz-Stream. */
  startSec: number;
  /** End-Sekunde im 1-Hz-Stream. */
  endSec: number;
  /** Zugehörige Pace in s/km. */
  paceSecPerKm: number;
  /** Quelle der erkannten Bestzeit (`CALCULATED` = ORBIT berechnet). */
  source: "CALCULATED";
  /** Optional hinterlegte Geräte-Bestzeit zum ehrlichen Vergleich (in Sekunden). */
  deviceRecordSec?: number;
  /** Differenz zur Geräte-Bestzeit in Sekunden (negativ = ORBIT-Abschnitt schneller). */
  deltaVsDeviceSec?: number;
  /** `true`, wenn der erkannte Abschnitt schneller als die hinterlegte Geräte-Bestzeit ist. */
  isFasterThanDevice?: boolean;
}

/** Verbindliche Standard-Distanzen für die gleitende PR-Erkennung (Phase 2.4). */
export const STANDARD_PR_DISTANCES: readonly PrDistanceSpec[] = [
  { key: "400m", labelDe: "400 m", labelEn: "400 m", distanceM: 400 },
  { key: "1km", labelDe: "1 km", labelEn: "1 km", distanceM: 1000 },
  { key: "5km", labelDe: "5 km", labelEn: "5 km", distanceM: 5000 },
  { key: "10km", labelDe: "10 km", labelEn: "10 km", distanceM: 10000 },
  { key: "10mi", labelDe: "10 Meilen", labelEn: "10 Miles", distanceM: 16093.44 },
  { key: "halfMarathon", labelDe: "Halbmarathon", labelEn: "Half Marathon", distanceM: 21097.5 },
  { key: "marathon", labelDe: "Marathon", labelEn: "Marathon", distanceM: 42195 },
];

/**
 * Berechnet den persönlichen TRIMP-Anker als 95. Perzentil historischer Tages-TRIMP-Werte
 * mit fester Untergrenze von mindestens `40`.
 *
 * Formel: Sortiere alle positiven Tages-TRIMP-Werte aufsteigend, interpoliere linear an
 * Position `p = 0.95 * (n - 1)` und gib `max(40, P95)` zurück.
 *
 * @param historicalDailyTrimps - Liste historischer Tages-TRIMP-Rohwerte (> 0)
 * @param minAnchor - Mindestanker (Standard: 40)
 * @returns Persönlicher Referenz-Anker (>= 40)
 */
export function calculatePersonalTrimpAnchor(
  historicalDailyTrimps: readonly number[],
  minAnchor = 40
): number {
  const valid = historicalDailyTrimps
    .filter((v) => typeof v === "number" && Number.isFinite(v) && v > 0)
    .sort((a, b) => a - b);

  if (valid.length === 0) {
    return minAnchor;
  }

  const pos = 0.95 * (valid.length - 1);
  const lowerIdx = Math.floor(pos);
  const upperIdx = Math.ceil(pos);
  const fraction = pos - lowerIdx;
  const p95 =
    lowerIdx === upperIdx
      ? valid[lowerIdx]
      : valid[lowerIdx] + fraction * (valid[upperIdx] - valid[lowerIdx]);

  return Number(Math.max(minAnchor, p95).toFixed(2));
}

/**
 * Berechnet den exponentiellen Banister-TRIMP (`TRIMPexp`) auf realen 1-Hz-Herzfrequenz-Rohdaten.
 *
 * Formel je gültiger Sekunde `i` (Δt = `sampleRateSec / 60` Minuten):
 * - Herzfrequenzreserve: `HRr_i = clamp((HR_i - HR_rest) / (HR_max - HR_rest), 0, 1)`
 * - Gewichtung nach Banister (1991): `k = 1.92` (männlich), `1.67` (weiblich), `1.80` (neutral)
 * - Sekunden-Beitrag: `ΔTRIMP_i = Δt * HRr_i * 0.64 * exp(k * HRr_i)`
 * - Normierung auf persönlichen 95.-Perzentil-Anker (min. 40), **OHNE** Obergrenze bei 100.
 *
 * Daten-Integritätsregel: Liegt kein einziger gültiger Herzfrequenzwert vor (`NO_HR`),
 * wird strikt `rawTrimp = null` und `normalizedLoad = null` zurückgegeben (niemals `0`).
 *
 * @param params - 1-Hz-HF-Stream, Ruhe-HF, Max-HF, Geschlecht, optionaler Anker/Historie
 * @returns Vollständiges TRIMPexp-Ergebnis inkl. Datenqualitäts-Flags
 */
export function calculateTrimpExpFrom1Hz(params: {
  heartRateStream: readonly (number | null | undefined)[];
  restingHrBpm: number;
  maxHrBpm: number;
  gender?: TrimpGender;
  sampleRateSec?: number;
  historicalDailyTrimps?: readonly number[];
  personalAnchorOverride?: number;
}): TrimpExpResult {
  const {
    heartRateStream,
    restingHrBpm,
    maxHrBpm,
    gender = "other",
    sampleRateSec = 1,
    historicalDailyTrimps = [],
    personalAnchorOverride,
  } = params;

  const exponentK = gender === "male" ? 1.92 : gender === "female" ? 1.67 : 1.8;
  const personalAnchor =
    typeof personalAnchorOverride === "number" &&
    Number.isFinite(personalAnchorOverride) &&
    personalAnchorOverride > 0
      ? Number(Math.max(40, personalAnchorOverride).toFixed(2))
      : calculatePersonalTrimpAnchor(historicalDailyTrimps, 40);

  const totalSamples = heartRateStream.length;
  let validHrSamples = 0;
  let rawTrimpSum = 0;

  const hrSpan = Math.max(1, maxHrBpm - restingHrBpm);
  const dtMin = Math.max(0.1, sampleRateSec) / 60.0;

  // Jede einzelne 1-Hz-Sekunde separat integrieren (niemals Durchschnitts-HF verwenden!)
  for (let i = 0; i < totalSamples; i++) {
    const hr = heartRateStream[i];
    if (typeof hr === "number" && Number.isFinite(hr) && hr > 0) {
      validHrSamples++;
      const hrr = Math.min(1, Math.max(0, (hr - restingHrBpm) / hrSpan));
      rawTrimpSum += dtMin * hrr * 0.64 * Math.exp(exponentK * hrr);
    }
  }

  // Ehrliche NO_HR-Behandlung: Ohne Pulsdaten niemals eine 0-Belastung vortäuschen
  if (totalSamples === 0 || validHrSamples === 0) {
    return {
      rawTrimp: null,
      personalAnchor,
      normalizedLoad: null,
      exponentK,
      validHrSamples: 0,
      totalSamples,
      hrMissingPercent: 100,
      hasHrDropoutWarning: false,
      hrStatus: "NO_HR",
      source: "CALCULATED",
    };
  }

  const missingSamples = totalSamples - validHrSamples;
  const hrMissingPercent = Number(((missingSamples / totalSamples) * 100).toFixed(1));
  const hasHrDropoutWarning = hrMissingPercent > 5.0;
  const hrStatus: TrimpHrStatus = hasHrDropoutWarning ? "DROPOUT_WARNING" : "COMPLETE";

  const rawTrimp = Number(rawTrimpSum.toFixed(2));
  // Bewusst NICHT bei 100 gedeckelt: harte Wettkampf-/Intervalltage dürfen > 100 erreichen
  const normalizedLoad = Number(((rawTrimp / personalAnchor) * 100).toFixed(1));

  return {
    rawTrimp,
    personalAnchor,
    normalizedLoad,
    exponentK,
    validHrSamples,
    totalSamples,
    hrMissingPercent,
    hasHrDropoutWarning,
    hrStatus,
    source: "CALCULATED",
  };
}

/**
 * Berechnet den metabolischen Energieaufwand des Laufens nach Minetti et al. (2002)
 * in J/(kg·m) als Polynom 5. Grades der Steigung `i` (begrenzt auf [-0.45, +0.45]).
 *
 * Formel:
 * `C(i) = 155.4 * i^5 - 30.4 * i^4 - 43.3 * i^3 + 46.3 * i^2 + 19.5 * i + 3.6`
 *
 * @param grade - Steigung als Dezimalzahl (z. B. `0.05` für +5 % bergauf, `-0.05` für -5 % bergab)
 * @returns Energieaufwand in J/(kg·m), Flachlauf-Referenz `C(0) = 3.6`
 */
export function calculateMinettiEnergyCost(grade: number): number {
  const i = Math.min(0.45, Math.max(-0.45, grade));
  const i2 = i * i;
  const i3 = i2 * i;
  const i4 = i3 * i;
  const i5 = i4 * i;
  const cost = 155.4 * i5 - 30.4 * i4 - 43.3 * i3 + 46.3 * i2 + 19.5 * i + 3.6;
  // Physiologische Untergrenze zur Sicherheit gegen numerische Artefakte bei extremen Gefällen
  return Math.max(1.5, cost);
}

/**
 * Berechnet die Grade-Adjusted Pace (`GAP`) nach Minetti et al. (2002) aus echten
 * 1-Hz-Höhen- und Geschwindigkeits-Streams.
 *
 * Ablauf:
 * 1. Prüft, ob ausreichend echte Höhendaten vorhanden sind. Fehlt der Höhen-Stream
 *    (oder < 2 gültige Höhenpunkte), wird strikt `null` zurückgegeben — niemals wird
 *    normale Pace stillschweigend als GAP ausgegeben!
 * 2. Glättet die Steigung über ein kleines zentriertes Fenster (±5 s), um barometrisches
 *    bzw. GPS-Höhenrauschen im 1-Hz-Signal zu dämpfen.
 * 3. Skaliert jede aktive Laufsekunde (`speed >= 0.8 m/s`) mit `C(i) / 3.6` auf die
 *    äquivalente Flachlauf-Geschwindigkeit `v_GAP`.
 *
 * @param params - 1-Hz-Geschwindigkeits- und Höhen-Streams
 * @returns GAP-Analyseergebnis oder `null` bei fehlenden Höhen-/Geschwindigkeitsdaten
 */
export function calculateGapMinetti2002(params: {
  speedStreamMps: readonly (number | null | undefined)[];
  altitudeStreamM: readonly (number | null | undefined)[];
  sampleRateSec?: number;
  smoothingHalfWindowSec?: number;
}): GapMinettiResult | null {
  const {
    speedStreamMps,
    altitudeStreamM,
    sampleRateSec = 1,
    smoothingHalfWindowSec = 5,
  } = params;

  const n = Math.min(speedStreamMps.length, altitudeStreamM.length);
  if (n < 2) return null;

  // Prüfen, ob überhaupt ein echter Höhen-Stream existiert (mind. 2 gültige Höhenwerte)
  let validAltCount = 0;
  for (let idx = 0; idx < n; idx++) {
    const a = altitudeStreamM[idx];
    if (typeof a === "number" && Number.isFinite(a)) {
      validAltCount++;
    }
  }
  if (validAltCount < 2) {
    return null;
  }

  // Kumulative Distanzreihe aus 1-Hz-Geschwindigkeit aufbauen
  const cumDist: number[] = new Array<number>(n).fill(0);
  for (let idx = 1; idx < n; idx++) {
    const s = speedStreamMps[idx];
    const step =
      typeof s === "number" && Number.isFinite(s) && s > 0 ? s * sampleRateSec : 0;
    cumDist[idx] = cumDist[idx - 1] + step;
  }

  const flatCost = 3.6;
  const gapPaceSeriesSecPerKm: (number | null)[] = new Array<number | null>(n).fill(null);

  let rawSpeedSum = 0;
  let gapSpeedSum = 0;
  let gradeSum = 0;
  let validSamples = 0;

  for (let idx = 0; idx < n; idx++) {
    const speed = speedStreamMps[idx];
    const altNow = altitudeStreamM[idx];
    if (
      typeof speed !== "number" ||
      !Number.isFinite(speed) ||
      speed < 0.8 ||
      typeof altNow !== "number" ||
      !Number.isFinite(altNow)
    ) {
      continue;
    }

    // Zentriertes Fenster zur stabilen Steigungsbestimmung (Δh / Δd)
    const startIdx = Math.max(0, idx - smoothingHalfWindowSec);
    const endIdx = Math.min(n - 1, idx + smoothingHalfWindowSec);
    const altStart = altitudeStreamM[startIdx];
    const altEnd = altitudeStreamM[endIdx];
    const deltaDist = cumDist[endIdx] - cumDist[startIdx];

    let grade = 0;
    if (
      typeof altStart === "number" &&
      Number.isFinite(altStart) &&
      typeof altEnd === "number" &&
      Number.isFinite(altEnd) &&
      deltaDist >= 5.0
    ) {
      grade = (altEnd - altStart) / deltaDist;
    }

    const energyCost = calculateMinettiEnergyCost(grade);
    const gapSpeed = speed * (energyCost / flatCost);

    if (gapSpeed > 0.5) {
      gapPaceSeriesSecPerKm[idx] = Number((1000 / gapSpeed).toFixed(1));
      rawSpeedSum += speed;
      gapSpeedSum += gapSpeed;
      gradeSum += grade;
      validSamples++;
    }
  }

  if (validSamples === 0 || gapSpeedSum <= 0 || rawSpeedSum <= 0) {
    return null;
  }

  const avgGapSpeedMps = gapSpeedSum / validSamples;
  const avgRawSpeedMps = rawSpeedSum / validSamples;
  const avgGapSecPerKm = Number((1000 / avgGapSpeedMps).toFixed(1));
  const avgRawPaceSecPerKm = Number((1000 / avgRawSpeedMps).toFixed(1));
  const avgGradePercent = Number(((gradeSum / validSamples) * 100).toFixed(2));

  return {
    avgGapSecPerKm,
    avgGapSpeedMps: Number(avgGapSpeedMps.toFixed(3)),
    avgRawPaceSecPerKm,
    avgGradePercent,
    validSamples,
    gapPaceSeriesSecPerKm,
    source: "CALCULATED",
  };
}

/**
 * Erkennt automatische Bestleistungen (PRs) über ein gleitendes Distanzfenster auf
 * 1-Hz-Rohdaten und misst konsequent die **verstrichene Zeit (Elapsed Time)** im Fenster.
 *
 * Algorithmus (O(N) Two-Pointer Sliding Window je Zieldistanz):
 * - Nutzt kumulative Distanz `D[i]` und zugehörige verstrichene Zeit `T[i]` (in Sekunden).
 * - Sobald `D[right] - D[left] >= targetDistanceM`, wird der exakte Durchgangszeitpunkt
 *   am Fensterende linear interpoliert und das Minimum über alle gültigen Fenster bestimmt.
 * - Vergleicht jede gefundene Bestzeit ehrlich mit optional hinterlegten Geräte-Bestzeiten.
 *
 * @param params - Zeitreihe (`timeSec`), kumulative Distanz (`cumulativeDistanceM`) oder
 *                 Geschwindigkeit (`speedStreamMps`) sowie optionale Geräte-Bestzeiten
 * @returns Liste aller in dieser Einheit erreichten Standard-Distanz-Bestzeiten
 */
export function detectSlidingWindowPrs(params: {
  timeStreamSec?: readonly number[];
  cumulativeDistanceM?: readonly number[];
  speedStreamMps?: readonly (number | null | undefined)[];
  sampleRateSec?: number;
  deviceRecordsSec?: Readonly<Record<string, number>>;
  distances?: readonly PrDistanceSpec[];
}): SlidingWindowPrResult[] {
  const {
    timeStreamSec,
    cumulativeDistanceM,
    speedStreamMps,
    sampleRateSec = 1,
    deviceRecordsSec = {},
    distances = STANDARD_PR_DISTANCES,
  } = params;

  // Kumulative Distanzreihe sicherstellen
  let dist: number[];
  if (cumulativeDistanceM && cumulativeDistanceM.length >= 2) {
    dist = [...cumulativeDistanceM];
  } else if (speedStreamMps && speedStreamMps.length >= 2) {
    dist = new Array<number>(speedStreamMps.length).fill(0);
    for (let i = 1; i < speedStreamMps.length; i++) {
      const s = speedStreamMps[i];
      const dt =
        timeStreamSec && i < timeStreamSec.length
          ? Math.max(0, timeStreamSec[i] - timeStreamSec[i - 1])
          : sampleRateSec;
      const step = typeof s === "number" && Number.isFinite(s) && s > 0 ? s * dt : 0;
      dist[i] = dist[i - 1] + step;
    }
  } else {
    return [];
  }

  const n = dist.length;
  if (n < 2) return [];

  const time: number[] =
    timeStreamSec && timeStreamSec.length === n
      ? [...timeStreamSec]
      : Array.from({ length: n }, (_, i) => i * sampleRateSec);

  const totalDist = dist[n - 1] - dist[0];
  const results: SlidingWindowPrResult[] = [];

  for (const spec of distances) {
    if (totalDist < spec.distanceM) continue;

    let bestElapsedSec = Number.POSITIVE_INFINITY;
    let bestStartSec = 0;
    let bestEndSec = 0;

    let right = 0;
    for (let left = 0; left < n - 1; left++) {
      const targetDist = dist[left] + spec.distanceM;
      while (right < n && dist[right] < targetDist) {
        right++;
      }
      if (right >= n) break;

      // Exakte lineare Interpolation der Durchgangszeit zwischen (right - 1) und right
      let endTime = time[right];
      if (right > left && dist[right] > dist[right - 1]) {
        const segDist = dist[right] - dist[right - 1];
        const needed = targetDist - dist[right - 1];
        const ratio = Math.min(1, Math.max(0, needed / segDist));
        endTime = time[right - 1] + ratio * (time[right] - time[right - 1]);
      }

      const elapsed = endTime - time[left];
      if (elapsed > 0 && elapsed < bestElapsedSec) {
        bestElapsedSec = elapsed;
        bestStartSec = time[left];
        bestEndSec = endTime;
      }
    }

    if (Number.isFinite(bestElapsedSec) && bestElapsedSec > 0) {
      const roundedElapsed = Number(bestElapsedSec.toFixed(1));
      const paceSecPerKm = Number(((roundedElapsed / spec.distanceM) * 1000).toFixed(1));
      const deviceSec = deviceRecordsSec[spec.key];
      const hasDevice = typeof deviceSec === "number" && Number.isFinite(deviceSec) && deviceSec > 0;

      results.push({
        key: spec.key,
        labelDe: spec.labelDe,
        labelEn: spec.labelEn,
        distanceM: spec.distanceM,
        elapsedTimeSec: roundedElapsed,
        startSec: Math.round(bestStartSec),
        endSec: Math.round(bestEndSec),
        paceSecPerKm,
        source: "CALCULATED",
        ...(hasDevice
          ? {
              deviceRecordSec: deviceSec,
              deltaVsDeviceSec: Number((roundedElapsed - deviceSec).toFixed(1)),
              isFasterThanDevice: roundedElapsed < deviceSec,
            }
          : {}),
      });
    }
  }

  return results;
}
