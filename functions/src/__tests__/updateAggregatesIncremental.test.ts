/**
 * @file __tests__/updateAggregatesIncremental.test.ts
 * @description Zähl- und Kosten-Tests für Block 2.1 (Phase 02):
 * Beweist mit 45 Tagen Historie, dass:
 * 1. ein heutiger Upload nur 1 `aggregates`-Write + 1 `dailyMetrics`-Write (statt ~90 Writes) auslöst,
 * 2. ein wiederholter Aufruf ohne Datenänderung 0 Writes (No-Op-Skip) erzeugt,
 * 3. ein reiner Titel-/Notiz-/RPE-Edit in `handleActivityWrittenEvent` 0 `dailyMetrics`-Writes auslöst,
 * 4. eine rückwirkende Änderung älter als 90 Tage sauber auf max. 90 Tage begrenzt bleibt.
 */

import * as admin from "firebase-admin";
import {
  MAX_INCREMENTAL_LOOKBACK_DAYS,
  handleActivityWrittenEvent,
  hasLoadRelevantActivityChange,
  updateAggregates,
} from "../metrics/activityTrigger";

/**
 * In-Memory-Firestore-Store mit Write-Zähler für deterministische Kosten-Tests.
 */
function createInMemoryFirestore() {
  const activities = new Map<string, Record<string, any>>();
  const aggregates = new Map<string, Record<string, any>>();
  const dailyMetrics = new Map<string, Record<string, any>>();

  const writeCounts = {
    aggregates: 0,
    dailyMetrics: 0,
    total: 0,
  };

  const makeDocRef = (col: "aggregates" | "dailyMetrics", id: string) => ({
    __col: col,
    id,
    get: async () => {
      const store = col === "aggregates" ? aggregates : dailyMetrics;
      const data = store.get(id);
      return {
        exists: data !== undefined,
        id,
        data: () => data,
      };
    },
    set: async (payload: Record<string, unknown>) => {
      const store = col === "aggregates" ? aggregates : dailyMetrics;
      store.set(id, { ...(store.get(id) || {}), ...payload });
      writeCounts[col]++;
      writeCounts.total++;
    },
  });

  const makeCollectionQuery = (
    store: Map<string, Record<string, any>>,
    colType?: "aggregates" | "dailyMetrics"
  ) => {
    const filters: Array<{ field: string; op: string; val: any }> = [];
    let orderDir: "asc" | "desc" | null = null;
    let limitNum: number | null = null;

    const query: any = {
      where(field: any, op: string, val: any) {
        const key = typeof field === "string" ? field : "__name__";
        filters.push({ field: key, op, val });
        return query;
      },
      orderBy(_field: any, dir: "asc" | "desc" = "asc") {
        orderDir = dir;
        return query;
      },
      limit(n: number) {
        limitNum = n;
        return query;
      },
      doc(id: string) {
        if (colType) return makeDocRef(colType, id);
        return {
          id,
          get: async () => ({ exists: false, data: () => undefined }),
        };
      },
      async get() {
        let entries = Array.from(store.entries()).filter(([id, data]) =>
          filters.every((f) => {
            const actual = f.field === "__name__" ? id : data[f.field];
            if (f.op === "==") return actual === f.val;
            if (f.op === ">=") return actual >= f.val;
            if (f.op === "<=") return actual <= f.val;
            if (f.op === "<") return actual < f.val;
            return true;
          })
        );
        if (orderDir === "desc") {
          entries.sort((a, b) => b[0].localeCompare(a[0]));
        } else if (orderDir === "asc") {
          entries.sort((a, b) => a[0].localeCompare(b[0]));
        }
        if (limitNum !== null) {
          entries = entries.slice(0, limitNum);
        }
        const docs = entries.map(([id, data]) => ({
          id,
          data: () => data,
        }));
        return { empty: docs.length === 0, docs };
      },
    };
    return query;
  };

  const db: any = {
    collection(name: string) {
      if (name === "activities") {
        return makeCollectionQuery(activities);
      }
      if (name === "users") {
        return {
          doc: () => ({
            collection: (sub: string) => {
              if (sub === "aggregates") return makeCollectionQuery(aggregates, "aggregates");
              if (sub === "dailyMetrics") return makeCollectionQuery(dailyMetrics, "dailyMetrics");
              return makeCollectionQuery(new Map());
            },
          }),
        };
      }
      return makeCollectionQuery(new Map());
    },
    batch() {
      const ops: Array<{ ref: any; payload: Record<string, unknown> }> = [];
      return {
        set(ref: any, payload: Record<string, unknown>) {
          ops.push({ ref, payload });
        },
        async commit() {
          for (const op of ops) {
            await op.ref.set(op.payload);
          }
        },
      };
    },
  };

  return { db, activities, aggregates, dailyMetrics, writeCounts };
}

function isoDaysAgo(baseIso: string, daysAgo: number): string {
  const dt = new Date(`${baseIso}T12:00:00Z`);
  dt.setUTCDate(dt.getUTCDate() - daysAgo);
  return dt.toISOString().split("T")[0];
}

describe("Block 2.1 — Inkrementelles updateAggregates & No-Op-Skip", () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("erzeugt bei 45 Tagen Historie für 1 heutigen Upload nur 1 Aggregate- + 1 dailyMetrics-Write (statt ~90 Writes) und 0 Writes bei No-Op", async () => {
    const store = createInMemoryFirestore();
    const today = "2026-12-28";
    const uid = "athlete_perf_1";

    // 45 Tage Historie (Tag -45 bis Tag -1) initial seeden
    for (let d = 45; d >= 1; d--) {
      const dateStr = isoDaysAgo(today, d);
      store.activities.set(`act_${d}`, {
        athleteId: uid,
        localDate: dateStr,
        metrics: { tss: 60 },
      });
    }

    const spy = jest.spyOn(admin, "firestore").mockReturnValue(store.db);
    Object.assign(spy, {
      FieldValue: { serverTimestamp: () => "TS" },
      FieldPath: { documentId: () => "__name__" },
    });

    // Initialer Voll-Rebuild erzeugt Basis-Historie
    const fullRes = await updateAggregates(uid, undefined, {
      fullRebuild: true,
      todayOverride: today,
    });
    expect(fullRes.daysProcessed).toBe(46);
    expect(fullRes.aggregatesWritten).toBe(46);
    expect(fullRes.dailyMetricsWritten).toBe(45);

    // Zähler zurücksetzen -> jetzt 1 neuen heutigen Upload simulieren
    store.writeCounts.aggregates = 0;
    store.writeCounts.dailyMetrics = 0;
    store.writeCounts.total = 0;

    store.activities.set("act_today", {
      athleteId: uid,
      localDate: today,
      metrics: { tss: 85 },
    });

    const incRes = await updateAggregates(uid, today, { todayOverride: today });
    expect(incRes.daysProcessed).toBe(1);
    expect(incRes.aggregatesWritten).toBe(1);
    expect(incRes.dailyMetricsWritten).toBe(1);
    expect(store.writeCounts.aggregates).toBe(1);
    // 1 Write für activitiesTss + max. 1 optionaler Health-Score-Refresh ausschließlich für heute (statt 91 Writes)
    expect(store.writeCounts.dailyMetrics).toBeLessThanOrEqual(2);

    // Wiederholter Aufruf ohne Änderung -> 0 Writes (strikt No-Op-frei)
    store.writeCounts.aggregates = 0;
    store.writeCounts.dailyMetrics = 0;
    store.writeCounts.total = 0;

    const noopRes = await updateAggregates(uid, today, { todayOverride: today });
    expect(noopRes.aggregatesWritten).toBe(0);
    expect(noopRes.dailyMetricsWritten).toBe(0);
    expect(store.writeCounts.total).toBe(0);
  });

  it("überspringt reine Titel-/Notiz-/RPE-Bearbeitungen komplett (0 dailyMetrics-Writes)", async () => {
    const store = createInMemoryFirestore();
    const spy = jest.spyOn(admin, "firestore").mockReturnValue(store.db);
    Object.assign(spy, {
      FieldValue: { serverTimestamp: () => "TS" },
      FieldPath: { documentId: () => "__name__" },
    });

    const beforeDoc = {
      athleteId: "athlete_1",
      localDate: "2026-12-28",
      sport: "RUN",
      title: "Morgenlauf",
      notes: "",
      rpe: 5,
      durationSec: 3600,
      distanceM: 12000,
      metricsVersion: "1",
      metrics: { tss: 72, quality: "COMPLETE" },
    };
    const afterDoc = {
      ...beforeDoc,
      title: "Morgenlauf am Main",
      notes: "Beine waren locker",
      rpe: 4,
    };

    expect(hasLoadRelevantActivityChange(beforeDoc, afterDoc)).toBe(false);

    const res = await handleActivityWrittenEvent({
      activityId: "act_edit_1",
      beforeData: beforeDoc,
      afterData: afterDoc,
      afterExists: true,
    });

    expect(res.skipped).toBe(true);
    expect(store.writeCounts.dailyMetrics).toBe(0);
    expect(store.writeCounts.aggregates).toBe(0);
  });

  it("deckelt rückwirkende inkrementelle Läufe auf maximal 90 Tage", async () => {
    const store = createInMemoryFirestore();
    const today = "2026-12-28";
    const veryOldDate = isoDaysAgo(today, 200);

    const spy = jest.spyOn(admin, "firestore").mockReturnValue(store.db);
    Object.assign(spy, {
      FieldValue: { serverTimestamp: () => "TS" },
      FieldPath: { documentId: () => "__name__" },
    });

    const res = await updateAggregates("athlete_old", veryOldDate, {
      todayOverride: today,
    });

    expect(res.daysProcessed).toBe(MAX_INCREMENTAL_LOOKBACK_DAYS + 1);
  });
});
