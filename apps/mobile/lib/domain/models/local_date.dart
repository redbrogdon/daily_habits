/// Immutable local calendar date (`YYYY-MM-DD`) decoupled from time-of-day
/// and UTC offsets.
final class const LocalDate({
  /// Four-digit Gregorian calendar year (e.g., `2026`).
  required final int year,

  /// Month of the year (`1` = January .. `12` = December).
  required final int month,

  /// Day of the month (`1..31`).
  required final int day,
}) implements Comparable<LocalDate> {
  /// Creates a [LocalDate].
  this;

  static final RegExp _isoDatePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

  /// Creates a [LocalDate] from the calendar fields of [localDateTime].
  factory LocalDate.fromDateTime(DateTime localDateTime) {
    return LocalDate(
      year: localDateTime.year,
      month: localDateTime.month,
      day: localDateTime.day,
    );
  }

  /// Returns today's local calendar date using [clock] (defaults to
  /// [DateTime.now]).
  factory LocalDate.today([DateTime Function()? clock]) {
    final DateTime now = (clock ?? DateTime.now)().toLocal();
    return LocalDate.fromDateTime(now);
  }

  /// Strictly parses a `YYYY-MM-DD` string, returning `null` if malformed or
  /// not a valid Gregorian calendar date (e.g., `2026-02-30`).
  static LocalDate? tryParse(String raw) {
    final RegExpMatch? match = _isoDatePattern.firstMatch(raw);
    if (match == null) {
      return null;
    }
    final int? y = int.tryParse(match.group(1)!);
    final int? m = int.tryParse(match.group(2)!);
    final int? d = int.tryParse(match.group(3)!);
    if (y == null || m == null || d == null) {
      return null;
    }
    if (m < 1 || m > 12 || d < 1 || d > 31) {
      return null;
    }
    // Verify calendar round-trip via UTC so impossible dates like Feb 30 fail.
    final DateTime roundTrip = DateTime.utc(y, m, d);
    if (roundTrip.year != y || roundTrip.month != m || roundTrip.day != d) {
      return null;
    }
    return LocalDate(year: y, month: m, day: d);
  }

  /// Strictly parses a `YYYY-MM-DD` string or throws [FormatException].
  factory LocalDate.parse(String raw) {
    final LocalDate? parsed = tryParse(raw);
    if (parsed == null) {
      throw FormatException('Invalid LocalDate string: "$raw".');
    }
    return parsed;
  }

  /// ISO-8601 weekday (`1` = Monday .. `7` = Sunday).
  int get weekday => DateTime.utc(year, month, day).weekday;

  /// Canonical `"YYYY-MM-DD"` string representation.
  String toIsoDate() {
    final String y = year.toString().padLeft(4, '0');
    final String m = month.toString().padLeft(2, '0');
    final String d = day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Canonical `"YYYY-MM"` month key used for completion sharding.
  String toYearMonth() {
    final String y = year.toString().padLeft(4, '0');
    final String m = month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  /// DST-safe date addition using UTC calendar arithmetic.
  LocalDate addDays(int delta) {
    final DateTime shifted = DateTime.utc(year, month, day + delta);
    return LocalDate(
      year: shifted.year,
      month: shifted.month,
      day: shifted.day,
    );
  }

  /// Returns the number of calendar days in [year] and [month].
  static int daysInMonth(int year, int month) {
    return DateTime.utc(year, month + 1, 0).day;
  }

  /// Whether this date occurs strictly before [other].
  bool isBefore(LocalDate other) => compareTo(other) < 0;

  /// Whether this date occurs strictly after [other].
  bool isAfter(LocalDate other) => compareTo(other) > 0;

  @override
  int compareTo(LocalDate other) {
    final int yearDiff = year.compareTo(other.year);
    if (yearDiff != 0) {
      return yearDiff;
    }
    final int monthDiff = month.compareTo(other.month);
    if (monthDiff != 0) {
      return monthDiff;
    }
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LocalDate &&
          year == other.year &&
          month == other.month &&
          day == other.day);

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => toIsoDate();
}
