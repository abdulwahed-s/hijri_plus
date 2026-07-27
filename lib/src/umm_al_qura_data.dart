/// Internal, immutable Umm al-Qura month-start data.
library;

import 'date_types.dart';

/// AH 1356 through AH 1500 data encoded as 29/30-day deltas.
///
/// The source table starts at 1937-03-14. It is represented as a compact
/// immutable table rather than a mutable public array. The 1446 Jumada
/// boundary is corrected here: Jumada I has 29 days and Jumada II has 30.
/// See NOTICE for source attribution and licensing.
class UmmAlQuraTableData {
  static const int firstYear = 1356;
  static const int lastYear = 1500;
  static const int monthCount = (lastYear - firstYear + 1) * 12;

  static final List<int> monthStartDays = _buildMonthStartDays();

  static int indexOf(int year, int month) =>
      (year - firstYear) * 12 + (month - 1);

  static int lengthAt(int index) =>
      monthStartDays[index + 1] - monthStartDays[index];

  static List<int> _buildMonthStartDays() {
    var day = GregorianDate(1937, 3, 14).dayNumber;
    final starts = <int>[day];
    for (var index = 0; index < monthCount; index++) {
      final packed = _packedMonthLengths[index ~/ 32];
      var length = 29 + ((packed >> (index % 32)) & 1);
      final exceptionalLength = _inheritedExceptionalLengths[index];
      if (exceptionalLength != null) length = exceptionalLength;
      day += length;
      starts.add(day);
    }
    if (starts.length != monthCount + 1) {
      throw StateError('Umm al-Qura table has an invalid boundary count.');
    }
    return List<int>.unmodifiable(starts);
  }
}

/// Bit `1` means 30 days; bit `0` means 29 days. Bits are little-endian in
/// each word, ordered from Muharram 1356 onward.
const List<int> _packedMonthLengths = <int>[
  0x4BD554D4,
  0x5D554976,
  0xD5555555,
  0x55D55755,
  0x5D555555,
  0xEA55556D,
  0xD5AAAD2A,
  0x9572655C,
  0xAAA555DA,
  0x6D52D555,
  0xD55555AA,
  0xD54D5374,
  0xD5D55556,
  0x5D54D552,
  0x52D655D4,
  0xD555AA5D,
  0xAD4B6AAA,
  0x4AEA5752,
  0x5556C976,
  0xDA55AAAB,
  0x2DA95D4A,
  0xA4DB25D9,
  0x5A55B4AB,
  0xB6A5752B,
  0x89BC4BD2,
  0xD52DA95B,
  0x6E4B6A5A,
  0xA6D92DC9,
  0xD2AE956A,
  0xB5536A56,
  0x9D94DAAA,
  0x52BA95D4,
  0xD555AA5B,
  0x6E92EA9A,
  0x4ADA55D2,
  0x54B6A56D,
  0xAE54EA97,
  0x2BA95ACA,
  0x64BB25D9,
  0x5555ACAB,
  0xAEA56D2B,
  0x52DA95E4,
  0x5936CAAD,
  0xD6956D27,
  0x4BAA5B52,
  0x693B49BA,
  0x6AA6B52B,
  0x2EC96D4B,
  0x54DB26D9,
  0xEA56D2AD,
  0xD6A96D4A,
  0x93B29B54,
  0x6A5752BA,
  0x6AAAB553,
  0x00000E93,
];

/// The supplied historic source table contains one inherited 28-day boundary
/// (Sha'ban 1364). It is retained for table fidelity; newly supplied manual
/// and remote boundaries must always produce 29- or 30-day months.
const Map<int, int> _inheritedExceptionalLengths = <int, int>{103: 28};
