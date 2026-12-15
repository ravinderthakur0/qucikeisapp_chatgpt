package com.example.ui.screens

import android.icu.util.ULocale
import java.util.Locale

internal val audioCountryGroups by lazy {
    // Unicode CLDR 48 territory containment, with the Americas split into two groups.
    val isoCountries = Locale.getISOCountries().toSet()
    linkedMapOf(
        "North America" to "AG AI AW BB BL BM BQ BS BZ CA CR CU CW DM DO GD GL GP GT HN HT JM KN KY LC MF MQ MS MX NI PA PM PR SV SX TC TT US VC VG VI",
        "Asia" to "AE AF AM AZ BD BH BN BT CN CY GE HK ID IL IN IQ IR JO JP KG KH KP KR KW KZ LA LB LK MM MN MO MV MY NP OM PH PK PS QA SA SG SY TH TJ TL TM TR TW UZ VN YE",
        "Europe" to "AD AL AT AX BA BE BG BY CH CQ CZ DE DK EE ES FI FO FR GB GG GI GR HR HU IE IM IS IT JE LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS RU SE SI SJ SK SM UA VA XK",
        "Africa" to "AO BF BI BJ BW CD CF CG CI CM CV DJ DZ EA EG EH ER ET GA GH GM GN GQ GW IC IO KE KM LR LS LY MA MG ML MR MU MW MZ NA NE NG RE RW SC SD SH SL SN SO SS ST SZ TD TF TG TN TZ UG YT ZA ZM ZW",
        "South America" to "AR BO BR BV CL CO EC FK GF GS GY PE PY SR UY VE",
        "Oceania" to "AC AQ AS AU CC CK CP CX DG FJ FM GU HM KI MH MP NC NF NR NU NZ PF PG PN PW SB TA TK TO TV UM VU WF WS"
    ).mapValues { (_, countries) -> countries.split(' ').filter { it in isoCountries }.sortedBy(::audioCountryLabel) }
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
