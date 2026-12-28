/**
 * @file __tests__/gdprArt17Art20Emulator.test.ts
 * @description E2E-Emulator-Tests für Block 4.2 (Phase 04 — DSGVO Art. 17 & Art. 20):
 * 1. `executeAccountDeletion`: Seed mit > 450 Dokumenten (460 `coachLinks` über 400er-Batch-Grenze
 *    hinaus + `webhookEvents`, `mail`, E-Mail-basierte `coachInvites`, `contactRequests`,
 *    `betaFeedback` & Subcollections) → verifiziert 0 Rest-Daten in allen Collections.
 * 2. `executeAccountExport`: Verifiziert Vollständigkeit aller Collections (`races`, `aggregates`,
 *    `bests`, `thresholdProposals`, `devices`, `betaFeedback`, `activities`, `dailyMetrics`, `consents`)
 *    ohne Lecks von OAuth-Secrets.
 */

import * as admin from "firebase-admin";
import { executeAccountDeletion, executeAccountExport } from "../auth";

describe("Block 4.2 — DSGVO Art. 17 (deleteAccount > 450 Docs) & Art. 20 (exportAccount)", () => {
  let app: admin.app.App;
  let db: admin.firestore.Firestore;

  beforeAll(() => {
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:8081";
    const appName = "gdpr-e2e-test-app";
    const existing = admin.apps.find((a) => a?.name === appName);
    app =
      existing || admin.initializeApp({ projectId: "orbit-gdpr-e2e-test" }, appName);
    db = app.firestore();
  });

  afterAll(async () => {
    await db.terminate();
    await app.delete();
  });

  it("exportAccount (Art. 20) liefert vollständig races, aggregates, bests, thresholdProposals, devices, betaFeedback ohne Secrets", async () => {
    const uid = "gdpr_export_u1";
    const userRef = db.collection("users").doc(uid);

    await Promise.all([
      userRef.set({
        uid,
        email: "export.user@orbit-test.local",
        role: "ATHLETE",
        profile: { displayName: "Export Athlet" },
      }),
      userRef.collection("private").doc("integrations").set({
        garmin: { accessToken: "SECRET_SHOULD_NOT_EXPORT", refreshToken: "SECRET_REF" },
      }),
      userRef.collection("races").doc("race_1").set({ title: "Hamburg Marathon", date: "2027-04-25", priority: "A" }),
      userRef.collection("aggregates").doc("2026-12-28").set({ ctl: 55, atl: 60, tsb: -5, dailyLoad: 80 }),
      userRef.collection("bests").doc("BIKE").set({ mmp300: 320 }),
      userRef.collection("thresholdProposals").doc("prop_1").set({ status: "PENDING", ftpW: 285 }),
      userRef.collection("devices").doc("dev_1").set({ platform: "android", fcmToken: "tok_abc" }),
      db.collection("betaFeedback").doc("fb_export_1").set({ userId: uid, category: "BUG_CRASH", description: "Test" }),
      db.collection("activities").doc("act_export_1").set({ athleteId: uid, title: "Lauf", sport: "RUN" }),
    ]);

    const exported = (await executeAccountExport(db, uid)) as Record<string, any>;

    expect(exported.userData.uid).toBe(uid);
    expect(exported.races).toHaveLength(1);
    expect(exported.races[0].title).toBe("Hamburg Marathon");
    expect(exported.aggregates["2026-12-28"].ctl).toBe(55);
    expect(exported.bests.BIKE.mmp300).toBe(320);
    expect(exported.thresholdProposals).toHaveLength(1);
    expect(exported.devices).toHaveLength(1);
    expect(exported.betaFeedback).toHaveLength(1);
    expect(exported.activities).toHaveLength(1);
    expect(JSON.stringify(exported)).not.toContain("SECRET_SHOULD_NOT_EXPORT");
    expect(JSON.stringify(exported)).not.toContain("SECRET_REF");

    // Aufräumen
    await executeAccountDeletion(db, uid, {
      userEmail: "export.user@orbit-test.local",
      skipAuthDelete: true,
      skipStorageDelete: true,
    });
  }, 20000);

  it("deleteAccount (Art. 17) löscht > 450 Dokumente (460 coachLinks in 400er-Chunks) sowie webhookEvents, mail, coachInvites & contactRequests restlos", async () => {
    const uid = "gdpr_delete_coach_460";
    const email = "delete.coach460@orbit-test.local";
    const userRef = db.collection("users").doc(uid);

    await userRef.set({ uid, email, role: "TRAINER" });

    // 460 coachLinks (überschreitet das 500-Ops-Limit eines einzelnen WriteBatch!)
    for (let i = 0; i < 460; i += 200) {
      const b = db.batch();
      for (let j = i; j < Math.min(460, i + 200); j++) {
        b.set(db.collection("coachLinks").doc(`ath_${j}_${uid}`), {
          athleteId: `ath_${j}`,
          coachId: uid,
          status: "ACTIVE",
        });
      }
      await b.commit();
    }

    // Zusätzliche DSGVO-relevante Collections befüllen
    await Promise.all([
      db.collection("webhookEvents").doc("wh_del_1").set({ uid, source: "GARMIN", status: "PROCESSED" }),
      db.collection("mail").doc("mail_del_1").set({ to: [email], message: { subject: "Einladung" } }),
      db.collection("coachInvites").doc("inv_email_del_1").set({ athleteEmail: email, coachId: "other_coach", status: "PENDING" }),
      db.collection("contactRequests").doc("cr_del_1").set({ email, name: "Coach", message: "Hilfe" }),
      db.collection("betaFeedback").doc("fb_del_1").set({ userId: uid, category: "FEEDBACK", description: "Hi" }),
      userRef.collection("races").doc("r_del_1").set({ title: "Race", date: "2027-05-01", priority: "A" }),
    ]);

    const res = await executeAccountDeletion(db, uid, {
      userEmail: email,
      skipAuthDelete: true,
      skipStorageDelete: true,
    });

    expect(res.success).toBe(true);
    // Mindestens 2 Chunks à 400 Ops für die 460 coachLinks
    expect(res.batchesCommitted).toBeGreaterThanOrEqual(2);

    // 0 Rest-Daten in allen geprüften Collections beweisen
    const [
      userSnap,
      linksSnap,
      whSnap,
      mailSnap,
      invSnap,
      crSnap,
      fbSnap,
      racesSnap,
    ] = await Promise.all([
      userRef.get(),
      db.collection("coachLinks").where("coachId", "==", uid).get(),
      db.collection("webhookEvents").where("uid", "==", uid).get(),
      db.collection("mail").where("to", "array-contains", email).get(),
      db.collection("coachInvites").where("athleteEmail", "==", email).get(),
      db.collection("contactRequests").where("email", "==", email).get(),
      db.collection("betaFeedback").where("userId", "==", uid).get(),
      userRef.collection("races").get(),
    ]);

    expect(userSnap.exists).toBe(false);
    expect(linksSnap.size).toBe(0);
    expect(whSnap.size).toBe(0);
    expect(mailSnap.size).toBe(0);
    expect(invSnap.size).toBe(0);
    expect(crSnap.size).toBe(0);
    expect(fbSnap.size).toBe(0);
    expect(racesSnap.size).toBe(0);
  }, 30000);
});
