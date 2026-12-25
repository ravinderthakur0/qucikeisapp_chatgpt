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

## Release checklist · 25 December 2026

See the [operator checklist](ACTIVATION.md) for current activation and verification steps. The relay now supports attested manual submissions with verified anonymous identity as well as weekly batches.

1. Use **one** delivery path. If Functions billing is already approved, use the existing Firebase `notifyRssRevision` Firestore trigger and App Check protected `reportRssHealth` callable in `us-central1`. Keep the named Firestore database configured in `firebase.json`. Otherwise use the relay described above with the same database and endpoint path. Do not run both senders. Do not enable billing as part of setup.
2. Register the exact application IDs in Firebase project `quickiesnewsapp`. CI uses Android `online.quickies.migration.quickies.finaltest` with the pinned APK distribution certificate and iOS `online.quickies.migration.quickies`. Configure [App Check](https://firebase.google.com/docs/app-check/flutter/default-providers) for each distribution. Play Integrity needs the appropriate signing fingerprint and distribution settings. Use a separate test project for debug attestation. Never ship a debug token. Enable FCM, upload the Apple APNs key in Firebase, enable Push Notifications on the App ID and sign with matching entitlements and a provisioning profile. Verify the [Apple messaging setup](https://firebase.google.com/docs/cloud-messaging/flutter/get-started). The unsigned IPA cannot validate this.
3. In GitHub Actions, set variable `QUICKIES_FIREBASE_SENDER_ID` from the project. For each platform prefix `QUICKIES_ANDROID_` or `QUICKIES_IOS_`, add variables ending in `FIREBASE_APP_ID`, `RSS_PUSH` and `RSS_REPORTS`, plus a secret ending in `FIREBASE_API_KEY` containing only the restricted client API key. Set each switch to `true` only when ready. Set `QUICKIES_RSS_REPORT_URL` only for the relay. The build script includes client options in the binary. Never use private credentials. Existing native signing secrets are unrelated. Unconfigured builds keep local reporting and the daily check. Enabling push on a previously unconfigured build requires installing a configured build once.
4. With approval, publish the updated admin Hosting files and verify administrator sign-in and private `client_health_days` reads. Use **RSS feeds → Review prioritized sources** or the country workbook. Legacy feed lists do not target these country topics. Update the existing Workers in place for admin-origin response headers. Confirm deployed partial audio search behavior before updating it. Check the D1 import against the original snapshot and use `cloudflare/audio-api/verify_live.py` after completion. Do not overwrite the database or manually mark the import ready.
5. On registered staging devices select two different countries. Long-press the introductory row under **Settings → About Quickies** and run **Backend Diagnostics**. Record local and server revisions. Publish one approved feed change in the first country. Verify the new revision on that device, unchanged revision on the second, and foreground, background, offline-reconnect and next-day fallback behavior. The diagnostics check itself reads server metadata without refreshing the catalogue. Notification delivery is best effort.
6. Check App Check and the upload probe. The probe writes no reports. Generate controlled failures in staging. After Monday UTC, verify the previous week's daily summaries appear once in **Backend Diagnostics** after a normal sync or resume. A rejected upload must stay queued. Confirm replay does not change totals. The six-hour retry throttle, weekly cutoff and 28-day local retention remain in place. Last successful sync is the latest reported successful RSS source timestamp, not a guarantee for all devices.
