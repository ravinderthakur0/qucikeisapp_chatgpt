package com.example.ui.screens

import android.icu.util.Region
import android.icu.util.ULocale
import java.util.Locale

internal val audioCountryGroups by lazy {
    val continents = linkedMapOf("019" to "North America", "142" to "Asia", "150" to "Europe",
        "002" to "Africa", "005" to "South America", "009" to "Oceania")
    val grouped = Locale.getISOCountries().groupBy { code ->
        val region = runCatching { Region.getInstance(code) }.getOrNull()
        val continent = region?.getContainingRegion(Region.RegionType.CONTINENT)?.toString()
        val subcontinent = region?.getContainingRegion(Region.RegionType.SUBCONTINENT)?.toString()
        continents[if (subcontinent == "005") "005" else continent]
    }
    continents.values.associateWith { group ->
        grouped[group].orEmpty().sortedBy(::audioCountryLabel)
    }
}

internal fun audioCountryLabel(code: String): String =
    Locale.Builder().setRegion(code).build().getDisplayCountry(Locale.ENGLISH)

internal fun audioLanguageLabel(code: String): String = when (code) {
    "yue" -> "Cantonese"
    "cmn" -> "Chinese (Mandarin)"
    else -> Locale.forLanguageTag(code).getDisplayLanguage(Locale.ENGLISH)
}

internal fun audioLanguageGroups(extra: List<String> = emptyList()): Map<String, List<String>> {
    val groups = linkedMapOf<String, MutableList<String>>(
        "South Asia" to mutableListOf(), "East and Southeast Asia" to mutableListOf(),
        "Europe and the Americas" to mutableListOf(), "Africa and the Middle East" to mutableListOf()
    )
    (Locale.getISOLanguages().toList() + listOf("fil", "yue", "cmn") + extra)
        .distinct().filterNot { it in setOf("en", "fr", "und", "iw", "in", "ji") }.forEach { code ->
            val area = ULocale.addLikelySubtags(ULocale.forLanguageTag(code)).country
            val group = when {
                area in setOf("IN", "PK", "BD", "NP", "LK", "BT", "MV", "AF") -> "South Asia"
                area in setOf("CN", "HK", "MO", "TW", "JP", "KP", "KR", "MN", "VN", "PH", "MY", "ID", "SG", "TH", "MM", "KH", "LA", "BN", "TL") -> "East and Southeast Asia"
                area in audioCountryGroups.getValue("Africa") ||
                    area in setOf("SA", "IR", "IQ", "IL", "TR", "SY", "JO", "PS", "AE", "YE", "LB", "OM", "KW", "BH", "QA") -> "Africa and the Middle East"
                else -> "Europe and the Americas"
            }
            groups.getValue(group).add(code)
        }
    return groups.mapValues { (_, codes) -> codes.sortedBy(::audioLanguageLabel) }
}
