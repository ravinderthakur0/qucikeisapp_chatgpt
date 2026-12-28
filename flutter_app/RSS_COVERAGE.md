# International RSS coverage and rollout

## 28 December 2026 · Active public directory

[Snapshot 602872b](https://github.com/ravinderthakur0/Quickies-RSS-Community/tree/602872b4d8e16a32155af1f85e26b456706596f8) contains 1,249 listed news feeds (CA 130, US 339, IN 281, GB 166, AU 180, NZ 153), 38,312 radio streams, 1,298 briefs and 47,656 podcasts. These are directory counts before local region, interest, administrative and user filters. The expansion used static HTTPS and metadata checks. Live availability, playable media and rights remain unverified. Keep private or withheld URLs and explicit restrictions excluded. Manage removals manually in the directory. The GitHub workflow refreshes hashes and indexes after source edits. No credentials or scheduled probes are required in the app.

## 27 December 2026 · Public link checks

The [community directory](https://github.com/ravinderthakur0/Quickies-RSS-Community/tree/7ecb4d8541f2f1a8b3e310a878baed7095ca7960) is the Flutter source of publisher metadata. Historical workbook and Firebase totals below do not indicate import eligibility. Of 773 active news candidates, the public endpoint check identified 738 feed responses. The audio catalogue has 966 radio, 1,287 brief and 1,444 podcast links eligible for import across the base and type-specific packs. The app never imports directly from the 120,308 archived rows. Artwork references point to external hosts. Publisher images are excluded from the Flutter bundle.

| Country | Importable news links |
| --- | ---: |
| Canada | 83 |
| USA | 242 |
| India | 227 |
| United Kingdom | 77 |
| Australia | 72 |
| New Zealand | 37 |

The checks sampled HTTPS response prefixes without credentials. They did not establish a license, availability in every region or sustained playback. Maintain `rightsStatus` separately. Verify public access, restrictions and removal requests before changing `access` or `appImportAllowed`. Follow the [schema](https://github.com/ravinderthakur0/Quickies-RSS-Community/blob/main/SCHEMA.md) and run `python3 index_catalogue.py` in the community repository after changes. The client validates selected rows again before saving.

## Previous bundled implementation

The live Canadian catalogue and bundled seed now use six verified publisher feed URLs. Two Financial Post URLs resolved to the same feed and had matching catalogue settings, so they were merged. The bundled seed now has 84 primary and 37 low-priority Canadian feeds. The table below records the original workbook counts.

## 18 December 2026 · Priority workbook (local integration)

The six country sheets and Defected RSS from Quickies_RSS_Prioritized.xlsx were compared row for row with the Flutter seeds. Coverage audit is informational. These counts describe input URLs, not reachable, licensed or enabled feeds.

| Country | Primary | Low priority |
| --- | ---: | ---: |
| Canada | 85 | 37 |
| USA | 253 | 86 |
| India | 233 | 48 |
| United Kingdom | 93 | 73 |
| Australia | 72 | 108 |
| New Zealand | 38 | 115 |
| Total | 774 | 467 |

All 1,241 URLs are distinct. Two US rows (USA Today Top Stories and Scientific American) use HTTP. Retain them for review without weakening platform transport policy. Do not infer usage rights from a class or successful download.

### Operations and rollout

- No production write or deployment was made. Review the Firestore rules prototype, admin hosting, existing named database and reportRssHealth callable before approving deployment. Preserve old public_config/rss and local-* for legacy clients.
- In the admin RSS section use Excel workbook and Apply workbook. This writes public_config/rss-{CA,US,IN,GB,AU,NZ} atomically. New URLs are staged disabled for review. Matching URLs retain their status unless reassigned or republished. Missing URLs remain stored. Use Review prioritized sources to test and authorize or disable a feed. Export prioritized RSS includes the six primary sheets and Defected RSS. The old workbook and editor address legacy clients only.
- Prepare approved coverage before rolling out the new reader. The app reads only the selected country document, cached for 15 minutes. A country document supersedes the seed even if all its feeds are disabled. In debug, the workbook seeds allow technical testing without backend rollout. Release requires enabled, approved rows. If no document exists, only matching prior nationwide defaults qualify as a release fallback. Some countries will have no release coverage until enabled.
- The App Check callable resolves source metadata from the country document and aggregates attempts by URL under rss_health. Only portal admins can read the export. Readers cannot write health documents directly. The TXT export is tab-delimited. A response status of zero means no HTTP response was available. Counts represent observed client attempts, not independent uptime measurements. Repeated batches are suppressed for the most recent 64 IDs per URL. No location coordinates, user identifiers or article bodies are sent.
- Register the Flutter test and release applications in the existing Firebase project and configure the platform App Check providers before enabling reports. Provide QUICKIES_FIREBASE_APP_ID, QUICKIES_FIREBASE_SENDER_ID and QUICKIES_FIREBASE_API_KEY through the approved private build configuration, with QUICKIES_RSS_REPORTS=true. Never put private credentials in source. Verify App Check and review write volume, privacy and quotas before rollout. No new paid service was enabled.
- Without activation or connectivity, the local SQLite outbox is limited to 100 batches of up to 25 observations and seven days. Uninstall can discard unsent data. Server aggregates survive app removal. Delivery requires a successful upload and is not guaranteed for abandoned sessions.

### Reader behavior

Setup stores one country, one subdivision, optional cities and up to 16 interests. Old follows are retained but inactive in this mode. Local accepts province-wide feeds and selected cities. World still requires the selected country. The dashboard uses the scoped Local section. Radio and briefing defaults use the chosen country. Explicit audio searches remain available worldwide. Audio uses its existing catalogue taxonomy.

Three workers consume A, B, C, one retry pass and then low priority. Authorization failures and rate limits do not trigger immediate retries. Per-host Retry-After and the existing conditional requests, article deduplication, image checks and persistent cache remain active. Technical validation used synthetic feeds and the demo Firestore emulator. Device GPS, live publisher availability, commercial permissions, production reports and physical-device behavior remain unverified.

Checkpoint on December 17, 2026, on Flutter `main` from `faad79d0d101e672f83791e69dab4b9a75d0fa84`. This is a local working-tree change.

## Registry and existing feeds

| Reader scope | Subdivisions in the picker | Bundled regional coverage carried forward |
| --- | ---: | --- |
| Canada | 13 | AB, BC, MB, NB, NL, NS, NT, ON, PE, QC and SK. NU and YT lack dedicated bundled sources. The NT feed may cover northern news beyond NT. |
| India | 36 | The registry has 28 states and 8 union territories. Dedicated bundled feeds and authorized production sources are pending for all 36. |
| United States | 51 | CA, CT, MN, NH and VT. The other 46 US subdivisions have no dedicated bundled sources. |

The December 17 read-only check returned 10 enabled sources for the existing Canada national document, 3 for Nova Scotia and 10 for the US national document. The India national request returned HTTP 403 under the deployed rules. Other production regions were outside this spot check. This repository already has 21 unscoped and 2 US-nationwide bundled entries. Regional codes are based on the existing admin conventions and the ISO 3166-2 India update. [ISO country codes](https://www.iso.org/iso-3166-country-codes.html)

The existing `public_config/rss` document remains Canada's national configuration. The existing `local-US` and new `local-IN` names cover US and India nationally. Subdivision documents remain `local-<region>`. The shared rules permit exact public document reads and retain the existing admin write gate, revision and size constraints. The admin editor loads the selected coverage scope. Workbook export still covers all configured scopes. City, publisher, language, priority, usage permission and validation stay on existing source rows.

## Publisher evidence and hold list

| Publisher and scope | Technical probe | Permission status |
| --- | --- | --- |
| [Global News](https://globalnews.ca/pages/feeds/) Canada, World and Halifax | HTTP 200 XML with recent items, HTTPS links and media tags. The Halifax response requires article-level geography review before counting it as new dedicated coverage. | Keep the existing catalogue selections. New uses need review of [Global News licensing](https://globalnews.ca/pages/global-news-licensing-requests/). |
| [CBC](https://www.cbc.ca/rss/) Canada, Politics, Business, Sports, Tech, Arts, World, Nova Scotia | The eight supplied endpoints encountered HTTP/2 stream errors on this network. Recheck with a device or another transport. | Existing configurations were retained. Additional use requires publisher review. |
| [Hindustan Times](https://www.hindustantimes.com/rss) India, Business, Sports, Technology, World and Chandigarh | HTTP 200 RSS responses with article entries and media fields. Politics returned an empty feed in the probe. Open article URLs and check per-item date and image rights before approval. | Held pending [publisher terms](https://www.hindustantimes.com/terms-of-use) and image clearance. |
| [The Hindu national feed](https://www.thehindu.com/news/national/feeder/default.rss) | HTTP 200 RSS with items and media metadata. Sample link and image rights review remains open. | Held. |
| [The Tribune](https://www.tribuneindia.com/rss-feeds) Punjab and neighbouring regions | The publisher lists geographic feeds. Item freshness, working article URLs and rights remain open. | Held. |
| [The Indian Express](https://indianexpress.com/rss/) India and regional editions | Publisher directory lists national, regional and multilingual feeds. | Terms limit RSS to personal and noncommercial use. Held pending separate authorization. |
| [NPR News](https://feeds.npr.org/1001/rss.xml) US | Returned recent RSS items and links. The probe found no Media RSS image tags or image enclosures. | Feed use is limited by [NPR terms](https://www.npr.org/about-npr/179876898/terms-of-use). Held. |
| [ABC News](https://abcnews.com/Site/page/rss-feeds-3520115), [CBS News](https://www.cbsnews.com/rss/), [Economic Times](https://economictimes.indiatimes.com/rss.cms), [Times of India](https://timesofindia.indiatimes.com/rss.cms) | Publisher directories located. Individual feeds, recent item links, image rights and geographic tags still need review. | Held. |
| [The Conversation](https://theconversation.com/us/republishing-guidelines) and [Inside Climate News](https://insideclimatenews.org/republish/?article=supreme-court-epa-west-virginia-ruling) | Republish guidance is available. Image licensing, third-party material, attribution and adaptation rules need per-item review. | Existing approved selections may continue under their applicable terms. Additional feeds are held. |

### US regional feeds verified in the publisher directory

The first item from each of the 39 [States Newsroom feeds](https://statesnewsroom.com/rss-feeds/) below was dated within seven days and included a same-publisher HTTPS article link and image markup. The records remain candidates pending linked page and image checks. The [republishing terms](https://statesnewsroom.com/republishing-guidelines/) permit specified newsroom-credited images with their original stories and require author and source credit. Third-party image reuse and ad placement need separate review. The DC Bureau mainly covers federal policy, so its feed does not close the Washington, DC local gap.

| Scope | Publisher feed |
| --- | --- |
| US-AK | [Alaska Beacon](https://alaskabeacon.com/feed/localFeed) |
| US-AL | [Alabama Reflector](https://alabamareflector.com/feed/localFeed) |
| US-AR | [Arkansas Advocate](https://arkansasadvocate.com/feed/localFeed) |
| US-AZ | [Arizona Mirror](https://azmirror.com/feed/localFeed) |
| US-CO | [Colorado Newsline](https://coloradonewsline.com/feed/localFeed) |
| US-FL | [Florida Phoenix](https://floridaphoenix.com/feed/localFeed) |
| US-GA | [Georgia Recorder](https://georgiarecorder.com/feed/localFeed) |
| US-IA | [Iowa Capital Dispatch](https://iowacapitaldispatch.com/feed/localFeed) |
| US-ID | [Idaho Capital Sun](https://idahocapitalsun.com/feed/localFeed) |
| US-IN | [Indiana Capital Chronicle](https://indianacapitalchronicle.com/feed/localFeed) |
| US-KS | [Kansas Reflector](https://kansasreflector.com/feed/localFeed) |
| US-KY | [Kentucky Lantern](https://kentuckylantern.com/feed/localFeed) |
| US-LA | [Louisiana Illuminator](https://lailluminator.com/feed/localFeed) |
| US-MD | [Maryland Matters](https://marylandmatters.org/feed/localFeed) |
| US-ME | [Maine Morning Star](https://mainemorningstar.com/feed/localFeed) |
| US-MI | [Michigan Advance](https://michiganadvance.com/feed/localFeed) |
| US-MN | [Minnesota Reformer](https://minnesotareformer.com/feed/localFeed) |
| US-MO | [Missouri Independent](https://missouriindependent.com/feed/localFeed) |
| US-MT | [Daily Montanan](https://dailymontanan.com/feed/localFeed) |
| US-NC | [NC Newsline](https://ncnewsline.com/feed/localFeed) |
| US-ND | [North Dakota Monitor](https://northdakotamonitor.com/feed/localFeed) |
| US-NE | [Nebraska Examiner](https://nebraskaexaminer.com/feed/localFeed) |
| US-NH | [New Hampshire Bulletin](https://newhampshirebulletin.com/feed/localFeed) |
| US-NJ | [New Jersey Monitor](https://newjerseymonitor.com/feed/localFeed) |
| US-NM | [Source New Mexico](https://sourcenm.com/feed/localFeed) |
| US-NV | [Nevada Current](https://nevadacurrent.com/feed/localFeed) |
| US-OH | [Ohio Capital Journal](https://ohiocapitaljournal.com/feed/localFeed) |
| US-OK | [Oklahoma Voice](https://oklahomavoice.com/feed/localFeed) |
| US-OR | [Oregon Capital Chronicle](https://oregoncapitalchronicle.com/feed/localFeed) |
| US-PA | [Pennsylvania Capital-Star](https://penncapital-star.com/feed/localFeed) |
| US-RI | [Rhode Island Current](https://rhodeislandcurrent.com/feed/localFeed) |
| US-SC | [SC Daily Gazette](https://scdailygazette.com/feed/localFeed) |
| US-SD | [South Dakota Searchlight](https://southdakotasearchlight.com/feed/localFeed) |
| US-TN | [Tennessee Lookout](https://tennesseelookout.com/feed/localFeed) |
| US-UT | [Utah News Dispatch](https://utahnewsdispatch.com/feed/localFeed) |
| US-VA | [Virginia Mercury](https://virginiamercury.com/feed/localFeed) |
| US-WA | [Washington State Standard](https://washingtonstatestandard.com/feed/localFeed) |
| US-WI | [Wisconsin Examiner](https://wisconsinexaminer.com/feed/localFeed) |
| US-WV | [West Virginia Watch](https://westvirginiawatch.com/feed/localFeed) |

The other US subdivisions are CA, CT, DC, DE, HI, IL, MA, MS, NY, TX, VT and WY. CA, CT and VT already have bundled feeds. Start Canadian territory follow-up with the [Government of Yukon RSS directory](https://yukon.ca/en/rss-feed) and [Canada's regional news-release feeds](https://www.canada.ca/en/news/subscribe-emails.html). These are official releases and need an editorial source mix for dedicated local news.

A feed response, article link or image URL records technical availability. Enabling a new source in the portal also requires approval for the intended use of the feed and images. Missing regions remain selectable and use available in-scope coverage or the empty state. No research candidates were enabled or deployed.
