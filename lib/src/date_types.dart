/// Immutable, date-only Gregorian and Hijri value types.
library;

/// A proleptic Gregorian civil date with no time or time-zone component.
///
/// [GregorianDate.fromDateTime] copies the calendar fields of its input; it
/// deliberately does not convert the instant to another time zone.
class GregorianDate implements Comparable<GregorianDate> {
  /// Creates a validated Gregorian civil date.
  GregorianDate(this.year, this.month, this.day) {
    if (year < 1) {
      throw RangeError.range(year, 1, null, 'year');
    }
    if (month < 1 || month > 12) {
      throw RangeError.range(month, 1, 12, 'month');
    }
    final maximumDay = daysInMonth(year, month);
    if (day < 1 || day > maximumDay) {
      throw RangeError.range(day, 1, maximumDay, 'day');
    }
  }

  /// Constructs a date from a [DateTime]'s year, month, and day fields.
  factory GregorianDate.fromDateTime(DateTime value) =>
      GregorianDate(value.year, value.month, value.day);

  /// Reconstructs a civil date from its internally used serial day number.
  factory GregorianDate.fromDayNumber(int dayNumber) {
    final z = dayNumber + 719468;
    final era = _floorDiv(z, 146097);
    final dayOfEra = z - era * 146097;
    final yearOfEra =
        (dayOfEra -
            dayOfEra ~/ 1460 +
            dayOfEra ~/ 36524 -
            dayOfEra ~/ 146096) ~/
        365;
    var civilYear = yearOfEra + era * 400;
    final dayOfYear =
        dayOfEra - (365 * yearOfEra + yearOfEra ~/ 4 - yearOfEra ~/ 100);
    final monthPrime = (5 * dayOfYear + 2) ~/ 153;
    final civilDay = dayOfYear - (153 * monthPrime + 2) ~/ 5 + 1;
    final civilMonth = monthPrime + (monthPrime < 10 ? 3 : -9);
    civilYear += civilMonth <= 2 ? 1 : 0;
    return GregorianDate(civilYear, civilMonth, civilDay);
  }

  /// Gregorian year, using the civil calendar's positive year numbering.
  final int year;

  /// Gregorian month, from 1 through 12.
  final int month;

  /// Gregorian day of month.
  final int day;

  /// A stable serial day number, with 1970-01-01 equal to zero.
  int get dayNumber {
    var adjustedYear = year;
    if (month <= 2) adjustedYear--;
    final era = _floorDiv(adjustedYear, 400);
    final yearOfEra = adjustedYear - era * 400;
    final monthPrime = month > 2 ? month - 3 : month + 9;
    final dayOfYear = (153 * monthPrime + 2) ~/ 5 + day - 1;
    final dayOfEra =
        yearOfEra * 365 + yearOfEra ~/ 4 - yearOfEra ~/ 100 + dayOfYear;
    return era * 146097 + dayOfEra - 719468;
  }

  /// ISO weekday, where Monday is 1 and Sunday is 7.
  int get weekday => ((dayNumber + 3) % 7 + 7) % 7 + 1;

  /// Returns this date displaced by whole civil [days].
  GregorianDate addDays(int days) =>
      GregorianDate.fromDayNumber(dayNumber + days);

  /// Creates a UTC [DateTime] at midnight for APIs that require one.
  DateTime toDateTimeUtc() => DateTime.utc(year, month, day);

  /// Whether [year] is a Gregorian leap year.
  static bool isLeapYear(int year) =>
      year % 4 == 0 && (year % 100 != 0 || year % 400 == 0);

  /// The valid count of days in a Gregorian [year]/[month].
  static int daysInMonth(int year, int month) {
    switch (month) {
      case 1:
      case 3:
      case 5:
      case 7:
      case 8:
      case 10:
      case 12:
        return 31;
      case 4:
      case 6:
      case 9:
      case 11:
        return 30;
      case 2:
        return isLeapYear(year) ? 29 : 28;
      default:
        throw RangeError.range(month, 1, 12, 'month');
    }
  }

  @override
  int compareTo(GregorianDate other) => dayNumber.compareTo(other.dayNumber);

  @override
  bool operator ==(Object other) =>
      other is GregorianDate &&
      year == other.year &&
      month == other.month &&
      day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// A structurally valid Hijri date.
///
/// A [HijriDate] validates positive years, months 1–12, and days 1–30. Its
/// actual month length depends on the configured Umm al-Qura resolver, so
/// [UmmAlQuraCalendar.toGregorian] performs the final contextual validation.
class HijriDate implements Comparable<HijriDate> {
  /// Creates a structurally valid Hijri date.
  HijriDate(this.year, this.month, this.day) {
    if (year < 1) {
      throw RangeError.range(year, 1, null, 'year');
    }
    if (month < 1 || month > 12) {
      throw RangeError.range(month, 1, 12, 'month');
    }
    if (day < 1 || day > 30) {
      throw RangeError.range(day, 1, 30, 'day');
    }
  }

  /// Hijri year.
  final int year;

  /// Hijri month, from 1 (Muharram) through 12 (Dhu al-Hijjah).
  final int month;

  /// Hijri day of month.
  final int day;

  /// English month name for the numeric [month].
  String get monthName => _englishMonthNames[month - 1];

  /// Formats numeric tokens: `d`, `dd`, `m`, `mm`, `yy`, and `yyyy`.
  ///
  /// Tokens are deliberately limited to numeric, English/default formatting.
  /// For example, `HijriDate(1446, 2, 1).format('dd/mm/yyyy')` returns
  /// `01/02/1446`.
  String format(String pattern) {
    final output = StringBuffer();
    var index = 0;
    while (index < pattern.length) {
      if (pattern.startsWith('yyyy', index)) {
        output.write(year.toString().padLeft(4, '0'));
        index += 4;
      } else if (pattern.startsWith('yy', index)) {
        output.write((year % 100).toString().padLeft(2, '0'));
        index += 2;
      } else if (pattern.startsWith('dd', index)) {
        output.write(day.toString().padLeft(2, '0'));
        index += 2;
      } else if (pattern.startsWith('d', index)) {
        output.write(day);
        index++;
      } else if (pattern.startsWith('mm', index)) {
        output.write(month.toString().padLeft(2, '0'));
        index += 2;
      } else if (pattern.startsWith('m', index)) {
        output.write(month);
        index++;
      } else {
        output.write(pattern[index]);
        index++;
      }
    }
    return output.toString();
  }

  @override
  int compareTo(HijriDate other) {
    final yearOrder = year.compareTo(other.year);
    if (yearOrder != 0) return yearOrder;
    final monthOrder = month.compareTo(other.month);
    if (monthOrder != 0) return monthOrder;
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) =>
      other is HijriDate &&
      year == other.year &&
      month == other.month &&
      day == other.day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '$day $monthName $year AH';
}

/// A Hijri year/month identifier for semantic month-start corrections.
class HijriMonth implements Comparable<HijriMonth> {
  /// Creates a structurally valid Hijri month identifier.
  HijriMonth(this.year, this.month) {
    if (year < 1) {
      throw RangeError.range(year, 1, null, 'year');
    }
    if (month < 1 || month > 12) {
      throw RangeError.range(month, 1, 12, 'month');
    }
  }

  /// Hijri year.
  final int year;

  /// Hijri month from 1 through 12.
  final int month;

  @override
  int compareTo(HijriMonth other) {
    final yearOrder = year.compareTo(other.year);
    return yearOrder == 0 ? month.compareTo(other.month) : yearOrder;
  }

  @override
  bool operator ==(Object other) =>
      other is HijriMonth && year == other.year && month == other.month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => '$year/${month.toString().padLeft(2, '0')} AH';
}

const List<String> _englishMonthNames = <String>[
  'Muharram',
  'Safar',
  "Rabi' al-Awwal",
  "Rabi' al-Thani",
  'Jumada I',
  'Jumada II',
  'Rajab',
  "Sha'ban",
  'Ramadan',
  'Shawwal',
  "Dhu al-Qi'dah",
  'Dhu al-Hijjah',
];

int _floorDiv(int dividend, int divisor) {
  if (divisor <= 0) {
    throw ArgumentError.value(divisor, 'divisor', 'Must be positive.');
  }
  if (dividend >= 0) return dividend ~/ divisor;
  return -((-dividend + divisor - 1) ~/ divisor);
}
