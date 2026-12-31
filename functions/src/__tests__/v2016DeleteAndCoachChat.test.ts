/**
 * @file v2016DeleteAndCoachChat.test.ts
 * @description Unit-Tests für v2.0.16:
 * 1. `ensureActiveCoachChat`: Unauthentifiziert, Nicht-Teilnehmer, REVOKED/PENDING/fehlend abgewiesen;
 *    ACTIVE V1-Link legt `chats/{athleteId}_{coachId}` idempotent für Athlet & Coach an;
 *    bestehender Chat wird niemals überschrieben.
 * 2. `handleActivityWrittenEvent` (`!afterExists`): ruft `syncCoachDashboardAthlete` nach Löschung auf.
 */

import * as admin from "firebase-admin";
import { ensureActiveCoachChat } from "../chat";
import * as coachDashboard from "../coach/dashboard";
import { handleActivityWrittenEvent } from "../metrics/activityTrigger";

describe("v2.0.16 — ensureActiveCoachChat & Coach-Dashboard-Sync bei Delete", () => {
  beforeEach(() => {
    jest.restoreAllMocks();
  });

  const runEnsureChat = (req: unknown) =>
    (ensureActiveCoachChat as unknown as {
      run: (r: unknown) => Promise<Record<string, unknown>>;
    }).run(req);

  test("ensureActiveCoachChat lehnt unauthentifizierte Aufrufe und Nicht-Teilnehmer ab", async () => {
    await expect(
      runEnsureChat({ auth: null, data: { athleteId: "ath_1", coachId: "coach_1" } })
    ).rejects.toMatchObject({ code: "unauthenticated" });

    await expect(
      runEnsureChat({
        auth: { uid: "stranger_1" },
        data: { athleteId: "ath_1", coachId: "coach_1" },
      })
    ).rejects.toMatchObject({ code: "permission-denied" });
  });

  test("ensureActiveCoachChat lehnt REVOKED, PENDING und fehlende Links strikt ab", async () => {
    for (const status of ["REVOKED", "PENDING", null]) {
      const fakeDb = {
        collection: () => ({
          doc: () => ({
            get: async () => ({
              exists: status !== null,
              data: () => (status !== null ? { status, athleteId: "ath_1", coachId: "coach_1" } : undefined),
            }),
          }),
        }),
      };
      jest
        .spyOn(admin, "firestore")
        .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);

      await expect(
        runEnsureChat({
          auth: { uid: "ath_1" },
          data: { athleteId: "ath_1", coachId: "coach_1" },
        })
      ).rejects.toMatchObject({ code: "failed-precondition" });
    }
  });

  test("ensureActiveCoachChat legt fehlendes Chat-Dokument für ACTIVE V1-Link idempotent an (Athlet & Coach) und überschreibt bestehende Chats nie", async () => {
    const createdChats: Array<Record<string, unknown>> = [];
    let chatExists = false;

    const fakeDb = {
      collection: (col: string) => ({
        doc: (id: string) => ({
          id,
          get: async () => {
            if (col === "coachLinks") {
              return {
                exists: true,
                data: () => ({
                  status: "ACTIVE",
                  athleteId: "ath_1",
                  coachId: "coach_1",
                  athleteName: "Alex",
                  coachName: "Coach Tim",
                }),
              };
            }
            return { exists: chatExists, data: () => (chatExists ? { status: "ACTIVE" } : undefined) };
          },
        }),
      }),
      runTransaction: async (fn: (tx: unknown) => Promise<unknown>) => {
        const tx = {
          get: async () => ({
            exists: chatExists,
            data: () => (chatExists ? { status: "ACTIVE" } : undefined),
          }),
          create: (_ref: unknown, data: Record<string, unknown>) => {
            createdChats.push(data);
            chatExists = true;
          },
        };
        return fn(tx);
      },
    };

    const fsSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(fsSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TS" },
    });

    // 1. Aufruf durch Athlet -> legt Chat-Dokument an
    const res1 = await runEnsureChat({
      auth: { uid: "ath_1" },
      data: { athleteId: "ath_1", coachId: "coach_1" },
    });
    expect(res1).toEqual({ chatId: "ath_1_coach_1", created: true, status: "ACTIVE" });
    expect(createdChats).toHaveLength(1);
    expect(createdChats[0].participants).toEqual(["ath_1", "coach_1"]);

    // 2. Aufruf durch Coach -> bestehender Chat wird NICHT überschrieben
    const res2 = await runEnsureChat({
      auth: { uid: "coach_1" },
      data: { athleteId: "ath_1", coachId: "coach_1" },
    });
    expect(res2).toEqual({ chatId: "ath_1_coach_1", created: false, status: "ACTIVE" });
    expect(createdChats).toHaveLength(1);
  });

  test("handleActivityWrittenEvent (!afterExists) synchronisiert Coach-Dashboard nach Aktivitätslöschung", async () => {
    const syncSpy = jest
      .spyOn(coachDashboard, "syncCoachDashboardAthlete")
      .mockResolvedValue(undefined);

    const fakeDb = {
      collection: (col: string) => {
        if (col === "coachLinks") {
          return {
            where: () => ({
              get: async () => ({
                docs: [
                  { data: () => ({ status: "ACTIVE", coachId: "coach_active_2" }) },
                  { data: () => ({ status: "REVOKED", coachId: "coach_revoked" }) },
                ],
              }),
            }),
          };
        }
        return {
          where: () => ({
            where: () => ({ get: async () => ({ docs: [] }) }),
            get: async () => ({ docs: [] }),
          }),
          doc: () => ({
            get: async () => ({ exists: false, data: () => ({}) }),
            collection: () => ({
              doc: () => ({
                get: async () => ({ exists: false, data: () => ({}) }),
                set: async () => {},
              }),
              where: () => ({ get: async () => ({ docs: [] }) }),
            }),
          }),
        };
      },
      batch: () => ({ set: () => {}, commit: async () => {} }),
    };

    const fsSpy = jest
      .spyOn(admin, "firestore")
      .mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);
    Object.assign(fsSpy, {
      FieldValue: { serverTimestamp: () => "SERVER_TS" },
    });

    await handleActivityWrittenEvent({
      activityId: "act_deleted_1",
      beforeData: {
        athleteId: "ath_1",
        coachId: "coach_1",
        localDate: "2026-12-31",
      },
      afterExists: false,
    });

    expect(syncSpy).toHaveBeenCalledWith("coach_1", "ath_1");
    expect(syncSpy).toHaveBeenCalledWith("coach_active_2", "ath_1");
    expect(syncSpy).not.toHaveBeenCalledWith("coach_revoked", "ath_1");
  });
});
