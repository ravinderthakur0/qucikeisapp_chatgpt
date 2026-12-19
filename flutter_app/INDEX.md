# Quickies Flutter index

## 18 December · Six-country reader

- See [RSS_COVERAGE.md](RSS_COVERAGE.md) for row counts, permissions and the release gates. Base 4b6fa42. Archived clients retain access to their own legacy config.
- lib/features/settings/presentation/rss_setup.dart and data/reader_settings.dart own the three-step setup, permission request and editable preferences. lib/app/quickies_runtime.dart blocks initial RSS until a saved selection exists. The background worker checks the stored revision.
- assets/news/rss-*.json, regions.json and lib/features/news/data/news_sources.dart implement the workbook contract. news_repository.dart, rss_decoder.dart, news_controller.dart and news_screen.dart handle priority, cache isolation, image validation and visible loading states.
- admin-web/prioritized.mjs and portal.mjs own priority import, review and export. lib/features/news/data/rss_health.dart stores observations for functions/rss-health.js and the existing Firestore database. Tests include test/prioritized_rss_test.dart, scripts/feed-workbook.test.mjs and firestore.test.js. RSS Hosting and Firestore are deployed. Device reporting, admin sign-in and physical upgrade validation remain open.

## Release candidate · 18 December 2026

Flutter is the only active app. The old reader classifier and default-feeds.json were removed. lib/core/data/bounded_http.dart and quickies_store.dart support synchronization and lease renewal. lib/features/news/ads/demo_feed_ad.dart and news_screen.dart handle ready placements after five stories, including the final group. Test coverage includes dashboard_release_test.dart and news_startup_test.dart. functions/rss-health.test.js checks batch replay. scripts/check-flutter-package.py verifies all six packaged catalogues. The portal replaces feed-workbook.mjs with prioritized.mjs. Release identity and version live in android/app/build.gradle.kts, AndroidManifest.xml and pubspec.yaml. See .github/workflows/flutter.yml and both scripts/sign-*.sh for signing. Audio matches 4b6fa42.

The following inventory is historical. Standalone native paths refer to archived source. The active Android and iOS host projects are inside flutter_app.

## Phase 1 — native reference inventory

| Slice | Native entry points and data owners | Behavior to preserve |
| --- | --- | --- |
| Application, navigation, settings | Android `MainActivity.kt`, `QuickiesApplication.kt`, `ui/screens/QuickiesAppShell.kt`, `ProfileScreen.kt`, `LocalRegionPicker.kt`; iOS `QuickiesApp.swift` | Guest startup, cloud session when configured, persistent custom tab order/visibility, three bottom destinations, audio mini-player across tabs, back behavior, compact gestures, profile/preferences/about/sources/licences, refresh entry, optional developer diagnostics |
| News data | Android `data/rss/{BundledNewsCatalogue,PublicRssFeedService,RssFeedParser,RssCategorizer,StoryClusterEngine}.kt`, `data/repository/{QuickiesRepository,ReaderContent,NewsRefreshWorker,ReaderPreferences}.kt`, `ui/viewmodel/QuickiesViewModel.kt`; iOS `NewsReader.swift`, `RssNewsDecoder.swift`, `PublicQuickiesConfig.swift` | Bundled and admin-managed news, local sources, independent refresh failures, cached guest feed, image eligibility, canonical URL and title clustering, linked related coverage, feed/category selection, official refresh reporting, ranking and retention, saved articles, hidden articles and publishers |
| News cards and routes | Android `NewsFeedScreen.kt`, `FeedEdgeEffect.kt`, `StoryReadingCard.kt`, `StoryDetailsSheet.kt`, `ReportArticleDialog.kt`, `sharing/SharedArticleLink.kt`; iOS `NewsScreen.swift`, `SharedLinks.swift`; contract `web-links/` | Horizontal category and vertical snap paging, stable reading position, full bleed hero and seam, coverage and archive actions, report and share, bookmark toggle, publisher link, narration, cold/warm article links and cached article matching |
| Daily | Android `daily/QuickiesDaily.kt`, `DailyGlassPanels.kt`, `DailyData.kt`, `DailyEditorial.kt`, `DailySectionPreferences.kt`, `DailyWeather{Location,Permission,Section}.kt`, `UsDailyWeather.kt`, `WeatherGlassIcon.kt`, `EcbRates.kt`; iOS `Daily{Card,Weather,MarketBlock,Preferences}.swift` | One leading My Feed card, local day/DST, glass and motion settings, automatic foreground CA/US weather and regional fallback, active alerts, audio briefing play/pause, actual regional headings opening local articles, index links, holidays/festivals, dated facts/words and motivation, compatible toggles |
| Directory and radio | Android `data/radio/{CuratedRadio,LocalRadioStations,RadioBrowserApi,RadioLogos,RadioMetadata,RadioStreams,WorldwideRadioDirectory}.kt`, `RadioScreen.kt`, `AudioFilterOptions.kt`; iOS `AudioCatalogue.swift`, `AudioScreen.swift` | Verified curated stations, Radio Browser, Online Radios, Icecast and broadcaster streams, debounced lookup/pagination/metadata/attribution, filtering across language/country/category, favorites, recent stations, add/edit/remove verified manual sources, fallback stream failover |
| Podcasts and News Briefs | Android `audio/{AudioDirectory,AudioModels,AudioSearchIndex,AudioSettingsRepository,AudioSources}.kt`, `AudioScreen.kt`; iOS `AudioCatalogue.swift`, `AudioScreen.swift` | Bundled catalogues plus published configuration and Apple discovery, search aliases/fuzzy relevance, episode RSS and paging, show favourites in a unified list, latest briefings queue, country/language recommendations, position/speed/seek/next |
| Playback OS services | Android `radio/{RadioPlaybackController,RadioPlaybackService}.kt`, `audio/ArticleNarrator.kt`, `AndroidManifest.xml`; iOS `AudioPlayer.swift`, `project.yml` | One active source, audio focus and disconnection, native media controls, background/lock-screen/Bluetooth, sleep timer, resume and failure transitions, suspend playback for article narration |
| Research | Android `data/ai/ExternalStoryPrompt.kt`, `StoryReadingCard.kt`, `ui/glass/{AmoebaAiButton,GlassMotion}.kt`; iOS `NewsScreen.swift`, `GlassOrb.swift`; text `functions/master-prompt.txt` and `admin-web/default-research.json` | External ChatGPT/Perplexity/Grok research, provider URL, accurate article/related context, admin/default/custom instruction precedence, prompt copy, accessible gesture and reduced motion |
| Ads, alerts and cloud | Android `NativeFeedAds.kt`, `news feed/viewmodel/shell`, `firebase/{AppCheckConfig,FirestoreErrorHandler}.kt`, `data/repository/ReaderContent.kt`; iOS `DemoNativeAd.swift`, `PublicQuickiesConfig.swift`; `firestore.rules` | Published defaults and per-region content; demo/production SDK IDs and consent; ad preload/placement without blank pages; sponsorships/announcements, real channels only, app-check and privacy behavior without changing production rules |
| Theme, resources, tooling | Android `ui/theme/{Color,Type,Theme,MonochromeContent}.kt` and original fonts, android resources; iOS XcodeGen and assets; `shared/src/commonMain/` | Preserve reading theme versus black chrome, Quickies red, Plus Jakarta Sans/Fraunces where used, accessibility scaling, platform safe areas, per-platform packaging, account identity/upgrade compatibility |

Android Kotlin paths above start at `app/src/main/java/com/example/` except the manifest under `app/src/main/`. Swift source paths start at `ios/Quickies/`. For the reference's actual build identities see `app/build.gradle.kts`, `ios/project.yml` and `.github/workflows/`.

### Models to port

- News: `Article`, `RssFeed`, `AppConfig`, `UserProfile`, `SavedArticle`, `NewsRegion`, `StoryCluster`, `ParsedRssItem`, `RssFetchResult`, `PublicRssSource`, `FeedRefreshProgress`, `ReaderContent`, `Interest`, `RankingWeights`, `ArchiveSearchFilter`, and load/error and detail options. Shared `SharedStory`; Swift `NewsStory`, `FeedSource`, `ReaderRegion`.
- Audio: `RadioStation`, `FavoriteStation`, `RadioFilters`, `RadioPage`, `RadioSearchUpdate`, `RadioDirectoryState`, `RadioPlaybackState`, `AudioSection`, `AudioShow`, `AudioEpisode`, `EpisodeFeed`, `AudioSearch`, `AudioDirectoryPage`, `AudioSettings`, `SpokenTrack`, and `AudioQueue`. Swift sources, tracks and queues live in `AudioCatalogue.swift` and `AudioPlayer.swift`.
- Daily: `ForecastCity`, `HourlyWeather`, `WeatherAlert`, `DailyWeather`, `DailyPlace`, `DailyEvent`, legacy `DailyRate` and `CalendarHoliday`; Swift readings and preferences live in the matching Daily files.
- Identity contracts: `shared/src/commonMain/kotlin/quickies/core/{ArticleLink,ReaderCore,DailyHoliday,DailyMarket}.kt`.

### Legacy data and upgrade contracts

| Storage | Location and compatibility rule |
| --- | --- |
| Cached news | `quickies_offline_cache.db/cached_articles`; v2 canonical URL-derived keys, publication-ms index, related fields/image eligibility, bounded cleanup. v1 rows require URL rekeying on import. |
| Saved articles | `quickies_offline_cache.db/local_saved_articles`; preserve article identity, saved time, all original article/attribution data. Swift JSON `quickies_bookmarks` in UserDefaults. |
| Station favorites | `quickies_offline_cache.db/local_favorite_stations`; preserve station UUID, stream, region/tags and saved time. |
| Reader preferences | `quickies_beta` Android preferences for region/categories/theme, research prompts, hiding, interests and manual radio; iOS `quickies_dark_theme`, `quickies_region` and other UserDefaults. |
| Daily state and weather | `quickies_daily` selects sections including legacy `section_Today in history`, weather opt-out, forecasts, alerts and retry TTL. Swift `quickies_daily_disabled`, city/weather/market cache keys. |
| Audio preferences | `quickies_audio_directory_settings`, `quickies_audio_favorites`, `quickies_played_briefings`, `quickies_audio_positions`, `radio_logo_failures`; Swift `quickies_audio_favourites`. |
| Diagnostics and reports | Android `developer_diagnostics` and `quickies_article_reports`; exclude internal and credential-bearing settings from data import. |
| Published backend | Named Firestore database `ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a` in `quickiesnewsapp`; `public_config`, `reader_content`, user contracts and bulletin configuration remain owned by the existing backend/rules. |
| Bundled resources | `app/src/main/assets/{news,audio,daily_facts.json,daily_words.json,weather-geomet-sites.json}`, `shared/content/`, original fonts and research prompt files. Preserve provenance and regenerate snapshots from the originals. |

### Lifecycle and parity checks

Compare old and new on the same devices and data. Capture the reader/daily/audio layouts in both themes at ordinary and large text scales. Cover guest and configured startup, foreground refresh/offline restoration, unpublished/invalid content, failed audio source/network recovery, permission denied and turned off, cold/warm shares, media interruptions, and old data imported twice without duplicate items. Keep verification builds independently installable until a signed Android in-place upgrade and a properly signed iOS device migration have passed.

## Flutter project map

- [AGENTS.md](AGENTS.md) defines the project boundaries and checkpoint rules.
- [INDEX.md](INDEX.md) maps all known native slices and records their Flutter counterparts.
- `.github/workflows/flutter-migration.yml` (repository root) is the migration-only scaffold/check pipeline.
- Phase 1 complete at the branch boundary. No Flutter behaviors have been claimed at this checkpoint.

### Phase 2 — Flutter composition

| Path | Responsibility |
| --- | --- |
| `pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `.gitignore` | Flutter package, pinned SDK workflow, analyzer, generated artifacts policy |
| `lib/main.dart`, `lib/app/quickies_app.dart` | Flutter root and app composition |
| `lib/app/tab_shell.dart` | Retained tab bodies, bottom chrome and optional audio player slot |
| `lib/core/theme/quickies_theme.dart`, `lib/core/widgets/glass_surface.dart`, `assets/fonts/` | Shared visual tokens and original font files |
| `test/navigation_test.dart` | Feed entry and Audio/Profile routing smoke test |

Platform projects are generated using the pinned Flutter SDK. The shell takes injected screens while each slice is brought over. At this stage the shell has no network or playback behavior.

### Phase 3 — data contracts and storage

- `lib/core/models/news_article.dart` and `catalogue.dart` define article, news source and playback records and URL/ID helpers. The native canonical fixture audit is still pending.
- `lib/core/state/load_state.dart` models loading/data/failure with a previous value for stale-while-refresh.
- `lib/core/data/bounded_http.dart` owns HTTP timeouts and response limits. `quickies_store.dart` owns the new SQLite database, a versioned document table, transactional writes, and cache-only pruning.
- `lib/core/platform/platform_services.dart` defines the allowed foreground location, open/share/copy, narration and legacy import calls. Device implementations are planned in Phase 10.
- `test/store_test.dart` checks cache isolation, replace and canonical IDs. The Flutter database is separate from Room and UserDefaults pending the read-only compatibility import.

The generated `android/` and `ios/` trees come from Flutter 3.50.3 and use the separate migration application identity. The first Phase 2 analyzer run flagged the SDK's deprecation of its Material entry point. The checkpoint now uses the Flutter team's standalone Material package and retains the same widgets. Both platform builds subsequently passed in Phase 11–12 checkpoints.

### Phase 4 — news data

- `assets/news/default-feeds.json` and `regions.json` are snapshots of the reference catalogues.
- `lib/features/news/data/rss_decoder.dart` decodes RSS/Atom fields, dates and image candidates. `news_sources.dart` combines bundled sources with published Firestore sources. `news_repository.dart` manages bounded refresh, conditional requests, image eligibility, cache and bookmarks.
- `lib/features/news/domain/story_cluster.dart` groups matching coverage through bounded candidate indexing. `lib/features/news/presentation/news_controller.dart` exposes cached/news state, refresh progress, selection and bookmarks.
- Per-device background scheduling, exact ranking, priorities, exclusions, Android's private-host DNS filtering and writable cloud profile parity are still open. This slice reads public Firestore configuration and does not deploy anything.

### Phase 5 — reader presentation

- `lib/features/news/domain/article_links.dart` validates and constructs the existing article-link contract without adding backend writes.
- `lib/features/news/presentation/news_screen.dart` adds category and story swiping, per-category pager state, pull-independent refresh responses, saved/share/narration/actions, coverage and research/Daily slots.
- `lib/features/news/presentation/story_reading_card.dart` implements the reading card, 41% image region, compact action seam and footer. Gesture handoff between a long summary and the pager, ad anchors, edge refresh, report delivery and screenshot parity still require focused work and testing.

Checkpoint for Phases 2–5: the Phase 3 analyzer and SQLite/widget tests passed on Linux. The Phase 4–5 analyzer found only multiline-style findings, corrected in the following checkpoint. `test/rss_reader_test.dart` verifies RSS dates, images, related coverage and article-share identity.

### Phase 6 — radio and shared audio engine

- `assets/audio/curated-radio.json` carries the verified Android curated streams. `lib/features/audio/domain/radio_station.dart` owns station data, filters and stable merge keys. `data/radio_directory.dart` combines curated/Radio Browser/Online Radios/Icecast/Radio Paradise with a bounded provider cache and local favorites/manual items.
- `lib/features/audio/data/quickies_audio_handler.dart` connects audio_service and just_audio for one queue, stream fallback, native-session metadata, progress, speed and sleep timer. Native manifests and two-target verification follow in Phase 10–11.
- `lib/features/audio/presentation/radio_screen.dart` adds radio search, playback entry, favorites, recently played and manual station actions. The nearest device behavior checks and full locale/filter option parity remain open.

The reader fixture caught Dart's HTTP-date exception on numeric time-zone offsets. The decoder now accepts that exception and explicitly applies the publisher offset.

### Phase 7 — podcasts and news briefings

- `assets/audio/catalogue-v1.json` and `popular-podcasts.json` preserve bundled show/feed IDs and the curated ranking hints.
- `lib/features/audio/domain/spoken_show.dart`, `data/spoken_directory.dart` implement show identity, bundled/Apple search, episode RSS, cache and saved shows. `presentation/spoken_screen.dart` adds browsing and the latest news queue.
- `lib/features/audio/presentation/audio_shell.dart` composes all three audio sections and attaches the shared mini-player, playback position/rate, queue reorder and sleep controls.
- Later checkpoints completed published audio overrides and unified favorites. Episode-feed pagination beyond the first retrieved document, richer provider metadata and played-briefing suppression remain open.

### Phase 8 — external research

- `assets/research/` contains the exact bundled reference instructions. `lib/features/research/data/research_prompt.dart` binds article context, chooses provider-specific instructions, handles the legacy/default/structured prompt and opens the original provider URLs, with long-prompt and Grok clipboard behavior.
- `lib/features/research/presentation/research_button.dart` provides the animated, accessible research menu. Its ticker stops off-screen, while backgrounded, and when reduced motion is requested.
- Phase 12 connects public editorial prompt configuration. Exact pixel/motion comparison remains open. No model inference or credential was added.

Audio checkpoint: the Flutter 3.50 analyzer identified a nullable cursor entry and the superseded reorder callback. Both were updated to the selected SDK API. Production feed integration remains untouched while these checks run.

### Phase 9 — application wiring and Daily/preferences

- `lib/app/quickies_runtime.dart` opens the SQLite-backed app, wires the migration slices, and manages foreground refresh lifecycle. `lib/main.dart` now starts the real runtime.
- `lib/features/settings/data/reader_settings.dart` persists theme, region, categories, hidden articles, daily switches and research preferences. `presentation/profile_screen.dart` adds profile, category order, preferences, saved articles, attribution and manual/GPS region selection. Additional regions were completed in Phase 12. Advanced personalization remains open.
- `assets/daily/` copies the dated facts, words, motivation and weather site IDs. `lib/features/daily/data/{daily_repository,daily_calendar}.dart` handles local content, forecasts and baseline holiday rules. `presentation/daily_card.dart` uses the shared glass treatment and audio engine, with publisher index links and direct local-reader routing.
- `lib/features/news/presentation/report_article_dialog.dart` saves a bounded local report and opens the share sheet. Nothing is submitted to a server.
- Detailed forecast and holiday behavior, animated weather and the exact Daily layout still require parity testing. A build under the migration package ID cannot replace or import the installed production app.

### Phase 10 — mobile platform bridges

- `lib/core/platform/mobile_services.dart` uses the Android/iOS foreground location, geocoding, TTS, native share sheet and external URL plugins. The article link contract is validated before displaying a saved or shared article.
- `lib/core/data/legacy_import.dart` and the platform entry points copy recognized same-sandbox data into SQLite. The native files stay intact, and completed imports record a local marker.
- `android/app/src/main/AndroidManifest.xml` and `ios/Runner/Info.plist` declare the applicable foreground permission, audio playback and link settings. Verified OS link association and in-place upgrade testing require the original identities and signing environment.

### Phase 11 — build and regression checks

- `.github/workflows/flutter-migration.yml` verifies the pinned SDK with static analysis and tests on Linux and builds separate Android and iOS verification artifacts. These use migration app identities and are never sent to an app store.

The Phase 10 check found a geocoding API change and a reader lint. The Android legacy importer now also checks saved podcast and briefing feeds and tolerates malformed optional radio lists.

### Phase 12 — parity fixes

- `lib/features/audio/presentation/audio_favorites.dart` is the same in-tab favorites list opened from Radio, News Briefs and Podcasts. It reads each existing favorite bucket, plays radio or the latest bulletin, and routes podcasts to the existing episode screen.
- `lib/features/news/ads/demo_feed_ad.dart` has an opt-in Google native test placement (`--dart-define=QUICKIES_DEMO_ADS=true`). It uses UMP and only inserts the first candidate slot if ready before the reader reaches it. Full feed cadence, creative presentation and on-device verification remain open.
- `lib/features/audio/data/quickies_audio_handler.dart` now honors pause during stream preparation and uses a playback generation to discard superseded opens. The reader pauses playback before narration and playback stops the narrator.
- The original `Local:<region>` category keys are now supported. Settings stores the additional regions and allows reorder, hide and removal without discarding the primary region. RSS refresh covers only selected regional scopes plus bundled national categories.
- `test/legacy_import_test.dart` exercises repeat startup against an in-memory SQLite store, including bookmarks, saved podcasts, regional tab order/visibility and malformed optional data.
- Published RSS configuration now uses scope-specific SQLite entries, a fifteen-minute freshness window and a last-known-good fallback. An empty or disabled admin source selection stays effective while bundled feeds remain available when the scope has never fetched valid configuration.
- `lib/features/news/domain/reader_ranking.dart` ports the native freshness, decay, unread and category-interest weighting into local, bounded storage. The controller caches clustered sections across progress-only updates. Remote engagement and weighted publisher popularity remain open.
- `lib/features/audio/data/published_audio.dart` reads the existing public audio configuration and enabled source collection using the same document-name pagination and limits as Android. The local cache preserves the last complete source set. Search honors provider flags and blocked canonical feeds.
- Radio and spoken search publish bundled matches first, then apply the server-configured results if the search is still current. `test/published_audio_test.dart` checks read-only Firestore query construction, concurrent request coalescing and cache reuse with a fake HTTP transport.
- `lib/features/audio/domain/spoken_search.dart` ports exact phrase, prefix and one-edit/transposition relevance. Podcasts use known feed metadata after discovery. Quickies Daily and the briefing queue share the same country/language-aware recommendation policy.
- Daily weather uses nearby NWS observations when fresh and shows NWS active alerts alongside the forecast. The Daily card reuses existing weather permission on load without triggering a new prompt, adds feels-like and condition-specific icons, and keeps the forecast label when live observations are unavailable.
- `lib/features/news/data/published_reader.dart` reads published articles, active announcements and editorial research strings from the existing public contracts. Announcements dismiss locally. Production sponsorship cadence and authenticated engagement remain separate parity items.

### Phase 13 — branch and verification record

- The migration branch starts at the audited native reference commit. The original app and its release workflows stay at their original paths.
- Checkpoint [49965264832](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/actions/runs/49965264832) passed analysis, five focused tests, Android Debug compilation and an unsigned iPhone device build. The latest source is checked independently. Superseded branch runs cancel automatically so only useful build reports accumulate.
- `test/spoken_search_test.dart` checks the basic podcast relevance order, aliases and adjacent-letter spelling mistakes.
- The app uses migration package IDs. An in-place update requires the original platform identities and signing, verification against actual user databases and device checks for background and lock-screen playback, deep-link association, location, motion, rendering and ads.
- Remaining native parity includes authenticated account and engagement behavior, remote sponsorship placement, some provider and podcast paging behavior, and exact weather, Daily and news-card visuals and gestures. Android background refresh is implemented and still requires device verification. The branch is an independently buildable migration, and production cutover is gated on parity verification.

- `lib/features/news/data/background_news_refresh.dart` restores Android's hourly, connectivity- and battery-constrained background refresh. The shared SQLite work guard prevents it from overlapping a refresh in the foreground. iOS continues the native reference's foreground-refresh behavior. Device execution and OS scheduling policy still require testing.
- `lib/core/widgets/cached_artwork.dart` restores persistent, bounded-by-entry artwork caching for radio, podcasts and news. List logos decode at thumbnail size, while broken artwork uses the existing fallback and suppresses repeated requests for a short window.
- `assets/audio/filter-options.json` snapshots the reference country groups and locale language labels using Node Intl. `lib/features/audio/domain/audio_filter_options.dart` and `presentation/audio_filter_menu.dart` share one grouped Country/Language control across the three audio sections.
- `lib/features/news/domain/reader_categories.dart` ports the native publisher-tag, headline and summary categorizer. The RSS asset contains the six native Kotlin default sources in addition to the bundled JSON, and cache keys keep regional coverage available when the national feed has the same canonical URL.

### Phase 14 — local-first audio catalogue & UI parity

- `assets/audio/quickies_audio.db.gz` (19.84 MB) bundles the consolidated 120,308-record SQLite catalogue (68,940 radio, 50,000 podcasts, 1,368 news briefs). `lib/features/audio/data/audio_catalogue_db.dart` extracts it on first run in an isolate to `<databasesPath>/quickies_audio.db` (separate from user `quickies.db`) and runs indexed `LIMIT 40` paginated queries.
- `lib/features/audio/domain/audio_normalization.dart` normalizes regional language codes, multi-language radio tags, country/language/category aliases, and multi-term queries (e.g. `Punjabi Canada`, `Hindi news`, `Halifax radio`, `French Canada`).
- `lib/features/audio/data/{radio_directory,spoken_directory}.dart` and `domain/audio_filter_options.dart` merge curated priority sources and Firebase `PublishedAudio` overrides ahead of local SQLite rows, expose independent per-section Country/Language filters, and fall back to online providers only when local results `< 15`.
- `lib/features/audio/presentation/{audio_shell,radio_screen,spoken_screen,audio_filter_menu}.dart` and `lib/core/widgets/cached_artwork.dart` match the Kotlin Audio UI, add News Briefs category buttons (`All`, `Headlines`, `Business`, `Sports`, `Weather`, `More`), and avoid per-row RSS fetching during scroll.
- `flutter analyze` passed with no issues and `flutter test` passed all 12 tests (including `test/audio_catalogue_db_test.dart` and `test/audio_feed_test.dart`). On-device Android/iOS verification of cold-start DB extraction, artwork loading, and playback remains open.

### Phase 15 — audio preparation and artwork draft

This working tree already contained a shared Language dropdown, artwork candidates and an initial audio preparation implementation. The December 17 checkpoint below replaces the blocking preparation flow and records the artwork rights gate.


### December 17, 2026 — progressive news and local-first audio

- `lib/features/news/data/{news_sources,news_repository,rss_decoder,background_news_refresh,published_reader}.dart` scopes requests to the active tab, primary country and enabled followed places, publishes validated articles as they arrive, retains conditional HTTP and a bounded response cache, and supports alternate article image candidates. The request budget starts at ten articles. Android's existing background worker uses the same saved scope.
- `lib/features/news/presentation/{news_controller,news_screen}.dart`, `lib/features/settings/`, `lib/core/platform/mobile_services.dart`, and `assets/news/regions.json` own paging, category preferences, stored automatic location and manual country or subdivision selection. Legacy Canada preferences resolve to National. The 100-subdivision registry covers CA, IN and US. [RSS coverage and permissions](RSS_COVERAGE.md) lists actual feeds and gaps.
- `lib/app/quickies_runtime.dart` opens the reader independently of the audio database. `lib/features/audio/data/` streams first-use SQLite extraction into a temporary file, checks the new snapshot, validates repeat opens with lightweight queries and gives directory searches a single initialization future. Audio sections show ten results per increment, retain curated ordering and mount on demand.
- `lib/core/widgets/cached_artwork.dart` and `lib/features/audio/data/audio_artwork_cache.dart` use the existing artwork URLs, small candidates and a bounded 64 px disk cache. Android uses the existing WebP encoder with a Flutter PNG fallback. The 300 candidate files stay outside the package until redistribution rights can be verified. The URL manifest remains bundled.
- `../admin-web/` and `../firestore.rules` extend the same RSS editor, workbook and exact Firestore scopes. Rule and portal changes are local. The production India document is pending approval and configuration.
- Verification used Flutter 3.50.3. Analysis passed with no findings, all 20 Flutter tests passed, and the Android debug APK compiled. The offline emulator rendered My Feed, presented the approximate-location permission prompt, proceeded after denial, and returned bundled BBC radio search results without restarting. The Windows-host SQLite probe measured about 79 ms for `PRAGMA quick_check` and 0.4 ms total for the three repeat-open queries. These are database timings, not app startup timings.
- The 12 admin tests and nine demo Firestore rules tests passed with Node 22.24.0. The emulator used the available Android Studio JBR 25. No production deployment or device playback acceptance was performed.
- Base `main` commit `faad79d0d101e672f83791e69dab4b9a75d0fa84`; use the migration package for testing. The native reference and release artifacts remain the rollback points. Physical Android and iOS playback, permission UX and complete publisher coverage still require verification.


### December 17, 2026 — local performance and loading follow-up

- GitHub recovery checkpoint [739a643de6caa36ea02ec0310b01d4e8ecf7b2c4](https://github.com/ravinderthakur0/qucikeisapp_chatgpt/commit/739a643de6caa36ea02ec0310b01d4e8ecf7b2c4) is on main and skipped push CI. The follow-up stays local pending phone testing and owner approval.
- Shared audio artwork tries catalogue artwork, source URL hints, and then original RSS or the publisher site. The viewport allows about 150 px of look-ahead after 250 ms, and four priority slots serve visible rows first. Off-screen queued work skips the network, while duplicate image requests share a future. The disk cache defaults to 100 MiB. Android encodes 64 px WebP with PNG as the fallback. Only the URL manifest is bundled. For protected feeds and logos, keep publisher permissions and technical checks separate.
- The direct source check returned image data for CBC Halifax and BBC Radio 1. The old RED FM Calgary URL returned 404 and the old Toronto URL returned HTML. RED FM now uses its official publisher logo URL, which returned WebP. NPR News Now, BBC Inside Science, Huberman Lab, Joe Rogan and Mel Robbins exposed channel artwork in their RSS feeds. All five named BBC, NPR and podcast feeds also returned JPEG bytes for their channel artwork URLs. Rendered artwork for the full set still needs device verification.
- Direct artwork, RSS artwork and publisher icon resolution share the same image transfer and the persisted thumbnail cache. Curated artwork stays first while merged database and provider URLs remain available as fallbacks. The APK includes the URL manifest. Set `QUICKIES_AUDIO_ARTWORK_CACHE_MB` to tune the 100 MiB default.
- The news controller reports actual location, source configuration, RSS and image-validation work. A three-worker queue replaces RSS batches, preserves the ten-article target and stops scheduling stale category work. The first eligible article reveals the feed and article image look-ahead is limited to two. National remains the stored identifier and displays Canada, India or USA. Domestic views reuse topic records and general feeds. Published India and subdivision coverage remain subject to the existing availability and permission gaps in RSS_COVERAGE.md. A topical view has its own completion stamp so visiting Politics first cannot stop Sports from processing the same domestic response. Raw RSS requests are reused while switching. Hiding News stops queued foreground refresh work and image look-ahead.
- Bottom tabs and audio sections initialize on first visit. Audio uses existing ten-row SQLite paging, curated entries, language filters, favourites and playback. SQLite quick_check returned ok, and the unchanged snapshot contains 68,940 radio stations, 50,000 podcasts and 1,368 briefing sources.
- Flutter 3.50.3 analysis passed and all 20 tests passed, including progressive RSS delivery before a slow source, offline thumbnail reuse in a fresh cache instance, RSS artwork extraction, and skipping off-screen artwork. The local Android debug APK compiled. The existing emulator profile showed the Canada label, offline Daily and retry, and Language with no Country dropdown across Radio, News Briefs and Podcasts. An offline category-switch smoke test showed the real RSS retrieval stage with the prior stages checked. Two process-cold launches on the existing emulator profile reported 6,271 and 10,087 ms to the activity draw. Physical Android and iOS acceptance, real-world slow-network checks, continuous playback and a controlled before/after startup benchmark remain open.
- A clean secondary Android emulator profile failed before Flutter rendered. Native WorkManager could not open its database under the new profile's missing no_backup directory. A retry stayed in the emulator's BOOTING user state. That attempt used an emulator profile still provisioning its app storage. The existing emulator profile opened that APK with its data intact.

#### Consolidated local validation

- GitHub default branch and remote `main` point to the recovery checkpoint `739a643de6caa36ea02ec0310b01d4e8ecf7b2c4`. The checkpoint used `[skip ci]`. Subsequent changes remain local.
- Code checks passed with Flutter 3.50.3, OpenJDK 21.0.13.1 and Node 22.24.0. Results include clean Flutter analysis, 20 Flutter tests, 12 admin tests, nine demo Firestore rules tests and a successful Android debug build. APK SHA-256 is `2A3FAE0D7E46A7B552C0C11714EAFF062F8D608F71E7F768189B9E6A4F88D7A7`. The APK contains the artwork URL manifest.
- A new unlocked Android API 37 emulator profile rendered the location prompt offline. After denial, the reader showed an offline fallback. Manual selection showed Canada, India and USA as applicable. Radio, News Briefs and Podcasts each showed Language. The first offline BBC query returned results, further results appeared after scrolling, and the offline repeat launch retained USA and the audio database. Android reported 6,994 ms to activity draw on that repeat process-cold launch.
- The unchanged SQLite asset passed `PRAGMA quick_check` and contains 68,940 radio stations, 50,000 podcasts and 1,368 briefing sources. Seven Windows-host samples gave a median of 112.548 ms for the full check and 0.493 ms for the three repeat-open probes. This measures the checks only. A controlled app startup comparison remains open.
- Physical S23 and iPhone acceptance, representative live artwork, real throttled connections and continuous audio during news work still need device validation. Android Studio's earlier Run failure was not reproduced in the standalone build. Publisher clearances, any Firebase rollout and the next GitHub push require owner review.

### December 17, 2026 — stable audio rows and first-launch news

- In `lib/core/widgets/cached_artwork.dart` and `lib/features/audio/data/audio_artwork_cache.dart`, recycled rows restore the decoded image from cached thumbnail bytes immediately, including images found through podcast RSS or a publisher site. Cached thumbnails skip the entrance fade. Radio, News Briefs and Podcasts retain ten-result increments and append views only on **Show More**. Episode pages retain their own manual continuation.
- The bundled Flutter news catalogue already contains all 38 RSS rows from native Android, plus the six Kotlin defaults. `news_sources.dart` follows Kotlin's configured-first merge while preserving disabled and restricted rows as exclusions. The existing named Firestore database and `public_config` contract are the source of admin overrides.
- The reader requests the saved or default country immediately while location is resolved. The Android background worker waits an hour on a fresh installation. Empty or transient first refreshes retry in the visible reader, source validators require usable results, and incomplete photo probes get a bounded retry. Cached articles still appear as soon as they load.
- Read-only connectivity checks reached the admin site and Canada's and the U.S. public RSS configurations. The India public RSS document returned HTTP 403 under the deployed configuration. The Global News Canada and World feeds returned RSS and JPEG artwork. The tested CBC Canada endpoint had an HTTP/2 stream error on the Windows connection.
- Flutter analysis was clean, all 21 Flutter tests, 12 admin tests and 9 demo Firestore rules tests passed, and the Android debug APK built with JDK 21. Offline Android emulator smoke testing verified the reader opened and Podcasts kept its **Show More** button after repeated scrolling. The button was tapped successfully. This was an install over the existing migration app. No before-and-after launch timing was captured for this change.
- The APK remains a migration-package debug build. Android application ID, signing, first-run physical-device news, store acceptance and moving existing data from the original Kotlin sandbox remain release gates. This local change is based on recovery checkpoint `739a643de6caa36ea02ec0310b01d4e8ecf7b2c4`.

## December 17, 2026 — supplied dashboard and release audit

Recovery on GitHub main is cff5522698ea15b8dc9df5ff1fe0aa62f40fd9cb. The new Flutter edits are local. This entry supersedes the earlier National tab and Daily trivia decisions.

- Steps 1–3. The admin portal, public_config/rss and public_config/local-US returned 200. Public_config/local-IN and public_config/audio_directory returned 403. Public_config/editorial and public_config/radio returned 404. The local rules already permit individual public document reads at these paths. Confirm the deployed named database rules and document population with the owner. No production writes were made. The guest client reads editorial settings, enabled spoken feeds, RSS and regional overrides, and now reads admin radio stations. A responding hosting page establishes reachability only. Account authentication, authenticated engagement, sponsorships, full editorial weighting controls and the separate Quickies Intelligence service remain open.
- Steps 3–5. Reader category selection uses Canada and US, with India for an Indian primary country. The Local title uses the region label. National is accepted for legacy data. Followed regions stay separate. The reference for settled swipes is Android NewsFeedScreen.kt. Direct tab jumps skip intermediate topic requests. NewsRepository parses RSS in an isolate. Cached rows, valid-image filtering, retries and two-image look-ahead remain in use.
- Radio starts with manual stations and assets/audio/curated-radio.json plus the Radio Paradise mixes in lib/features/audio/data/radio_directory.dart. The admin source is public_config/radio.stations in published_audio.dart. assets/audio/quickies_audio.db.gz expands to quickies_audio.db. In audio_catalogue_db.dart the radio table sorts votes descending, name and stationuuid ascending. Stream precedence is url_resolved then url. The logo column is favicon. The podcasts and news_briefs tables use url and artwork. The URL fallback is assets/audio/artwork/manifest.json under urlById. The four curated CBC Halifax and RED FM entries inspected lack a direct artwork field and have URL fallbacks. Original single-frame images up to 32 KiB and 192 pixels per side can bypass re-encoding after validation. The display uses 64 px decoding. Unlicensed artwork candidates remain excluded.
- Steps 6–10. lib/features/daily/presentation/daily_card.dart adapts real inputs for dashboard.dart and market.dart. Weather uses the existing Canadian and US services and solar metadata where available. India has no connected weather provider. The Flutter facts and words assets and loaders were removed. Around You uses up to three local stories from the current reader snapshot. Settings retain the legacy Market snapshot key. Markets links out to Yahoo Finance and saves up to three extras from the supplied catalogue. ResearchButton integrates the supplied orb and glass popup with the existing provider prompt and callbacks. The client passes externalAiProviders when configured.
- Market licensing. Twelve Data Basic lists 8 credits per minute and 800 per day for individual use. Finnhub Free lists 60 requests per minute and personal use, with TSX data separately listed. Alpha Vantage documents US and Toronto symbols and a standard free allowance of 25 daily calls. Commercial display rights for the requested indices and equities were not established. No quote requests, prices or simulated series are active. [Twelve Data](https://twelvedata.com/pricing) · [Finnhub](https://api.finnhub.io/pricing) · [Alpha Vantage](https://www.alphavantage.co/terms_of_service/) · [Limits](https://www.alphavantage.co/support/api-key/) · [Coverage](https://www.alphavantage.co/documentation/)
- Steps 11–14. DemoFeedAd requires the demo build flag, a valid enabled editorial interval and UMP permission. It inserts loaded placements into My Feed only. The native reference also supports additional topics. Verify ad disclosure, production identifiers, consent and actual placement on devices. QuickiesAudioHandler now separates transport changes from progress ticks for the Daily, radio and episode lists. Flutter uses online.quickies.migration.quickies on both platforms, version 2.1.0+1 and Android debug signing. Native Android uses com.aistudio.quickiesnews.krxvpz and iOS uses com.aistudio.quickiesnews.ios. A migration build cannot read another app’s sandbox. LegacyImport covers bookmarks, cached articles, preferences, playback positions, stations and spoken favourites in fixtures. Verify real in-place upgrades, version codes, pinned signing, auth continuity, iOS provisioning, privacy policy and store data disclosures, publisher permissions and artwork rights before cutover. [UMP](https://developers.google.com/admob/flutter/privacy) · [Google Play user data](https://support.google.com/googleplay/android-developer/answer/10144311) · [Apple review](https://developer.apple.com/app-store/review/guidelines/)
- Steps 15–16. Flutter analysis clean. All 26 Flutter tests including test/dashboard_release_test.dart, 12 admin tests and 9 demo-quickies-beta rules tests passed. The new tests cover both country scopes, each weather scene with fixture data, visibility, instrument persistence, external prompts through a recording platform adapter, and ad slot arithmetic with missed placements. SQLite quick_check returned ok for 68,940 radio, 50,000 podcast and 1,368 news brief records. Android debug APK built with QUICKIES_DEMO_ADS=true and JDK 21. SHA-256 65AA4E05C433936BED17E89FC8D7E0CE692A65AF39E8FE159AB8EED020C4CC2A. The build warned about future Kotlin plugin compatibility for flutter_tts and workmanager_android.
- The offline emulator accepted an update of the migration app. Android reported activity launch times of 9,624 ms and 6,091 ms on separate cold launches. These are debug emulator observations without a controlled baseline. Verified the reader tabs, offline message, weather access prompt, briefing control, both index links, dashboard scrolling, Language All, and tapping podcast Show More. Reopening reached My Feed. Network state restored. Fresh online first article, cached live stories, real card swipes, permission flows, provider handoff, artwork, background playback, native ad delivery, physical upgrade, memory and frame profiling, iOS build and store approval remain unverified.

## December 18 Cloudflare migration

- The branch starts at GitHub main `81b0ff4c9c6af7e7db65721ed2bceeb84877b799`. The original compressed audio database and a Git bundle are preserved outside the worktree. The original contains 68,940 radio stations, 50,000 podcasts and 1,368 briefings. The bundled database remains a transitional search fallback until a complete remote import and live verification.
- [Default stations](assets/audio/default-stations.json) is the editable starter catalogue. It contains 50 radio stations, 190 podcasts across 19 categories and 50 briefings across five categories. The directory reads this file first, then uses indexed Quickies search and the existing external providers for discovery. Playback continues to use broadcaster URLs and the existing persistent artwork, favourites and recent history stores.
- The Worker, D1 schema and checkpointed importer are in `cloudflare/audio-api/`. They reserve six writes per imported row for the table and five indexes. The importer reserves at most 78,000 writes per UTC day, leaving headroom under the 100,000-write Free quota. The API readiness marker is set after all three counts match. Production use requires verification of the account's Workers Free plan and the destination hostname. The importer publishes factual catalogue metadata and screened public URLs, omitting publisher descriptions and credential-like URLs.
- Flutter keeps playback controls in Audio and limits the navigation animation to audible playback. Its news refresh uses the existing bounded parallel, conditional fetch path and exposes a retry only after automatic retries fail. Saved Canadian city coordinates come from the existing Environment Canada catalogue. Automatic location checks are foreground-only and never initiate an OS permission prompt.
- Economy uses [Bank of Canada Valet](https://www.bankofcanada.ca/valet-api-how-to/) and [Statistics Canada WDS](https://www.statcan.gc.ca/en/developers/wds). The Bank's [terms](https://www.bankofcanada.ca/terms/) permit reuse with attribution and disclosure of calculations. The [Statistics Canada Open Licence](https://www.statcan.gc.ca/en/terms-conditions/open-licence) permits commercial use with attribution. The dashboard derives CAD/INR from the reciprocal INR/CAD rate and year-over-year inflation from comparable CPI months.
- Travel selects geographically matching providers from [the registry](assets/transit/providers.json). Toronto road updates use the [municipal Current Road Restriction service](https://gis.toronto.ca/arcgis/rest/services/cot_geospatial2/MapServer/5). Halifax uses [municipal GTFS-Realtime](https://www.halifax.ca/transportation/halifax-transit/transit-technology/general-transit-feed-gtfs) and a compact stop/route index built with `scripts/build-transit-stops.py`. [Mobility Database](https://mobilitydatabase.org/faq) supplies discovery metadata. Individual feed licences still apply. Unsupported services are absent and stale GTFS predictions are discarded.
- Release testing uses an isolated GitHub checkout and test signing. Production Firebase, admin, AdMob and store configuration remain outside this workflow. The migration package needs device verification and retains its separate application identity.
