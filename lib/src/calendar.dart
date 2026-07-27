/// The offline Umm al-Qura resolver and manual calibration API.
library;

import 'date_types.dart';
import 'umm_al_qura_data.dart';
import 'verification.dart';

/// The calendar data source that determined a resolved month start.
enum CalendarSource {
  /// The embedded offline Umm al-Qura table was used.
  embedded,

  /// A cached, validated remote verified start was used.
  remoteVerified,

  /// An explicit per-month user override was used.
  manualOverride,
}

/// A whole-calendar display/interpretation adjustment.
///
/// This does not mutate the embedded table. A positive value displays a Hijri
/// date that many civil days ahead of the resolved table; a month override is
/// preferable when a specific authoritative month boundary is known.
enum DayAdjustment {
  /// Display Hijri dates two days earlier.
  minusTwo(-2),

  /// Display Hijri dates one day earlier.
  minusOne(-1),

  /// Use the resolved table without a whole-calendar adjustment.
  none(0),

  /// Display Hijri dates one day later.
  plusOne(1),

  /// Display Hijri dates two days later.
  plusTwo(2);

  const DayAdjustment(this.days);

  /// Signed number of calendar days in this adjustment.
  final int days;

  /// Returns the supported adjustment for [days].
  static DayAdjustment fromDays(int days) {
    for (final value in DayAdjustment.values) {
      if (value.days == days) return value;
    }
    throw RangeError.range(days, -2, 2, 'days');
  }
}

/// A semantic, user-controlled Hijri month-start correction.
class ManualMonthOverride {
  /// Creates a month-start override. Range and neighbour validation happen
  /// when it is installed on an [UmmAlQuraCalendar].
  const ManualMonthOverride({required this.month, required this.startsOn});

  /// The Hijri month whose first day starts on [startsOn].
  final HijriMonth month;

  /// The date-only Gregorian start of [month].
  final GregorianDate startsOn;

  @override
  bool operator ==(Object other) =>
      other is ManualMonthOverride &&
      month == other.month &&
      startsOn == other.startsOn;

  @override
  int get hashCode => Object.hash(month, startsOn);

  @override
  String toString() => '$month starts $startsOn';
}

/// Exportable instance-owned manual calibration settings.
class CalendarCalibration {
  /// Creates calibration values that can be persisted by a host application.
  CalendarCalibration({
    this.dayAdjustment = DayAdjustment.none,
    Iterable<ManualMonthOverride> manualMonthOverrides =
        const <ManualMonthOverride>[],
  }) : manualMonthOverrides = List<ManualMonthOverride>.unmodifiable(
         manualMonthOverrides,
       ) {
    final months = <HijriMonth>{};
    for (final override in this.manualMonthOverrides) {
      if (!months.add(override.month)) {
        throw ArgumentError.value(
          manualMonthOverrides,
          'manualMonthOverrides',
          'Contains duplicate starts for ${override.month}.',
        );
      }
    }
  }

  /// Final display/interpretation adjustment.
  final DayAdjustment dayAdjustment;

  /// Explicit month-start corrections, in semantic Hijri year/month form.
  final List<ManualMonthOverride> manualMonthOverrides;

  @override
  bool operator ==(Object other) =>
      other is CalendarCalibration &&
      dayAdjustment == other.dayAdjustment &&
      _sameValues(manualMonthOverrides, other.manualMonthOverrides);

  @override
  int get hashCode =>
      Object.hash(dayAdjustment, Object.hashAll(manualMonthOverrides));
}

/// A conversion result with the source used for its resolved Hijri month.
class CalendarConversion<T> {
  /// Creates a conversion result.
  const CalendarConversion({
    required this.date,
    required this.source,
    required this.manualOffsetDays,
  });

  /// The converted date value.
  final T date;

  /// Source of the month start used for the resolved date.
  final CalendarSource source;

  /// Applied whole-calendar adjustment in signed days.
  final int manualOffsetDays;

  /// Whether a non-zero whole-calendar adjustment was applied.
  bool get hasManualOffset => manualOffsetDays != 0;

  @override
  bool operator ==(Object other) =>
      other is CalendarConversion<T> &&
      date == other.date &&
      source == other.source &&
      manualOffsetDays == other.manualOffsetDays;

  @override
  int get hashCode => Object.hash(date, source, manualOffsetDays);
}

/// A conversion request outside the resolver's supported table range.
class UnsupportedCalendarDateError implements Exception {
  /// Creates a clear unsupported-range error.
  const UnsupportedCalendarDateError(this.message);

  /// Explanation of the unsupported request.
  final String message;

  @override
  String toString() => 'UnsupportedCalendarDateError: $message';
}

/// A Hijri date whose day is not valid in the resolved calendar month.
class InvalidHijriDateError implements Exception {
  /// Creates a clear resolved-month validation error.
  const InvalidHijriDateError(this.message);

  /// Explanation of the invalid date.
  final String message;

  @override
  String toString() => 'InvalidHijriDateError: $message';
}

/// A manual or verified month start that would make invalid boundaries.
class MonthStartValidationError implements Exception {
  /// Creates a clear month-boundary validation error.
  const MonthStartValidationError(this.message);

  /// Explanation of the rejected boundary.
  final String message;

  @override
  String toString() => 'MonthStartValidationError: $message';
}

/// An offline-first Umm al-Qura calendar resolver for AH 1356–1500.
///
/// Each instance owns its calibration. It has no global locale, timer, clock,
/// or network state. Gregorian inputs are [GregorianDate] values, so no
/// time-zone conversion can silently change a date.
class UmmAlQuraCalendar {
  /// Creates an offline resolver with optional explicit calibration.
  factory UmmAlQuraCalendar({
    DayAdjustment dayAdjustment = DayAdjustment.none,
    Iterable<ManualMonthOverride> manualMonthOverrides =
        const <ManualMonthOverride>[],
    VerificationSettings verificationSettings = const VerificationSettings(),
    VerifiedMonthStartProvider? verifiedMonthStartProvider,
    VerifiedCalendarStore? verifiedCalendarStore,
    VerifiedCalendarCache? initialVerifiedCache,
  }) {
    final calendar = UmmAlQuraCalendar._(
      dayAdjustment: dayAdjustment,
      verificationSettings: verificationSettings,
      verifiedMonthStartProvider: verifiedMonthStartProvider,
      verifiedCalendarStore:
          verifiedCalendarStore ?? InMemoryVerifiedCalendarStore(),
    );
    calendar._replaceManualOverrides(manualMonthOverrides);
    if (initialVerifiedCache != null) {
      try {
        calendar._installVerifiedCache(initialVerifiedCache);
        calendar._verificationCacheLoaded = true;
      } on MonthStartValidationError {
        // An untrusted cache is intentionally ignored in favour of the table.
      } on UnsupportedCalendarDateError {
        // An untrusted cache is intentionally ignored in favour of the table.
      }
    }
    return calendar;
  }

  UmmAlQuraCalendar._({
    required this._dayAdjustment,
    required this._verificationSettings,
    required this._verifiedMonthStartProvider,
    required this._verifiedCalendarStore,
  });

  final Map<int, ManualMonthOverride> _manualOverrides =
      <int, ManualMonthOverride>{};
  final Map<int, VerifiedMonthStart> _verifiedMonthStarts =
      <int, VerifiedMonthStart>{};
  final VerifiedCalendarStore _verifiedCalendarStore;
  DayAdjustment _dayAdjustment;
  VerificationSettings _verificationSettings;
  VerifiedMonthStartProvider? _verifiedMonthStartProvider;
  DateTime? _lastVerificationCheck;
  bool _verificationCacheLoaded = false;

  /// First supported Hijri year in the embedded table.
  static const int firstSupportedHijriYear = UmmAlQuraTableData.firstYear;

  /// Last supported Hijri year in the embedded table.
  static const int lastSupportedHijriYear = UmmAlQuraTableData.lastYear;

  /// The instance's explicit whole-calendar display adjustment.
  DayAdjustment get dayAdjustment => _dayAdjustment;

  /// Current runtime policy for explicit remote verification calls.
  VerificationSettings get verificationSettings => _verificationSettings;

  /// The last provider refresh attempt loaded from or written to the cache.
  DateTime? get lastVerificationCheck => _lastVerificationCheck;

  /// Valid cached starts currently taking precedence over the embedded table.
  List<VerifiedMonthStart> get verifiedMonthStarts {
    final values = _verifiedMonthStarts.values.toList()
      ..sort((left, right) => left.month.compareTo(right.month));
    return List<VerifiedMonthStart>.unmodifiable(values);
  }

  /// Manual semantic corrections sorted by Hijri year and month.
  List<ManualMonthOverride> get manualMonthOverrides {
    final values = _manualOverrides.values.toList()
      ..sort((left, right) => left.month.compareTo(right.month));
    return List<ManualMonthOverride>.unmodifiable(values);
  }

  /// Converts a Gregorian civil date to its resolved Hijri date.
  ///
  /// A non-zero [dayAdjustment] is applied as a final display layer. This
  /// intentionally extends accepted input by at most two civil days at either
  /// end while keeping the forward and inverse mappings consistent.
  CalendarConversion<HijriDate> toHijri(GregorianDate date) {
    final resolved = _resolveHijriDay(date.dayNumber + _dayAdjustment.days);
    return CalendarConversion<HijriDate>(
      date: resolved.date,
      source: resolved.source,
      manualOffsetDays: _dayAdjustment.days,
    );
  }

  /// Convenience form of [toHijri] for a [DateTime]'s displayed date fields.
  CalendarConversion<HijriDate> toHijriDateTime(DateTime value) =>
      toHijri(GregorianDate.fromDateTime(value));

  /// Converts a Hijri date to its resolved Gregorian civil date.
  ///
  /// The date is checked against the actual resolved month length before the
  /// optional final [dayAdjustment] is reversed.
  CalendarConversion<GregorianDate> toGregorian(HijriDate date) {
    final index = _indexForMonth(date.year, date.month);
    final monthLength = _monthLengthAt(index);
    if (date.day > monthLength) {
      throw InvalidHijriDateError(
        '$date is invalid because ${date.monthName} ${date.year} has '
        '$monthLength days in this resolver.',
      );
    }
    final source = _sourceForIndex(index);
    final unadjustedDay = _startDayForIndex(index) + date.day - 1;
    return CalendarConversion<GregorianDate>(
      date: GregorianDate.fromDayNumber(unadjustedDay - _dayAdjustment.days),
      source: source,
      manualOffsetDays: _dayAdjustment.days,
    );
  }

  /// Returns the resolved length of a supported Hijri month.
  int daysInMonth(int year, int month) =>
      _monthLengthAt(_indexForMonth(year, month));

  /// Returns the sum of months 1 through 12 for a supported Hijri year.
  int daysInYear(int year) {
    _assertSupportedYear(year);
    var total = 0;
    for (var month = 1; month <= 12; month++) {
      total += daysInMonth(year, month);
    }
    return total;
  }

  /// Changes the instance-only display/interpretation adjustment.
  void setDayAdjustment(DayAdjustment adjustment) {
    _dayAdjustment = adjustment;
  }

  /// Changes the instance-only policy used by future explicit refresh calls.
  void setVerificationSettings(VerificationSettings settings) {
    _verificationSettings = settings;
  }

  /// Changes the host-supplied provider used by future explicit refresh calls.
  void setVerifiedMonthStartProvider(VerifiedMonthStartProvider? provider) {
    _verifiedMonthStartProvider = provider;
  }

  /// Loads a previously stored cache without making a network request.
  ///
  /// Invalid or unreadable cache data is ignored and leaves current conversion
  /// behaviour intact.
  Future<bool> loadCachedVerification() async {
    if (_verificationCacheLoaded) return _verifiedMonthStarts.isNotEmpty;
    _verificationCacheLoaded = true;
    try {
      final cache = await _verifiedCalendarStore.read();
      if (cache == null) return false;
      _installVerifiedCache(cache);
      return true;
    } on Object {
      return false;
    }
  }

  /// Refreshes only if verification is enabled and its interval is due.
  ///
  /// This method never reads the system clock or starts background work. The
  /// host supplies [now], which makes scheduling and testing explicit.
  Future<VerificationRefreshResult> refreshIfDue(DateTime now) =>
      refreshVerification(now);

  /// Explicitly attempts a provider refresh under the configured policy.
  ///
  /// Set [force] to bypass the refresh interval. It intentionally does not
  /// bypass [VerificationSettings.enabled].
  Future<VerificationRefreshResult> refreshVerification(
    DateTime now, {
    bool force = false,
  }) async {
    await loadCachedVerification();
    if (!_verificationSettings.enabled) {
      return const VerificationRefreshResult(
        status: VerificationRefreshStatus.disabled,
      );
    }
    final provider = _verifiedMonthStartProvider;
    if (provider == null) {
      return const VerificationRefreshResult(
        status: VerificationRefreshStatus.noProvider,
      );
    }

    final requestedAt = now.toUtc();
    if (!force &&
        !_verificationSettings.isDue(
          lastCheckedAt: _lastVerificationCheck,
          now: requestedAt,
        )) {
      return const VerificationRefreshResult(
        status: VerificationRefreshStatus.notDue,
      );
    }

    late final List<VerifiedMonthStart> starts;
    try {
      starts = (await provider.fetch(
        VerificationRequest(
          requestedAt: requestedAt,
          lastCheckedAt: _lastVerificationCheck,
        ),
      )).toList(growable: false);
    } on Object catch (error) {
      _lastVerificationCheck = requestedAt;
      return VerificationRefreshResult(
        status: VerificationRefreshStatus.failed,
        error: error,
        cachePersisted: await _persistVerifiedCache(),
      );
    }

    if (starts.isEmpty) {
      _lastVerificationCheck = requestedAt;
      return VerificationRefreshResult(
        status: VerificationRefreshStatus.noSupportedStarts,
        cachePersisted: await _persistVerifiedCache(),
      );
    }

    try {
      final candidate = Map<int, VerifiedMonthStart>.from(_verifiedMonthStarts);
      final seen = <int>{};
      for (final start in starts) {
        final index = _indexForMonth(start.month.year, start.month.month);
        if (!seen.add(index)) {
          throw MonthStartValidationError(
            'Provider returned duplicate starts for ${start.month}.',
          );
        }
        candidate[index] = start;
      }
      _validateVerifiedStarts(candidate);
      _validateEffectiveConfiguration(verifiedStarts: candidate);
      _verifiedMonthStarts
        ..clear()
        ..addAll(candidate);
      _lastVerificationCheck = requestedAt;
      return VerificationRefreshResult(
        status: VerificationRefreshStatus.refreshed,
        acceptedStarts: starts.length,
        cachePersisted: await _persistVerifiedCache(),
      );
    } on Object catch (error) {
      _lastVerificationCheck = requestedAt;
      return VerificationRefreshResult(
        status: VerificationRefreshStatus.rejected,
        error: error,
        cachePersisted: await _persistVerifiedCache(),
      );
    }
  }

  /// Forces a provider call when verification is enabled, ignoring its interval.
  Future<VerificationRefreshResult> forceRefreshVerification(DateTime now) =>
      refreshVerification(now, force: true);

  /// Sets or replaces one semantic manual month start.
  void setManualMonthStart(ManualMonthOverride override) {
    final index = _indexForMonth(override.month.year, override.month.month);
    final candidate = Map<int, ManualMonthOverride>.from(_manualOverrides)
      ..[index] = override;
    _validateManualOverrides(candidate);
    _manualOverrides
      ..clear()
      ..addAll(candidate);
  }

  /// Replaces every manual month start atomically.
  void replaceManualMonthOverrides(Iterable<ManualMonthOverride> overrides) {
    _replaceManualOverrides(overrides);
  }

  /// Exports manual month starts without including the whole-calendar offset.
  List<ManualMonthOverride> exportManualMonthOverrides() =>
      manualMonthOverrides;

  /// Imports semantic manual starts, replacing existing entries by default.
  ///
  /// Set [replace] to `false` to merge new, non-duplicate month starts into
  /// the current instance-owned list.
  void importManualMonthOverrides(
    Iterable<ManualMonthOverride> overrides, {
    bool replace = true,
  }) {
    if (replace) {
      _replaceManualOverrides(overrides);
      return;
    }
    _replaceManualOverrides(<ManualMonthOverride>[
      ...manualMonthOverrides,
      ...overrides,
    ]);
  }

  /// Exports the current manual calibration in persistable value objects.
  CalendarCalibration exportCalibration() => CalendarCalibration(
    dayAdjustment: _dayAdjustment,
    manualMonthOverrides: manualMonthOverrides,
  );

  /// Imports calibration atomically after validating all month boundaries.
  void importCalibration(CalendarCalibration calibration) {
    final candidate = _indexManualOverrides(calibration.manualMonthOverrides);
    _validateManualOverrides(candidate);
    _manualOverrides
      ..clear()
      ..addAll(candidate);
    _dayAdjustment = calibration.dayAdjustment;
  }

  /// Clears a single manual month start, returning whether one was present.
  bool clearManualMonthStart(HijriMonth month) =>
      _manualOverrides.remove(_indexForMonth(month.year, month.month)) != null;

  /// Clears all manual month starts owned by this resolver.
  void clearManualMonthOverrides() => _manualOverrides.clear();

  void _replaceManualOverrides(Iterable<ManualMonthOverride> overrides) {
    final candidate = _indexManualOverrides(overrides);
    _validateManualOverrides(candidate);
    _manualOverrides
      ..clear()
      ..addAll(candidate);
  }

  Map<int, ManualMonthOverride> _indexManualOverrides(
    Iterable<ManualMonthOverride> overrides,
  ) {
    final candidate = <int, ManualMonthOverride>{};
    for (final override in overrides) {
      final index = _indexForMonth(override.month.year, override.month.month);
      if (candidate.containsKey(index)) {
        throw MonthStartValidationError(
          'Duplicate manual start for ${override.month}.',
        );
      }
      candidate[index] = override;
    }
    return candidate;
  }

  void _validateManualOverrides(Map<int, ManualMonthOverride> candidate) {
    _validateEffectiveConfiguration(manualOverrides: candidate);
  }

  void _installVerifiedCache(VerifiedCalendarCache cache) {
    final candidate = _indexVerifiedStarts(cache.monthStarts);
    _validateVerifiedStarts(candidate);
    _validateEffectiveConfiguration(verifiedStarts: candidate);
    _verifiedMonthStarts
      ..clear()
      ..addAll(candidate);
    _lastVerificationCheck = cache.lastCheckedAt;
  }

  Map<int, VerifiedMonthStart> _indexVerifiedStarts(
    Iterable<VerifiedMonthStart> starts,
  ) {
    final candidate = <int, VerifiedMonthStart>{};
    for (final start in starts) {
      final index = _indexForMonth(start.month.year, start.month.month);
      if (candidate.containsKey(index)) {
        throw MonthStartValidationError(
          'Duplicate verified start for ${start.month}.',
        );
      }
      candidate[index] = start;
    }
    return candidate;
  }

  void _validateVerifiedStarts(Map<int, VerifiedMonthStart> candidate) {
    final boundaries = _affectedBoundaries(candidate.keys);
    for (final boundary in boundaries) {
      _validateBoundary(
        boundary,
        _startDayForIndex(
          boundary,
          verifiedStarts: candidate,
          includeManualOverrides: false,
        ),
        _startDayForIndex(
          boundary + 1,
          verifiedStarts: candidate,
          includeManualOverrides: false,
        ),
      );
    }
  }

  void _validateEffectiveConfiguration({
    Map<int, ManualMonthOverride>? manualOverrides,
    Map<int, VerifiedMonthStart>? verifiedStarts,
  }) {
    final manual = manualOverrides ?? _manualOverrides;
    final verified = verifiedStarts ?? _verifiedMonthStarts;
    final boundaries = _affectedBoundaries(<int>{
      ...manual.keys,
      ...verified.keys,
    });
    for (final boundary in boundaries) {
      _validateBoundary(
        boundary,
        _startDayForIndex(
          boundary,
          manualOverrides: manual,
          verifiedStarts: verified,
        ),
        _startDayForIndex(
          boundary + 1,
          manualOverrides: manual,
          verifiedStarts: verified,
        ),
      );
    }
  }

  Set<int> _affectedBoundaries(Iterable<int> indexes) {
    final boundaries = <int>{};
    for (final index in indexes) {
      if (index > 0) boundaries.add(index - 1);
      boundaries.add(index);
    }
    return boundaries;
  }

  Future<bool> _persistVerifiedCache() async {
    try {
      await _verifiedCalendarStore.write(
        VerifiedCalendarCache(
          lastCheckedAt: _lastVerificationCheck,
          monthStarts: _verifiedMonthStarts.values,
        ),
      );
      return true;
    } on Object {
      return false;
    }
  }

  void _validateBoundary(int boundary, int start, int nextStart) {
    final length = nextStart - start;
    if (length == 29 || length == 30) return;

    final embeddedStart = UmmAlQuraTableData.monthStartDays[boundary];
    final embeddedNext = UmmAlQuraTableData.monthStartDays[boundary + 1];
    if (start == embeddedStart && nextStart == embeddedNext) return;

    final month = _monthForIndex(boundary);
    throw MonthStartValidationError(
      'The boundary at $month would make a $length-day month; manual and '
      'verified starts must preserve 29- or 30-day neighbouring months.',
    );
  }

  _ResolvedHijriDay _resolveHijriDay(int dayNumber) {
    final first = _startDayForIndex(0);
    final end = _startDayForIndex(UmmAlQuraTableData.monthCount);
    if (dayNumber < first || dayNumber >= end) {
      throw UnsupportedCalendarDateError(
        'Gregorian date is outside the supported AH '
        '$firstSupportedHijriYear–$lastSupportedHijriYear Umm al-Qura '
        'range after applying the configured day adjustment.',
      );
    }

    var low = 0;
    var high = UmmAlQuraTableData.monthCount;
    while (low + 1 < high) {
      final middle = (low + high) ~/ 2;
      if (_startDayForIndex(middle) <= dayNumber) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final month = _monthForIndex(low);
    return _ResolvedHijriDay(
      date: HijriDate(
        month.year,
        month.month,
        dayNumber - _startDayForIndex(low) + 1,
      ),
      source: _sourceForIndex(low),
    );
  }

  int _monthLengthAt(int index) =>
      _startDayForIndex(index + 1) - _startDayForIndex(index);

  int _startDayForIndex(
    int index, {
    Map<int, ManualMonthOverride>? manualOverrides,
    Map<int, VerifiedMonthStart>? verifiedStarts,
    bool includeManualOverrides = true,
  }) {
    if (index == UmmAlQuraTableData.monthCount) {
      return UmmAlQuraTableData.monthStartDays[index];
    }
    final manual = manualOverrides ?? _manualOverrides;
    if (includeManualOverrides) {
      final override = manual[index];
      if (override != null) return override.startsOn.dayNumber;
    }
    final verified = verifiedStarts ?? _verifiedMonthStarts;
    final verifiedStart = verified[index];
    return verifiedStart?.startsOn.dayNumber ??
        UmmAlQuraTableData.monthStartDays[index];
  }

  CalendarSource _sourceForIndex(int index) {
    if (_manualOverrides.containsKey(index)) {
      return CalendarSource.manualOverride;
    }
    if (_verifiedMonthStarts.containsKey(index)) {
      return CalendarSource.remoteVerified;
    }
    return CalendarSource.embedded;
  }

  int _indexForMonth(int year, int month) {
    _assertSupportedYear(year);
    if (month < 1 || month > 12) {
      throw RangeError.range(month, 1, 12, 'month');
    }
    return UmmAlQuraTableData.indexOf(year, month);
  }

  void _assertSupportedYear(int year) {
    if (year < firstSupportedHijriYear || year > lastSupportedHijriYear) {
      throw UnsupportedCalendarDateError(
        'Hijri year $year is outside the supported AH '
        '$firstSupportedHijriYear–$lastSupportedHijriYear range.',
      );
    }
  }

  HijriMonth _monthForIndex(int index) =>
      HijriMonth(firstSupportedHijriYear + index ~/ 12, index % 12 + 1);
}

class _ResolvedHijriDay {
  const _ResolvedHijriDay({required this.date, required this.source});

  final HijriDate date;
  final CalendarSource source;
}

bool _sameValues<T>(List<T> left, List<T> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}
