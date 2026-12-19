# Quickies

The active app lives in [flutter_app](flutter_app/INDEX.md). Follow its [agent guide](flutter_app/AGENTS.md). The repository of record is https://github.com/ravinderthakur0/qucikeisapp_chatgpt. Preserve the archived native reference on OLD-KOTLIN-SWIFT and the checkpoint at 4b6fa42. Keep the Kotlin and Swift host bridges under Flutter. Never remove upgrade readers or user data as part of cleanup.

| Feature | Owner |
| --- | --- |
| Flutter application, Android and iOS adapters | flutter_app/lib, flutter_app/android, flutter_app/ios |
| Active RSS catalogue and rollout | flutter_app/assets/news, flutter_app/lib/features/news, flutter_app/RSS_COVERAGE.md |
| Admin, Firestore policies and diagnostics | admin-web, firestore.rules, functions |
| Website and link associations | web-links |
| Android release candidates | .github/workflows/flutter.yml, scripts/sign-apk.sh, scripts/sign-play-bundle.sh |

The production Firebase project is quickiesnewsapp. Keep public_config contracts backward compatible. Use the demo project for Firestore tests. Deployments, billing, live ad activation and store publication require explicit approval. Never expose secrets. Preserve main, latest-working, stable tags and recovery branches. Verify the two Android signing identities separately. Run Node 22 and JDK 21 for backend checks. Use the commands in README.md.

### How to work

- Codex is the primary coding agent. In discussions, explain options in plain English, call out tradeoffs and wait for an implementation request before producing a coding prompt or making changes. Preserve unrelated working behaviour.
- Use credits and GitHub Actions minutes carefully: inspect only what is relevant, check for work already done, reuse working components, and avoid rewrites, redundant dependencies and paid APIs. Prefer reliable free and open-source options without lowering essential testing, security or reliability. When a build is requested, prefer GitHub Actions and build only the platform being tested. Do not rebuild to check a minor change if an existing artifact or focused test answers the question.
- Report the result, exact branch and commit, tests run, limitations, and a download link when requested. Distinguish implemented, compiled, tested, owner-approved and production-ready. Report failures and gaps without claiming validation.
- Use GitHub for durable project memory. Keep `AGENTS.md` for standing rules and `PROJECT_STATUS.md` concise and current. Use `PROJECT_HISTORY.md`, `DESIGN_RULES.md` and `ARCHITECTURE.md` where they have distinct content; reuse existing records instead of duplicating them. After substantive work, update the relevant record with the date, request, change, commit, build if any, test results, unresolved limits, owner approval and rollback reference when relevant. Preserve superseded decisions in history.

### Product decisions to preserve

- **News:** Use RSS feeds with valid article images, original publisher attribution and direct source links. Clean malformed text and markup. Keep bookmarks, sharing and mutually exclusive likes/dislikes. Do not add a login barrier to reading news. Preserve approved cards and scrolling.
- **Research:** Keep supported external providers and the Gemini-backed Quickies Intelligence flow. Adapt research to the story. Cite claims, distinguish facts from allegations and uncertainty, use authentic sourced visuals only where appropriate, and use tables, timelines and interactions only when useful. Provide readable static results if an interaction is unsupported; do not force opposing views.
- **Audio:** Keep worldwide radio, news briefs and podcasts, with search, favourites, custom station URLs and history. Show available bundled or cached items at startup while remote catalogues refresh. Distinguish directory loading, episode retrieval and audio buffering. Preserve the playback wave animation.
- **Daily and design:** Keep the approved compact, high-contrast glass card, including automatic location-based weather, current local headlines, TSX/S&P 500 outbound links, holidays, one short motivational line, and the approved briefing/research controls. Keep the BBC-style red accent (`#B80000`), dark mode, compact search/settings and readable typography. Prefer visible state over success toasts; keep controls above Android system navigation and stop unnecessary off-screen animation.
- **Ads and release checks:** Use official AdMob test ads unless production is approved and ready. Verify the correct application and ad units, consent, privacy, frequency and test/production separation. Failed or unloaded ads must not flash black or leave blank cards. Never click live ads during testing. Test permissions, sharing, playback, saved-data behaviour and a signed in-place upgrade when the change affects them.
