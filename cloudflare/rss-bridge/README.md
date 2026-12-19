# Quickies RSS bridge

This Worker provides a free-plan deployment path for the app's FCM RSS revision
messages and existing weekly diagnostics. It shares the server-side summary
validation with Firebase Functions. It does not change the audio Worker,
database bindings, DNS, or the app signing setup.

Deployment needs a Quickies Firebase service account authorized for Firestore and
FCM, an active FCM API, and registered Android and Apple app IDs with App Check.
Set the account JSON as the Worker secret FIREBASE_RELAY_SERVICE_ACCOUNT. Set
FIREBASE_PROJECT_NUMBER and FIREBASE_APP_IDS (comma separated) on that Worker.
Use the Worker runtime with nodejs_compat for the shared aggregation source and
a 15-minute Cron Trigger. Bundle worker.mjs and its dependencies before deployment.
Deploy the admin's read-only reporting rules for client_health_days. Test with
development credentials and a demo Firestore project first.

Set QUICKIES_RSS_REPORT_URL to the Worker's HTTPS /reportRssHealth URL,
QUICKIES_RSS_PUSH and QUICKIES_RSS_REPORTS to true, and supply the corresponding
public Firebase app options when building a correctly registered app.
For iOS data-only delivery configure APNs and the remote-notification entitlement.

No service account, released test-app attestation, or a running relay is assumed.
A rejected or unavailable upload leaves the local aggregates queued. The daily
selected-country revision check remains available without push.
