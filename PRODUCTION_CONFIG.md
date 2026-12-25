# Quickies production configuration

Verified 25 December 2026 against the existing Quickies GitHub repository, Firebase registrations, Play Console, the public signing certificates, and AdMob. Use the existing accounts and listings. Keep the integration build separate from store distribution.

## App identities and Firebase

| Use | Package or bundle ID | Firebase App ID |
| --- | --- | --- |
| Android production and existing Play listing | `com.aistudio.quickiesnews.krxvpz` | `1:493413811669:android:4bd777fd72453c8d9fa95c` |
| Signed Android integration APK | `online.quickies.migration.quickies.finaltest` | `1:493413811669:android:efbc492a9ff9804f9fa95c` |
| Local Android development | `online.quickies.migration.quickies` | Keep production backend delivery disabled |
| iOS | `online.quickies.migration.quickies` | `1:493413811669:ios:954815466199b1f19fa95c` |
| Admin web | `admin.quickies.online` | `1:493413811669:web:1a9ce0a0e0c9e4e89fa95c` |

Firebase project `quickiesnewsapp`, project number and FCM sender ID `493413811669`, named Firestore database `ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a`, Storage bucket `quickiesnewsapp.firebasestorage.app`, and Auth domain `quickiesnewsapp.firebaseapp.com`.

Android Gradle uses `QUICKIES_ANDROID_DISTRIBUTION=development|integration|production` or the `quickiesDistribution` Gradle property. The checked-in local default is `development`. The GitHub APK workflow explicitly selects `integration`. Approved production builds select `production` and feed unsigned release output to the existing signing process. Keep the Java/Kotlin namespace independent of the distribution ID.

The [Firebase build helper](scripts/flutter-backend-config.py) selects the matching client from an exported SDK file and checks the exact app ID. For Android production pass `--android-distribution production`. Keep SDK exports and generated Dart define files outside Git. The runtime checks the installed package against the configured Firebase app before registering for push or reporting.

## Google Play and signing

The December 25 store listing and public support contact are saved. The Play dashboard shows 0 of 12 closed testers. Run the closed test with at least 12 continuously opted-in testers for 14 days and apply for production access. Google requires merchant setup before the store products can be configured. Keep purchases off until the verifier and store products are ready. The protected upload environment currently allows only the retired `codex/play-release-preparation` branch. An authorized maintainer must restore an approved signing path before uploading a new production-package AAB. The signed integration APK is distributed separately.

Reuse **Quickies** in the **ravin labs** developer account. Developer account ID `5847526409799270997`, Play internal app ID `4974762259064578765`. The console showed Internal testing and an unreviewed listing. Production access requires the closed test and the store setup shown in its dashboard. The account owner must also complete the trader-status declaration in Play Console. [Quickies Play Console](https://play.google.com/console/u/0/developers/5847526409799270997/app/4974762259064578765/app-dashboard).

| Certificate | SHA-1 | SHA-256 |
| --- | --- | --- |
| Pinned APK distribution certificate, verified on `c875137` | `FC:B8:B7:C4:66:A1:A7:D6:FD:06:A8:18:38:04:55:6D:8F:AF:41:57` | `A3:5A:95:97:6C:6E:49:A2:9A:26:AF:22:A7:60:08:C6:4F:F5:B2:8C:22:72:85:21:83:52:95:58:79:91:DC:6E` |
| Play app-signing deployment certificate in Play's Digital Asset Links sample | `7E:4B:2F:BA:C2:D7:E7:91:1F:88:DE:14:27:67:76:2F:27:E4:97:B7` | `44:DB:1B:64:01:20:80:81:16:5D:0A:08:B6:D4:2A:6D:81:64:3D:80:67:EF:14:B9:C6:9B:15:C5:AC:84:B7:87` |
| Play upload certificate, verified against the protected signing workflow | `AC:59:D9:23:7B:B7:A6:66:9D:D0:6D:11:AC:43:30:B7:E6:40:6F:39` | `56:8D:FA:21:ED:09:70:84:7A:97:F4:21:7A:33:37:D9:58:DD:AE:58:F1:CC:87:3C:FE:0E:8A:EE:C2:1C:1F:90` |
| Earlier certificate in production Firebase, retained for existing clients | `40:1B:40:D8:E1:26:3C:D5:39:2C:34:50:C1:FB:22:A7:E5:32:9D:34` | `AC:42:E9:75:47:38:22:C2:04:0D:C8:96:5B:59:4A:BC:F2:E1:C8:21:06:5C:32:AD:AE:CC:6C:12:6A:EE:C4:DD` |

The deployment SHA-1 and SHA-256 are registered on the production Firebase app. The pinned APK SHA-256 remains registered on the integration app. Play Console also shows a quantum-ready beta certificate set. Validate the actual certificate of a Play-installed build before opening distribution to a new signing cohort. The Play upload key signs AAB uploads. Play signs installed apps with its app-signing key. The integration signing workflow pins its separate APK certificate.

## App Check and ads

| Client | Configuration |
| --- | --- |
| Android production | Play Integrity registered in Firebase. The existing Quickies Play app is linked to `quickiesnewsapp` (`493413811669`) and the Play Integrity API is enabled. Validate a Play-installed build before enabling enforcement. |
| Android integration | Play Integrity registered for the isolated package and pinned certificate. Verify token delivery on an eligible physical device. |
| iOS | DeviceCheck registered. Keep the existing Runner bundle ID and background audio/remote notification modes. Apple membership, matching provisioning and an APNs key are required for signed device and push verification. |
| Admin web | reCAPTCHA Enterprise registered for `admin.quickies.online`. Public site key `6LeJTFAuAAAAAAvkscGrzl5V3a0Ctq9CBeZygTc2`. The portal initializes App Check before Auth and Firestore on that origin. |

Firestore and Authentication App Check enforcement remains off. Verify telemetry and delivery on all intended clients before changing enforcement. The consoles can use different authorized Google logins. Confirm that the Play app, Google Cloud project number and linked store package match before making changes.

| Ad placement | App ID | Unit ID |
| --- | --- | --- |
| Android production, Quickies News Feed Ad | `ca-app-pub-7539401624128726~5849056926` | `ca-app-pub-7539401624128726/4267008795` |
| Android production, quickiesNEW alternate | Same Quickies Android app | `ca-app-pub-7539401624128726/7709512394` |
| Android Google demo native | `ca-app-pub-3940256099942544~3347511713` | `ca-app-pub-3940256099942544/2247696110` |
| iOS Google demo native | `ca-app-pub-3940256099942544~1458002511` | `ca-app-pub-3940256099942544/3986624511` |
| iOS production | Pending an iOS AdMob app and store record | Pending a native unit in that iOS app |

The existing Quickies Android AdMob record showed **Requires review**, **Limited ad serving**, and no store package attached. Reuse this AdMob record after the existing Play listing becomes linkable. Verify app-ads.txt, UMP consent, privacy disclosures and the editorial ad settings before enabling live ads. Test builds use `QUICKIES_DEMO_ADS=true`. The release-only `QUICKIES_PRODUCTION_ADS=true` gate also checks the installed Android production package. Preserve iOS demo ads until its production record is available. [Quickies AdMob app](https://admob.google.com/v2/apps/5849056926/overview).

## Endpoints and files

| Endpoint or setting | Location and status |
| --- | --- |
| [Admin](https://admin.quickies.online) | [Portal](admin-web/portal.mjs), [Hosting configuration](firebase.admin-hosting.json), and the live Hosting SDK config at `/__/firebase/init.json`. The diagnostics and App Check client update is deployed. |
| [Quickies web](https://quickies.online) | [Link site](web-links/firebase.json), [Android App Links](web-links/public/.well-known/assetlinks.json). The apex and www did not return serving A records in verification. Complete Hosting custom-domain verification and HTTPS before enabling verified links. |
| [Audio API](https://terminal.quickies.online/v1/search?kind=radio&limit=1) and [health](https://terminal.quickies.online/health) | [Audio Worker](cloudflare/audio-api/worker.mjs) and existing D1. During import health returns `503 importing` and search can serve partial pages. Keep the current resumable import and its checkpoint. |
| Weather | `https://terminal.quickies.online/v1/weather`, [Weather Worker](cloudflare/weather-proxy/worker.mjs). Keep its existing route. |
| Silent RSS revision delivery and private reports | [RSS relay](cloudflare/rss-bridge/wrangler.toml) and [activation instructions](cloudflare/rss-bridge/ACTIVATION.md). The [private production relay](https://quickies-rss-bridge.quickies-project-weather.workers.dev/reportRssHealth) is the single sender. It runs on the existing Cloudflare Free account. Unattested uploads return HTTP 401. Fixed read-only Worker bindings let the admin display audio and weather status without changing the import or existing Workers. The former Functions endpoint is unused. |
| Android build and IDs | [Gradle](flutter_app/android/app/build.gradle.kts), [manifest](flutter_app/android/app/src/main/AndroidManifest.xml), [signed integration workflow](.github/workflows/quickies-integration-download.yml). |
| iOS bundle and capabilities | [Xcode project](flutter_app/ios/Runner.xcodeproj/project.pbxproj), [Info.plist](flutter_app/ios/Runner/Info.plist) and [entitlements](flutter_app/ios/Runner/Runner.entitlements). |
| Firebase and advertising | [Build input helper](scripts/flutter-backend-config.py), [Firestore rules](firestore.rules), [App Check](flutter_app/lib/features/news/data/rss_health.dart), and [ad gates and unit IDs](flutter_app/lib/features/news/ads/demo_feed_ad.dart). |

## Secure storage and activation

- Repository Actions secrets hold `APK_KEYSTORE_B64`, `APK_KEYSTORE_PASSWORD`, `QUICKIES_ANDROID_FIREBASE_API_KEY`, and `QUICKIES_IOS_FIREBASE_API_KEY`. The integration and iOS app IDs and sender ID are Actions variables. The protected `quickies-play-upload` environment holds `PLAY_UPLOAD_KEYSTORE_B64`, `PLAY_UPLOAD_KEYSTORE_PASSWORD` and the separate `QUICKIES_ANDROID_PRODUCTION_FIREBASE_API_KEY`. The Play signing workflow is archived under the Play-preparation recovery tag. Reuse its protected signing environment when preparing an approved store workflow.
- Store the narrowly scoped relay service account JSON in Cloudflare Worker secret `FIREBASE_RELAY_SERVICE_ACCOUNT`. Keep APNs private material in the owner’s secure storage and the Firebase Cloud Messaging settings. Keep debug tokens, passwords, private keys and downloaded SDK options out of the repository and diagnostics.
- The approved named Firestore rules and admin Hosting are deployed. Enabled audio reads succeed. Add editorial settings in the portal when their values are approved, and add audio sources as they are approved. Keep the current App Check enforcement settings.
- The protected relay, Anonymous Authentication and the Android integration build flags are active. The dedicated credential is scoped to the named Firestore database and FCM send, and the relay starts from the recorded current revisions. Run **Settings → About Quickies → long-press the introduction → Backend Diagnostics**. Verify App Check, the selected-country revision, a manual receipt in **Admin → Diagnostics**, and a single authorized silent revision delivery. [Activation steps](cloudflare/rss-bridge/ACTIVATION.md).
- Confirm the Play signing SHA-256 on an actual Play-installed build. Complete closed testing, trader status and the listing in the existing Play account. Link that listing in the existing AdMob app, verify its review and consent, and enable live ads only after approval. Complete Apple signing, APNs and iOS AdMob setup when the Apple account is ready.
