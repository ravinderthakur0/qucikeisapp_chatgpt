package com.example.data.radio

import com.example.model.RadioStation
import java.util.Locale

private val whitespace = Regex("\\s+")
private val wordStarts = Regex("(^|[ -])\\p{L}")
private val wordSeparators = Regex("[^\\p{L}\\p{N}]+")
private val absentMetadata = setOf("", "unknown", "na", "none", "und", "unspecified", "notavailable", "null")
private val countries = Locale.getISOCountries().toSet()
private val languagesByName by lazy {
    Locale.getISOLanguages().map { Locale.forLanguageTag(it).getDisplayLanguage(Locale.ENGLISH) }
        .associateBy(::radioSearchKey) + mapOf(
        "mandarin" to "Mandarin", "cantonese" to "Cantonese", "filipino" to "Filipino",
        "tagalog" to "Tagalog", "panjabi" to "Punjabi"
    )
}

internal fun isoRadioCountry(value: String): String? = value.trim().uppercase(Locale.ROOT)
    .takeIf { it in countries } ?: radioCountryCode(value)

internal fun radioCountryName(code: String): String = Locale.Builder().setRegion(code).build().getDisplayCountry(Locale.ENGLISH)

internal fun cleanRadioMetadata(value: String): String = value.trim().replace(whitespace, " ")
    .takeUnless { radioSearchKey(it) in absentMetadata }
    .orEmpty()

internal fun knownRadioLanguage(value: String): String? = languagesByName[radioSearchKey(value)]

private fun titleRadioMetadata(value: String): String = value.lowercase(Locale.ROOT)
    .replace(wordStarts) { it.value.uppercase(Locale.ROOT) }

private val musicTags = setOf("music", "rock", "pop", "jazz", "classical", "dance", "hiphop", "country",
    "oldies", "electronic", "electro", "soul", "blues", "metal", "ambient", "eclectic", "folk", "reggae",
    "latin", "latino", "lounge", "indie", "top40", "rnb", "disco", "soundtrack", "chill", "hits", "instrumental")

internal fun RadioStation.radioGenre(): String {
    val values = listOf(genre) + tags.split(',', ';', '|')
    var music = false
    for (value in values) {
        val tag = cleanRadioMetadata(value)
        val words = tag.lowercase(Locale.ROOT).split(wordSeparators).filter(String::isNotBlank)
        if (tag.length > 30 || words.size > 4) continue
        when {
            "news" in words -> return "News"
            "talk" in words -> return "Talk"
            "sports" in words || "sport" in words -> return "Sports"
            tag != country && (radioSearchKey(tag) in musicTags || words.firstOrNull() in musicTags) -> {
                if (value == genre) return "Music"
                music = true
            }
        }
        if (value == genre && tag.isNotEmpty() && !music) return titleRadioMetadata(tag)
    }
    return if (music) "Music" else ""
}

internal fun RadioStation.radioSecondaryText(): String {
    val countryName = cleanRadioMetadata(country)
    val code = isoRadioCountry(countryCode) ?: isoRadioCountry(countryName)
    val area = listOf(city, state).map(::cleanRadioMetadata).firstOrNull {
        it.isNotEmpty() && radioSearchKey(it) != radioSearchKey(countryName) && !it.equals(code, true)
    }
    val location = when {
        area != null && code != null -> "$area $code"
        code != null -> radioCountryName(code)
        else -> countryName
    }
    val languages = language.split(',', ';', '|', '/').map(::cleanRadioMetadata).filter { it.length in 2..30 }
        .map { knownRadioLanguage(it) ?: if (it.length == 2) {
            Locale.forLanguageTag(it).getDisplayLanguage(Locale.ENGLISH).takeUnless { label -> label.equals(it, true) }.orEmpty()
        } else titleRadioMetadata(it) }
        .filter(String::isNotBlank).distinctBy(::radioSearchKey).take(3).joinToString(", ")
    return listOf(location, radioGenre(), languages).filter(String::isNotBlank).distinctBy(::radioSearchKey).joinToString(" | ")
}
