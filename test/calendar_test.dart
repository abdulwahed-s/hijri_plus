import 'package:hijri_plus/hijri_plus.dart';
import 'package:test/test.dart';

void main() {
  group('offline Umm al-Qura conversion', () {
    final calendar = UmmAlQuraCalendar();

    test('converts the supported range boundaries', () {
      expect(
        calendar.toHijri(GregorianDate(1937, 3, 14)).date,
        HijriDate(1356, 1, 1),
      );
      expect(
        calendar.toGregorian(HijriDate(1356, 1, 1)).date,
        GregorianDate(1937, 3, 14),
      );
      expect(
        calendar.toHijri(GregorianDate(2077, 11, 16)).date,
        HijriDate(1500, 12, 30),
      );
      expect(
        calendar.toGregorian(HijriDate(1500, 12, 30)).date,
        GregorianDate(2077, 11, 16),
      );
    });

    test('round trips representative supported dates', () {
      final dates = <GregorianDate>[
        GregorianDate(1937, 3, 14),
        GregorianDate(1970, 1, 1),
        GregorianDate(2000, 2, 29),
        GregorianDate(2024, 11, 3),
        GregorianDate(2077, 11, 16),
      ];
      for (final gregorian in dates) {
        final hijri = calendar.toHijri(gregorian).date;
        expect(calendar.toGregorian(hijri).date, gregorian);
      }
    });

    test('rejects dates outside the embedded range', () {
      expect(
        () => calendar.toHijri(GregorianDate(1937, 3, 13)),
        throwsA(isA<UnsupportedCalendarDateError>()),
      );
      expect(
        () => calendar.toHijri(GregorianDate(2077, 11, 17)),
        throwsA(isA<UnsupportedCalendarDateError>()),
      );
      expect(
        () => calendar.toGregorian(HijriDate(1355, 12, 30)),
        throwsA(isA<UnsupportedCalendarDateError>()),
      );
    });

    test(
      'contains the corrected 1446 Jumada boundaries in both directions',
      () {
        final starts = <(HijriDate, GregorianDate)>[
          (HijriDate(1446, 5, 1), GregorianDate(2024, 11, 3)),
          (HijriDate(1446, 6, 1), GregorianDate(2024, 12, 2)),
          (HijriDate(1446, 7, 1), GregorianDate(2025, 1, 1)),
        ];
        for (final (hijri, gregorian) in starts) {
          expect(calendar.toGregorian(hijri).date, gregorian);
          expect(calendar.toHijri(gregorian).date, hijri);
        }
        expect(calendar.daysInMonth(1446, 5), 29);
        expect(calendar.daysInMonth(1446, 6), 30);
        expect(
          () => calendar.toGregorian(HijriDate(1446, 5, 30)),
          throwsA(isA<InvalidHijriDateError>()),
        );
      },
    );

    test('calculates month and year lengths using months 1 through 12', () {
      final sum = List<int>.generate(
        12,
        (index) => calendar.daysInMonth(1446, index + 1),
      ).fold<int>(0, (total, days) => total + days);
      expect(calendar.daysInYear(1446), sum);
    });
  });

  group('date values and formatting', () {
    test('pads every numeric formatting token correctly', () {
      final date = HijriDate(1446, 2, 1);
      expect(date.format('d'), '1');
      expect(date.format('dd'), '01');
      expect(date.format('m'), '2');
      expect(date.format('mm'), '02');
      expect(date.format('yy'), '46');
      expect(date.format('yyyy'), '1446');
      expect(date.format('dd/mm/yyyy'), '01/02/1446');
    });

    test('validates civil and structural Hijri date values', () {
      expect(() => GregorianDate(2024, 2, 30), throwsRangeError);
      expect(() => HijriDate(1446, 13, 1), throwsRangeError);
      expect(() => HijriDate(1446, 1, 31), throwsRangeError);
    });
  });

  group('manual calibration', () {
    test('supports every permitted whole-calendar adjustment reversibly', () {
      const adjustments = <DayAdjustment>[
        DayAdjustment.minusTwo,
        DayAdjustment.minusOne,
        DayAdjustment.none,
        DayAdjustment.plusOne,
        DayAdjustment.plusTwo,
      ];
      final gregorian = GregorianDate(2024, 11, 10);
      for (final adjustment in adjustments) {
        final calendar = UmmAlQuraCalendar(dayAdjustment: adjustment);
        final converted = calendar.toHijri(gregorian);
        expect(converted.manualOffsetDays, adjustment.days);
        expect(converted.hasManualOffset, adjustment != DayAdjustment.none);
        expect(calendar.toGregorian(converted.date).date, gregorian);
      }
    });

    test('manual month starts are semantic, validated, and inspectable', () {
      final calendar = UmmAlQuraCalendar();
      final override = ManualMonthOverride(
        month: HijriMonth(1446, 6),
        startsOn: GregorianDate(2024, 12, 3),
      );
      calendar.setManualMonthStart(override);

      final result = calendar.toHijri(GregorianDate(2024, 12, 3));
      expect(result.date, HijriDate(1446, 6, 1));
      expect(result.source, CalendarSource.manualOverride);
      expect(calendar.manualMonthOverrides, <ManualMonthOverride>[override]);
      expect(
        calendar.toGregorian(HijriDate(1446, 6, 1)).date,
        override.startsOn,
      );

      expect(
        () => calendar.setManualMonthStart(
          ManualMonthOverride(
            month: HijriMonth(1446, 6),
            startsOn: GregorianDate(2024, 12, 4),
          ),
        ),
        throwsA(isA<MonthStartValidationError>()),
      );
    });
  });
}
