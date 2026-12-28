/**
 * @file __tests__/cronPaginationAndWebhookTtl.test.ts
 * @description Unit-Tests für Block 2.4 (Phase 02):
 * 1. Verifiziert Cursor-Paginierung (`forEachUserPage`) über 350 simulierte Nutzer in 100er-Batches.
 * 2. Verifiziert, dass `handleGarminWebhookRequest` ein 30-Tage-TTL-Feld (`expiresAt`) auf
 *    `webhookEvents`-Dokumenten erzeugt.
 */

import * as admin from "firebase-admin";
import { Timestamp } from "firebase-admin/firestore";
import { forEachUserPage } from "../notifications";
import {
  WEBHOOK_EVENT_TTL_DAYS,
  handleGarminWebhookRequest,
  resetWebhookRateLimitForTesting,
} from "../import/garmin/webhook";

describe("Block 2.4 — Cron-Paginierung & webhookEvents TTL", () => {
  afterEach(() => {
    jest.restoreAllMocks();
    resetWebhookRateLimitForTesting();
  });

  it("paginiert 350 simulierte Nutzer sauber in 100er-Batches (4 Seiten, kein unbegrenztes .get())", async () => {
    // 350 deterministische Nutzer-IDs erzeugen (`user_001` .. `user_350`)
    const allUsers = Array.from({ length: 350 }, (_, idx) => {
      const id = `user_${String(idx + 1).padStart(3, "0")}`;
      return {
        id,
        data: () => ({ settings: { notifications: { summary: true } } }),
      };
    });

    const batchSizesObserved: number[] = [];

    const makeUsersQuery = (cursorId: string | null, limitCount: number | null) => ({
      orderBy: () => makeUsersQuery(cursorId, limitCount),
      limit: (n: number) => makeUsersQuery(cursorId, n),
      startAfter: (doc: { id: string }) => makeUsersQuery(doc.id, limitCount),
      get: async () => {
        if (limitCount === null) {
          throw new Error("Unbegrenztes .get() ohne .limit() ist in Crons verboten!");
        }
        const startIdx = cursorId
          ? allUsers.findIndex((u) => u.id === cursorId) + 1
          : 0;
        const slice = allUsers.slice(startIdx, startIdx + limitCount);
        batchSizesObserved.push(slice.length);
        return {
          empty: slice.length === 0,
          docs: slice,
        };
      },
    });

    const fakeDb = {
      collection: (name: string) => {
        expect(name).toBe("users");
        return makeUsersQuery(null, null);
      },
    } as unknown as FirebaseFirestore.Firestore;

    const visitedIds: string[] = [];
    const stats = await forEachUserPage(
      fakeDb,
      async (doc) => {
        visitedIds.push(doc.id);
      },
      100
    );

    expect(stats.pagesProcessed).toBe(4);
    expect(stats.usersProcessed).toBe(350);
    expect(batchSizesObserved).toEqual([100, 100, 100, 50]);
    expect(visitedIds).toHaveLength(350);
    expect(visitedIds[0]).toBe("user_001");
    expect(visitedIds[349]).toBe("user_350");
  });

  it("schreibt bei jedem gültigen Garmin-Webhook das TTL-Feld `expiresAt` (+30 Tage) auf webhookEvents", async () => {
    const addedDocs: Record<string, unknown>[] = [];
    const fakeDb = {
      collection: (name: string) => {
        expect(name).toBe("webhookEvents");
        return {
          add: async (doc: Record<string, unknown>) => {
            addedDocs.push(doc);
            return { id: "evt_ttl_1" };
          },
        };
      },
    };
    jest.spyOn(admin, "firestore").mockReturnValue(fakeDb as unknown as admin.firestore.Firestore);

    let statusCode = 0;
    let bodyText = "";
    const res = {
      status(code: number) {
        statusCode = code;
        return this;
      },
      send(text: string) {
        bodyText = text;
      },
    };

    const beforeMs = Date.now();
    await handleGarminWebhookRequest(
      {
        method: "POST",
        ip: "198.51.100.10",
        headers: { "x-garmin-webhook-secret": "test-secret" },
        body: {
          activities: [{ summaryId: "sum_1", userId: "garmin_u1" }],
        },
      },
      res,
      { webhookSecret: "test-secret" }
    );

    expect(statusCode).toBe(200);
    expect(bodyText).toBe("OK");
    expect(addedDocs).toHaveLength(1);
    const saved = addedDocs[0];
    expect(saved.expiresAt).toBeInstanceOf(Timestamp);

    const expiresMs = (saved.expiresAt as Timestamp).toMillis();
    const expectedMinMs = beforeMs + (WEBHOOK_EVENT_TTL_DAYS - 1) * 86400 * 1000;
    const expectedMaxMs = beforeMs + (WEBHOOK_EVENT_TTL_DAYS + 1) * 86400 * 1000;
    expect(expiresMs).toBeGreaterThan(expectedMinMs);
    expect(expiresMs).toBeLessThan(expectedMaxMs);
  });
});
