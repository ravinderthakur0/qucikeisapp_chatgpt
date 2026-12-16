# Quickies

The repository of record is https://github.com/ravinderthakur0/qucikeisapp_chatgpt. Read this map before editing. Keep migrations incremental and patch the feature’s normal entry points. Preserve the existing Android package and user data.

| Feature | Shared or platform owner |
| --- | --- |
| Shared feed categories, reader search helpers and article link contract | `shared/src/commonMain/kotlin/quickies/core/` |
| Android article models, RSS validation, ranking, Android persistence | `app/src/main/java/com/example/model/`, `data/rss/`, `data/repository/`, `data/local/`, `ui/viewmodel/QuickiesViewModel.kt` |
| Android native ads and pager | `ui/components/NativeFeedAds.kt`, `ui/screens/NewsFeedScreen.kt` |
| Glass motion, AI research and Daily | Android `ui/glass/`, `ui/components/StoryReadingCard.kt`, and `daily/`. iOS `GlassOrb.swift`, `DailyCard.swift`, and `NewsScreen.swift`. |
| Offline Daily content and supported holiday rules | `shared/content/`, `scripts/build-daily-content.py`, and `shared/src/commonMain/kotlin/quickies/core/DailyHoliday.kt`. Both apps bundle the same daily JSON. |
| Audio sources, playback, and search | Android `audio/`, `data/radio/`, `radio/`. iOS `AudioCatalogue.swift`, `AudioPlayer.swift`, and `AudioScreen.swift`. iOS consumes the bundled catalogue from `app/src/main/assets/audio/`. |
| Article routing and website fallback | Android `sharing/` and `MainActivity.kt`. iOS `SharedLinks.swift`. Hosting files and association statements are under `web-links/`. |
| iOS reader, native APIs and guest configuration | `ios/Quickies/`. `ios/project.yml` generates the simulator project via XcodeGen. |
| Admin and security | `admin-web/`, `firestore.rules`, and `functions/`. |

Shared Kotlin has no Android or Firebase dependencies. Android consumes its JVM target. iOS consumes a Kotlin/Native framework and uses SwiftUI, AVFoundation, Core Motion, and Google’s iOS Ads SDK. Gradle and the Kotlin version catalogue pin the toolchain. Keep Android media, permissions and UMP in the Android adapter. Keep iOS native callbacks out of shared Kotlin. Move portable policy and models into shared code when touching both platforms, then test both integrations. Existing Android RSS and audio policies still own Android behaviour while the iOS adapters are brought to parity.

Keep one continuous surface on Quickies Daily and reuse platform reading styles elsewhere. Keep motion tied to visibility, lifecycle and reduction settings. Avoid new fees, polling and credentials in binaries or repository history. Treat feed HTML and share query metadata as untrusted. Preserve source attribution. App Links use the deployed website association file and the Android APK distribution certificate. Apple Universal Links need the final Apple team ID and signed domain entitlement.

The production Firebase project is `quickiesnewsapp`, named Firestore database `ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a`. Keep `public_config` and reader contracts backward compatible. Use the demo Firebase project for rules tests. Production, billing and hosting deployments require the owner’s approval.

Use JDK 21, Node 22 and the lockfiles. Prepare Android with `bash scripts/setup-android.sh`, run focused `:app:testDebugUnitTest` and `:shared:jvmTest`. iOS requires Xcode 26.4, `xcodegen`, and the Actions simulator job. Run `node --test scripts/feed-workbook.test.mjs scripts/audio-admin.test.mjs` and `npm run test:rules` for admin changes. Update this map when responsibilities move.

The Android package is `com.aistudio.quickiesnews.krxvpz`. Sign a sideload test APK using the pinned certificate and an increasing version code. Use the explicit demo-ad build input for Google test ads. Keep the separate Google Play upload key environment and original APK secrets intact. Preserve `main`, `latest-working`, stable tags, and the backup before each substantial upgrade. Store upload and public store release require explicit approval.

The Android Daily UI lives in daily/QuickiesDaily.kt and daily/DailyGlassPanels.kt. The approved Kotlin Earth component is ui/glass/RecessedGlassEarthButton.kt. Its texture is procedural and shared across cards. Weather is from Environment and Climate Change Canada. The CAD/USD chart uses ECB reference rates. Keep data provenance and limit motion to the settled page and resumed lifecycle.

The Xcode device and simulator configurations link the corresponding QuickiesCore framework. The simulator artifact is unsigned. Device distribution requires an Apple team and provisioning. Enable the associated-domain entitlement when the public association file is deployed.