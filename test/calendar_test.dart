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

      final exported = calendar.exportCalibration();
      final restored = UmmAlQuraCalendar();
      restored.importCalibration(exported);
      expect(restored.manualMonthOverrides, <ManualMonthOverride>[override]);
      expect(restored.clearManualMonthStart(override.month), isTrue);
      expect(restored.manualMonthOverrides, isEmpty);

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

  group('opt-in verified starts', () {
    final checkedAt = DateTime.utc(2025, 1, 2, 12);

    test('disabled verification makes no provider call', () async {
      final provider = _FakeProvider(
        response: <VerifiedMonthStart>[
          _verifiedStart(GregorianDate(2024, 12, 3)),
        ],
      );
      final calendar = UmmAlQuraCalendar(verifiedMonthStartProvider: provider);

      final result = await calendar.refreshIfDue(checkedAt);
      expect(result.status, VerificationRefreshStatus.disabled);
      expect(provider.calls, 0);
    });

    test('a not-due interval makes no provider call', () async {
      final provider = _FakeProvider(
        response: <VerifiedMonthStart>[
          _verifiedStart(GregorianDate(2024, 12, 3)),
        ],
      );
      final calendar = UmmAlQuraCalendar(
        verificationSettings: const VerificationSettings(
          enabled: true,
          refreshInterval: Duration(days: 7),
        ),
        verifiedMonthStartProvider: provider,
        initialVerifiedCache: VerifiedCalendarCache(lastCheckedAt: checkedAt),
      );

      final result = await calendar.refreshIfDue(
        checkedAt.add(const Duration(days: 1)),
      );
      expect(result.status, VerificationRefreshStatus.notDue);
      expect(provider.calls, 0);
    });

    test('a force refresh calls the provider despite its interval', () async {
      final provider = _FakeProvider(
        response: <VerifiedMonthStart>[
          _verifiedStart(GregorianDate(2024, 12, 3)),
        ],
      );
      final calendar = UmmAlQuraCalendar(
        verificationSettings: const VerificationSettings(
          enabled: true,
          refreshInterval: Duration(days: 30),
        ),
        verifiedMonthStartProvider: provider,
        initialVerifiedCache: VerifiedCalendarCache(lastCheckedAt: checkedAt),
      );

      final result = await calendar.forceRefreshVerification(
        checkedAt.add(const Duration(days: 1)),
      );
      expect(result.status, VerificationRefreshStatus.refreshed);
      expect(provider.calls, 1);
      expect(
        calendar.toHijri(GregorianDate(2024, 12, 3)).source,
        CalendarSource.remoteVerified,
      );
    });

    test(
      'validated remote cache precedes embedded data and manual overrides it',
      () {
        final remote = _verifiedStart(GregorianDate(2024, 12, 3));
        final calendar = UmmAlQuraCalendar(
          initialVerifiedCache: VerifiedCalendarCache(
            lastCheckedAt: checkedAt,
            monthStarts: <VerifiedMonthStart>[remote],
          ),
        );

        final remoteResult = calendar.toHijri(GregorianDate(2024, 12, 3));
        expect(remoteResult.date, HijriDate(1446, 6, 1));
        expect(remoteResult.source, CalendarSource.remoteVerified);

        calendar.setManualMonthStart(
          ManualMonthOverride(
            month: HijriMonth(1446, 6),
            startsOn: GregorianDate(2024, 12, 2),
          ),
        );
        final manualResult = calendar.toHijri(GregorianDate(2024, 12, 2));
        expect(manualResult.date, HijriDate(1446, 6, 1));
        expect(manualResult.source, CalendarSource.manualOverride);
      },
    );

    test(
      'invalid provider data is rejected without corrupting fallback',
      () async {
        final provider = _FakeProvider(
          response: <VerifiedMonthStart>[
            _verifiedStart(GregorianDate(2024, 12, 4)),
          ],
        );
        final calendar = UmmAlQuraCalendar(
          verificationSettings: const VerificationSettings(
            enabled: true,
            refreshInterval: Duration(days: 1),
          ),
          verifiedMonthStartProvider: provider,
        );

        final result = await calendar.refreshIfDue(checkedAt);
        expect(result.status, VerificationRefreshStatus.rejected);
        expect(provider.calls, 1);
        final fallback = calendar.toHijri(GregorianDate(2024, 12, 2));
        expect(fallback.date, HijriDate(1446, 6, 1));
        expect(fallback.source, CalendarSource.embedded);
      },
    );

    test('request failures retain a valid cached fallback', () async {
      final provider = _FakeProvider(failure: StateError('unavailable'));
      final cached = _verifiedStart(GregorianDate(2024, 12, 3));
      final calendar = UmmAlQuraCalendar(
        verificationSettings: const VerificationSettings(
          enabled: true,
          refreshInterval: Duration(days: 1),
        ),
        verifiedMonthStartProvider: provider,
        initialVerifiedCache: VerifiedCalendarCache(
          lastCheckedAt: checkedAt.subtract(const Duration(days: 2)),
          monthStarts: <VerifiedMonthStart>[cached],
        ),
      );

      final result = await calendar.refreshIfDue(checkedAt);
      expect(result.status, VerificationRefreshStatus.failed);
      expect(provider.calls, 1);
      expect(
        calendar.toHijri(GregorianDate(2024, 12, 3)).source,
        CalendarSource.remoteVerified,
      );
    });

    test('a durable store can hydrate cache without any provider', () async {
      final store = _FakeStore(
        VerifiedCalendarCache(
          lastCheckedAt: checkedAt,
          monthStarts: <VerifiedMonthStart>[
            _verifiedStart(GregorianDate(2024, 12, 3)),
          ],
        ),
      );
      final calendar = UmmAlQuraCalendar(verifiedCalendarStore: store);

      expect(
        calendar.toHijri(GregorianDate(2024, 12, 3)).source,
        CalendarSource.embedded,
      );
      expect(await calendar.loadCachedVerification(), isTrue);
      expect(store.reads, 1);
      expect(
        calendar.toHijri(GregorianDate(2024, 12, 3)).source,
        CalendarSource.remoteVerified,
      );
    });
  });

  group('crescent forecast', () {
    final observer = ObserverLocation(
      latitude: 23.588,
      longitude: 58.3829,
      elevationMeters: 10,
    );
    final observationTime = DateTime.utc(2024, 11, 3, 14, 30);

    test('is deterministic and clearly does not confirm a sighting', () {
      final first = forecastCrescentVisibility(
        observationTime: observationTime,
        observer: observer,
      );
      final second = forecastCrescentVisibility(
        observationTime: observationTime,
        observer: observer,
      );

      expect(first.observationTime, observationTime);
      expect(first.elongationDegrees, inInclusiveRange(0, 180));
      expect(first.illuminationFraction, inInclusiveRange(0, 1));
      expect(first.moonAltitudeDegrees.isFinite, isTrue);
      expect(first.sunAltitudeDegrees.isFinite, isTrue);
      expect(first.visibilityScore.isFinite, isTrue);
      expect(first.confirmsPhysicalSighting, isFalse);
      expect(first.visibility, second.visibility);
      expect(first.elongationDegrees, second.elongationDegrees);
    });

    test('does not mutate any calendar conversion result', () {
      final calendar = UmmAlQuraCalendar();
      final civilDate = GregorianDate(2024, 11, 3);
      final before = calendar.toHijri(civilDate);

      forecastCrescentVisibility(
        observationTime: observationTime,
        observer: observer,
      );

      final after = calendar.toHijri(civilDate);
      expect(after.date, before.date);
      expect(after.source, before.source);
      expect(after.manualOffsetDays, before.manualOffsetDays);
    });

    test('requires a valid explicit observer location', () {
      expect(
        () => ObserverLocation(latitude: 91, longitude: 0),
        throwsRangeError,
      );
      expect(
        () => ObserverLocation(latitude: 0, longitude: double.nan),
        throwsRangeError,
      );
    });
  });
}

VerifiedMonthStart _verifiedStart(GregorianDate startsOn) => VerifiedMonthStart(
  month: HijriMonth(1446, 6),
  startsOn: startsOn,
  authority: 'test authority',
  verifiedAt: DateTime.utc(2025),
);

class _FakeProvider implements VerifiedMonthStartProvider {
  factory _FakeProvider({
    Iterable<VerifiedMonthStart> response = const <VerifiedMonthStart>[],
    Object? failure,
  }) => _FakeProvider._(response, failure);

  _FakeProvider._(this._response, this.failure);

  final Iterable<VerifiedMonthStart> _response;
  final Object? failure;
  int calls = 0;

  @override
  Future<Iterable<VerifiedMonthStart>> fetch(
    VerificationRequest request,
  ) async {
    calls++;
    if (failure != null) throw failure!;
    return _response;
  }
}

class _FakeStore implements VerifiedCalendarStore {
  _FakeStore(this.cache);

  VerifiedCalendarCache? cache;
  int reads = 0;

  @override
  Future<VerifiedCalendarCache?> read() async {
    reads++;
    return cache;
  }

  @override
  Future<void> write(VerifiedCalendarCache value) async {
    cache = value;
  }
}
