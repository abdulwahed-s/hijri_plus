import 'dart:convert';

import 'package:hijri_plus/hijri_plus.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('official Umm al-Qura Today provider', () {
    test(
      'does not fetch on construction or a disabled calendar refresh',
      () async {
        final requests = <http.Request>[];
        final calendar = UmmAlQuraCalendar(
          verifiedMonthStartProvider: OfficialUmmAlQuraTodayProvider(
            client: MockClient((request) async {
              requests.add(request);
              return http.Response('unexpected request', 500);
            }),
          ),
        );

        expect(requests, isEmpty);
        final refresh = await calendar.refreshIfDue(DateTime.utc(2024, 12, 15));

        expect(refresh.status, VerificationRefreshStatus.disabled);
        expect(requests, isEmpty);
      },
    );

    test('derives a contiguous, source-attributed month window', () async {
      final requests = <http.Request>[];
      final provider = OfficialUmmAlQuraTodayProvider(
        client: _validTodayClient(requests),
      );
      final requestedAt = DateTime.utc(2024, 12, 14, 22);

      final starts = (await provider.fetch(
        VerificationRequest(requestedAt: requestedAt),
      )).toList();

      expect(starts.map((start) => start.month), <HijriMonth>[
        HijriMonth(1446, 5),
        HijriMonth(1446, 6),
        HijriMonth(1446, 7),
      ]);
      expect(starts.map((start) => start.startsOn), <GregorianDate>[
        GregorianDate(2024, 11, 3),
        GregorianDate(2024, 12, 2),
        GregorianDate(2025, 1, 1),
      ]);
      expect(starts.map((start) => start.authority).toSet(), <String>{
        OfficialUmmAlQuraTodayProvider.defaultAuthority,
      });
      expect(starts.map((start) => start.verifiedAt).toSet(), <DateTime>{
        requestedAt,
      });

      expect(requests, hasLength(3));
      expect(_queryDate(requests.first.url), '2024-12-15');
      expect(
        requests.map((request) => _queryDate(request.url)).toSet(),
        <String>{'2024-12-01', '2024-12-15', '2025-01-02'},
      );
      for (final request in requests) {
        expect(request.method, 'GET');
        expect(request.headers['accept'], 'application/json');
        expect(request.url.origin, 'https://umqserv.kacst.gov.sa');
        expect(request.url.path, '/api/v1/Prayer/GetPrayers');
        expect(request.url.queryParameters['lang'], 'en');
        expect(request.url.queryParameters['format'], '24');
        expect(request.url.queryParameters['lon'], '0');
        expect(request.url.queryParameters['lat'], '0');
        expect(request.url.queryParameters['zone'], '0');
      }
    });

    test(
      'is accepted only through an explicit enabled calendar refresh',
      () async {
        final calendar = UmmAlQuraCalendar(
          verificationSettings: const VerificationSettings(
            enabled: true,
            refreshInterval: Duration(days: 1),
          ),
          verifiedMonthStartProvider: OfficialUmmAlQuraTodayProvider(
            client: _validTodayClient(<http.Request>[]),
          ),
        );

        final refresh = await calendar.refreshIfDue(DateTime.utc(2024, 12, 15));

        expect(refresh.status, VerificationRefreshStatus.refreshed);
        expect(refresh.acceptedStarts, 3);
        expect(
          calendar.toHijri(GregorianDate(2024, 12, 2)).source,
          CalendarSource.remoteVerified,
        );
        expect(
          calendar.toHijri(GregorianDate(2024, 12, 2)).date,
          HijriDate(1446, 6, 1),
        );
      },
    );

    test(
      'rejects an inconsistent structured response before caching it',
      () async {
        final provider = OfficialUmmAlQuraTodayProvider(
          client: MockClient(
            (_) async => http.Response(
              jsonEncode(
                _todayPayload(
                  gregorian: GregorianDate(2024, 12, 16),
                  hijriYear: 1446,
                  hijriMonth: 6,
                  hijriDay: 15,
                ),
              ),
              200,
            ),
          ),
        );

        await expectLater(
          provider.fetch(
            VerificationRequest(requestedAt: DateTime.utc(2024, 12, 15)),
          ),
          throwsA(isA<OfficialUmmAlQuraTodayResponseException>()),
        );
      },
    );

    test(
      'request failure leaves offline conversion and manual adjustment intact',
      () async {
        final calendar = UmmAlQuraCalendar(
          dayAdjustment: DayAdjustment.plusOne,
          verificationSettings: const VerificationSettings(
            enabled: true,
            refreshInterval: Duration(days: 1),
          ),
          verifiedMonthStartProvider: OfficialUmmAlQuraTodayProvider(
            client: MockClient((_) async => http.Response('', 503)),
          ),
        );
        final civilDate = GregorianDate(2024, 12, 2);
        final before = calendar.toHijri(civilDate);

        final refresh = await calendar.refreshIfDue(DateTime.utc(2024, 12, 15));
        final after = calendar.toHijri(civilDate);

        expect(refresh.status, VerificationRefreshStatus.failed);
        expect(refresh.error, isA<OfficialUmmAlQuraTodayHttpException>());
        expect(after, before);
        expect(after.source, CalendarSource.embedded);
        expect(after.manualOffsetDays, 1);
      },
    );
  });
}

http.Client _validTodayClient(List<http.Request> requests) =>
    MockClient((request) async {
      requests.add(request);
      final response = switch (_queryDate(request.url)) {
        '2024-12-01' => _todayPayload(
          gregorian: GregorianDate(2024, 12, 1),
          hijriYear: 1446,
          hijriMonth: 5,
          hijriDay: 29,
        ),
        '2024-12-15' => _todayPayload(
          gregorian: GregorianDate(2024, 12, 15),
          hijriYear: 1446,
          hijriMonth: 6,
          hijriDay: 14,
        ),
        '2025-01-02' => _todayPayload(
          gregorian: GregorianDate(2025, 1, 2),
          hijriYear: 1446,
          hijriMonth: 7,
          hijriDay: 2,
        ),
        _ => null,
      };
      if (response == null) return http.Response('not found', 404);
      return http.Response(jsonEncode(response), 200);
    });

Map<String, Object> _todayPayload({
  required GregorianDate gregorian,
  required int hijriYear,
  required int hijriMonth,
  required int hijriDay,
}) => <String, Object>{
  'date': '${gregorian}T00:00:00',
  'gregorianDate': <String, int>{
    'year': gregorian.year,
    'month': gregorian.month,
    'day': gregorian.day,
  },
  'hijriDate': <String, int>{
    'year': hijriYear,
    'month': hijriMonth,
    'day': hijriDay,
  },
};

String _queryDate(Uri uri) {
  final year = uri.queryParameters['yg'];
  final month = uri.queryParameters['mg'];
  final day = uri.queryParameters['dg'];
  return '$year-${month?.padLeft(2, '0')}-${day?.padLeft(2, '0')}';
}
