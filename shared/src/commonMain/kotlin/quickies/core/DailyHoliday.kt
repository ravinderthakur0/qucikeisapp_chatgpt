package quickies.core

data class CalendarHoliday(val month: Int, val day: Int, val title: String)

object DailyHoliday {
    fun forYear(year: Int, region: String): List<CalendarHoliday> {
        val us = region.startsWith("US")
        val common = mutableListOf(CalendarHoliday(1, 1, "New Year’s Day"), CalendarHoliday(12, 25, "Christmas Day"))
        if (us) {
            common += listOf(CalendarHoliday(1, monday(year, 1, 3), "Martin Luther King Jr. Day"),
                CalendarHoliday(2, monday(year, 2, 3), "Washington’s Birthday"),
                CalendarHoliday(5, 31 - (weekday(year, 5, 31) + 6) % 7, "Memorial Day"),
                CalendarHoliday(6, 19, "Juneteenth"), CalendarHoliday(7, 4, "Independence Day"),
                CalendarHoliday(9, monday(year, 9, 1), "Labor Day"), CalendarHoliday(11, 11, "Veterans Day"),
                CalendarHoliday(11, 22 + (4 - weekday(year, 11, 1) + 7) % 7, "Thanksgiving Day"))
        } else {
            common += listOf(CalendarHoliday(7, 1, "Canada Day"),
                CalendarHoliday(9, monday(year, 9, 1), "Labour Day"))
            val a = year % 19
            val b = year / 100
            val h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
            val l = (32 + 2 * (b % 4) + 2 * (year % 100 / 4) - h - year % 4) % 7
            val date = h + l - 7 * ((a + 11 * h + 22 * l) / 451) + 114
            val month = date / 31
            val easterDay = date % 31 + 1
            common += if (month == 4 && easterDay <= 2) CalendarHoliday(3, 29 + easterDay, "Good Friday")
                else CalendarHoliday(month, easterDay - 2, "Good Friday")
            if (region in setOf("AB", "BC", "MB", "NB", "NS", "ON", "PE", "SK")) {
                val title = when (region) {
                    "MB" -> "Louis Riel Day"
                    "NS" -> "Heritage Day"
                    "PE" -> "Islander Day"
                    else -> "Family Day"
                }
                common += CalendarHoliday(2, monday(year, 2, 3), title)
            }
            if (region == "QC") common += CalendarHoliday(6, 24, "Québec National Holiday")
            if (region in setOf("AB","BC","MB","NT","NU","ON","QC","SK","YT")) {
                common += CalendarHoliday(10, monday(year, 10, 2), "Thanksgiving Day")
            }
            if (region in setOf("AB","BC","NB","NL","NS","NT","NU","PE","SK","YT")) {
                common += CalendarHoliday(11, 11, "Remembrance Day")
            }
            if (region in setOf("ON","NL")) common += CalendarHoliday(12, 26, "Boxing Day")
        }
        return common.sortedWith(compareBy({ it.month }, { it.day }))
    }

    private fun monday(year: Int, month: Int, occurrence: Int) =
        1 + (8 - weekday(year, month, 1)) % 7 + 7 * (occurrence - 1)

    private fun weekday(year: Int, month: Int, day: Int): Int {
        val offsets = intArrayOf(0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4)
        val adjusted = if (month < 3) year - 1 else year
        return (adjusted + adjusted / 4 - adjusted / 100 + adjusted / 400 + offsets[month - 1] + day) % 7
    }
}
