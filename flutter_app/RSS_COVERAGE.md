# International RSS coverage and rollout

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
