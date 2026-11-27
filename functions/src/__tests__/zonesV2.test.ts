/**
 * @file zonesV2.test.ts
 * @description Serverseitige Unit-Tests für die ORBIT V2.0.0 Phase 2.2
 * Leistungsdiagnostik- und Zonenformeln (`functions/src/metrics/zones.ts`).
 * Prüft LTHR vs. %HFmax-Fallback, 10s-Max-Plausibilität, Daniels-VDOT
 * (inkl. > 18 Monate Alters-Warnung), Coggan FTP Z1–Z7 und LIT/MIT/HIT.
 */

import {
  calculateHeartRateZones,
  calculatePowerZonesCoggan,
  calculateRunPaceZones,
  calculateRunVdot,
  deriveThreeZoneModel,
  evaluateMaxHrPlausibility,
} from "../metrics/zones";

describe("ORBIT V2.0.0 Phase 2.2 — Zonen & Leistungsdiagnostik (Server)", () => {
  it("berechnet Herzfrequenzzonen bevorzugt aus LTHR (<85%, 85-89%, 90-94%, 95-99%, >=100%)", () => {
    const res = calculateHeartRateZones({
      lthrBpm: 170,
      lthrMeasuredAt: "2026-10-18",
      profileMaxHrBpm: 192,
      measured10sMaxHrBpm: 188,
    });

    expect(res.anchorSource).toBe("MEASURED_THRESHOLD");
    expect(res.anchorValueBpm).toBe(170);
    expect(res.zones).toHaveLength(5);
    expect(res.zones[0].maxValue).toBe(144);
    expect(res.zones[1].minValue).toBe(145);
    expect(res.zones[1].maxValue).toBe(152);
    expect(res.zones[2].minValue).toBe(153);
    expect(res.zones[2].maxValue).toBe(161);
    expect(res.zones[3].minValue).toBe(162);
    expect(res.zones[3].maxValue).toBe(169);
    expect(res.zones[4].minValue).toBe(170);
    expect(res.zones[4].maxValue).toBe(192);
  });

  it("fällt ohne LTHR auf %HFmax zurück und erfindet ohne HFmax niemals 220 - Alter", () => {
    const profRes = calculateHeartRateZones({ profileMaxHrBpm: 190 });
    expect(profRes.anchorSource).toBe("DERIVED_MAX_HR_PROFILE");
    expect(profRes.zones).toHaveLength(5);
    expect(profRes.zones[0].minValue).toBe(95);
    expect(profRes.zones[4].minValue).toBe(171);

    const max10sRes = calculateHeartRateZones({
      measured10sMaxHrBpm: 186,
      maxHrSource: "MEASURED_10S",
    });
    expect(max10sRes.anchorSource).toBe("DERIVED_MAX_HR_10S_LOWER_BOUND");
    expect(max10sRes.anchorValueBpm).toBe(186);

    const noneRes = calculateHeartRateZones({});
    expect(noneRes.anchorSource).toBe("UNAVAILABLE");
    expect(noneRes.zones).toHaveLength(0);
  });

  it("prüft Plausibilität zwischen Profil-HFmax und gemessenem 10s-Maximum exakt", () => {
    const higher = evaluateMaxHrPlausibility(185, 191);
    expect(higher.status).toBe("MEASURED_HIGHER_THAN_PROFILE");
    expect(higher.diffBpm).toBe(6);
    expect(higher.diffPercent).toBe(3.2);

    const below = evaluateMaxHrPlausibility(200, 185);
    expect(below.status).toBe("SIGNIFICANTLY_BELOW_PROFILE");
    expect(below.diffBpm).toBe(-15);
    expect(below.diffPercent).toBe(-7.5);

    const ok = evaluateMaxHrPlausibility(192, 188);
    expect(ok.status).toBe("PLAUSIBLE");
    expect(ok.diffBpm).toBe(-4);
  });

  it("berechnet Daniels-VDOT-Tempozonen und markiert Bestleistungen > 18 Monate als veraltet", () => {
    const vdot10k40 = calculateRunVdot(10000, 2400);
    expect(vdot10k40).toBeGreaterThan(50);
    expect(vdot10k40).toBeLessThan(54);

    const fresh = calculateRunPaceZones({
      personalBests: {
        "10km": { timeSec: 2400, achievedAt: "2026-08-01" },
      },
      referenceDateIso: "2026-11-27T12:00:00Z",
    });
    expect(fresh.source).toBe("VDOT_CURRENT");
    expect(fresh.isBestOutdated).toBe(false);
    expect(fresh.zones).toHaveLength(5);

    const outdated = calculateRunPaceZones({
      personalBests: {
        "10km": { timeSec: 2400, achievedAt: "2024-01-01" },
      },
      referenceDateIso: "2026-11-27T12:00:00Z",
    });
    expect(outdated.source).toBe("VDOT_OUTDATED_WARNING");
    expect(outdated.isBestOutdated).toBe(true);
    expect(outdated.bestAgeDays).toBeGreaterThan(548);
  });

  it("berechnet Coggan Rad-Leistungszonen (Z1–Z7) und leitet LIT/MIT/HIT ab", () => {
    const hr = calculateHeartRateZones({ lthrBpm: 170, profileMaxHrBpm: 192 });
    const run = calculateRunPaceZones({ thresholdPaceSecPerKm: 250 });
    const pwr = calculatePowerZonesCoggan(300, "2026-10-20");

    expect(pwr.available).toBe(true);
    expect(pwr.zones).toHaveLength(7);
    expect(pwr.zones[0].maxValue).toBe(165);
    expect(pwr.zones[1].maxValue).toBe(225);
    expect(pwr.zones[3].maxValue).toBe(315);
    expect(pwr.zones[6].maxValue).toBeNull();

    const threeZone = deriveThreeZoneModel({
      hrZones: hr.zones,
      runPaceZones: run.zones,
      powerZones: pwr.zones,
    });
    expect(threeZone.map((z) => z.code)).toEqual(["LIT", "MIT", "HIT"]);
    expect(threeZone[0].powerRangeW?.max).toBe(225);
    expect(threeZone[1].powerRangeW?.min).toBe(226);
    expect(threeZone[2].powerRangeW?.min).toBe(316);
    expect(threeZone[2].hrRangeBpm?.min).toBe(170);
  });
});
