package com.example.data.rss

import com.example.model.QuickiesConstants
import java.util.Locale

/**
 * Deterministic 3-tier RSS auto-categorizer:
 * 1. Explicit RSS/Atom <category> XML tags supplied by the publisher
 * 2. Weighted keyword scoring (headline 3x, summary 1x) with word-boundary regexes
 * 3. Source feed default category fallback
 */
object RssCategorizer {

    private val tagMappings: Map<String, String> = mapOf(
        "sport" to "Sports",
        "sports" to "Sports",
        "hockey" to "Sports",
        "nhl" to "Sports",
        "nba" to "Sports",
        "nfl" to "Sports",
        "mlb" to "Sports",
        "soccer" to "Sports",
        "football" to "Sports",
        "cricket" to "Sports",
        "tennis" to "Sports",
        "olympics" to "Sports",
        "business" to "Finance",
        "finance" to "Finance",
        "economy" to "Finance",
        "markets" to "Finance",
        "money" to "Finance",
        "investing" to "Finance",
        "politics" to "Politics",
        "political" to "Politics",
        "government" to "Politics",
        "parliament" to "Politics",
        "elections" to "Politics",
        "tech" to "Tech",
        "technology" to "Tech",
        "science" to "Tech",
        "ai" to "Tech",
        "climate" to "Climate",
        "environment" to "Climate",
        "weather" to "Climate",
        "energy" to "Climate",
        "culture" to "Culture",
        "entertainment" to "Culture",
        "arts" to "Culture",
        "music" to "Culture",
        "movies" to "Culture",
        "film" to "Culture",
        "books" to "Culture",
        "world" to "World",
        "international" to "World",
        "europe" to "World",
        "asia" to "World",
        "middle east" to "World",
        "canada" to "Canada",
        "toronto" to "Canada",
        "ontario" to "Canada",
        "quebec" to "Canada",
        "montreal" to "Canada",
        "vancouver" to "Canada",
        "alberta" to "Canada",
        "ottawa" to "Canada"
    )

    private val categoryKeywords: Map<String, List<String>> = mapOf(
        "Sports" to listOf(
            "nhl", "nba", "nfl", "mlb", "fifa", "uefa", "ipl", "cfl", "pwhl",
            "hockey", "basketball", "baseball", "soccer", "football", "cricket",
            "tennis", "golf", "olympics", "playoffs", "championship", "tournament",
            "coach", "quarterback", "goaltender", "striker", "leafs", "canadiens",
            "oilers", "canucks", "raptors", "blue jays", "grand slam", "medal", "hat trick"
        ),
        "Finance" to listOf(
            "stock", "stocks", "market", "markets", "bank of canada", "federal reserve",
            "interest rate", "inflation", "recession", "gdp", "tsx", "nasdaq", "dow",
            "s&p", "sensex", "nifty", "brent", "crude", "oil", "barrel", "tariff", "tariffs",
            "earnings", "revenue", "profit", "quarterly", "ipo", "merger", "rebrands",
            "rebrand", "investors", "mortgage", "housing prices", "bitcoin", "crypto",
            "billion", "economy", "economic", "trade deal", "loonie", "shares", "bond"
        ),
        "Politics" to listOf(
            "parliament", "prime minister", "president", "senate", "congress", "cabinet",
            "election", "ballot", "mp", "mpp", "premier", "bill", "legislation", "policy",
            "liberal", "conservative", "ndp", "bloc", "democrat", "republican", "coalition",
            "diplomatic", "sanctions", "budget vote", "minister", "house of commons",
            "white house", "ottawa", "carney", "poilievre", "trump", "ford", "legault"
        ),
        "Tech" to listOf(
            "ai", "artificial intelligence", "openai", "gemini", "apple", "google", "meta",
            "microsoft", "nvidia", "tesla", "semiconductor", "chip", "cybersecurity",
            "ransomware", "data breach", "smartphone", "iphone", "android", "software",
            "startup", "quantum", "spacecraft", "nasa", "satellite", "robot", "robotics"
        ),
        "Climate" to listOf(
            "climate", "wildfire", "wildfires", "emissions", "carbon", "renewable",
            "solar", "wind power", "ev", "electric vehicle", "glacier", "arctic",
            "drought", "flooding", "hurricane", "heatwave", "biodiversity", "net zero",
            "fossil fuel", "clean energy", "environment"
        ),
        "Culture" to listOf(
            "movie", "film", "oscar", "oscars", "grammy", "juno", "tiff", "netflix",
            "album", "concert", "tour", "actor", "actress", "director", "fashion",
            "museum", "exhibition", "novel", "bestseller", "festival", "broadway", "tv series"
        ),
        "World" to listOf(
            "united nations", "nato", "g7", "g20", "european union", "ukraine", "russia",
            "china", "india", "israel", "gaza", "iran", "hormuz", "london", "paris",
            "tokyo", "beijing", "moscow", "brussels", "middle east", "overseas", "global"
        ),
        "Canada" to listOf(
            "canada", "canadian", "ontario", "quebec", "british columbia", "alberta",
            "manitoba", "saskatchewan", "nova scotia", "toronto", "vancouver", "montreal",
            "calgary", "edmonton", "winnipeg", "halifax", "rcmp", "via rail", "air canada",
            "indigenous", "first nations", "ttc"
        )
    )

    private val compiledPatterns: Map<String, List<Regex>> = categoryKeywords.mapValues { (_, words) ->
        words.map { word ->
            Regex("\\b${Regex.escape(word)}\\b", RegexOption.IGNORE_CASE)
        }
    }

    fun classify(
        headline: String,
        summary: String,
        rawCategories: List<String>,
        feedDefaultCategory: String
    ): String {
        val normalizedDefault = normalizeCategory(feedDefaultCategory)

        // Tier 1: Direct publisher RSS <category> tag match (strong signal)
        val tagScores = mutableMapOf<String, Int>()
        for (rawTag in rawCategories) {
            val lower = rawTag.trim().lowercase(Locale.ROOT)
            for ((needle, targetCat) in tagMappings) {
                if (lower == needle || lower.contains(needle)) {
                    tagScores[targetCat] = (tagScores[targetCat] ?: 0) + 4
                }
            }
        }

        // Tier 2: Weighted keyword scoring (headline = 3 pts, summary = 1 pt)
        val scores = tagScores.toMutableMap()
        val lowerHeadline = headline.lowercase(Locale.ROOT)
        val lowerSummary = summary.lowercase(Locale.ROOT)

        for ((category, regexes) in compiledPatterns) {
            var score = scores[category] ?: 0
            for (regex in regexes) {
                if (regex.containsMatchIn(lowerHeadline)) {
                    score += 3
                } else if (regex.containsMatchIn(lowerSummary)) {
                    score += 1
                }
            }
            if (score > 0) {
                scores[category] = score
            }
        }

        // Pick highest-scoring specific category if it meets threshold (>= 3 points).
        // Prefer specific vertical topics (Sports, Finance, Politics, Tech, Climate, Culture) over generic Canada/World on ties.
        val specificVerticals = listOf("Sports", "Finance", "Politics", "Tech", "Climate", "Culture")
        val bestEntry = scores.entries.maxWithOrNull(
            compareBy<Map.Entry<String, Int>> { it.value }
                .thenBy { if (it.key in specificVerticals) 1 else 0 }
        )

        return if (bestEntry != null && bestEntry.value >= 3) {
            bestEntry.key
        } else {
            normalizedDefault
        }
    }

    fun normalizeCategory(raw: String): String {
        val trimmed = raw.trim()
        if (trimmed.equals("US", ignoreCase = true)) return "US"
        if (trimmed.equals("Business", ignoreCase = true)) return "Finance"
        return QuickiesConstants.ARTICLE_CATEGORIES.firstOrNull {
            it.equals(trimmed, ignoreCase = true)
        } ?: trimmed.take(40).takeIf {
            it.isNotBlank() && it.none { c -> c.isISOControl() || c == '|' } &&
                !it.equals("Local", true) && !it.equals("My Feed", true) && !it.equals("All", true)
        } ?: "Canada"
    }
}
