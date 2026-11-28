/**
 * @file index.ts
 * @description Zentraler Einstiegspunkt für alle Cloud Functions 2nd Gen von ORBIT.
 * Alle Funktionen laufen DSGVO-konform ausschließlich in der Region europe-west3 (Frankfurt).
 */

import { setGlobalOptions } from "firebase-functions/v2";

// Set default region to europe-west3 (Frankfurt) for GDPR compliance
// enforceAppCheck: false allows sideloaded/USB beta APKs without Play Integrity attestation
setGlobalOptions({ region: "europe-west3", enforceAppCheck: false });

// 1. Auth Functions (onCall)
export {
  setInitialRole,
  deleteAccount,
  exportAccount,
  verifyBetaUserEmail,
} from "./auth";

// 2. Coach & Collaboration Functions
export {
  createInvite,
  redeemInvite,
  updatePermissions,
  revokeLink,
  requestAthleteLinkByEmail,
  respondToCoachLinkRequest,
  claimPendingCoachInvites,
  revokeCoachInvite,
  ensureStorageCors,
  downloadActivityFit,
} from "./coach";
export {
  onCoachLinkChanged,
  onActivityCreatedForCoachDashboard,
} from "./coach/dashboard";
export { seedCoachAthletes } from "./seeds/seed_coach_athletes";

// 3. Metrics & Diagnostics Functions (Triggers & Callables)
export { onActivityWritten, recomputeMetrics } from "./metrics/index";

// 4. Activity Import & Storage Triggers
export {
  processFitUpload,
  processActivityUpload,
  importBulkActivityFile,
} from "./import/index";
export { deleteActivity } from "./import/deleteActivity";
export {
  garminAuthStart,
  garminAuthCancel,
  garminAuthCallback,
  garminDisconnect,
  garminWebhook,
  processGarminWebhook,
  garminBackfill,
  requestGarminBackfill,
  requestGarminHistorySync,
  syncGarminActivitiesNow,
} from "./import/garmin";

// 5. Calendar Planning Trigger
export { onPlannedWorkoutWritten } from "./calendar";

// 6. Chat & Training-Kommentar-Trigger (Phase 2.6)
export {
  onMessageCreated,
  onChatStateWritten,
  onActivityCommentCreated,
  onPlannedWorkoutCommentCreated,
} from "./chat";

// 7. Health & Recovery Trigger
export { onDailyMetricsWritten } from "./health";

// 8. Push Notifications & Scheduled Briefings
export {
  sendMorningRecoveryBriefing,
  sendWeeklySummaryNotification,
  sendTestPushNotification,
} from "./notifications";

// 9. Feedback & Beta Ticket Pipeline (Phase 28.2)
export { onBetaFeedbackCreated } from "./feedback/onBetaFeedbackCreated";


