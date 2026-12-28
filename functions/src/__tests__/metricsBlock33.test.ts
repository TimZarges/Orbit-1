/**
 * @file __tests__/metricsBlock33.test.ts
 * @description Unit-Tests für Block 3.3 (Phase 03):
 * 1. Korrekter Banister-TSB-Zeitversatz (`TSB_heute = CTL_gestern - ATL_gestern`, kein Off-by-one).
 * 2. `NO_HR`-Tag verfälscht CTL/ATL nicht als 0-Ruhetag (`loadStatus: "NO_HR_MISSING"`).
 * 3. 100 % Parität zwischen Coach-Form-Ampel (`determineFormStatus`) und Athleten-`FormCalculator` (`TSB / CTL`).
 * 4. Pausen-`null`-Ausschluss bei Watt (`extractActivePowerSamples` + `calculatePowerMetrics`).
 * 5. Korrekter `bestWatt`-PR-Wert (`resolvePeakPowerWatt` nutzt Peak/MMP statt NP).
 */

import * as admin from "firebase-admin";
import {
  resolvePeakPowerWatt,
  updateAggregates,
} from "../metrics/activityTrigger";
import { determineFormStatus } from "../coach/dashboard";
import { extractActivePowerSamples } from "../import/activityParser";
import { calculatePowerMetrics } from "../metrics/power";

describe("Block 3.3 — TSB-Off-by-one, Coach-Ampel, Watt-Pausen & PR-Push-Bug", () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("berechnet TSB_heute = CTL_gestern - ATL_gestern (kein Off-by-one) und hält CTL/ATL an NO_HR-Tagen neutral", async () => {
    const activities = new Map<string, Record<string, any>>();
    const aggregates = new Map<string, Record<string, any>>();
    const dailyMetrics = new Map<string, Record<string, any>>();

    // Tag 1 (2026-12-26): 100 TSS -> Vortages-Seed 0/0 => TSB_Tag1 = 0
    activities.set("a1", { athleteId: "u1", localDate: "2026-12-26", metrics: { tss: 100 } });
    // Tag 2 (2026-12-27): 0 TSS -> TSB_Tag2 = CTL_Tag1 - ATL_Tag1 (muss negativ sein!)
    // Tag 3 (2026-12-28): Reale Einheit ohne Puls (NO_HR) -> darf CTL/ATL nicht abklingen lassen!
    activities.set("a3", {
      athleteId: "u1",
      localDate: "2026-12-28",
      metrics: { tss: null, loadUnavailableReason: "NO_HR" },
      dataQuality: { hasHeartRate: false, hrStatus: "NO_HR" },
    });

    const makeQuery = (store: Map<string, Record<string, any>>, col?: "agg" | "dm") => {
      const filters: Array<{ field: string; op: string; val: any }> = [];
      const q: any = {
        where(f: any, op: string, val: any) {
          filters.push({ field: typeof f === "string" ? f : "__name__", op, val });
          return q;
        },
        orderBy() { return q; },
        limit() { return q; },
        doc(id: string) {
          return {
            id,
            get: async () => ({ exists: store.has(id), id, data: () => store.get(id) }),
            set: async (payload: Record<string, unknown>) => {
              store.set(id, { ...(store.get(id) || {}), ...payload });
            },
          };
        },
        async get() {
          const docs = Array.from(store.entries())
            .filter(([id, data]) =>
              filters.every((fl) => {
                const v = fl.field === "__name__" ? id : data[fl.field];
                if (fl.op === "==") return v === fl.val;
                if (fl.op === ">=") return v >= fl.val;
                if (fl.op === "<=") return v <= fl.val;
                if (fl.op === "<") return v < fl.val;
                return true;
              })
            )
            .map(([id, data]) => ({ id, data: () => data }));
          return { empty: docs.length === 0, docs };
        },
      };
      return col ? q : q;
    };

    const fakeDb: any = {
      collection(name: string) {
        if (name === "activities") return makeQuery(activities);
        return {
          doc: () => ({
            collection: (sub: string) =>
              sub === "aggregates"
                ? makeQuery(aggregates, "agg")
                : makeQuery(dailyMetrics, "dm"),
          }),
        };
      },
      batch() {
        const ops: Array<{ ref: any; payload: any }> = [];
        return {
          set(ref: any, payload: any) { ops.push({ ref, payload }); },
          async commit() {
            for (const o of ops) await o.ref.set(o.payload);
          },
        };
      },
    };

    const spy = jest.spyOn(admin, "firestore").mockReturnValue(fakeDb);
    Object.assign(spy, {
      FieldValue: { serverTimestamp: () => "TS" },
      FieldPath: { documentId: () => "__name__" },
    });

    await updateAggregates("u1", undefined, {
      fullRebuild: true,
      todayOverride: "2026-12-28",
    });

    const d1 = aggregates.get("2026-12-26")!;
    const d2 = aggregates.get("2026-12-27")!;
    const d3 = aggregates.get("2026-12-28")!;

    // Tag 1 startet mit CTL_gestern = 0, ATL_gestern = 0 -> TSB = 0 (kein Off-by-one!)
    expect(d1.tsb).toBe(0);
    expect(d1.ctl).toBeGreaterThan(0);
    expect(d1.atl).toBeGreaterThan(d1.ctl);

    // Tag 2 hat TSB = CTL_Tag1 - ATL_Tag1 (negativ!)
    expect(d2.tsb).toBeCloseTo(Number((d1.ctl - d1.atl).toFixed(1)), 0);
    expect(d2.tsb).toBeLessThan(0);

    // Tag 3 (NO_HR-only): CTL & ATL bleiben neutral auf Tag-2-Stand, loadStatus == "NO_HR_MISSING", dailyLoad == null
    expect(d3.loadStatus).toBe("NO_HR_MISSING");
    expect(d3.dailyLoad).toBeNull();
    expect(d3.ctl).toBe(d2.ctl);
    expect(d3.atl).toBe(d2.atl);
    // Und kein fälschlicher 0-Write in dailyMetrics für den NO_HR-Tag
    expect(dailyMetrics.get("2026-12-28")).toBeUndefined();
  });

  it("gleicht Coach-Form-Ampel exakt an FormCalculator (TSB / CTL) an", () => {
    // CTL < 10 -> building
    expect(determineFormStatus(9.5, 5)).toBe("building");
    // TSB/CTL = -16 / 50 = -0.32 < -0.30 -> caution (veryTired)
    expect(determineFormStatus(50, -16)).toBe("caution");
    // TSB/CTL = -10 / 50 = -0.20 (-0.30 .. -0.10) -> wellLoaded
    expect(determineFormStatus(50, -10)).toBe("wellLoaded");
    // TSB/CTL = 0 / 50 = 0.00 (-0.10 .. +0.15) -> optimal (balanced)
    expect(determineFormStatus(50, 0)).toBe("optimal");
    // TSB/CTL = +10 / 50 = +0.20 > +0.15 -> fresh
    expect(determineFormStatus(50, 10)).toBe("fresh");
  });

  it("klammert Pausen-nulls aus Leistungs-Durchschnitten aus, behält echte 0-W-Messpunkte aber bei", () => {
    // 60 s bei 200 W + 60 s Pause (null) -> Durchschnitt & NP müssen 200 W bleiben (nicht 100 W!)
    const streamWithPause: (number | null)[] = [
      ...Array(60).fill(200),
      ...Array(60).fill(null),
    ];
    const active = extractActivePowerSamples(streamWithPause);
    expect(active).toHaveLength(60);
    const pm = calculatePowerMetrics(active, 250);
    expect(pm.avgPower).toBe(200);
    expect(pm.np).toBe(200);

    // Echte 0-W-Rollphase (Zahl 0, nicht null) bleibt enthalten
    const activeWithCoasting = extractActivePowerSamples([200, 0, null, 200]);
    expect(activeWithCoasting).toEqual([200, 0, 200]);
  });

  it("liefert für bestWatt echte Peak-/Intervall-Leistung statt Normalized Power (NP)", () => {
    // Wenn MMP-5min vorhanden -> 5-Minuten-Intervall-Bestwert
    expect(
      resolvePeakPowerWatt({
        metrics: { np: 240, mmp: { "300": 315, "60": 420 } },
        summary: { maxPowerW: 780 },
      })
    ).toBe(315);

    // Ohne MMP -> summary.maxPowerW (niemals np!)
    expect(
      resolvePeakPowerWatt({
        metrics: { np: 240 },
        summary: { maxPowerW: 690 },
      })
    ).toBe(690);

    // Nur NP ohne Peak/MMP -> undefined (NP wird nicht als Peak-PR verkauft)
    expect(resolvePeakPowerWatt({ metrics: { np: 240 } })).toBeUndefined();
  });
});
