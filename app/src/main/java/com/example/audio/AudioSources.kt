package com.example.audio

// The publisher URLs are listed in NASA's NASACast feed directory and the producers' own subscription pages.
internal val builtInAudio = listOf(
    AudioShow("https://feeds.acast.com/public/shows/dth", "Daily Tech Headlines",
        "Daily Tech News Show", "en", "US", artwork = "", site = "https://dailytechnewsshow.com/subscribe/",
        briefing = true, featured = true, terms = "Publisher-syndicated RSS"),
    AudioShow("https://www.spreaker.com/show/3549823/episodes/feed", "Modern Technology Watches",
        "Modern Technology Podcast Network", "en", category = "Culture",
        site = "https://modern.technology/open-sauce/", terms = "CC BY-SA 4.0"),

    AudioShow("https://www.hackerpublicradio.org/hpr_mp3.rss", "Hacker Public Radio",
        "Hacker Public Radio", "en", category = "Technology",
        site = "https://www.hackerpublicradio.org/contribute.html", terms = "CC BY-SA 4.0"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/curious-universe", "NASA’s Curious Universe",
        "NASA", "en", "US", "Education", site = "https://www.nasa.gov/podcasts/curious-universe/",
        featured = true, terms = "NASA"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/universo-curioso-de-la-nasa", "Universo curioso de la NASA",
        "NASA", "es", "US", "Education", site = "https://www.nasa.gov/rss-feeds/", terms = "NASA"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/houston-we-have-a-podcast", "Houston, We Have a Podcast",
        "NASA", "en", "US", "Education", site = "https://www.nasa.gov/podcasts/houston-we-have-a-podcast/", terms = "NASA"),
    AudioShow("https://www.nasa.gov/feeds/podcasts/small-steps-giant-leaps", "Small Steps, Giant Leaps",
        "NASA", "en", "US", "Technology", site = "https://www.nasa.gov/rss-feeds/", terms = "NASA")
)
