package quickies.core

data class SharedStory(
    val id: String,
    val headline: String,
    val publisher: String,
    val originalUrl: String,
    val summary: String,
    val imageUrl: String?
)

object ReaderCore {
    val categories = listOf("My Feed", "Canada", "Politics", "Finance", "Sports", "Tech", "Climate", "Culture", "World")
    val researchProviders = listOf("ChatGPT", "Perplexity", "Grok")

    fun greeting(hour: Int): String = when (hour) {
        in 4..11 -> "Good morning."
        in 12..16 -> "Good afternoon."
        else -> "Good evening."
    }

    fun dayKey(month: Int, day: Int): String = month.toString().padStart(2, '0') + "-" + day.toString().padStart(2, '0')

    fun cleanSearch(text: String): String = text.lowercase().split(Regex("[^\\p{L}\\p{N}]+"))
        .filter(String::isNotBlank).joinToString(" ")

    fun matchesSearch(query: String, title: String, author: String): Boolean =
        cleanSearch(query).split(' ').all { it in cleanSearch("$title $author") }
}
