/**
 * @file dataQuality.test.ts
 * @description Automatisierte Unit- und Integrations-Tests für die Datenqualitäts-Prüfung
 * im Aktivitäts-Parser (ORBIT V2.0.0 Phase 2.1): Bewegungszeit vs. Gesamtzeit,
 * 1-Hz-Puls-Lücken (> 5 % Warnung), Markierung „ohne Puls“ (niemals Belastung 0)
 * sowie eindeutige Quellen-Kennzeichnung (`DEVICE` vs. `CALCULATED`).
 */

import * as admin from "firebase-admin";
import { evaluateActivityDataQuality } from "../import/dataQuality";
import { parseActivityAndSave, parseActivityBuffer } from "../import/activityParser";

describe("Activity Data Quality (ORBIT V2.0.0 Phase 2.1)", () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("trennt Bewegungszeit und Gesamtzeit und berechnet Pausenzeit korrekt", () => {
    const hrStream = Array.from({ length: 100 }, () => 145);
    const dq = evaluateActivityDataQuality({
      movingTimeSec: 3420,
      elapsedTimeSec: 3600,
      heartRateStream: hrStream,
      metricSources: {
        avgHr: "DEVICE",
        orbitLoad: "CALCULATED",
      },
    });

    expect(dq.movingTimeSec).toBe(3420);
    expect(dq.elapsedTimeSec).toBe(3600);
    expect(dq.pausedTimeSec).toBe(180);
    expect(dq.hasHeartRate).toBe(true);
    expect(dq.hrMissingPercent).toBe(0);
    expect(dq.hasHrDropoutWarning).toBe(false);
    expect(dq.hrStatus).toBe("COMPLETE");
    expect(dq.metricSources.avgHr).toBe("DEVICE");
    expect(dq.metricSources.orbitLoad).toBe("CALCULATED");
  });

  it("löst ab > 5 % Puls-Lücken in der 1-Hz-Reihe hasHrDropoutWarning aus (<= 5 % noch OK)", () => {
    // Genau 5 % fehlend -> noch keine Warnung
    const hr5PercentMissing: (number | null)[] = [
      ...Array.from({ length: 95 }, () => 150),
      ...Array.from({ length: 5 }, () => null),
    ];
    const dqOk = evaluateActivityDataQuality({
      movingTimeSec: 100,
      elapsedTimeSec: 100,
      heartRateStream: hr5PercentMissing,
    });
    expect(dqOk.hrMissingPercent).toBe(5);
    expect(dqOk.hasHrDropoutWarning).toBe(false);
    expect(dqOk.hrStatus).toBe("COMPLETE");

    // 6 % fehlend -> klare Warnung (> 5 %)
    const hr6PercentMissing: (number | null)[] = [
      ...Array.from({ length: 94 }, () => 150),
      ...Array.from({ length: 6 }, () => null),
    ];
    const dqWarn = evaluateActivityDataQuality({
      movingTimeSec: 100,
      elapsedTimeSec: 100,
      heartRateStream: hr6PercentMissing,
    });
    expect(dqWarn.hrMissingPercent).toBe(6);
    expect(dqWarn.validHrSamples).toBe(94);
    expect(dqWarn.missingHrSamples).toBe(6);
    expect(dqWarn.hasHeartRate).toBe(true);
    expect(dqWarn.hasHrDropoutWarning).toBe(true);
    expect(dqWarn.hrStatus).toBe("DROPOUT_WARNING");
  });

  it("markiert komplett fehlende Pulsreihen eindeutig als NO_HR (ohne Puls)", () => {
    const dqEmpty = evaluateActivityDataQuality({
      movingTimeSec: 1800,
      elapsedTimeSec: 1800,
      heartRateStream: [null, null, 0, null],
    });

    expect(dqEmpty.hasHeartRate).toBe(false);
    expect(dqEmpty.validHrSamples).toBe(0);
    expect(dqEmpty.hrMissingPercent).toBe(100);
    expect(dqEmpty.hasHrDropoutWarning).toBe(false);
    expect(dqEmpty.hrStatus).toBe("NO_HR");
  });

  it("markiert eine Einheit ohne Puls im Parser als NO_HR und schreibt niemals Belastung 0", async () => {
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
            where: jest.fn(() => ({
              where: jest.fn(() => ({
                limit: jest.fn(() => ({
                  get: jest.fn(async () => ({ empty: true, docs: [] })),
                })),
              })),
            })),
            doc: jest.fn((id: string) => ({
              set: jest.fn(async (data: any) => {
                storedActivities[id] = { ...(storedActivities[id] || {}), ...data };
              }),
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

    // GPX ohne Herzfrequenz und ohne Power (Sportart OTHER)
    const gpxNoHr = `<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1">
  <trk>
    <name>Abendspaziergang ohne Pulsgurt</name>
    <type>Other</type>
    <trkseg>
      <trkpt lat="50.1100" lon="8.6800"><ele>100</ele><time>2026-11-20T18:00:00Z</time></trkpt>
      <trkpt lat="50.1120" lon="8.6820"><ele>102</ele><time>2026-11-20T18:10:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>`;

    await parseActivityAndSave("u_nohr", "act_nohr_1", Buffer.from(gpxNoHr, "utf-8"), "GPX_UPLOAD", "walk.gpx");
    const saved = storedActivities["act_nohr_1"];

    expect(saved.dataQuality.hasHeartRate).toBe(false);
    expect(saved.dataQuality.hrStatus).toBe("NO_HR");
    expect(saved.metrics.hrStatus).toBe("NO_HR");
    expect(saved.metrics.loadUnavailableReason).toBe("NO_HR");
    expect(saved.metrics.tss).toBeUndefined();
    expect(saved.summary.orbitLoad).toBeUndefined();
  });

  it("erkennt Bewegungszeit < Gesamtzeit und Puls-Lücken > 5 % in TCX-Dateien", async () => {
    const tcxWithPauseAndDropouts = `<?xml version="1.0" encoding="UTF-8"?>
<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
  <Activities>
    <Activity Sport="Running">
      <Id>2026-11-20T08:00:00.000Z</Id>
      <Lap StartTime="2026-11-20T08:00:00.000Z">
        <TotalTimeSeconds>40.0</TotalTimeSeconds>
        <DistanceMeters>200.0</DistanceMeters>
        <Track>
          <Trackpoint><Time>2026-11-20T08:00:00.000Z</Time><HeartRateBpm><Value>145</Value></HeartRateBpm></Trackpoint>
          <Trackpoint><Time>2026-11-20T08:00:01.000Z</Time><HeartRateBpm><Value>146</Value></HeartRateBpm></Trackpoint>
          <Trackpoint><Time>2026-11-20T08:01:00.000Z</Time><HeartRateBpm><Value>152</Value></HeartRateBpm></Trackpoint>
        </Track>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>`;

    const parsed = await parseActivityBuffer(Buffer.from(tcxWithPauseAndDropouts, "utf-8"), "pause.tcx");

    expect(parsed.movingTimeSec).toBe(40);
    expect(parsed.elapsedTimeSec).toBe(60);
    expect(parsed.dataQuality.pausedTimeSec).toBe(20);
    expect(parsed.dataQuality.hasHeartRate).toBe(true);
    expect(parsed.dataQuality.hasHrDropoutWarning).toBe(true);
    expect(parsed.dataQuality.hrStatus).toBe("DROPOUT_WARNING");
  });
});
