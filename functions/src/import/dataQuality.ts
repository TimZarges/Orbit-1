/**
 * @file dataQuality.ts
 * @description Ehrliche, nachvollziehbare Datenqualitäts-Prüfung für importierte
 * Aktivitäten (.fit, .tcx, .gpx) in ORBIT Version 2.0.0 (Phase 2.1).
 * Trennt Bewegungszeit von verstrichener Gesamtzeit, zählt 1-Hz-Puls-Lücken
 * (Warnung ab > 5 %), markiert Einheiten ohne Puls explizit als `NO_HR`
 * (niemals als Belastung 0) und dokumentiert je Kennzahl die Datenquelle
 * (`DEVICE` vs. `CALCULATED`).
 */

/** Eindeutige Quellen-Kennzeichnung für Aktivitäts-Kennzahlen. */
export type MetricSourceType = "DEVICE" | "CALCULATED";

/** Eindeutiger Puls-Status einer Aktivität. */
export type ActivityHrStatus = "COMPLETE" | "DROPOUT_WARNING" | "NO_HR";

/** Quellen-Zuordnung je einzelner Aktivitäts-Kennzahl. */
export interface ActivityMetricSources {
  avgHr?: MetricSourceType;
  maxHr?: MetricSourceType;
  avgPowerW?: MetricSourceType;
  maxPowerW?: MetricSourceType;
  elevationGainM?: MetricSourceType;
  avgPaceSecPerKm?: MetricSourceType;
  orbitLoad?: MetricSourceType;
  normalizedPowerW?: MetricSourceType;
  intensityFactor?: MetricSourceType;
}

/** Vollständige Datenqualitäts-Bewertung einer importierten Trainingseinheit. */
export interface ActivityDataQuality {
  /** Reine Bewegungszeit in Sekunden (FIT: totalTimerTime). */
  movingTimeSec: number;
  /** Verstrichene Gesamtzeit inkl. Pausen in Sekunden (FIT: totalElapsedTime). */
  elapsedTimeSec: number;
  /** Pausenzeit in Sekunden (`max(0, elapsedTimeSec - movingTimeSec)`). */
  pausedTimeSec: number;
  /** Gesamtzahl der betrachteten 1-Hz-Zeitpunkte. */
  totalSamples: number;
  /** Anzahl gültiger 1-Hz-Pulswerte (> 0 bpm). */
  validHrSamples: number;
  /** Anzahl fehlender oder ungültiger 1-Hz-Pulswerte. */
  missingHrSamples: number;
  /** Prozentualer Anteil fehlender Pulswerte (0.0 bis 100.0, 1 Nachkommastelle). */
  hrMissingPercent: number;
  /** `true`, wenn mindestens ein gültiger Pulswert aufgezeichnet wurde. */
  hasHeartRate: boolean;
  /** `true`, wenn Pulsdaten vorliegen, aber > 5 % der 1-Hz-Reihe fehlen. */
  hasHrDropoutWarning: boolean;
  /** Eindeutiger Puls-Status (`COMPLETE`, `DROPOUT_WARNING` oder `NO_HR`). */
  hrStatus: ActivityHrStatus;
  /** Eindeutige Quellen-Kennzeichnung je Kennzahl (`DEVICE` vs. `CALCULATED`). */
  metricSources: ActivityMetricSources;
}

/** Schwellenwert in Prozent, ab dem eine Puls-Lücken-Warnung ausgelöst wird. */
export const HR_DROPOUT_WARNING_THRESHOLD_PERCENT = 5.0;

/**
 * Bewertet die Datenqualität einer Aktivität anhand von Bewegungszeit, Gesamtzeit,
 * 1-Hz-Herzfrequenz-Zeitreihe und bekannten Geräte-/Berechnungsquellen.
 *
 * Warum: Garantiert sportwissenschaftliche Ehrlichkeit (AGENTS.md Abschnitt 8.3):
 * - Klare Trennung zwischen `movingTimeSec` und `elapsedTimeSec`.
 * - Zählung von Puls-Lücken in der 1-Hz-Reihe mit Warnung ab > 5 %.
 * - Einheiten komplett ohne Puls werden eindeutig als `NO_HR` markiert.
 *
 * @param params - Eingabeparameter der Aktivitäts-Auswertung.
 * @returns Vollständige, serialisierbare {@link ActivityDataQuality}-Struktur.
 */
export function evaluateActivityDataQuality(params: {
  movingTimeSec: number;
  elapsedTimeSec: number;
  heartRateStream: (number | null)[];
  metricSources?: ActivityMetricSources;
}): ActivityDataQuality {
  // 1. Bewegungszeit, Gesamtzeit und Pausenzeit konsistent normalisieren
  const safeMoving = Math.max(0, Math.round(params.movingTimeSec || 0));
  const safeElapsed = Math.max(safeMoving, Math.round(params.elapsedTimeSec || safeMoving));
  const pausedTimeSec = Math.max(0, safeElapsed - safeMoving);

  // 2. 1-Hz-Pulsreihe auf gültige Werte (> 0 bpm) und Lücken auswerten
  const hrStream = Array.isArray(params.heartRateStream) ? params.heartRateStream : [];
  const totalSamples = hrStream.length;
  let validHrSamples = 0;

  for (const hr of hrStream) {
    if (typeof hr === "number" && Number.isFinite(hr) && hr > 0) {
      validHrSamples++;
    }
  }

  const missingHrSamples = Math.max(0, totalSamples - validHrSamples);
  const hasHeartRate = validHrSamples > 0;

  // Prozentualen Lückenanteil bestimmen (bei fehlender Reihe = 100 %)
  const hrMissingPercent =
    totalSamples > 0
      ? Number(((missingHrSamples / totalSamples) * 100).toFixed(1))
      : 100.0;

  // Warnung ab > 5 % fehlender Pulswerte bei grundsätzlich vorhandener Pulsreihe
  const hasHrDropoutWarning =
    hasHeartRate && hrMissingPercent > HR_DROPOUT_WARNING_THRESHOLD_PERCENT;

  // Eindeutigen Puls-Status ableiten
  let hrStatus: ActivityHrStatus;
  if (!hasHeartRate) {
    hrStatus = "NO_HR";
  } else if (hasHrDropoutWarning) {
    hrStatus = "DROPOUT_WARNING";
  } else {
    hrStatus = "COMPLETE";
  }

  // 3. Quellen-Map ohne undefined-Werte bereinigen
  const cleanSources: ActivityMetricSources = {};
  if (params.metricSources) {
    for (const [key, val] of Object.entries(params.metricSources)) {
      if (val === "DEVICE" || val === "CALCULATED") {
        (cleanSources as Record<string, MetricSourceType>)[key] = val;
      }
    }
  }

  return {
    movingTimeSec: safeMoving,
    elapsedTimeSec: safeElapsed,
    pausedTimeSec,
    totalSamples,
    validHrSamples,
    missingHrSamples,
    hrMissingPercent,
    hasHeartRate,
    hasHrDropoutWarning,
    hrStatus,
    metricSources: cleanSources,
  };
}
