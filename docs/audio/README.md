# Audio catalogue research and bundled seed

Research date: **December 14, 2026 (America/Halifax)**. Exact feed/probe timestamps are recorded in UTC in the manifest.

| Dataset | Briefing feeds | Podcast feeds | Total |
| --- | ---: | ---: | ---: |
| Research snapshot |160|462|622|
| New active bundled records |129|330|459|
| Existing sources retained |1|6|7|
| Combined bundled catalogue |130|336|466|

The new active records cover 63 publisher-origin country/edition codes and 45 base languages. The entire research snapshot covers 68 origin codes and 46 base languages, including held/archived entries. Language services from an international broadcaster do not imply a separate local publisher in each language's country.

## Files

- [`catalogue-research-2026-12-14.json`](catalogue-research-2026-12-14.json) is the full evidence manifest. Every row has a real feed URL and provenance links. It is not a Firestore export or an automatic production-rights approval.
- [`../../app/src/main/assets/audio/catalogue-v1.json`](../../app/src/main/assets/audio/catalogue-v1.json) is the small runtime catalogue. It contains source metadata and feed links only.
- [`../../scripts/build-audio-catalogue.py`](../../scripts/build-audio-catalogue.py) generates that runtime asset without contacting publishers. Run it with `--check` to detect drift without modifying files.
- [`../../CODEX_AUDIO_HANDOFF.md`](../../CODEX_AUDIO_HANDOFF.md) lists the implemented changes, verification limits and remaining build/device checks.

## Inclusion rules

The bundled seed includes recent RSS-checked candidates without an identified blocking flag. It excludes 45 held records, 108 optional podcast archives and 10 KBS briefing feeds whose episode duration was not verified. The 19 current BBC podcast candidates needing the verified HTTPS route are included with a narrowly scoped resolver in the app. The failed BBC route is excluded.

Each research row distinguishes RSS verification, short response probes and full playback.600 feeds had RSS/audio-enclosure metadata checked. 52 selected non-BBC audio URLs and 20 of 21 BBC samples returned bounded audio responses. **No full episode was downloaded or decoded, and no Android playback test is claimed.** Temporary/signed CDN URLs are not stored as permanent catalogue entries.

Runtime briefing eligibility is stricter than source inclusion: a feed must provide an eligible audio item with a valid date no more than 72 hours old, not in the future, and a known duration of at most 20 minutes. Mixed-length feeds can supply a short bulletin without promoting their longer interviews. A stale or failed source does not turn old news into a current briefing.

## Updating the catalogue

1. Verify the publisher/feed identity, audio enclosure, language and origin. Keep source links and observed timestamps in the manifest. Avoid assigning country from a directory storefront or language alone.
2. Set the research status and evidence honestly. Leave restricted, unverified or unsuitable entries held. Keep genuine archives separate from current-news defaults.
3. Run `python3 scripts/build-audio-catalogue.py`, review the changed rows and run it again with `--check`.
4. Compile/test the app through its existing process. A bundled seed update requires an APK update. Existing admin overrides can still add or disable sources without replacing the APK.

The full research manifest is documentation, not an app asset. Only the small generated catalogue is packaged. Android reads it once, validates it and retains the original seven sources if loading fails. Cached feed metadata, images and streaming remain handled by the existing app components; no complete podcast library is predownloaded.

## Primary references

- [Apple Search API](https://performance-partners.apple.com/search-api): finite search limits and storefront semantics.
- [Apple RSS requirements](https://podcasters.apple.com/support/823-podcast-requirements): feed identity and audio enclosure requirements.
- [Changing an RSS feed URL](https://podcasters.apple.com/support/837-change-the-rss-feed-url): publisher feed migration.
- [Firestore cursor pagination](https://firebase.google.com/docs/firestore/query-data/query-cursors).
- [Firestore offline data and metadata events](https://firebase.google.com/docs/firestore/manage-data/enable-offline).
- [SRF programme catalogue](https://www.srf.ch/audio/a-z).
- [Deutschlandfunk podcasts](https://www.deutschlandfunk.de/podcasts).
- [KBS multilingual podcast directory](https://world.kbs.co.kr/service/about_podcasts.htm?lang=e).
- [CNA podcasts](https://www.channelnewsasia.com/listen).
- [SBS News Headlines](https://www.sbs.com.au/news/podcast/sbs-news-headlines).
- [The Canadian Press podcasts](https://www.thecanadianpressnews.ca/multimedia/podcasts/).

Publisher terms must be considered separately from technical availability. For example, the manifest holds sources with an identified personal/noncommercial restriction rather than declaring every public feed freely redistributable. The app retains source attribution and streams from the publisher; this research does not grant content rights.
