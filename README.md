# Quickies Android

This private repository is the source of truth for Quickies Android. Its [latest signed APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/latest/download/Quickies.apk) is available to signed-in GitHub users with repository access. Each successful main build publishes an APK, checksum and verification archive. [GitHub Actions](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions) retains the run history.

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

The static portal in `admin-web/` targets `admin.quickies.online`. Its Hosting-only configuration is `firebase.admin-hosting.json`. Use project `quickiesnewsapp` and its named Firestore database `ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a`.

Before a production launch, register a Web App under that project, connect the subdomain to its Firebase Hosting site, and authorize the subdomain in Firebase Authentication. Check the live rules separately. The rules in this checkout cover the new editorial fields, while the deployed rules checked on December 9 lacked the public configuration paths. Test Google sign-in, a non-admin account, the article workflow and the published configuration with the intended client before retiring the in-app console. Production Hosting and rules changes require owner approval.

The portal uses Firebase client configuration and Google session authentication. Firestore rules authorize each administrative operation. Keep service-account credentials and private data out of the Hosting directory.
