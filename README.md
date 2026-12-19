# Quickies

[Flutter](flutter_app/INDEX.md) is the active Android and iOS app. See [RSS rollout](flutter_app/RSS_COVERAGE.md) and [project status](PROJECT_STATUS.md). The old standalone mobile projects are available on OLD-KOTLIN-SWIFT and in Git history at 4b6fa42. No existing store release is replaced by this workflow.

## Validation

Use Flutter 3.50.3 inside flutter_app. Run flutter pub get --enforce-lockfile, flutter analyze --no-pub, flutter test --no-pub, flutter build apk --release and flutter build appbundle --release. Local release outputs are unsigned. With JDK 21 and Node 22 at the repository root run npm ci, node --test scripts/feed-workbook.test.mjs scripts/audio-admin.test.mjs functions/policy.test.js functions/rss-health.test.js and npm run test:rules. Rules tests use demo-quickies-beta.

## Android candidates

The release package is com.aistudio.quickiesnews.krxvpz. Debug and profile retain the separate migration ID. Bump the version in flutter_app/pubspec.yaml before each Play upload. On main, the [sign-candidate] commit marker or manual dispatch requests APK signing. Fast-forward codex/play-release-preparation to the same release and dispatch the workflow there with play_run_id set to the main push run. The protected job checks the run, successful build job, ancestry and source tree before signing the matching AAB. Each compares the signer with its pinned certificate. Play signing remains protected by quickies-play-upload. Download the signed artifacts from the specific workflow run. Never distribute unsigned inputs. There is no automatic store, Firebase or Hosting deployment.

## Browser admin

The [admin portal](https://admin.quickies.online/) uses quickiesnewsapp and its named Firestore database. The six-country workbook is the sole active RSS catalogue. The old documents remain inert to preserve historical data. The Flutter reader uses the six documents in the [rollout guide](flutter_app/RSS_COVERAGE.md). The owner confirmed feed and image rights for these 1,241 URLs. Verify rights for any additions. Confirm real App Check delivery before enabling reporting. A disabled or missing adsEnabled setting keeps ads off. The Flutter cadence is five news stories per placement. Demo builds use QUICKIES_DEMO_ADS. Live activation requires separate approval, a matching Android app ID supplied through QUICKIES_ADMOB_APP_ID and the QUICKIES_ANDROID_AD_UNIT Dart define. Neither is enabled by the candidate workflow.
