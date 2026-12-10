/// Gemini's daily quotas reset at midnight US Pacific time. Pacific is UTC-8 (PST), or UTC-7
/// (PDT) from the second Sunday of March 02:00 to the first Sunday of November 02:00 local.
library;

DateTime _nthSunday(int year, int month, int n) {
  final first = DateTime.utc(year, month, 1);
  final toSunday = (DateTime.sunday - first.weekday) % 7;
  return first.add(Duration(days: toSunday + 7 * (n - 1)));
}

/// True when Pacific time is on daylight saving at this UTC instant.
bool _isPdt(DateTime utc) {
  final y = utc.year;
  final start = _nthSunday(y, 3, 2).add(const Duration(hours: 2 + 8)); // 02:00 PST in UTC
  final end = _nthSunday(y, 11, 1).add(const Duration(hours: 2 + 7)); // 02:00 PDT in UTC
  return !utc.isBefore(start) && utc.isBefore(end);
}

/// UTC instant of 00:00 Pacific on a local calendar date. Midnight is never inside a DST gap
/// (changes happen at 02:00), so the offset at that midnight is unambiguous.
DateTime _midnightUtc(int y, int m, int d) {
  final pst = DateTime.utc(y, m, d, 8);
  return _isPdt(pst.subtract(const Duration(hours: 1))) ? DateTime.utc(y, m, d, 7) : pst;
}

/// The latest Pacific midnight at or before [nowUtc] (start of the current quota day).
DateTime previousPacificMidnight(DateTime nowUtc) {
  final utc = nowUtc.toUtc();
  final local = utc.add(Duration(hours: _isPdt(utc) ? -7 : -8));
  return _midnightUtc(local.year, local.month, local.day);
}

/// The first Pacific midnight strictly after [nowUtc] (when the quota resets).
DateTime nextPacificMidnight(DateTime nowUtc) {
  final prev = previousPacificMidnight(nowUtc);
  // 26 hours later is always inside the next local day, whatever the DST change.
  final local = prev.add(const Duration(hours: 26)).add(Duration(hours: _isPdt(prev) ? -7 : -8));
  return _midnightUtc(local.year, local.month, local.day);
}
