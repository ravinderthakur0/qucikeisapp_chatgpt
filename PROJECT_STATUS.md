# Quickies Android development status

## 28 December 2026 · Directory expansion and audio playback

The [community directory](https://github.com/ravinderthakur0/Quickies-RSS-Community/commit/602872b4d8e16a32155af1f85e26b456706596f8) now lists 1,249 news links and 87,266 audio links. Availability of the additions is untested. No publisher clearance is inferred. The source index workflow ran successfully. A local import and offline reopen test covered the full directory snapshot. Confirmed selections stay on the device. No new reporting service was added. Earlier counts and setup details below describe previous builds.

Settings offers independent audio tabs. First launch still shows each choice in sequence. New radio placeholders use six stable local patterns. Android build 10054 lacked the audio library's dynamically named transport drawables. Preserve them during shrinking. The player now uses native request headers and allows more time for HLS. Test media controls on a physical Samsung and iPhone, CBC Halifax playback, large selections and in-place upgrades. See [Flutter notes](flutter_app/INDEX.md).

## 27 December 2026 · Grouped imports and separate audio steps

The [community update](https://github.com/ravinderthakur0/Quickies-RSS-Community/commit/7ecb4d8541f2f1a8b3e310a878baed7095ca7960) preceded the reader update from Android build 10053. A Flutter smoke test using that directory snapshot staged all 738 news links across six countries and saved and reopened 3,697 audio choices. Halifax suggested 44 of 83 Canadian feeds. Select All covers the suggested area, national and international feeds. Extra provinces stay optional. Info buttons expose individual links.

Radio, News Briefs and Podcasts have separate confirmation or skip steps. Directory search runs on the device. The Android test build excludes the old artwork bundle and source lists. Publishers still host their own material. See [coverage and limits](flutter_app/RSS_COVERAGE.md) and [implementation notes](flutter_app/INDEX.md). Physical upgrade testing and live playback across regions remain open.

## 27 December 2026 · Public source imports

The [community directory](https://github.com/ravinderthakur0/Quickies-RSS-Community/commit/1839dd795cdedddab3440d9c1484af52c5d63781) distinguishes access from rights status. Checks of public HTTPS responses identified 738 news feeds and 572 audio links after merging one duplicate. Publisher rights remain unverified. 39 endpoints that failed checks stayed disabled. The separate review archive remains excluded.

The app suggests country-wide, international, provincial and selected city feeds. Other areas are optional. Prior selections take precedence in the same area. Both source pickers require an unchecked-by-default consent box and an explicit download action. The app stages only selected sources and applies them when setup finishes. Audio discovery remains global. Empty selections can be saved without importing anything.

A Flutter test against the directory snapshot staged all six countries and parsed the audio catalogue. Halifax had 44 suggested feeds out of 83 available in Canada. This verifies the import metadata. It does not certify publisher rights or continuous availability, playback or physical device behaviour. Build 10052 corresponds to the previous implementation at `a144327`.

## 27 December 2026 · Explicit source selection

The active Flutter app uses [Quickies RSS Community](https://github.com/ravinderthakur0/Quickies-RSS-Community/commit/256b49a51a4d50cb056ea198f42b41ad8ff28839) for publisher and audio imports. The previous Flutter build is `f02db83`. Missing asset metadata was recovered into the external catalogue and review files before removing the Flutter lists. Native reference apps remain intact.

New readers start with no publishers or audio providers. Returning readers review sources on upgrade. Custom additions, favourites and prior explicit imports stay on device. The final setup screen follows Audio Sources. Settings retains both pickers. GitHub failures leave saved choices usable. Firestore policy and disabled URLs still restrict results.

At migration, all 773 indexed feeds and 577 audio entries were awaiting rights review. No permission was granted by this change. Live Cloudflare radio discovery returned results. Podcast and brief queries were incomplete and empty. The owner can review individual sources using [the catalogue instructions](https://github.com/ravinderthakur0/Quickies-RSS-Community/blob/main/SCHEMA.md). Device verification of the signed integration update remains open.

## 26 December 2026 · News Sources and Audio Sources

The reader now asks for publishers after the region and before interests. Settings opens both source managers. User-selected feeds and global audio additions are stored locally. See [Flutter index](flutter_app/INDEX.md) for the import contract and cache policy. The [community directory](https://github.com/ravinderthakur0/Quickies-RSS-Community) at `84f1b3e` marks seeded feeds unverified with imports disabled. The audio file returned 404. Existing approved feeds, bundled audio and custom additions remain available. Verify permitted imports against live files when published.

The focused widget and repository tests covered five-step setup, recovery, scoped imports, permission checks, missing catalogues, offline audio, custom podcast entry and favourite retention. The [signed Android workflow](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/workflows/quickies-integration-download.yml) verifies the exact build commit, package, Firebase registration and certificate. Physical upgrade and playback approval remain open. Rollback source is `85cafed9b141f1aac06a7a0245941220a60967e7`.

## 25 December 2026 · Regional RSS and audio integration

[Signed arm64 APK 10050](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-rss-audio-10050/Quickies.apk) from `9af3689` passed [GitHub checks and signing](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51751775915). The public download returned HTTP 200 and 26,512,113 bytes. This integration package uses test ads. Verify notification and lock-screen playback on a physical device, including switching networks, queue navigation and pausing News Briefs. Radio failures get a bounded check of up to three streams. All must report 404 or 410 for two-hour suppression. The expanded player includes a source favorite and the navigation animation remains.

The owner approved rollout of automatic regional updates. Admin Add, Edit, Remove, Enable and Disable write a country revision transaction. New publishers and changed URLs require Enable. Worker version `c7570206-0293-41fb-b428-965dfc3fa6dd` checks revisions every 15 minutes. A matching phone can apply the changed slice directly in SQLite. A large edit or mismatched base uses the country snapshot. A missed push can recover through the daily revision check during reader use. The relay and Canada both reported revision 20 with 121 rows. Of those, 65 were nationwide. Region, city and topic filters determine the reader count. Device delivery and on-phone synchronization time remain unconfirmed. Rollback reference for relay and admin code is `d32c6d9`.

The missing audio_directory document was initialized with an empty block list and returned HTTP 200. The manual report collection returned no records during this check. The 81-second phone event could not be traced. The client counts final HTTP failures separately from transport errors and keeps cached stories until a versioned catalogue confirms removal.

The Play listing has the supplied eight phone images, the existing Quickies banner, updated English Canada descriptions and the verified public developer contact. Play disabled review submission and production access. No closed testers were opted in. Merchant setup is required for purchases. Regional charity links are independent of store billing. See [production configuration](PRODUCTION_CONFIG.md) before release work.

## Canadian RSS catalogue repair

The owner approved production catalogue revision 6. Six replacement publisher URLs passed the live admin checker. Matching Financial Post duplicates were merged. The full Canada batch reported 106 passed, 14 failed and one inconclusive across 121 enabled feeds. Remaining publisher blocks, empty feeds and missing endpoints require confirmed replacements. The bundled Canadian seed has the same URL repairs. All seven workbook checks passed. No APK was built.

## 25 December 2026 · Country-first RSS administration

The owner approved a Hosting-only redesign of the RSS feeds page. The country selector opens its published catalogue directly. Status filters, search and row actions share one compact list. Location filters derive provinces and cities from the saved country catalogue. The city list follows the selected province and includes newly imported cities automatically. Enable and Disable act immediately. The owner’s enable action records approval for an unreviewed feed and preserves its validation history. Explicitly restricted and retired feeds stay blocked. Test RSS is a separate, read-only browser check. CBC returns RSS to non-browser clients and omits the cross-origin header required by the admin browser. Excel import, exports, reports and legacy feeds remain under Excel & reports. Browser fixture checks covered both directions of toggling, country filters and 320–1440 px layouts. No live feed records or workbook contents were changed.

## 25 December 2026 · Windows continuation

[Signed Android integration APK, version code 10047](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51737530683/artifacts/17829184984) was built from `d4cde28` in GitHub Actions. Flutter analysis, automated checks, the exact test Firebase registration and the pinned distribution certificate passed. Google test ads are enabled. Owner phone checks for App Check, receipt delivery, silent RSS and background playback are pending.

An authenticated admin session verified the private reports view. The dashboard shows D1 importing, both audio catalogues partial and Weather connected through fixed read-only relay service bindings. No phone report had arrived during the check.

The approved free Cloudflare RSS relay is live with a 15-minute schedule. It rejects unattested requests. The dedicated service account passed named database access and an FCM validation without sending a notification. Initial cursors record all six current revisions, so existing revisions will not replay. Firebase Anonymous sign-in and the signed Android integration flags are active. A physical-device test is still required to prove an accepted manual receipt and silent FCM delivery.

The approved Firestore rules and Admin Hosting update are live. The named database kept its existing admin-only RSS probe. All nine demo rules tests passed. Guests can query enabled audio sources (HTTP 200, currently empty) and still receive 403 for private manual reports. The optional audio and editorial configuration documents are absent (HTTP 404). The new admin diagnostics module serves over HTTPS. The relay and an attested device report remain unverified.

Synced the existing Flutter checkout to `c875137` and reapplied the Windows edits from local recovery stash `926b3b4`. The [stable Android APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-stable-c875137/Quickies.apk) matches the pinned distribution SHA-256 certificate for `online.quickies.migration.quickies.finaltest`. The supplied Firebase mobile registrations match the live apps, and GitHub Actions holds the app IDs and restricted client keys. Android Play Integrity, iOS DeviceCheck and web reCAPTCHA Enterprise registrations exist. Firestore and Authentication App Check enforcement remain off.

Before the approved rollout, the live named Firestore rules lacked the checked-in audio and manual-report rules. Canada returns 200, public audio configuration returns 403 and the editorial document returns 404. The previous admin deployment lacked the diagnostics module. The former Functions reporter returned 404 and the dedicated relay Worker and anonymous sign-in were not yet active. The apex has no public IPv4 answer and `www` is absent. The audio Worker reports `503 importing` on health while search returns partial radio and empty podcast/briefing results. The independent Windows D1 importer and its checkpoint were untouched.

The app coalesces missing editorial reads, keeps cached content through an outage, limits background RSS joins and uses connectivity events for recovery. Client audio searches use available alternatives while D1 is incomplete. The existing Android foreground media service and iOS background audio now retain playback intent through buffering and try the same stream during network handover. The admin shows the latest private manual receipt. Live publication, signed-device push, report ingestion and physical lock-screen playback still need the [activation and device checks](cloudflare/rss-bridge/ACTIVATION.md).

## December 25, 2026 · Stabilization and backend checks

The Canada snapshot was revision 1 with 122 enabled approved rows. The Halifax selection includes 66 nationwide, three province-wide and two city feeds. Published national and NS queries returned 200. Audio configuration and enabled audio queries returned 403, radio and editorial configuration returned 404, and the default report callable returned 404. D1 health reported importing with partial radio results and no podcast or brief samples. Live partial search filters, pagination, four external directory endpoints and three sample briefing audio headers passed.

Android CI uses the existing repository signing secret and verifies the pinned certificate for the isolated Flutter package. Temporary signing keys used by earlier Flutter runs are unavailable. Keep old installations intact. Physical upgrade, media playback, app attestation, FCM delivery and confirmed report ingestion require device and operator access. See the [activation steps](cloudflare/rss-bridge/ACTIVATION.md). Previous source is `a52567f`. No billing or production deployment changes.

## 24 December 2026 · Reader recovery and diagnostic test builds

Settings recovery, local audio fallback and technical logging follow the [previous build](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/tag/quickies-backend-725f9be). See [Flutter index](flutter_app/INDEX.md). Rollback source is `1e493e3`. Device approval and live reporting checks remain open.

For manual reports configure the existing RSS reports flag and registered Firebase clients, App Check, Firebase anonymous authentication, the revised reportRssHealth callable and Firestore rules. The client requests a temporary anonymous session only during Send and requests account removal afterwards. No session credentials go into SQLite. Use server-side cleanup for orphaned anonymous accounts and expired `client_health_manual` and `client_health_limits` records (`expiresAt`). No deployment or paid services enabled.

Server limits are one accepted manual report per random installation key and anonymous account in a rolling 24 hours, 50 per UTC hour and 500 per UTC day globally. A reinstall can reset the key. Only portal administrators can read reports. Catalogue fields are local revision, cached feed count, server revision and server feed count in that order. Missing values are zero. Logs on the device retain up to seven UTC dates. The manual upload sends only typed counters and coarse error categories. Weekly receipts keep their existing protocol.

## 24 December 2026 · Backend integration and diagnostics

[App source 725f9be](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/tag/quickies-backend-725f9be) passed analysis and [56 Flutter tests](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51641903886). The [Android test APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-backend-725f9be/Quickies.apk) has a different certificate than 25c2a59. Local tests passed for 28 backend and admin cases and 9 demo rules cases. The [unsigned device IPA](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-backend-725f9be/Quickies-Unsigned.ipa) passed ARM64, iPhoneOS and archive checks in [CI at 2e6c46e](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51644978604). Only workflow and status files changed since the APK build. The release IPA SHA-256 matches the CI download (`280c395c3e0811cf9ba6832e6fbc938701bfdd2402e2378df5052c9d087322ba`). Apple signing is still required.

The website could not be reached during the follow-up check. No repository variables were listed for the optional privacy and terms URLs. Verify the published pages before configuring those links.

Shared client registration, silent RSS revision handling and weekly report receipts use the existing Firebase or relay path. The authenticated admin portal has **Backend Diagnostics**. Long-press the introductory row in **Settings → About Quickies** for on-demand device checks and text export. See the [release checklist](cloudflare/rss-bridge/README.md) and [test builds](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases) for the source tag and CI results. Rollback to `25c2a59`.

Read-only checks found revision 1 in six country catalogues, the admin domain authorized in Firebase Auth, and a weather forecast. The D1 endpoint reported importing. Radio returned a partial result, with no podcast or brief results in the samples. The default reporting endpoint returned 404. No production deployment, credential changes, paid services or store publication. The demo rules tests verified receipt deduplication and administrator-only access. Live APNs/FCM, App Check uploads and an authenticated admin round trip still need registered builds and a configured backend. Neither test build has physical owner approval.

## 24 December 2026 · Reader stability

[25c2a59](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/tag/quickies-stability-25c2a59) passed Flutter analysis and 54 tests. The APK uses a different CI test certificate than c627628. macOS runner capacity prevented the separate stability IPA. The following combined build includes those changes. Startup no longer waits on the whole cache or media session. Database reopens, interrupted setup, reading-only themes, manual country selection, RSS quality and local diagnostics have regression coverage. The original device hang was not reproduced. Rollback tag `quickies-recovery-pre-stability-af66bb7`.

## 23 December 2026 · Settings, voluntary support and country-aware interests

[Build c627628](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/tag/quickies-support-c627628) includes a test APK and unsigned ARM64 device IPA. Both downloads and checksums verified. [Android checks](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51497083434) passed analysis, 50 Flutter tests and the workflow backend checks. [iOS](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51497408123/attempts/2) compiled after a runner capacity retry.

Settings now includes dynamic theme labels, support, direct charity links and native sharing. Store checkout remains disabled pending [payment setup](PAYMENTS.md). No deployment or store publication. Confirm website DNS, charity redirects, signed device testing and payment approvals. Monthly plans require recurring value. Setup and tabs use eligible feeds across six countries. Background SQLite connections are isolated. The exact device save exception remains unconfirmed. Rollback tag is `quickies-android-dff2c03-51478019903`.

## 23 December 2026 · Audio refinements

[Build dff2c03](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51478019903) passed analysis and 47 Flutter tests. [ARM64 test APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-android-dff2c03-51478019903/Quickies.apk) verified by checksum. The compact player stays in Audio and navigation reflects all playback. Failed items hide on return for up to 24 hours with fresh search and successful retry available. Physical checks pending. Rollback to the owner-tested player at `dc90ede`.

## 23 December 2026 · Audio player

[Build dc90ede](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51468884497) passed Flutter analysis, all 45 tests and Android packaging after the artwork fixture fix. [Direct ARM64 APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-android-dc90ede-51468884497/Quickies.apk). Release checksum matched the workflow artifact.

The owner reported that the previous app and automatic skipping work well. The shared Flutter player now opens compactly above navigation and expands for live radio waves, spoken seeking, the sleep timer and Up Next. The existing recovery budget is unchanged. Android and iOS physical checks remain open. Rollback tag is `quickies-android-efbe377-51449887695`.

## 23 December 2026 · Flutter playback and feed recovery

[Android build efbe377](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/51449887695) passed analysis, tests and packaging. [Download the ARM64 test APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-android-efbe377-51449887695/Quickies.apk). Physical Android and iPhone checks remain pending.

The Android and iOS Flutter player now tries alternate streams and subsequent queue items within a bounded recovery budget. Feed preparation reuses saved results, retries interruptions once automatically and lets readers restart failed work. The location and weather cache policy is unchanged. See the Flutter index for test coverage and device checks. Roll back to `quickies-android-1329233-50820711326-2`. No backend changes or production release.

## 21 December 2026 · Final polish

The display name is Quickies on both platforms. Setup, manual refresh, location selection, loading-card contrast and artwork reuse preserve the existing reader and playback flows. The Android workflow produces an isolated test APK. The iPhone workflow packages an unsigned device build. Approved external legal pages are configured through the optional build variables documented in the [Flutter index](flutter_app/INDEX.md).

## 20 December 2026 · Repository of record

[Quickies](https://github.com/ravinderthakur0/qucikeisapp_chatgpt) is the only official repository. All development and release workflows use `main`, the sole branch and GitHub default. The latest verified working app is `8fecf0f9deab7cdeb6bcfa9bcdc8de240913e79d`. Its test APK and older build records remain in the official release history.

Older Quickies repositories are under dependency review. The legacy Firebase project has deployed resources, and the older Ionic repository has a configured Appflow webhook. Legacy source and signing material must be retained in private recovery storage while ownership and deployment dependencies are resolved.

## 20 December 2026 · Branding and reader readiness

The Flutter app on `main` uses the supplied Quickies artwork and #A71313. The news reader publishes only image-ready stories, with optional early setup entry after six ready cards. About Quickies now includes configured source coverage and provider credits. See [the Flutter index](flutter_app/INDEX.md) for implementation details and release review requirements.

## 20 December 2026 · Active development

The GitHub default and sole development branch is `main`. It carries the verified Flutter app from `quickies/final-preparation`. Its physically tested baseline is `39774ce`. Recovery refs include `quickies-approved-39774ce` and `quickies-recovery-main-204cfa8`. Historical branch tips are preserved by recovery tags. The current Flutter build workflow runs on demand from `main`. Notes below this entry describe historical development.

This change starts country and location news scans during onboarding and resumes durable progress on Screen 4. It adds an optional shared-player radio preview, imports the 171 curated channels and local artwork, and broadens audio search when filters return no match. Flutter analysis, the automated suites and package checks passed at `6e8950d796153e936161c14be7f4af7c9e94c56c`. [Android physical-test APK](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/download/quickies-onboarding-6e8950d/Quickies.apk). The APK uses Google test ads. Physical device validation of this follow-up is pending.

## 18 December 2026 · Flutter reader integration

Local work on quickies/dashboard-ai-insights, base and rollback reference 4b6fa42. Added editable six-country onboarding, 16-topic filtering, workbook import and export, a staged refresh queue and admin health reporting. Workbook comparison confirmed 774 primary and 467 low-priority URLs. The demo Firestore emulator accepted all six documents and retained counters across transactions. Flutter analysis passed, along with 33 Flutter tests, 13 admin tests, 9 rules tests and 4 backend policy tests. The Android debug APK built and its packaged six JSON files contained all 1,241 distinct URLs. No push, deployment, release, production data change or owner device approval. See [rollout and limitations](flutter_app/RSS_COVERAGE.md) for publisher review, App Check and activation requirements.


At that checkpoint the development branch was `quickies-ui-polish`, based on `e5ecdd0`. The published signed APK remains available on the [latest release](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/releases/latest/download/Quickies.apk). Main-branch APK automation retains the existing application ID, version scheme and signing certificate.

- The branch keeps the home icon, playback pulse, overlapping article photo panels, grouped reactions and quiet bookmark/favourite interactions. Article reports let readers pick a reason, save a local copy and choose a recipient in Android's share sheet. RSS and existing Room rows use the same text cleanup.
- The native AI borders respect the active pager, clipping, foreground lifecycle and animator scale. Profile has dedicated saved articles, appearance, preferences, storage and Intelligence pages. Intelligence counts confirmed new server results on this device per UTC day. The current server interface does not expose account-wide remaining quota. The hidden Telegram delivery controls are under About Quickies.
- Live Radio searches [Radio Browser](https://api.radio-browser.info/) and the independent [Xiph Icecast directory](https://dir.xiph.org/). [Radio Paradise](https://radioparadise.com/listen/stream-links) publishes the five included M3U links for third-party players. All five playlists responded and their HTTPS streams returned AAC audio. Radio Browser's Punjabi language search returned HTTPS entries across eight countries. The Icecast endpoint returned a full directory with HTTPS mounts, and the listed KracRadio Jazz stream returned MP3 audio. Radio plays streams directly from their sources.
- Custom stations, their favourites and playback history stay on-device. Station verification prepares the audio with Android MediaPlayer. The editor accepts HTTPS audio and supported playlists, with an explicit save-anyway option for streams that cannot be verified at the time.
- Debug and unsigned release APK builds passed on JDK 21. All 13 Android JVM/Robolectric tests, 4 backend policy tests, and 6 demo Firestore rules tests passed. The guest build was verified using the application ID `com.aistudio.quickiesnews.krxvpz`. Production Firebase and live Gemini require the authorized client configuration described in the README. The local software emulator did not expose a usable ADB connection, so on-device UI and playback smoke tests remain unverified.

## Flutter development · December 17, 2026

The local Flutter working tree extends `main` at `faad79d0d101e672f83791e69dab4b9a75d0fa84` with scoped international RSS, incremental news and audio pages, first-use catalogue extraction and bounded artwork. Flutter 3.50.3 analysis and 20 tests passed. See the [migration index](flutter_app/INDEX.md) and [publisher coverage record](flutter_app/RSS_COVERAGE.md) for verification and rollout gaps. Release approval, regional source clearance and physical device parity are pending.

The recovery checkpoint for the working Flutter startup changes is 739a643de6caa36ea02ec0310b01d4e8ecf7b2c4 on main. The local follow-up retains merged publisher artwork alternatives, shares thumbnail downloads, and isolates RSS completion across views. It preserves progressive news, country labels and the existing audio database. Flutter 3.50.3 analysis, 20 Flutter tests, 12 admin tests, nine demo rules tests and the Android debug build passed. A fresh offline emulator profile verified location denial, Canada, India and USA labels, the shared audio Language control, BBC search, pagination and repeat launch. Physical playback and live artwork acceptance remain open. The SQLite snapshot is unchanged. See the migration index for device validation and remaining coverage gaps. A follow-up push still requires owner approval.

The latest local follow-up keeps podcast thumbnails stable when rows return and requires Show More for each additional audio page. News combines the live admin list with the same bundled RSS catalogue used by Kotlin, starts without waiting for location and retries an empty first refresh. Canada and U.S. public configurations and admin hosting responded. India's public configuration currently returns HTTP 403. The debug build remains separate from the production Android app and its saved data.

## December 17, 2026 — Flutter publication review

GitHub main recovery checkpoint cff5522698ea15b8dc9df5ff1fe0aa62f40fd9cb precedes the local Daily, weather, Markets, research popup, reader and audio updates. Flutter analysis, 26 Flutter tests, 12 admin tests, 9 demo rules tests and the Android migration debug build passed. The offline emulator opened the dashboard twice and reached manual podcast pagination. Production India and audio directory reads returned 403, radio and editorial returned 404. See [the release audit](flutter_app/INDEX.md) for the exact component map, licensing limits, timing evidence and open account, signing, physical device and iOS checks. Owner approval is required for a subsequent push, deployment or publication.
