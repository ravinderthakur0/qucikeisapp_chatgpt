# Quickies Android

The primary repository is https://github.com/ravinderthakur0/qucikeisapp_chatgpt on main.

Use JDK 21, Node.js 22 and the checked-in Gradle and npm lock files. Run `bash scripts/setup-android.sh` in a new Linux cloud environment before building. The README lists verification commands.

Keep the application ID and pinned APK signing certificate unchanged so updates install over prior builds. Keep secrets in GitHub Actions Secrets or Firebase Secret Manager. Use the demo Firebase project for rules tests. Production deployment, paid services and billing changes require the owner's approval.

## Shared project guidance for Codex and Gemini

Quickies is an independent news, live radio and podcast app. It started in Google AI Studio, moved to native Android with Kotlin and Jetpack Compose, and is being evaluated for shared Android/iOS development with Flutter. Treat the native Android app as the working reference. Keep it available until the owner approves feature parity on the target devices.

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
