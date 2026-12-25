# Quickies activation on existing free infrastructure

The approved Firestore rules and admin portal update are live. Enabled audio queries return successfully and guests cannot read private reports. Editorial configuration is optional and currently absent.

The free [Quickies relay](https://quickies-rss-bridge.quickies-project-weather.workers.dev/reportRssHealth) is deployed on its existing account with a 15-minute schedule and the approved app IDs. The dedicated credential is stored as a Worker secret. An unauthenticated probe receives HTTP 401. The relay identity passed a named database read, wrote initial cursors for six countries without sending FCM, and passed an FCM validate-only request. Firebase Anonymous sign-in and the Android test-build push and reporting flags are enabled. Leave iOS delivery flags off until a signed iPhone passes attestation. Firestore and Auth App Check enforcement remains off.

Remaining proof requires an eligible phone. In **Settings → About Quickies**, long-press the introduction, select **Run All Checks**, then **Send report**. Confirm the receipt time in **Admin → Backend Diagnostics**. On the next approved country edit, verify the selected device advances and another country's device does not.

For a local build, run `python scripts/flutter-backend-config.py android <private-output.json> --client-file "<path-to-google-services.json>"` or use `ios` and the downloaded plist. Keep the generated file outside Git and pass it with `--dart-define-from-file`. Use the registered package and certificate only for an attestation test. Ordinary Windows QA builds use a separate app ID and keep remote reporting and push disabled.

Use the same project and database throughout. The December 25 checks reached the six-country reader's Canada document, national stories and Nova Scotia stories. The two public audio requests returned 403. The default Functions reporter returned 404. D1 reported an incomplete import. Production administration requires authenticated operator access. Stop if any step asks to add billing or change plans.

## 1. Firebase access and reader permissions

1. Connect Firebase as the Quickies project operator or run `firebase login` locally. Select [quickiesnewsapp](https://console.firebase.google.com/project/quickiesnewsapp/overview). In [Firestore](https://console.firebase.google.com/project/quickiesnewsapp/firestore), select database `ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a`. Compare the deployed rules with [firestore.rules](../../firestore.rules) before publishing. Keep all other restrictions. In particular only published reader content and enabled audio sources should be returned by the existing limited public queries. Check that the audio_directory configuration contains only public provider flags and blocks.
2. Test `public_config/audio_directory` get and `audio_sources` list with `enabled == true`, sorted by document name, limit 150, as a reader. In the project root run `npm run test:rules` against the demo emulator. If the checked-in rules match the approved changes, publish with `firebase deploy --only firestore:rules --project quickiesnewsapp` using this repository's named-database configuration. Do not deploy Functions. Verify the reader queries again. If denied, inspect [App Check request metrics](https://console.firebase.google.com/project/quickiesnewsapp/appcheck) for rejected requests before changing any access policy. Keep enforcement enabled where already enabled.
3. Use [Project settings → Your apps](https://console.firebase.google.com/project/quickiesnewsapp/settings/general) to register or select Android `online.quickies.migration.quickies.finaltest` and Apple `online.quickies.migration.quickies`. The native Android app has a different ID. Add the Android SHA-256 fingerprint `A3:5A:95:97:6C:6E:49:A2:9A:26:AF:22:A7:60:08:C6:4F:F5:B2:8C:22:72:85:21:83:52:95:58:79:91:DC:6E`. Use the matching application-restricted Firebase client keys. Keep private credentials out of the repository and client.
4. In [App Check](https://console.firebase.google.com/project/quickiesnewsapp/appcheck) register the exact Android client with [Play Integrity](https://firebase.google.com/docs/app-check/android/play-integrity-provider) and Apple with the configured Apple provider. Check that the test distribution satisfies the project's attestation policy. A sideloaded debug-signed build might not qualify. Use an eligible signed distribution if necessary. Do not ship debug tokens. Under [Authentication → Sign-in method](https://console.firebase.google.com/project/quickiesnewsapp/authentication/providers) enable Anonymous for manual reports if the project is approved for anonymous auth. Confirm signed-in readers have no privileged access.
5. In [Cloud Messaging](https://console.firebase.google.com/project/quickiesnewsapp/settings/cloudmessaging) verify FCM v1. In [Apple Identifiers](https://developer.apple.com/account/resources/identifiers/list) enable Push Notifications for the bundle. Upload the existing APNs key to Firebase. Sign with the matching profile. An unsigned IPA cannot demonstrate APNs delivery.

## 2. Complete the existing D1 import

1. In [Cloudflare](https://dash.cloudflare.com/) open Workers & Pages → quickies-audio-api → Settings → Bindings. Check that DB is quickies-audio, SEARCH_LIMIT is present, and terminal.quickies.online points to that Worker. Leave the weather route intact. Verify Workers Free and check [D1 usage](https://developers.cloudflare.com/d1/platform/pricing/).
2. In Storage & databases → D1 → quickies-audio → Console run `SELECT kind,COUNT(*) FROM audio GROUP BY kind;` and `SELECT key,value FROM migration;`. Copy the database ID and account ID. On the original import host check the existing hourly job and its ledger before starting anything. Only one uploader may run. Match the backup SHA-256 to the source marker. The importer processes 68,940 radio rows before 50,000 podcasts and 1,368 briefs.
3. Resume the original job with the original snapshot, staging file and ledger. If it stopped, use these commands from the repo root with those paths and IDs in the named environment variables and an account-scoped D1 Edit token in the local secret environment. Confirm Workers Free before using the confirmation flag. Keep the previous ledger and check the remaining daily allowance. The import may span several UTC days.

```sh
python3 cloudflare/audio-api/import_catalogue.py "$BACKUP" "$STAGED" \
  --account "$ACCOUNT_ID" --database "$D1_ID" --state "$STATE_DIR" \
  --confirmed-workers-free --continue-across-days
python3 cloudflare/audio-api/verify_live.py
```

The verifier must confirm 120,308 records and all three searches. Never insert a ready marker manually. The live Worker already serves partial search results.

## 3. App Check protected free relay

Use exactly one sender. Leave any paid Functions deployment disabled. For an existing active relay, update it in place and reuse its delivery cursors.

1. In [IAM](https://console.cloud.google.com/iam-admin/serviceaccounts?project=quickiesnewsapp) select a dedicated service account. Limit access to FCM message creation and required database reads and writes on the named database. Never use an Owner or Editor key. Check the [FCM API](https://console.cloud.google.com/apis/library/fcm.googleapis.com?project=quickiesnewsapp). The existing relay requires a service-account JSON secret. If organization policy forbids keys, stop and arrange an approved server credential.
2. In `cloudflare/rss-bridge`, set FIREBASE_APP_IDS in a **local copy** of wrangler.toml to the registered comma-separated Firebase app IDs. Confirm the correct Worker name and account. Run `npm ci --ignore-scripts`, `npm test` and `npx wrangler login`. Use `npx wrangler secret put FIREBASE_RELAY_SERVICE_ACCOUNT < "$PRIVATE_JSON_PATH"` with a protected local file outside Git. If the Worker is new, allow creation only in the existing free account. Deploy with `npx wrangler deploy`. Check the 15-minute Cron Trigger and the workers.dev URL. Only enable this when queued revisions are approved for delivery. The first run can send all revisions without a delivery cursor.
3. POST the diagnostic probe to the Worker path `/reportRssHealth` without credentials. Expect 401. With a registered and attested client the in-app probe must say verified. A manual submission needs an anonymous Firebase ID token too. Check the admin-only client_health_manual record, retry deduplication and the 24-hour limit. Arrange cleanup for expired reports and client_health_limits using the existing free maintenance process. No automatic paid TTL configuration is assumed.

## 4. Build and prove delivery

In [Actions variables](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/settings/variables/actions) keep QUICKIES_FIREBASE_SENDER_ID at 493413811669. Set QUICKIES_RSS_REPORT_URL to the verified Worker URL including /reportRssHealth. Use the per-platform settings below only for the activated clients.

| Variable or [Actions secret](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/settings/secrets/actions) | Android | iOS |
| --- | --- | --- |
| Firebase app ID variable | QUICKIES_ANDROID_FIREBASE_APP_ID | QUICKIES_IOS_FIREBASE_APP_ID |
| Restricted client API key secret | QUICKIES_ANDROID_FIREBASE_API_KEY | QUICKIES_IOS_FIREBASE_API_KEY |
| Push variable set to true | QUICKIES_ANDROID_RSS_PUSH | QUICKIES_IOS_RSS_PUSH |
| Reporting variable set to true | QUICKIES_ANDROID_RSS_REPORTS | QUICKIES_IOS_RSS_REPORTS |

Run [Android](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/workflows/quickies-integration-download.yml) and [iPhone](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/workflows/quickies-iphone-download.yml) on main once after configuration. Settings → About Quickies → long-press the introductory row → Run All Checks. Confirm token, topic, matching local/server revisions, report receipt and no duplicates. On the next authorized catalogue revision confirm that the selected country advances and a second country stays unchanged. Test foreground, background, offline reconnect and the next weekly upload. Keep the existing installation intact if Android reports a signature mismatch.
