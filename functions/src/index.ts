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
export { onCoachLinkChanged } from "./coach/dashboard";
// Hinweis: `seedCoachAthletes` wird aus Sicherheitsgründen bewusst NICHT als Produktiv-Function exportiert.

// 3. Metrics & Diagnostics Functions (Triggers & Callables)
export { onActivityWritten, recomputeMetrics } from "./metrics/index";

// 4. Activity Import & Storage Triggers (einzelner kanonischer Storage-Trigger ohne Doppel-Alias)
export {
  processFitUpload,
  importBulkActivityFile,
} from "./import/index";
export { deleteActivity } from "./import/deleteActivity";
export {
  garminAuthStart,
  garminAuthCancel,
  garminAuthCallback,
  garminOAuthHttpCallback,
  garminDisconnect,
  garminWebhook,
  processGarminWebhook,
  garminBackfill,
  requestGarminBackfill,
  requestGarminHistorySync,
  syncGarminActivitiesNow,
  reprocessGarminFitStreams,
} from "./import/garmin";

// 5. Calendar Planning Trigger
export { onPlannedWorkoutWritten } from "./calendar";

// 6. Chat & Training-Kommentar-Trigger (Phase 2.6 + V1-Chat-Heilung)
export {
  onMessageCreated,
  onChatStateWritten,
  onActivityCommentCreated,
  onPlannedWorkoutCommentCreated,
  ensureActiveCoachChat,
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


