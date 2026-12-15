package com.example.model

enum class NewsRegion(val label: String, val emoji: String, val country: String = "CA") {
    AB("Alberta", "⛰️", "CA"),
    BC("British Columbia", "🌲", "CA"),
    MB("Manitoba", "🌾", "CA"),
    NB("New Brunswick", "🌊", "CA"),
    NL("Newfoundland and Labrador", "🐋", "CA"),
    NS("Nova Scotia", "🦞", "CA"),
    NT("Northwest Territories", "🌌", "CA"),
    NU("Nunavut", "🐻‍❄️", "CA"),
    ON("Ontario", "🍁", "CA"),
    PE("Prince Edward Island", "🥔", "CA"),
    QC("Quebec", "⚜️", "CA"),
    SK("Saskatchewan", "🌻", "CA"),
    YT("Yukon", "🏔️", "CA"),
    US_AL("Alabama", "🌺", "US"),
    US_AK("Alaska", "🏔️", "US"),
    US_AZ("Arizona", "🌵", "US"),
    US_AR("Arkansas", "💎", "US"),
    US_CA("California", "🌴", "US"),
    US_CO("Colorado", "⛰️", "US"),
    US_CT("Connecticut", "🌳", "US"),
    US_DE("Delaware", "🐎", "US"),
    US_FL("Florida", "🍊", "US"),
    US_GA("Georgia", "🍑", "US"),
    US_HI("Hawaii", "🌺", "US"),
    US_ID("Idaho", "🥔", "US"),
    US_IL("Illinois", "🏙️", "US"),
    US_IN("Indiana", "🏎️", "US"),
    US_IA("Iowa", "🌽", "US"),
    US_KS("Kansas", "🌻", "US"),
    US_KY("Kentucky", "🐎", "US"),
    US_LA("Louisiana", "🎷", "US"),
    US_ME("Maine", "🦞", "US"),
    US_MD("Maryland", "🦀", "US"),
    US_MA("Massachusetts", "⛵", "US"),
    US_MI("Michigan", "🚗", "US"),
    US_MN("Minnesota", "🛶", "US"),
    US_MS("Mississippi", "🎸", "US"),
    US_MO("Missouri", "🎺", "US"),
    US_MT("Montana", "🏔️", "US"),
    US_NE("Nebraska", "🌽", "US"),
    US_NV("Nevada", "🏜️", "US"),
    US_NH("New Hampshire", "⛰️", "US"),
    US_NJ("New Jersey", "🍅", "US"),
    US_NM("New Mexico", "🌶️", "US"),
    US_NY("New York", "🗽", "US"),
    US_NC("North Carolina", "✈️", "US"),
    US_ND("North Dakota", "🌾", "US"),
    US_OH("Ohio", "✈️", "US"),
    US_OK("Oklahoma", "🌾", "US"),
    US_OR("Oregon", "🌲", "US"),
    US_PA("Pennsylvania", "🔔", "US"),
    US_RI("Rhode Island", "⚓", "US"),
    US_SC("South Carolina", "🌴", "US"),
    US_SD("South Dakota", "🦬", "US"),
    US_TN("Tennessee", "🎸", "US"),
    US_TX("Texas", "🤠", "US"),
    US_UT("Utah", "🏜️", "US"),
    US_VT("Vermont", "🍁", "US"),
    US_VA("Virginia", "🌸", "US"),
    US_WA("Washington", "🍎", "US"),
    US_WV("West Virginia", "⛰️", "US"),
    US_WI("Wisconsin", "🧀", "US"),
    US_WY("Wyoming", "🦬", "US"),
    US_NATIONAL("US", "🇺🇸", "US");

    val key: String get() = if (this == US_NATIONAL) "US" else name.replace('_', '-')
    val feedPrefix: String get() = if (this == US_NATIONAL) "local-US-national-" else "local-$key-"
    val topic: String get() = "Local:" + key
    val tabLabel: String get() = "$emoji $label"

    companion object {
        val localRegions = entries.filter { it != US_NATIONAL }

        fun fromTopic(value: String): NewsRegion? = value.takeIf { it.startsWith("Local:") }
            ?.substringAfter(':')?.let(::fromSaved)

        fun fromSaved(value: String?): NewsRegion? = localRegions.firstOrNull {
            it.key.equals(value, true) || (it.country == "CA" && it.label.equals(value, true))
        }

        fun fromArea(country: String?, area: String?): NewsRegion? = localRegions.firstOrNull {
            it.country.equals(country, true) && (
                it.label.equals(area, true) || it.key.substringAfter("US-").equals(area, true) ||
                    (it == QC && area.equals("Québec", true))
                )
        }
    }
}
