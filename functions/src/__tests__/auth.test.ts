
import * as fft from "firebase-functions-test";
import axios from "axios";
import {
  setInitialRole,
  deregisterGarminUserIfConnected,
  sanitizeExportValue,
} from "../auth";

jest.mock("axios");
const mockedAxios = axios as jest.Mocked<typeof axios>;

const testEnv = fft();

describe("setInitialRole", () => {
  let wrapped: any;

  beforeAll(() => {
    wrapped = testEnv.wrap(setInitialRole);
  });

  afterAll(() => {
    testEnv.cleanup();
  });

  it("should fail if user is not authenticated", async () => {
    try {
      await wrapped({ data: { role: "ATHLETE" }, auth: null });
      fail("Should have thrown an error");
    } catch (e: any) {
      expect(e.code).toBe("unauthenticated");
    }
  });

  it("should fail if role is invalid", async () => {
    try {
      
      await wrapped({ data: { role: "ADMIN" }, auth: { uid: "test1", token: {} } });

      fail("Should have thrown an error");
    } catch (e: any) {
      expect(e.code).toBe("invalid-argument");
    }
  });

  // Weitere Tests erfordern einen laufenden Emulator für Firestore/Auth.
  // Das prüfen wir später im Emulator-Run.
});

describe("deregisterGarminUserIfConnected", () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  function createFakeDb(docs: Record<string, any>) {
    const deletedPaths: string[] = [];
    const updatedPaths: Array<{ path: string; payload: any }> = [];

    const makeDocRef = (path: string): any => ({
      path,
      get: async () => ({
        exists: docs[path] !== undefined,
        data: () => docs[path],
      }),
      delete: async () => {
        deletedPaths.push(path);
      },
      update: async (payload: any) => {
        updatedPaths.push({ path, payload });
      },
    });

    const makeCollectionRef = (colPath: string): any => ({
      doc: (id: string) => makeDocRef(`${colPath}/${id}`),
      where: () => ({
        limit: () => ({
          get: async () => ({
            empty: true,
            docs: [],
          }),
        }),
        get: async () => ({
          empty: true,
          docs: [],
        }),
      }),
    });

    const fakeDb: any = {
      collection: (name: string) => ({
        doc: (id: string) => ({
          ...makeDocRef(`${name}/${id}`),
          collection: (sub: string) => makeCollectionRef(`${name}/${id}/${sub}`),
        }),
        where: () => ({
          get: async () => ({
            empty: true,
            docs: [],
          }),
        }),
      }),
      batch: () => ({
        delete: jest.fn(),
        commit: async () => undefined,
      }),
    };

    return { fakeDb, deletedPaths, updatedPaths };
  }

  it("ruft offizielle Garmin-Deregistrierung auf und löscht garminUsers sowie Token-Dokumente", async () => {
    mockedAxios.delete.mockResolvedValueOnce({ status: 204 });
    const { fakeDb, deletedPaths, updatedPaths } = createFakeDb({
      "users/u1/private/integrations": {
        garmin: {
          oauthToken: "tok_1",
          oauthTokenSecret: "sec_1",
          garminUserId: "g_abc",
        },
      },
      "users/u1/integrationStatus/garmin": { garminUserId: "g_abc" },
      "users/u1/integrations/garmin": { garminUserId: "g_abc" },
    });

    const res = await deregisterGarminUserIfConnected(fakeDb, "u1", {
      key: "ck",
      secret: "cs",
    });

    expect(res.attemptedApiDeregister).toBe(true);
    expect(res.deletedGarminIds).toEqual(["g_abc"]);
    expect(mockedAxios.delete).toHaveBeenCalledWith(
      "https://apis.garmin.com/wellness-api/rest/user/registration",
      expect.objectContaining({
        headers: expect.objectContaining({
          Authorization: expect.stringContaining("OAuth "),
        }),
      })
    );
    expect(deletedPaths).toContain("garminUsers/g_abc");
    expect(deletedPaths).toContain("users/u1/integrations/garmin");
    expect(deletedPaths).toContain("users/u1/integrationStatus/garmin");
    expect(updatedPaths[0]?.path).toBe("users/u1/private/integrations");
  });

  it("blockiert Kontolöschung nicht, falls die externe Garmin-API fehlschlägt", async () => {
    mockedAxios.delete.mockRejectedValueOnce(new Error("Garmin 503"));
    const warnSpy = jest.spyOn(console, "warn").mockImplementation(() => undefined);
    const { fakeDb, deletedPaths } = createFakeDb({
      "users/u2/private/integrations": {
        garmin: {
          oauthToken: "tok_2",
          oauthTokenSecret: "sec_2",
          garminUserId: "g_xyz",
        },
      },
    });

    const res = await deregisterGarminUserIfConnected(fakeDb, "u2", {
      key: "ck",
      secret: "cs",
    });

    expect(res.attemptedApiDeregister).toBe(true);
    expect(deletedPaths).toContain("garminUsers/g_xyz");
    expect(warnSpy).toHaveBeenCalled();
    warnSpy.mockRestore();
  });
});

describe("sanitizeExportValue (Art. 20 DSGVO Datenschutz-Filter)", () => {
  it("entfernt rekursiv OAuth-/Server-Secrets und formatiert Timestamps als ISO-8601", () => {
    const fakeTimestamp = {
      toDate: () => new Date("2026-11-19T08:00:00.000Z"),
    };
    const cleaned = sanitizeExportValue({
      uid: "u_export",
      email: "athlet@orbit.training",
      oauthToken: "secret_tok",
      oauthTokenSecret: "secret_sec",
      nested: {
        refreshToken: "ref_123",
        accessTokenSecret: "acc_sec",
        createdAt: fakeTimestamp,
        sport: "TRIATHLON",
      },
      private: { hidden: true },
    }) as Record<string, any>;

    expect(cleaned.uid).toBe("u_export");
    expect(cleaned.oauthToken).toBeUndefined();
    expect(cleaned.oauthTokenSecret).toBeUndefined();
    expect(cleaned.private).toBeUndefined();
    expect(cleaned.nested.refreshToken).toBeUndefined();
    expect(cleaned.nested.accessTokenSecret).toBeUndefined();
    expect(cleaned.nested.sport).toBe("TRIATHLON");
    expect(cleaned.nested.createdAt).toBe("2026-11-19T08:00:00.000Z");
  });

  it("erhält Trainingsvorlagen und geplante Trainings inkl. nutrition im Art.-20-Export sauber", () => {
    const cleaned = sanitizeExportValue({
      workoutTemplates: [
        {
          id: "tpl_1",
          title: "4x4 Schwelle",
          sport: "BIKE",
          nutrition: { carbsGramsPerHour: 75, fluidsMlPerHour: 700, notes: "Iso" },
          oauthToken: "must_be_removed",
        },
      ],
      plannedWorkouts: [
        {
          id: "pw_1",
          localDate: "2026-11-27",
          status: "PLANNED",
          nutrition: { carbsGramsPerHour: 80, fluidsMlPerHour: 750 },
        },
      ],
    }) as Record<string, any>;

    expect(cleaned.workoutTemplates).toHaveLength(1);
    expect(cleaned.workoutTemplates[0].nutrition.carbsGramsPerHour).toBe(75);
    expect(cleaned.workoutTemplates[0].oauthToken).toBeUndefined();
    expect(cleaned.plannedWorkouts).toHaveLength(1);
    expect(cleaned.plannedWorkouts[0].nutrition.fluidsMlPerHour).toBe(750);
  });

  it("erhält Chats, Kommentare und Mitteilungen im Art.-20-Export und entfernt Secrets", () => {
    const cleaned = sanitizeExportValue({
      chats: [
        {
          id: "ath_coach",
          status: "ACTIVE",
          messages: [
            {
              id: "m1",
              type: "ACTIVITY_SHARE",
              text: "Super Block!",
              attachedActivityId: "act_1",
              accessToken: "secret_should_vanish",
            },
          ],
        },
      ],
      comments: [
        { id: "c1", text: "Konstante Watt!", sharedToChat: true },
      ],
      notifications: [
        { id: "n1", type: "CHAT_MESSAGE", title: "Neue Nachricht", isRead: false },
      ],
    }) as Record<string, any>;

    expect(cleaned.chats[0].messages[0].attachedActivityId).toBe("act_1");
    expect(cleaned.chats[0].messages[0].accessToken).toBeUndefined();
    expect(cleaned.comments[0].sharedToChat).toBe(true);
    expect(cleaned.notifications[0].type).toBe("CHAT_MESSAGE");
  });
});
