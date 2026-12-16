package com.example.daily

import android.icu.util.ChineseCalendar
import com.example.model.NewsRegion
import quickies.core.DailyHoliday
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit

internal data class DailyEvent(val date: LocalDate, val name: String, val icon: String)

internal fun upcomingDailyEvents(day: LocalDate, region: NewsRegion?): List<DailyEvent> {
    val calendar = ChineseCalendar(android.icu.util.TimeZone.getTimeZone("UTC"))
    val festivals = generateSequence(day) { it.plusDays(1) }.take(400).mapNotNull { date ->
        if (date.monthValue == 4 && date.dayOfMonth == 14) return@mapNotNull DailyEvent(date, "Vaisakhi", "🌾")
        calendar.timeInMillis = date.atStartOfDay(ZoneOffset.UTC).plusHours(12).toInstant().toEpochMilli()
        if (calendar.get(ChineseCalendar.MONTH) == 0 && calendar.get(ChineseCalendar.DAY_OF_MONTH) == 1 &&
            calendar.get(ChineseCalendar.IS_LEAP_MONTH) == 0) DailyEvent(date, "Lunar New Year", "🏮") else null
    }.take(2).toList()
    val holidays = (day.year..day.year + 1).flatMap { year ->
        DailyHoliday.forYear(year, region?.key ?: "CA").map { holiday ->
            val icon = when (holiday.title) {
                "Christmas Day" -> "🎄"
                "New Year’s Day", "New Year's Day" -> "🎆"
                "Canada Day" -> "🍁"
                "Remembrance Day" -> "🌺"
                "Good Friday", "Easter Monday" -> "🌷"
                "Boxing Day" -> "🎁"
                else -> "📅"
            }
            DailyEvent(LocalDate.of(year, holiday.month, holiday.day), holiday.title, icon)
        }
    }
    return (holidays + festivals).filter { it.date >= day }
        .sortedBy(DailyEvent::date).distinctBy { it.date to it.name }.take(2)
}

internal fun DailyEvent.countdown(from: LocalDate): String = when (val days = ChronoUnit.DAYS.between(from, date)) {
    0L -> "Today"
    1L -> "1 day"
    else -> "$days days"
}
