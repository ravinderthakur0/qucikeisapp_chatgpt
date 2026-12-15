# Quickies Android

This private repository is the source of truth for Quickies Android. The approved Radio, News Briefs and Podcasts release is build `10039`. The `latest-working` branch tracks the promoted source and the [stable backup tag](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/tree/stable-dec14-radio-news-briefs-podcasts-first-build) identifies the exact APK source. Its [latest signed APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/latest/download/Quickies.apk) is available to signed-in GitHub users with repository access. Each successful main build publishes an APK, checksum and verification archive. [GitHub Actions](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions) retains the run history.

## Build and test

Use JDK 21, Node.js 22, curl and unzip. In GitHub Actions or a Linux Codex Cloud setup, run:

```sh
bash scripts/setup-android.sh
npm ci --ignore-scripts --no-audit --no-fund
./gradlew :app:assembleDebug :app:testDebugUnitTest
node --test functions/policy.test.js
npm run test:rules
```

On Windows, install Android SDK Platform 36.1 and Build Tools 36.0.0, set `ANDROID_HOME`, and use `gradlew.bat` in place of `./gradlew`. The Android source, assets, Firebase rules, backend sources and npm locks are in version control. A Firebase configuration file is optional for a reproducible guest build. To connect an authorized Firebase project later, put its base64-encoded Android client configuration in the `FIREBASE_ANDROID_CONFIG_B64` GitHub Actions secret.

## APK signing

GitHub Actions builds a release APK, then signs it with the same certificate as the delivered Quickies 2.1 beta debug APK. It independently checks the signing certificate digest against `.github/apk-signing-certificate.sha256`. The encrypted keystore and its password are GitHub Actions secrets. Release build numbers increase with the workflow run number, starting at 10001. A previously installed APK must have the same application ID and certificate to update in place. Keep the original signing key and a protected recovery copy.

## Codex Cloud

Grant the Codex GitHub connection access to this repository and select it in a cloud environment. Use the Linux setup above during environment setup so dependencies can be fetched before an offline agent phase. Warm the Gradle and Robolectric caches with the build and test command if the environment runs with restricted internet after setup. Signed APK releases run on GitHub's standard Linux runners and require no laptop or signing key in Codex. The workflow uses the plan's included Actions quota.

The [beta verification baseline](docs/verification/2.1-beta-local.txt) includes the Firebase, Gemini and AdMob deployment prerequisites. The APK workflow uses a demo Firestore emulator for rules tests and makes no production deployments.

## Browser admin

The static [admin portal](admin-web/) targets [admin.quickies.online](https://admin.quickies.online). The [Firebase Hosting URL](https://quickiesnewsapp.web.app) is available for verification.

Android, the portal and the existing backend use project quickiesnewsapp and the named database ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a. The portal requires the verified Google UID and email pinned in Firestore rules. Firebase Hosting supplies the web client configuration. Private credentials belong outside the repository and Hosting directory.

- National RSS uses public_config/rss. The Local catalogues use public_config/local-XX, where XX is the Canadian region code. An unconfigured region shows an empty state.
- The portal stores audience-specific news, sponsorships and announcements in reader_content by region. Firestore only exposes published items to guests. Android checks the content dates and uses a persistent Firestore cache alongside its local RSS cache.
- Public configuration controls ad spacing, foreground refresh and the shared external AI default. Personal prompt changes and the selected region are stored locally.
- Administrator-provided stations supplement the existing radio directory. Announcements are in-app. The portal links to Firebase Analytics when aggregate reporting is available through the console.

Test a publisher feed before enabling it. If browser access is blocked, validate a downloaded XML sample and confirm the source and geographic coverage. The Android parser also checks images before a story can appear.

Rollback references are apk-13 (published APK) and recovery-quickies-build-10017 (verified source). Candidate branches retain their APKs in Actions. Approved test APKs can also be promoted in place.

### RSS city categories and Excel

Choose a province or territory in Local News, then enter an optional city subcategory and the news category for each feed. Android continues to show all eligible sources for the selected province or territory. The city field is available for future city filtering.

Both RSS screens can export all national and regional sources as one Excel workbook. Keep the existing column headings. Use the feed ID to edit a row and leave it blank for a new feed. Import applies rows without removing omitted feeds. Test new or changed feed URLs before enabling them. Excel parsing runs in the browser using the bundled SheetJS Community Edition mini build (0.20.3).

Run the workbook tests with:

    node --test scripts/feed-workbook.test.mjs

## Canada and U.S. RSS catalogue

The RSS feeds tab and its Excel workbook now include both national catalogues and every Canadian province, Canadian territory, and U.S. state. Country and region are separate workbook columns. A blank region is nationwide. Canadian workbooks from earlier releases can still be imported.

The app displays the saved regional name and emoji on the Local tab. Location uses Android's approximate permission. The manual fallback is available from Profile preferences.

Production builds use the existing Quickies Google AdMob application and feed unit. Debug builds use Google test IDs. AdMob account approval and app-store review determine live serving. The portal sets the reading-card interval and can disable native placements.

## Shared app and iOS

See [AGENTS.md](AGENTS.md) for the feature-to-file map and cross-platform change checklist. Android keeps its existing platform integrations and consumes the JVM target in `shared`. The same Kotlin policies and offline Daily content are available to the iOS SwiftUI app. The iOS app reads the existing published Firebase configuration as a guest and keeps its own native media and persistence adapters.

On a Mac with Xcode 26.4, JDK 21 and XcodeGen, run:

```sh
./gradlew :shared:jvmTest :shared:linkDebugFrameworkIosSimulatorArm64
cd ios
xcodegen generate
open Quickies.xcodeproj
```

The simulator configuration uses Google's iOS demo identifiers. iOS production registration, signing, consent configuration and the Apple Associated Domains entitlement depend on the app’s eventual Apple team and production configuration. No separate Firebase project is necessary.

## Quickies Daily and sharing

History excerpts come from Wikimedia’s On This Day feed. Each row includes a link to the corresponding contributors and article. Vocabulary uses Princeton WordNet with the bundled licence. The Android weather adapter uses Environment and Climate Change Canada’s City Page Weather. CAD/USD is calculated from European Central Bank reference rates. TSX and S&P 500 values are omitted pending a compatible free redistribution licence.

Android constructs stateless article links and prefers the existing cached article on receipt. The direct publisher link is included when it can be shared safely. The Firebase Hosting preview in `web-links/` is an isolated hosting target. Serving its association files on `quickies.online` requires an active DNS and hosting mapping. Substitute the real Apple team prefix before serving the Apple association file. Add public store links only once the listings resolve. No new Firestore collection is required for Daily or sharing.
