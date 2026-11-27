/**
 * @file trimpGapPr.test.ts
 * @description Automatisierte Unit-Tests für die kanonischen Phase-2.4-Berechnungen
 * (`TRIMPexp` auf 1-Hz-Rohdaten, `GAP` nach Minetti 2002 und automatische
 * Sliding-Window-PR-Erkennung mit Elapsed Time).
 */

import {
  calculateGapMinetti2002,
  calculateMinettiEnergyCost,
  calculatePersonalTrimpAnchor,
  calculateTrimpExpFrom1Hz,
  detectSlidingWindowPrs,
} from "../metrics/trimpGapPr";

describe("Phase 2.4: TRIMPexp, GAP (Minetti 2002) & Sliding-Window-PRs", () => {
  describe("calculatePersonalTrimpAnchor", () => {
    it("hält den Mindestanker von 40 ein, wenn Historie leer oder sehr klein ist", () => {
      expect(calculatePersonalTrimpAnchor([])).toBe(40);
      expect(calculatePersonalTrimpAnchor([12, 18, 25, 30])).toBe(40);
    });

    it("berechnet das 95. Perzentil historischer Tages-TRIMP-Werte exakt", () => {
      const history = Array.from({ length: 20 }, (_, i) => (i + 1) * 10); // 10..200
      // Position = 0.95 * 19 = 18.05 -> 190 + 0.05 * 10 = 190.5
      expect(calculatePersonalTrimpAnchor(history)).toBeCloseTo(190.5, 1);
    });
  });

  describe("calculateTrimpExpFrom1Hz", () => {
    it("liefert bei fehlendem Puls (NO_HR) strikt null und niemals Belastung 0", () => {
      const res = calculateTrimpExpFrom1Hz({
        heartRateStream: [null, null, null, 0, null],
        restingHrBpm: 50,
        maxHrBpm: 190,
        gender: "male",
      });

      expect(res.hrStatus).toBe("NO_HR");
      expect(res.rawTrimp).toBeNull();
      expect(res.normalizedLoad).toBeNull();
      expect(res.validHrSamples).toBe(0);
      expect(res.hasHrDropoutWarning).toBe(false);
    });

    it("skaliert harte Einheiten ehrlich über 100 (keine Deckelung bei 100)", () => {
      // 60 Minuten intensives Intervalltraining bei 175 bpm (HRr = 125/140 = 0.8929)
      const hardHr = new Array<number>(3600).fill(175);
      const res = calculateTrimpExpFrom1Hz({
        heartRateStream: hardHr,
        restingHrBpm: 50,
        maxHrBpm: 190,
        gender: "male",
        personalAnchorOverride: 100,
      });

      expect(res.hrStatus).toBe("COMPLETE");
      expect(res.rawTrimp).not.toBeNull();
      expect(res.normalizedLoad).not.toBeNull();
      expect(res.normalizedLoad!).toBeGreaterThan(150);
    });

    it("unterscheidet 1-Hz-Intervallverläufe ehrlich vom konstanten Durchschnittspuls", () => {
      // 30 Min locker (120 bpm) + 30 Min hart (180 bpm) vs. 60 Min konstant 150 bpm
      const intervalStream = [
        ...new Array<number>(1800).fill(120),
        ...new Array<number>(1800).fill(180),
      ];
      const steadyStream = new Array<number>(3600).fill(150);

      const resInterval = calculateTrimpExpFrom1Hz({
        heartRateStream: intervalStream,
        restingHrBpm: 50,
        maxHrBpm: 190,
        gender: "male",
      });
      const resSteady = calculateTrimpExpFrom1Hz({
        heartRateStream: steadyStream,
        restingHrBpm: 50,
        maxHrBpm: 190,
        gender: "male",
      });

      // Durch die konvexe Exponentialfunktion ist TRIMPexp bei Intervallen höher als beim Mittelwert
      expect(resInterval.rawTrimp!).toBeGreaterThan(resSteady.rawTrimp!);
    });

    it("meldet bei > 5 % fehlenden 1-Hz-Pulswerten eine Datenqualitäts-Warnung", () => {
      const stream = Array.from({ length: 100 }, (_, i) => (i < 10 ? null : 155));
      const res = calculateTrimpExpFrom1Hz({
        heartRateStream: stream,
        restingHrBpm: 50,
        maxHrBpm: 190,
        gender: "female",
      });

      expect(res.hrStatus).toBe("DROPOUT_WARNING");
      expect(res.hasHrDropoutWarning).toBe(true);
      expect(res.hrMissingPercent).toBe(10);
      expect(res.exponentK).toBe(1.67);
    });
  });

  describe("calculateGapMinetti2002", () => {
    it("berechnet C(0) = 3.6 exakt für flaches Gelände", () => {
      expect(calculateMinettiEnergyCost(0)).toBeCloseTo(3.6, 5);
      expect(calculateMinettiEnergyCost(0.1)).toBeGreaterThan(3.6);
      expect(calculateMinettiEnergyCost(-0.08)).toBeLessThan(3.6);
    });

    it("lässt GAP bei fehlendem Höhen-Stream strikt weg (null statt normale Pace)", () => {
      const speed = new Array<number>(600).fill(3.5);
      const noAltitude = new Array<null>(600).fill(null);

      const res = calculateGapMinetti2002({
        speedStreamMps: speed,
        altitudeStreamM: noAltitude,
      });

      expect(res).toBeNull();
    });

    it("bewertet Bergauflauf schneller als reale Pace (äquivalente Flachlauf-Pace)", () => {
      // 300 s mit konstant 3.0 m/s (5:33 /km) bei +8 % Steigung (+0.24 m pro Sekunde)
      const speed = new Array<number>(300).fill(3.0);
      const alt = Array.from({ length: 300 }, (_, i) => 100 + i * 0.24);

      const res = calculateGapMinetti2002({
        speedStreamMps: speed,
        altitudeStreamM: alt,
      });

      expect(res).not.toBeNull();
      expect(res!.avgRawPaceSecPerKm).toBeCloseTo(333.3, 0);
      // Bergauf-GAP muss deutlich schneller (kleinere s/km) sein als die reale Pace
      expect(res!.avgGapSecPerKm).toBeLessThan(260);
      expect(res!.avgGradePercent).toBeGreaterThan(7);
    });
  });

  describe("detectSlidingWindowPrs", () => {
    it("findet schnellste 400m und 1km über verstrichene Zeit inkl. Geräte-PR-Vergleich", () => {
      // 600 s Lauf: 0..200s locker (3.0 m/s), 200..450s schnell (4.5 m/s -> 1125 m in 250 s), Rest locker
      const speeds: number[] = [];
      for (let i = 0; i < 600; i++) {
        speeds.push(i >= 200 && i < 450 ? 4.5 : 3.0);
      }

      const prs = detectSlidingWindowPrs({
        speedStreamMps: speeds,
        deviceRecordsSec: { "400m": 92, "1km": 230 },
      });

      const pr400 = prs.find((p) => p.key === "400m");
      const pr1k = prs.find((p) => p.key === "1km");
      const pr5k = prs.find((p) => p.key === "5km");

      expect(pr400).toBeDefined();
      expect(pr400!.elapsedTimeSec).toBeCloseTo(400 / 4.5, 0); // ~88.9 s
      expect(pr400!.isFasterThanDevice).toBe(true);
      expect(pr400!.deltaVsDeviceSec!).toBeLessThan(0);

      expect(pr1k).toBeDefined();
      expect(pr1k!.elapsedTimeSec).toBeCloseTo(1000 / 4.5, 0); // ~222.2 s
      expect(pr1k!.isFasterThanDevice).toBe(true);

      // Gesamtdistanz ~2175 m -> 5 km darf nicht erfunden werden
      expect(pr5k).toBeUndefined();
    });
  });
});
