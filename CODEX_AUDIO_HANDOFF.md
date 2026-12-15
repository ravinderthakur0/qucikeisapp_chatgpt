# Quickies audio catalogue — continue from this implementation

## Start here

The user asked ChatGPT to put the researched sources and internal reliability fixes directly into the repository, then let Codex inspect, compile and supply **one test APK**. The implementation is already in this branch. Do not restart the research or reimplement the changes below.

- Repository: `ravinderthakur0/qucikeisapp_chatgpt`.
- Working branch: `codex/audio-catalogue-expansion-2026-12-14`.
- Inspected base: `2e614baa9cef2686ed1d4a4416a9878a980cbd05` on `main`.
- Approved APK reference: `quickies-audio-test-10039`.
- Stable backup: `stable-dec14-radio-news-briefs-podcasts-first-build`.
- Application ID, pinned signing certificate, current screens, navigation and controls are preserved.

Read `AGENTS.md`, inspect this branch's diff against its base, and check for newer work before integrating. Preserve unrelated work and the approved release. This change has not deployed Firebase or replaced the published APK.

## What is implemented

### Bundled data

`app/src/main/assets/audio/catalogue-v1.json` contains **459 new records: 129 news briefing feeds and 330 podcast feeds**, spanning **63 publisher-origin country/edition codes and 45 base languages**. It is **142,252 bytes**, about 139 KiB, before APK compression. The seven existing bundled sources remain, giving **466 sources: 130 briefs and 336 podcasts**, before any administrator overrides.

The larger research snapshot is `docs/audio/catalogue-research-2026-12-14.json`: **622 distinct feed records**, including 160 briefing records and 462 podcasts. It includes actual feed links, source/publisher links, country/language basis, verification status, dates, duration samples and exclusion reasons.

The active asset excludes 45 held entries, 108 optional archives and 10 briefing feeds with unverified duration. Do not enable those merely to increase a counter. Existing source identities and terms remain intact. There is no claim of 196-country coverage or universal licensing clearance.

`scripts/build-audio-catalogue.py` deterministically generates the small asset from that snapshot. `--check` verifies the checked-in asset without network requests. Verified redirects/aliases are included where observed. Audio files, signed episode URLs and full episode archives are not packaged.

### Internal app behavior

- `AudioSources.kt`: bounded, cached asset loading; record validation; safe fallback to the original seven sources if the asset is invalid; verified alias support.
- `AudioDirectory.kt`: local paging beyond 80 results; a finite 200-result Apple discovery snapshot; cached results and failure/rate-limit cooldown; correct end-of-results; structured filtering after known metadata enrichment. Apple storefront country is not treated as programme origin. Provider text relevance is preserved.
- Identity matching uses canonical feeds, verified aliases, show-level GUIDs and directory IDs. Identical titles alone do not merge shows. A feed's `atom:self` cannot silently change a saved identity.
- `AudioSettingsRepository.kt`: Firestore source paging in 150-record queries, bounded at 20 pages / 3000 remote records; cached provider flags and blocked hashes; listener cancellation and stale-callback checks; preservation of the last complete source list while replacement pages are pending or fail. The database remains the existing named Quickies database.
- Briefings require valid short duration, a non-future date within 72 hours and an eligible audio enclosure. Narrow trailer/promotion checks avoid treating an app advert as current news. Existing podcast handling still permits unknown durations.
- The BBC exception is restricted to its observed `open.live.bbc.co.uk/mediaselector/.../proto/http/...` route, requesting HTTPS and `/proto/https/`. It does not globally enable cleartext or rewrite unrelated hosts.
- Existing bounded feed requests, feed cache, cancellation and 12-source briefing-queue limit remain. New briefing defaults are featured and use an origin-country round robin within each language for queue priority.
- `RadioPlaybackService.kt`: playback intent guards prevent late preparation/error/completion/retry callbacks from restarting audio after pause, stop, permanent focus loss or headphone removal. Normal transient focus recovery and natural queue advancement remain. Focus denial clears buffering and updates MediaSession state.
- Two screen files contain only identity-comparison/import changes for favourites and heart state. There is **no layout or visual redesign**.

### Existing web admin

`admin-web/portal.mjs` now pages sources by kind/document ID instead of loading only 250. Disable, remove and URL replacement update the existing blocked hashes atomically with the source write; enable removes the matching block. Provider settings are preserved. This prevents a bundled default from reappearing after an admin disables its override.

The existing Firestore maximum of 150 blocked hashes is unchanged. Exceeding it fails the transaction visibly without partially changing data. The portal also has an explicit bounded maximum of 100 pages of 150 records. No Firebase rules, administrator identity, billing, domain or deployment configuration was changed.

## Verification already performed

- Research checks found valid RSS/audio-enclosure metadata for 600 of 622 records.
- 52 selected non-BBC audio URLs returned bounded HTTP 206 audio responses; 20 of 21 tested BBC HTTPS routes returned bounded audio responses. These were at most 2048-byte checks, **not full decoding or Android playback**. A failed BBC source stays held.
- The generated asset passes deterministic `--check`, schema/identity review and size limits.
- `git diff --check` and Node 22 syntax checks pass.
- All seven reproducible admin data-path tests in `scripts/audio-admin.test.mjs` passed under Node 22.
- Focused Android tests were added for actual packaged-asset loading, pagination (including `AudioSourcePaginationTest`), filtering, identity/alias/favourite preservation, briefing eligibility, provider settings and playback intent. These tests have not executed here.

**Android compilation and Android tests have not run in this environment.** JDK 21 was present. The required `bash scripts/setup-android.sh` downloaded and checksum-verified its pinned tools archive, then the Google Android CLI download failed with `Connection refused`. No Android build success or APK claim is made. Do not disable TLS verification or replace the signing key to work around that environment issue.

## Your next steps

1. Inspect the diff and run the focused checks below. Fix concrete defects in this scope. Use the existing JDK 21/Node 22/Gradle/npm setup and dependencies. Do not redesign the player or app, add a new framework, invent more sources, or repeat the large research crawl.
2. Use a functioning Android build environment to compile and execute the new tests. Run the repository's required release gates before promotion. Keep the original application ID and certificate, and use a versionCode greater than the installed build 10039 so the APK can update it. The default local versionCode 3 is for compilation checks, not an installable update over that release.
3. Exercise the small device/emulator checklist below. Be explicit about checks that could not be run. Do not call the app crash-proof or every feed playable merely because a build succeeds.
4. Produce one installable test APK through the existing approved signing process, and give the user its single link plus a short result/blocker. Keep source changes and test evidence in GitHub; no DOCX, alternative APK variants or duplicate report downloads.

```bash
python3 scripts/build-audio-catalogue.py --check
node --check admin-web/portal.mjs
node --test scripts/audio-admin.test.mjs
bash scripts/setup-android.sh
./gradlew --no-daemon --console=plain :app:assembleDebug :app:testDebugUnitTest
```

The existing workflow builds any manually selected ref, but its signing job allows only explicitly listed branches. A dispatch on this new branch alone will produce an unsigned build artifact. **Use the existing authorized test/signing path after inspecting its current head; do not force-push it, create a replacement signing key, or merge to main solely to obtain signing.** Existing backend/rules/release gates still apply where the workflow requires them.

### Focused acceptance checks

- Fresh install shows the bundled catalogue without waiting for Firebase; no download of all shows' episodes or artwork. Test the existing Canada/India/language filters and scrolling/load-more past 80 results.
- Existing favourites, hearts and saved progress survive an update, including a verified old/new feed alias. Unrelated shows with the same title remain separate.
- Test one Canadian English bulletin, one Indian business bulletin, Punjabi/Hindi programme metadata, a BBC podcast and a non-English podcast. Short news is not relabelled from long talk programmes.
- Empty/failed Apple search, HTTP 429, offline mode, malformed RSS, expired/404 media and broken artwork keep the app responsive and preserve useful cached data. A publisher outage may end playback gracefully; it must not restart an unrelated programme without the existing queue policy.
- For Firestore pagination, use emulator/demo data beyond 150 records. Insert/delete around page boundaries, interrupt a replacement page request, and check that previous rows remain while replacements are pending. Confirm disabled bundled sources remain suppressed offline and that restored/config-deleted states resolve correctly.
- Pause, stop, headphone removal, permanent/transient focus loss, retry while buffering and late player callbacks do not produce surprise playback. Confirm notification/lock-screen actions on a phone.
- Admin enable/disable/remove updates sources and suppression together. Test 150-block capacity with no partial write. Test source changes beyond the first page. Use the demo project for rules tests.

## Fixed scope and limits

This is a catalogue and internal data/reliability update. It does not add paid APIs, deploy a new backend, migrate Firebase, alter radio directories, change the theme or add screens. Existing radio directory providers and search controls are retained. Small metadata is bundled; live/latest audio still needs publisher access and a network connection.

Production Quickies uses `quickiesnewsapp` and database `ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a`. The separate STB Dating project `quickies-oy4lg` is outside this task.

Public RSS is evidence of availability, not a blanket commercial licence. Keep attribution, publisher links and restrictions; review terms before a production distribution decision. Country means verified publisher/programme origin or edition, not every country discussed or an Apple storefront. Unknown metadata stays unknown. The Indian business addition is not claimed as comprehensive Indian general news.
