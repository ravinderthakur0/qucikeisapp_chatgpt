# Quickies Flutter index

This project lives beside the native applications. The reference commit is `4ea153f97920d7cae33e14fb9329ac329b54ff54` on `codex/quickies-daily-ui`. The native apps remain the reference and release owners throughout migration. Paths below are relative to the repository root unless prefixed by `lib/`, `android/`, `ios/` or `test/` in the Flutter project map.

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
