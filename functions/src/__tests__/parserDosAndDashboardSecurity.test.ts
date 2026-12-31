/**
 * @file __tests__/parserDosAndDashboardSecurity.test.ts
 * @description Sicherheits- und DoS-Negativtests für Block 1.4 (Phase 01):
 * - Gzip-Bomben-Abwehr (`maxOutputLength`-Cap in `parseActivityBuffer`)
 * - XXE- und Billion-Laughs-Abwehr in TCX/GPX (`DOCTYPE`/`ENTITY` + `processEntities: false`)
 * - 1-Hz-Stream-Obergrenze (`MAX_STREAM_DURATION_SEC` = 48 Stunden)
 * - Granulare Berechtigungsprüfung in `syncCoachDashboardAthlete` (`activities` / `calendar`)
 */

import * as zlib from "zlib";
import * as admin from "firebase-admin";
import {
  MAX_DECOMPRESSED_ACTIVITY_BYTES,
  MAX_STREAM_DURATION_SEC,
  expandStreamsTo,
  initStreams,
  parseActivityBuffer,
} from "../import/activityParser";
import { syncCoachDashboardAthlete } from "../coach/dashboard";

describe("Block 1.4 — Parser-DoS-Schutz (Gzip-Bombe, XXE/Billion-Laughs, 48h-Stream-Limit)", () => {
  it("lehnt eine Gzip-Bombe (> 50 MiB dekomprimiert) sauber ab, statt OOM auszulösen", async () => {
    // 52 MiB Null-Bytes lassen sich per Gzip auf wenige Kilobyte komprimieren (klassische Gzip-Bombe)
    const bombRaw = Buffer.alloc(MAX_DECOMPRESSED_ACTIVITY_BYTES + 2 * 1024 * 1024, 0x41);
    const bombGz = zlib.gzipSync(bombRaw, { level: zlib.constants.Z_BEST_COMPRESSION });
    expect(bombGz.length).toBeLessThan(200 * 1024);

    await expect(parseActivityBuffer(bombGz, "bomb.gpx.gz")).rejects.toThrow(
      /überschreitet das Limit/i
    );
  });

  it("lehnt XXE-/Billion-Laughs-Payloads (DOCTYPE/ENTITY) in GPX-Dateien ab", async () => {
    const xxeGpx = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE gpx [
  <!ENTITY lol "lol">
  <!ENTITY lol2 "&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;&lol;">
  <!ENTITY xxe SYSTEM "file:///etc/passwd">
]>
<gpx version="1.1">
  <trk>
    <name>&xxe;&lol2;</name>
    <trkseg>
      <trkpt lat="50.0" lon="8.0"><time>2026-10-14T10:00:00Z</time></trkpt>
    </trkseg>
  </trk>
</gpx>`;

    await expect(parseActivityBuffer(Buffer.from(xxeGpx, "utf-8"), "evil.gpx")).rejects.toThrow(
      /Unsichere XML-Deklaration/i
    );
  });

  it("lehnt XXE-/Billion-Laughs-Payloads (DOCTYPE/ENTITY) in TCX-Dateien ab", async () => {
    const xxeTcx = `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE TrainingCenterDatabase [
  <!ENTITY xxe SYSTEM "http://169.254.169.254/latest/meta-data/">
]>
<TrainingCenterDatabase>
  <Activities>
    <Activity Sport="Running">
      <Id>2026-10-14T10:00:00Z</Id>
      <Lap StartTime="2026-10-14T10:00:00Z">
        <TotalTimeSeconds>60</TotalTimeSeconds>
        <DistanceMeters>200</DistanceMeters>
      </Lap>
    </Activity>
  </Activities>
</TrainingCenterDatabase>`;

    await expect(parseActivityBuffer(Buffer.from(xxeTcx, "utf-8"), "evil.tcx")).rejects.toThrow(
      /Unsichere XML-Deklaration/i
    );
  });

  it("begrenzt 1-Hz-Streams strikt auf maximal 48 Stunden (172.800 Sekunden)", () => {
    const streams = initStreams(999_999);
    expect(streams.length).toBe(MAX_STREAM_DURATION_SEC);

    // Manipulierter Offset weit jenseits von 48 Stunden wird gekappt
    expandStreamsTo(streams, MAX_STREAM_DURATION_SEC + 500_000);
    expect(streams.time.length).toBe(MAX_STREAM_DURATION_SEC);
    expect(streams.heartRate.length).toBe(MAX_STREAM_DURATION_SEC);
  });
});

describe("Block 1.4 — Coach-Dashboard Berechtigungsprüfung (syncCoachDashboardAthlete)", () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("unterdrückt Aktivitäten-, Aggregat- und Kalenderdaten komplett, wenn permissions.activities/calendar false sind", async () => {
    const savedDocs: Record<string, unknown>[] = [];
    const queriedCollections: string[] = [];

    const fakeDb = {
      collection: (name: string) => {
        queriedCollections.push(name);
        if (name === "coachLinks") {
          return {
            doc: () => ({
              get: async () => ({
                exists: true,
                data: () => ({
                  status: "ACTIVE",
                  permissions: {
                    activities: false,
                    calendar: false,
                    health: false,
                  },
                }),
              }),
            }),
          };
        }
        if (name === "users") {
          return {
            doc: () => ({
              get: async () => ({
                exists: true,
                data: () => ({
                  profile: {
                    displayName: "Anna Athletin",
                    primarySport: "RUN",
                    raceGoal: {
                      title: "Berlin Marathon",
                      date: "2027-09-26",
                    },
                  },
                }),
              }),
              collection: (sub: string) => {
                queriedCollections.push(`users/${sub}`);
                return {
                  where: () => ({ get: async () => ({ empty: true, docs: [] }) }),
                };
              },
            }),
          };
        }
        if (name === "chats") {
          return {
            doc: () => ({
              get: async () => ({ exists: false, data: () => undefined }),
            }),
          };
        }
        if (name === "coachDashboard") {
          return {
            doc: () => ({
              collection: () => ({
                doc: () => ({
                  set: async (data: Record<string, unknown>) => {
                    savedDocs.push(data);
                  },
                }),
              }),
            }),
          };
        }
        // Sollte bei gesperrten Permissions niemals aufgerufen werden
        return {
          where: () => {
            throw new Error(`Unerlaubter Zugriff auf Collection ${name} trotz fehlender Freigabe!`);
          },
        };
      },
    };

    const firestoreSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    // Statische Eigenschaften (FieldValue, FieldPath) auf dem Mock-Funktionsobjekt erhalten
    Object.assign(firestoreSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" },
      FieldPath: { documentId: () => "__name__" },
    });

    await syncCoachDashboardAthlete("coach_1", "athlete_1");

    expect(savedDocs).toHaveLength(1);
    const result = savedDocs[0];
    expect(result.ctl).toBe(0);
    expect(result.atl).toBe(0);
    expect(result.tsb).toBe(0);
    expect(result.actualLoad7d).toBe(0);
    expect(result.plannedLoad7d).toBe(0);
    expect(result.compliance7d).toBe(0);
    expect(result.pendingProposalsCount).toBe(0);
    expect(result.latestActivity).toBeNull();
    expect(result.raceGoal).toBeNull();
    expect(result.alert).toBeNull();
    expect(queriedCollections).not.toContain("activities");
    expect(queriedCollections).not.toContain("plannedWorkouts");
    expect(queriedCollections).not.toContain("users/aggregates");
    expect(queriedCollections).not.toContain("users/thresholdProposals");
  });

  test("onCoachLinkChanged löscht coachDashboard und archiviert beide Chat-IDs bei DECLINED/PENDING/INACTIVE", async () => {
    const { onCoachLinkChanged } = await import("../coach/dashboard");
    const deletedPaths: string[] = [];
    const archivedChatIds: string[] = [];

    const fakeDb = {
      collection: (colName: string) => ({
        doc: (docId: string) => ({
          get: async () => ({ exists: colName === "chats" }),
          set: async (data: Record<string, unknown>) => {
            if (colName === "chats" && data.status === "REVOKED") {
              archivedChatIds.push(docId);
            }
          },
          collection: (sub: string) => ({
            doc: (subId: string) => ({
              delete: async () => {
                deletedPaths.push(`${colName}/${docId}/${sub}/${subId}`);
              },
            }),
          }),
        }),
      }),
    };

    const firestoreSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(firestoreSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TIMESTAMP" },
    });

    const handler = (onCoachLinkChanged as unknown as {
      run: (event: unknown) => Promise<void>;
    }).run;

    for (const status of ["DECLINED", "PENDING", "INACTIVE"]) {
      deletedPaths.length = 0;
      archivedChatIds.length = 0;
      await handler({
        data: {
          before: { exists: true, data: () => ({ athleteId: "ath_1", coachId: "coach_1", status: "ACTIVE" }) },
          after: { exists: true, data: () => ({ athleteId: "ath_1", coachId: "coach_1", status }) },
        },
      });
      expect(deletedPaths).toEqual(["coachDashboard/coach_1/athletes/ath_1"]);
      expect(archivedChatIds).toEqual(["ath_1_coach_1", "coach_1_ath_1"]);
    }
  });

  test("updatePermissions lehnt REVOKED- und PENDING-Links strikt mit failed-precondition ab", async () => {
    const { updatePermissions } = await import("../coach");
    const handler = (updatePermissions as unknown as {
      run: (req: unknown) => Promise<unknown>;
    }).run;

    for (const status of ["REVOKED", "PENDING"]) {
      const fakeDb = {
        collection: () => ({
          doc: () => ({
            get: async () => ({
              exists: true,
              data: () => ({ athleteId: "ath_1", coachId: "coach_1", status }),
            }),
          }),
        }),
      };
      jest
        .spyOn(admin, "firestore")
        .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);

      await expect(
        handler({
          auth: { uid: "ath_1" },
          data: {
            coachId: "coach_1",
            permissions: { activities: true, calendar: true, health: false },
          },
        })
      ).rejects.toMatchObject({ code: "failed-precondition" });
    }
  });

  test("seedCoachAthletes bricht außerhalb des Emulators ab und ist nicht in index.ts exportiert", async () => {
    const prev = process.env.FUNCTIONS_EMULATOR;
    delete process.env.FUNCTIONS_EMULATOR;
    try {
      const { seedCoachAthletes } = await import("../seeds/seed_coach_athletes");
      await expect(seedCoachAthletes("coach_1")).rejects.toThrow(/Emulator/i);
      const indexExports = await import("../index");
      expect("seedCoachAthletes" in indexExports).toBe(false);
    } finally {
      if (prev !== undefined) process.env.FUNCTIONS_EMULATOR = prev;
    }
  });
});
