/**
 * @file bulkImportAndHistorySync.test.ts
 * @description Automatisierte Backend-Tests für ORBIT V2.0.0 Phase 2.3:
 * 1. Bulk-Upload (`processSingleBulkActivityFile`, `computeActivityFileHash`):
 *    SHA-256-Duplikat-Erkennung, Datenqualitäts-Rückgabe (`NO_HR`), Fehlervalidierung.
 * 2. History Garmin Sync (`buildHistoricalBackfillWindows`, `executeGarminHistorySync`):
 *    30-Tage-Fenster-Aufteilung (bis 365 Tage), Emulator-Simulation und HTTP-429-Rate-Limit-Schutz.
 */

import * as admin from "firebase-admin";
import axios from "axios";
import {
  computeActivityFileHash,
  processSingleBulkActivityFile,
} from "../import/bulkImport";
import {
  buildHistoricalBackfillWindows,
  executeGarminHistorySync,
} from "../import/garmin/backfill";

describe("ORBIT V2.0.0 Phase 2.3 — Bulk-Upload & History Garmin Sync", () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("verarbeitet eine Bulk-Datei mit dataQuality (NO_HR) und erkennt identische Datei als Duplikat", async () => {
    const storedActivities: Record<string, any> = {};

    jest.spyOn(admin, "storage").mockReturnValue({
      bucket: jest.fn(() => ({
        file: jest.fn(() => ({
          save: jest.fn(async () => undefined),
        })),
      })),
    } as any);

    jest.spyOn(admin, "firestore").mockReturnValue({
      collection: jest.fn((colName: string) => {
        if (colName === "activities") {
          return {
            where: jest.fn((f1: string, _op1: string, v1: any) => ({
              where: jest.fn((f2: string, _op2: string, v2: any) => ({
                limit: jest.fn(() => ({
                  get: jest.fn(async () => {
                    const match = Object.entries(storedActivities).find(
                      ([, d]) => d[f1] === v1 && d[f2] === v2
                    );
                    if (!match) return { empty: true, docs: [] };
                    return {
                      empty: false,
                      docs: [{ id: match[0], data: () => match[1] }],
                    };
                  }),
                })),
              })),
            })),
            doc: jest.fn((id: string) => ({
              set: jest.fn(async (data: any) => {
                storedActivities[id] = { ...(storedActivities[id] || {}), ...data };
              }),
              get: jest.fn(async () => ({
                exists: Boolean(storedActivities[id]),
                data: () => storedActivities[id],
              })),
            })),
          };
        }
        return {
          doc: jest.fn(() => ({
            get: jest.fn().mockResolvedValue({ exists: false, data: () => ({}) }),
          })),
        };
      }),
    } as any);

    const gpxNoHr = `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1">
  <trk>
    <name>Historischer Lauf ohne Puls</name>
    <type>Other</type>
    <trkseg>
      <trkpt lat="50.11" lon="8.68"><ele>100</ele><time>2026-07-01T08:00:00Z</time></trkpt>
      <trkpt lat="50.12" lon="8.69"><ele>105</ele><time>2026-07-01T08:20:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>`;
    const buf = Buffer.from(gpxNoHr, "utf-8");

    const first = await processSingleBulkActivityFile("u_bulk", "hist_01.gpx", buf, undefined, "job_1");
    expect(first.isDuplicate).toBe(false);
    expect(first.fileHash).toBe(computeActivityFileHash(buf));
    expect(first.dataQuality?.hrStatus).toBe("NO_HR");
    expect(first.dataQuality?.hasHeartRate).toBe(false);

    // Zweiter Upload derselben Datei -> sofort als Duplikat erkannt
    const second = await processSingleBulkActivityFile("u_bulk", "hist_01_copy.gpx", buf, undefined, "job_1");
    expect(second.isDuplicate).toBe(true);
    expect(second.activityId).toBe(first.activityId);

    // Ungültige Dateiendung & leere Datei werden sauber abgelehnt
    await expect(
      processSingleBulkActivityFile("u_bulk", "notes.txt", Buffer.from("hello"))
    ).rejects.toThrow(/Nicht unterstütztes Dateiformat/);
    await expect(
      processSingleBulkActivityFile("u_bulk", "empty.fit", Buffer.alloc(0))
    ).rejects.toThrow(/Datei ist leer/);
  });

  it("teilt 180 und 365 Tage strikt in API-konforme <=30-Tage-Fenster auf", () => {
    const nowSec = 1795000000;
    const w180 = buildHistoricalBackfillWindows(nowSec, 180);
    expect(w180).toHaveLength(6);
    expect(w180.every((w) => w.days <= 30)).toBe(true);

    const w365 = buildHistoricalBackfillWindows(nowSec, 365);
    expect(w365).toHaveLength(13);
    expect(w365.reduce((sum, w) => sum + w.days, 0)).toBe(365);
    expect(w365.every((w) => w.days <= 30)).toBe(true);
  });

  it("simuliert History Garmin Sync im lokalen Emulator und protokolliert Status in Firestore", async () => {
    const statusWrites: any[] = [];
    jest.spyOn(admin, "firestore").mockReturnValue({
      collection: jest.fn(() => ({
        doc: jest.fn(() => ({
          collection: jest.fn(() => ({
            doc: jest.fn(() => ({
              set: jest.fn(async (data: any) => {
                statusWrites.push(data);
              }),
            })),
          })),
        })),
      })),
    } as any);

    const res = await executeGarminHistorySync("u_emu", 180, undefined, {
      simulateInEmulator: true,
      nowSec: 1795000000,
    });

    expect(res.success).toBe(true);
    expect(res.simulated).toBe(true);
    expect(res.state).toBe("SIMULATED_COMPLETED");
    expect(res.totalWindows).toBe(6);
    expect(res.completedWindows).toBe(6);
    expect(statusWrites).toHaveLength(1);
    expect(statusWrites[0].backfill.state).toBe("SIMULATED_COMPLETED");
  });

  it("pausiert History Garmin Sync bei HTTP 429 Rate-Limit sauber (RATE_LIMITED)", async () => {
    const statusWrites: any[] = [];
    jest.spyOn(admin, "firestore").mockReturnValue({
      collection: jest.fn(() => ({
        doc: jest.fn(() => ({
          collection: jest.fn((sub: string) => ({
            doc: jest.fn(() => ({
              get: jest.fn(async () => ({
                exists: sub === "private",
                data: () => ({
                  garmin: { oauthToken: "tok", oauthTokenSecret: "sec" },
                }),
              })),
              set: jest.fn(async (data: any) => {
                statusWrites.push(data);
              }),
            })),
          })),
        })),
      })),
    } as any);

    jest.spyOn(axios, "get").mockRejectedValue({
      response: { status: 429, data: "Rate limit exceeded" },
    });

    const prevEmu = process.env.FUNCTIONS_EMULATOR;
    delete process.env.FUNCTIONS_EMULATOR;
    try {
      const res = await executeGarminHistorySync(
        "u_live_mock",
        60,
        { key: "ck", secret: "cs" },
        { delayMs: 0, simulateInEmulator: false }
      );
      expect(res.rateLimited).toBe(true);
      expect(res.state).toBe("RATE_LIMITED");
      expect(res.totalWindows).toBe(2);
      expect(statusWrites[statusWrites.length - 1].backfill.state).toBe("RATE_LIMITED");
    } finally {
      if (prevEmu !== undefined) process.env.FUNCTIONS_EMULATOR = prevEmu;
    }
  });
});
