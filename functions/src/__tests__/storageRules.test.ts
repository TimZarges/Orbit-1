/**
 * @file __tests__/storageRules.test.ts
 * @description Cloud-Storage-Sicherheitsregel-Tests für Block 1.4 (Phase 01):
 * Verifiziert gegen den lokalen Firebase Storage- und Firestore-Emulator, dass Profilbilder
 * (`users/{uid}/avatars/*` und `users/{uid}/profile/*`) nicht pauschal von beliebigen
 * eingeloggten Nutzern gelesen werden können, sondern ausschließlich vom Eigentümer sowie
 * aktiv verknüpften Coaches/Athleten.
 */

import {
  initializeTestEnvironment,
  RulesTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";
import * as fs from "fs";
import * as path from "path";

describe("Block 1.4 — Cloud Storage Security Rules (Avatar-Leseschutz)", () => {
  let testEnv: RulesTestEnvironment;

  beforeAll(async () => {
    const firestoreRules = fs.readFileSync(
      path.resolve(__dirname, "../../../firestore.rules"),
      "utf8"
    );
    const storageRules = fs.readFileSync(
      path.resolve(__dirname, "../../../storage.rules"),
      "utf8"
    );

    // Cross-Service-Regeln (`firestore.exists` in `storage.rules`) lösen im lokalen Emulator
    // gegen das aktive Emulator-Projekt (`orbit-app-mvp`) auf. Wir verwenden isolierte Test-IDs
    // und löschen am Ende gezielt nur unsere eigenen Test-Dokumente (kein globaler clearFirestore).
    testEnv = await initializeTestEnvironment({
      projectId: "orbit-app-mvp",
      firestore: {
        rules: firestoreRules,
        host: "127.0.0.1",
        port: 8081,
      },
      storage: {
        rules: storageRules,
        host: "127.0.0.1",
        port: 9199,
      },
    });
  });

  afterAll(async () => {
    if (testEnv) {
      await testEnv.cleanup();
    }
  });

  const athleteId = "storage_rule_test_alice";
  const activeCoachId = "storage_rule_test_coach_bob";
  const revokedCoachId = "storage_rule_test_coach_old";
  const strangerId = "storage_rule_test_eve";

  beforeEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      // Aktive und widerrufene Coach-Verknüpfungen anlegen
      await db.collection("coachLinks").doc(`${athleteId}_${activeCoachId}`).set({
        athleteId,
        coachId: activeCoachId,
        status: "ACTIVE",
        permissions: { activities: true, calendar: true, health: false },
      });
      await db.collection("coachLinks").doc(`${athleteId}_${revokedCoachId}`).set({
        athleteId,
        coachId: revokedCoachId,
        status: "REVOKED",
        permissions: { activities: false, calendar: false, health: false },
      });

      // Beispiel-Avatare unter beiden Pfaden ablegen
      const storage = ctx.storage();
      const fakePng = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10]);
      await storage
        .ref(`users/${athleteId}/avatars/profile.png`)
        .put(fakePng, { contentType: "image/png" });
      await storage
        .ref(`users/${athleteId}/profile/avatar.png`)
        .put(fakePng, { contentType: "image/png" });
    });
  });

  afterEach(async () => {
    await testEnv.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await db.collection("coachLinks").doc(`${athleteId}_${activeCoachId}`).delete();
      await db.collection("coachLinks").doc(`${athleteId}_${revokedCoachId}`).delete();
      const storage = ctx.storage();
      await storage.ref(`users/${athleteId}/avatars/profile.png`).delete().catch(() => undefined);
      await storage.ref(`users/${athleteId}/profile/avatar.png`).delete().catch(() => undefined);
    });
  });

  it("verweigert fremden eingeloggten Nutzern und widerrufenen Coaches das Lesen von Profilbildern", async () => {
    const eveStorage = testEnv.authenticatedContext(strangerId).storage();
    const oldCoachStorage = testEnv.authenticatedContext(revokedCoachId).storage();

    // Fremder eingeloggter Nutzer -> strikt abgelehnt
    await assertFails(eveStorage.ref(`users/${athleteId}/avatars/profile.png`).getMetadata());
    await assertFails(eveStorage.ref(`users/${athleteId}/profile/avatar.png`).getMetadata());

    // Widerrufener Coach -> strikt abgelehnt
    await assertFails(oldCoachStorage.ref(`users/${athleteId}/avatars/profile.png`).getMetadata());
    await assertFails(oldCoachStorage.ref(`users/${athleteId}/profile/avatar.png`).getMetadata());
  });

  it("erlaubt Eigentümerin und aktiv verknüpftem Coach das Lesen der Profilbilder", async () => {
    const aliceStorage = testEnv.authenticatedContext(athleteId).storage();
    const bobStorage = testEnv.authenticatedContext(activeCoachId).storage();

    await assertSucceeds(aliceStorage.ref(`users/${athleteId}/avatars/profile.png`).getMetadata());
    await assertSucceeds(aliceStorage.ref(`users/${athleteId}/profile/avatar.png`).getMetadata());
    await assertSucceeds(bobStorage.ref(`users/${athleteId}/avatars/profile.png`).getMetadata());
    await assertSucceeds(bobStorage.ref(`users/${athleteId}/profile/avatar.png`).getMetadata());
  });
});
