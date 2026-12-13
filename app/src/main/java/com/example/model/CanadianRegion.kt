package com.example.model

enum class CanadianRegion(val label: String) {
    AB("Alberta"),
    BC("British Columbia"),
    MB("Manitoba"),
    NB("New Brunswick"),
    NL("Newfoundland and Labrador"),
    NS("Nova Scotia"),
    ON("Ontario"),
    PE("Prince Edward Island"),
    QC("Quebec"),
    SK("Saskatchewan"),
    NT("Northwest Territories"),
    NU("Nunavut"),
    YT("Yukon");

    val feedPrefix get() = "local-$name-"

    companion object {
        fun fromArea(area: String?): CanadianRegion? = entries.firstOrNull {
            it.name.equals(area, ignoreCase = true) || it.label.equals(area, ignoreCase = true) ||
                (it == QC && area.equals("Québec", ignoreCase = true))
        }
    }
}
