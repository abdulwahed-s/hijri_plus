/// Opt-in adapter for the official Umm al-Qura Today data service.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'date_types.dart';
import 'verification.dart';

/// A failure while reading or validating official Umm al-Qura Today data.
///
/// The calendar treats this exactly like any other provider failure: the last
/// valid cache, then the embedded table, remains available for conversion.
class OfficialUmmAlQuraTodayException implements Exception {
  /// Creates a descriptive Today-service failure.
  const OfficialUmmAlQuraTodayException(this.message, {this.cause});

  /// Human-readable description suitable for host logging.
  final String message;

  /// Underlying transport or parsing error, when one is available.
  final Object? cause;

  @override
  String toString() => '$runtimeType: $message';
}

/// A non-successful HTTP response from the official Today service.
class OfficialUmmAlQuraTodayHttpException
    extends OfficialUmmAlQuraTodayException {
  /// Creates a response-status failure.
  OfficialUmmAlQuraTodayHttpException({
    required this.uri,
    required this.statusCode,
  }) : super('The Today service returned HTTP $statusCode for $uri.');

  /// Requested endpoint, including its date query parameters.
  final Uri uri;

  /// HTTP status received from the endpoint.
  final int statusCode;
}

/// A malformed, inconsistent, or unexpectedly large Today-service response.
class OfficialUmmAlQuraTodayResponseException
    extends OfficialUmmAlQuraTodayException {
  /// Creates a response-validation failure.
  const OfficialUmmAlQuraTodayResponseException(super.message, {super.cause});
}

/// An explicitly enabled provider backed by Umm al-Qura's public Today data.
///
/// The official [Today page](https://www.ummulqura.org.sa/en/today) is a
/// client-rendered application, so this provider reads its structured KACST
/// data response instead of parsing unstable page markup. It does nothing
/// until a host calls [UmmAlQuraCalendar.refreshVerification] or
/// [UmmAlQuraCalendar.refreshIfDue] with verification enabled.
///
/// A refresh obtains the selected Saudi civil day plus the immediately
/// preceding and following Hijri month boundaries. Returning this small window
/// lets the resolver validate both sides of any accepted boundary before the
/// cache takes precedence over the embedded table.
class OfficialUmmAlQuraTodayProvider implements VerifiedMonthStartProvider {
  /// Creates an opt-in provider for the public official Today-data endpoint.
  ///
  /// Supply [client] to control HTTP behaviour, testing, proxies, or client
  /// lifetime. When omitted, this provider creates a client that can be
  /// released with [close]. [endpoint] is configurable for a host-operated
  /// proxy or a future official endpoint change.
  OfficialUmmAlQuraTodayProvider({
    http.Client? client,
    Uri? endpoint,
    String authority = defaultAuthority,
    this.timeout = const Duration(seconds: 10),
    this.maxResponseBytes = 256 * 1024,
    this.saudiUtcOffset = const Duration(hours: 3),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       endpoint = endpoint ?? defaultEndpoint,
       authority = authority.trim() {
    if (!this.endpoint.isAbsolute || this.endpoint.host.isEmpty) {
      throw ArgumentError.value(
        this.endpoint,
        'endpoint',
        'Must be an absolute endpoint URI.',
      );
    }
    if (this.authority.isEmpty) {
      throw ArgumentError.value(authority, 'authority', 'Must not be empty.');
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(timeout, 'timeout', 'Must be positive.');
    }
    if (maxResponseBytes <= 0) {
      throw ArgumentError.value(
        maxResponseBytes,
        'maxResponseBytes',
        'Must be positive.',
      );
    }
  }

  /// Public structured endpoint currently used by Umm al-Qura's Today page.
  static final Uri defaultEndpoint = Uri.parse(
    'https://umqserv.kacst.gov.sa/api/v1/Prayer/GetPrayers',
  );

  /// Provenance recorded on accepted starts from the default endpoint.
  static const String defaultAuthority =
      'Umm al-Qura official Today service (KACST)';

  final http.Client _client;
  final bool _ownsClient;
  bool _isClosed = false;

  /// Endpoint used for structured Today data.
  final Uri endpoint;

  /// Provenance stored with each returned verified month start.
  final String authority;

  /// Maximum duration for headers and for reading a response body.
  final Duration timeout;

  /// Upper bound for a JSON response body before it is rejected.
  final int maxResponseBytes;

  /// Offset used to select the Saudi civil day from [VerificationRequest].
  ///
  /// Saudi Arabia uses UTC+03:00 and no daylight-saving transition. A host can
  /// override this only when routing the provider through a deliberate proxy
  /// with different civil-date semantics.
  final Duration saudiUtcOffset;

  /// Releases a client created by this provider and prevents further fetches.
  ///
  /// A caller-provided [http.Client] remains owned by that caller and is not
  /// closed here.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    if (_ownsClient) _client.close();
  }

  @override
  Future<Iterable<VerifiedMonthStart>> fetch(
    VerificationRequest request,
  ) async {
    if (_isClosed) {
      throw const OfficialUmmAlQuraTodayException(
        'The Today provider has been closed.',
      );
    }

    final selectedDate = _saudiDateFor(request.requestedAt);
    final current = await _fetchForDate(selectedDate);
    final surrounding = await Future.wait(<Future<_OfficialTodayRecord>>[
      _fetchForDate(current.monthStart.addDays(-1)),
      _fetchForDate(current.monthStart.addDays(31)),
    ]);
    final previous = surrounding[0];
    final following = surrounding[1];

    if (previous.month != _previousMonth(current.month) ||
        following.month != _nextMonth(current.month)) {
      throw const OfficialUmmAlQuraTodayResponseException(
        'The Today service did not return a contiguous Hijri month window.',
      );
    }

    final records = <_OfficialTodayRecord>[previous, current, following]
      ..sort((left, right) => left.month.compareTo(right.month));
    return records
        .map(
          (record) => VerifiedMonthStart(
            month: record.month,
            startsOn: record.monthStart,
            authority: authority,
            verifiedAt: request.requestedAt,
          ),
        )
        .toList(growable: false);
  }

  GregorianDate _saudiDateFor(DateTime requestedAt) {
    final saudiTime = requestedAt.toUtc().add(saudiUtcOffset);
    return GregorianDate(saudiTime.year, saudiTime.month, saudiTime.day);
  }

  Future<_OfficialTodayRecord> _fetchForDate(GregorianDate date) async {
    final uri = _uriFor(date);
    final body = await _readBody(uri);
    return _OfficialTodayRecord.parse(body, expectedDate: date);
  }

  Uri _uriFor(GregorianDate date) {
    final parameters = <String, String>{
      ...endpoint.queryParameters,
      'lang': 'en',
      'format': '24',
      'yg': '${date.year}',
      'mg': '${date.month}',
      'dg': '${date.day}',
      'lon': '0',
      'lat': '0',
      'zone': '0',
    };
    return endpoint.replace(queryParameters: parameters);
  }

  Future<String> _readBody(Uri uri) async {
    try {
      final request = http.Request('GET', uri)
        ..headers['accept'] = 'application/json';
      final response = await _client.send(request).timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw OfficialUmmAlQuraTodayHttpException(
          uri: uri,
          statusCode: response.statusCode,
        );
      }
      final bytes = await _readLimitedBytes(response.stream).timeout(timeout);
      try {
        return utf8.decode(bytes);
      } on FormatException catch (error) {
        throw OfficialUmmAlQuraTodayResponseException(
          'The Today service response was not UTF-8 JSON.',
          cause: error,
        );
      }
    } on OfficialUmmAlQuraTodayException {
      rethrow;
    } on TimeoutException catch (error) {
      throw OfficialUmmAlQuraTodayException(
        'The Today service request timed out after $timeout.',
        cause: error,
      );
    } on Object catch (error) {
      throw OfficialUmmAlQuraTodayException(
        'The Today service request failed.',
        cause: error,
      );
    }
  }

  Future<Uint8List> _readLimitedBytes(Stream<List<int>> stream) async {
    final bytes = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in stream) {
      length += chunk.length;
      if (length > maxResponseBytes) {
        throw OfficialUmmAlQuraTodayResponseException(
          'The Today service response exceeded $maxResponseBytes bytes.',
        );
      }
      bytes.add(chunk);
    }
    return bytes.takeBytes();
  }
}

class _OfficialTodayRecord {
  const _OfficialTodayRecord({required this.month, required this.monthStart});

  final HijriMonth month;
  final GregorianDate monthStart;

  static _OfficialTodayRecord parse(
    String body, {
    required GregorianDate expectedDate,
  }) {
    final root = _decodeObject(body);
    final declaredDate = _parseIsoDate(_requiredString(root, 'date'));
    final gregorian = _requiredObject(root, 'gregorianDate');
    final receivedGregorian = _gregorianDateFrom(gregorian);
    if (declaredDate != expectedDate || receivedGregorian != expectedDate) {
      throw OfficialUmmAlQuraTodayResponseException(
        'The Today service returned $receivedGregorian for requested date '
        '$expectedDate.',
      );
    }

    final hijri = _requiredObject(root, 'hijriDate');
    final year = _requiredInt(hijri, 'year');
    final month = _requiredInt(hijri, 'month');
    final day = _requiredInt(hijri, 'day');
    try {
      return _OfficialTodayRecord(
        month: HijriMonth(year, month),
        monthStart: receivedGregorian.addDays(-(day - 1)),
      );
    } on RangeError catch (error) {
      throw OfficialUmmAlQuraTodayResponseException(
        'The Today service contained an invalid Hijri date.',
        cause: error,
      );
    } on ArgumentError catch (error) {
      throw OfficialUmmAlQuraTodayResponseException(
        'The Today service contained an invalid Hijri date.',
        cause: error,
      );
    }
  }
}

Map<Object?, Object?> _decodeObject(String body) {
  try {
    Object? decoded = jsonDecode(body);
    for (var depth = 0; depth < 3 && decoded is String; depth++) {
      decoded = jsonDecode(decoded);
    }
    if (decoded is! Map) {
      throw const OfficialUmmAlQuraTodayResponseException(
        'The Today service response was not a JSON object.',
      );
    }
    return Map<Object?, Object?>.from(decoded);
  } on OfficialUmmAlQuraTodayException {
    rethrow;
  } on FormatException catch (error) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service response was not valid JSON.',
      cause: error,
    );
  }
}

Map<Object?, Object?> _requiredObject(
  Map<Object?, Object?> object,
  String key,
) {
  final value = object[key];
  if (value is! Map) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service response omitted object "$key".',
    );
  }
  return Map<Object?, Object?>.from(value);
}

String _requiredString(Map<Object?, Object?> object, String key) {
  final value = object[key];
  if (value is! String || value.isEmpty) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service response omitted text "$key".',
    );
  }
  return value;
}

int _requiredInt(Map<Object?, Object?> object, String key) {
  final value = object[key];
  if (value is! int) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service response omitted integer "$key".',
    );
  }
  return value;
}

GregorianDate _parseIsoDate(String value) {
  final match = RegExp(r'^(\d{4,})-(\d{2})-(\d{2})(?:T|$)').firstMatch(value);
  if (match == null) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service returned an invalid Gregorian date "$value".',
    );
  }
  try {
    return GregorianDate(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
    );
  } on FormatException catch (error) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service returned an invalid Gregorian date "$value".',
      cause: error,
    );
  } on RangeError catch (error) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service returned an invalid Gregorian date "$value".',
      cause: error,
    );
  }
}

GregorianDate _gregorianDateFrom(Map<Object?, Object?> object) {
  try {
    return GregorianDate(
      _requiredInt(object, 'year'),
      _requiredInt(object, 'month'),
      _requiredInt(object, 'day'),
    );
  } on RangeError catch (error) {
    throw OfficialUmmAlQuraTodayResponseException(
      'The Today service contained an invalid Gregorian date.',
      cause: error,
    );
  }
}

HijriMonth _previousMonth(HijriMonth month) => month.month == 1
    ? HijriMonth(month.year - 1, 12)
    : HijriMonth(month.year, month.month - 1);

HijriMonth _nextMonth(HijriMonth month) => month.month == 12
    ? HijriMonth(month.year + 1, 1)
    : HijriMonth(month.year, month.month + 1);
