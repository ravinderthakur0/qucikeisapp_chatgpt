class DailyHoliday {
  const DailyHoliday(this.date, this.label, this.icon);

  final DateTime date;
  final String label;
  final String icon;
}

String dailyDateLabel(DateTime date) {
  const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final day = date.day.toString().padLeft(2, '0');
  return '${weekdays[date.weekday - 1]}, $day ${months[date.month - 1]}';
}

String dailyGreeting(DateTime date) => switch (date.hour) {
  >= 4 && <= 11 => 'Good Morning.',
  >= 12 && <= 16 => 'Good Afternoon.',
  _ => 'Good Evening.',
};

List<DailyHoliday> upcomingHolidays(DateTime day, String? region) {
  final DateTime today = DateTime(day.year, day.month, day.day);
  final bool us = region?.startsWith('US') == true;
  final List<DailyHoliday> dates = <DailyHoliday>[];
  for (final int year in <int>[today.year, today.year + 1]) {
    void event(int month, int date, String title, String icon) =>
        dates.add(DailyHoliday(DateTime(year, month, date), title, icon));
    DateTime monday(int month, int count) {
      final DateTime first = DateTime(year, month);
      return first.add(Duration(days: (8 - first.weekday) % 7 + 7 * (count - 1)));
    }
    event(1, 1, 'New Year’s Day', '🎆');
    event(12, 25, 'Christmas Day', '🎄');
    event(4, 14, 'Vaisakhi', '🌾');
    if (us) {
      event(1, monday(1, 3).day, 'Martin Luther King Jr. Day', '📅');
      event(2, monday(2, 3).day, 'Washington’s Birthday', '📅');
      event(6, 19, 'Juneteenth', '📅');
      event(7, 4, 'Independence Day', '🇺🇸');
      event(9, monday(9, 1).day, 'Labor Day', '📅');
      event(11, 11, 'Veterans Day', '🌺');
      final DateTime first = DateTime(year, 11);
      event(11, 22 + (DateTime.thursday - first.weekday + 7) % 7, 'Thanksgiving Day', '🍂');
    } else {
      event(7, 1, 'Canada Day', '🍁');
      event(9, monday(9, 1).day, 'Labour Day', '📅');
      if (<String>{'AB','BC','MB','NB','NS','ON','PE','SK'}.contains(region)) {
        final String name = switch (region) {
          'NS' => 'Heritage Day', 'MB' => 'Louis Riel Day', 'PE' => 'Islander Day', _ => 'Family Day',
        };
        event(2, monday(2, 3).day, name, '📅');
      }
      if (region == 'QC') event(6, 24, 'Québec National Holiday', '📅');
      if (<String>{'AB','BC','MB','NT','NU','ON','QC','SK','YT'}.contains(region)) {
        event(10, monday(10, 2).day, 'Thanksgiving Day', '🍂');
      }
      if (<String>{'AB','BC','NB','NL','NS','NT','NU','PE','SK','YT'}.contains(region)) {
        event(11, 11, 'Remembrance Day', '🌺');
      }
      if (<String>{'ON','NL'}.contains(region)) event(12, 26, 'Boxing Day', '🎁');
    }
  }
  dates.sort((DailyHoliday a, DailyHoliday b) => a.date.compareTo(b.date));
  return dates.where((DailyHoliday holiday) => !holiday.date.isBefore(today)).take(2).toList();
}
