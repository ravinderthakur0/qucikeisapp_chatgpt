# Quickies

`main` is the sole development branch and GitHub default. Its Flutter app was promoted from `quickies/final-preparation`. The owner physically approved `39774ce` and its Android APK. Start follow-up work from `main`. Recover the superseded line through tag `quickies-recovery-main-204cfa8` and the approved baseline through `quickies-approved-39774ce`. Historical branch tips and legacy workflows are available under `recovery/main-promotion-2026-12-20/` tags. Avoid merging superseded application trees wholesale. Use the exact commit in each verified APK release tag for reproducibility. The latest consolidated Android verification is `6e8950d796153e936161c14be7f4af7c9e94c56c`.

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

The Android package is `com.aistudio.quickiesnews.krxvpz`. Sign a sideload test APK using the pinned certificate and an increasing version code. Use the explicit demo-ad build input for Google test ads. Keep the separate Google Play upload key environment and original APK secrets intact. Preserve `main`, recovery tags, stable tags, and the backup before each substantial upgrade. Store upload and public store release require explicit approval.

The Android Daily UI lives in daily/QuickiesDaily.kt and daily/DailyGlassPanels.kt. The approved Kotlin Earth component is ui/glass/RecessedGlassEarthButton.kt. Its texture is procedural and shared across cards. Weather is from Environment and Climate Change Canada. The CAD/USD chart uses ECB reference rates. Keep data provenance and limit motion to the settled page and resumed lifecycle.

The Xcode device and simulator configurations link the corresponding QuickiesCore framework. The simulator artifact is unsigned. Device distribution requires an Apple team and provisioning. Enable the associated-domain entitlement when the public association file is deployed.

## Shared project guidance for Codex and Gemini

Quickies is an independent news, live radio and podcast app. It started in Google AI Studio, moved to native Android with Kotlin and Jetpack Compose, and now uses Flutter as the active development codebase for Android and iOS. Start new feature work in `flutter_app/` by default. Read the [Flutter agent guide](flutter_app/AGENTS.md) and [migration index](flutter_app/INDEX.md) for the working branch, layout and open parity checks. The native Android app remains the working reference and must stay available until the owner approves feature parity on the target devices.

- [GitHub releases](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases) contains downloadable builds. [Project status](PROJECT_STATUS.md) contains historical work and may lag the branches. Verify the default branch, the branch for the task, the exact commit, the newest test artifact and the last owner-approved build. A newer build is not necessarily stable. In-place Android upgrades require compatible application ID, signing and version code; a separate Flutter test package does not prove upgrade compatibility. An unsigned ARM64 device IPA, simulator run or iDroid experiment does not replace Apple signing or a physical iPhone test.
- The admin portal is https://admin.quickies.online and the Firebase project is `quickiesnewsapp`. Keep production and test settings separate. Verify Firestore rules and admin permissions when relevant. Never publish account mappings, personal email addresses, passwords, keys, recovery codes, signing material or tokens. Do not deploy, enable paid services, change billing, activate production ads or promote a test release without the owner's explicit approval.

### How to work

- Codex is the primary coding agent. In discussions, explain options in plain English, call out tradeoffs and wait for an implementation request before producing a coding prompt or making changes. Preserve unrelated working behaviour.
- Use credits and GitHub Actions minutes carefully: inspect only what is relevant, check for work already done, reuse working components, and avoid rewrites, redundant dependencies and paid APIs. Prefer reliable free and open-source options without lowering essential testing, security or reliability. When a build is requested, prefer GitHub Actions and build only the platform being tested. Do not rebuild to check a minor change if an existing artifact or focused test answers the question.
- Report the result, exact branch and commit, tests run, limitations, and a download link when requested. Distinguish implemented, compiled, tested, owner-approved and production-ready. Report failures and gaps without claiming validation.
- Use GitHub for durable project memory. Keep `AGENTS.md` for standing rules and `PROJECT_STATUS.md` concise and current. Use `PROJECT_HISTORY.md`, `DESIGN_RULES.md` and `ARCHITECTURE.md` where they have distinct content; reuse existing records instead of duplicating them. After substantive work, update the relevant record with the date, request, change, commit, build if any, test results, unresolved limits, owner approval and rollback reference when relevant. Preserve superseded decisions in history.

### Product decisions to preserve

- **News:** Use RSS feeds with valid article images, original publisher attribution and direct source links. Clean malformed text and markup. Keep bookmarks, sharing and mutually exclusive likes/dislikes. Do not add a login barrier to reading news. Preserve approved cards and scrolling.
- **Research:** Keep supported external providers and the Gemini-backed Quickies Intelligence flow. Adapt research to the story. Cite claims, distinguish facts from allegations and uncertainty, use authentic sourced visuals only where appropriate, and use tables, timelines and interactions only when useful. Provide readable static results if an interaction is unsupported; do not force opposing views.
- **Audio:** Keep worldwide radio, news briefs and podcasts, with search, favourites, custom station URLs and history. Show available bundled or cached items at startup while remote catalogues refresh. Distinguish directory loading, episode retrieval and audio buffering. Preserve the playback wave animation.
- **Daily and design:** Keep the approved compact, high-contrast glass card, including automatic location-based weather, current local headlines, TSX/S&P 500 outbound links, holidays, offline facts and rare words, one short motivational line, and the approved briefing/research controls. Keep the BBC-style red accent (`#B80000`), dark mode, compact search/settings and readable typography. Prefer visible state over success toasts; keep controls above Android system navigation and stop unnecessary off-screen animation.
- **Ads and release checks:** Use official AdMob test ads unless production is approved and ready. Verify the correct application and ad units, consent, privacy, frequency and test/production separation. Failed or unloaded ads must not flash black or leave blank cards. Never click live ads during testing. Test permissions, sharing, playback, saved-data behaviour and a signed in-place upgrade when the change affects them.
