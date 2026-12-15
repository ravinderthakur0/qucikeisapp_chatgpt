package com.example.audio

import com.example.data.radio.isoRadioCountry
import java.text.Normalizer
import java.util.Locale

private val latinAccents = Regex("(\\p{IsLatin})\\p{M}+")
private val searchSeparators = Regex("[^\\p{L}\\p{M}\\p{N}]+")

private fun searchWords(value: String): List<String> =
    Normalizer.normalize(value.lowercase(Locale.ROOT), Normalizer.Form.NFD)
        .replace(latinAccents, "$1").split(searchSeparators).filter(String::isNotBlank)

private data class IndexedShow(val heading: List<String>, val secondary: List<String>)

private val audioIndex = LinkedHashMap<AudioShow, IndexedShow>(64, 0.75f, true)
private fun audioIndexEntry(show: AudioShow): IndexedShow = synchronized(audioIndex) {
    audioIndex[show] ?: IndexedShow(searchWords(listOf(show.title, show.publisher, show.keywords).joinToString(" ")),
        searchWords(show.category + " " + show.description).take(100)).also {
        audioIndex[show] = it
        if (audioIndex.size > 2048) audioIndex.remove(audioIndex.keys.first())
    }
}

internal fun matchesAudioFilters(show: AudioShow, search: AudioSearch): Boolean {
    if (search.language.isNotBlank() && !show.language.substringBefore('-')
            .equals(search.language.substringBefore('-'), true)) return false
    if (search.country.isNotBlank() && (isoRadioCountry(search.country) == null ||
            isoRadioCountry(show.country) != isoRadioCountry(search.country))) return false
    return search.category == "All" || show.category == search.category
}

internal fun audioRelevance(show: AudioShow, input: String): Int {
    val terms = searchWords(input)
    if (terms.isEmpty()) return 1
    val title = audioIndexEntry(show)
    val phrase = terms.joinToString("")
    if (phrase.length > 2 && phrase in title.heading.joinToString("")) return 100 + terms.size
    var score = 0
    for (term in terms) {
        score += when {
            term in title.heading -> 18
            term.length >= 3 && title.heading.any { it.startsWith(term) } -> 12
            term in title.secondary -> 8
            term.length >= 4 && title.secondary.any { it.startsWith(term) } -> 6
            term.length >= 4 && title.heading.any { oneEditAway(term, it) } -> 4
            else -> return 0
        }
    }
    return score
}

private fun oneEditAway(first: String, second: String): Boolean {
    if (kotlin.math.abs(first.length - second.length) > 1) return false
    val shorter = if (first.length <= second.length) first else second
    val longer = if (first.length <= second.length) second else first
    val mismatch = shorter.indices.firstOrNull { shorter[it] != longer[it] } ?: return true
    if (shorter.length < longer.length) return shorter.regionMatches(mismatch, longer, mismatch + 1, shorter.length - mismatch)
    val tail = shorter.length - mismatch - 1
    return shorter.regionMatches(mismatch + 1, longer, mismatch + 1, tail) ||
        (tail >= 1 && shorter[mismatch] == longer[mismatch + 1] && shorter[mismatch + 1] == longer[mismatch] &&
            shorter.regionMatches(mismatch + 2, longer, mismatch + 2, tail - 1))
}
