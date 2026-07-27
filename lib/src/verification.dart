/// Injectable, opt-in verified-calendar provider and cache contracts.
library;

import 'date_types.dart';

/// A provenance-bearing verified start for one Hijri month.
///
/// A host application can obtain these from an authorised authority, its own
/// backend, or an explicitly enabled provider. The core calendar remains
/// offline until the host performs a refresh.
class VerifiedMonthStart {
  /// Creates a claimed verified month start.
  VerifiedMonthStart({
    required this.month,
    required this.startsOn,
    required String authority,
    required DateTime verifiedAt,
  }) : authority = authority.trim(),
       verifiedAt = verifiedAt.toUtc() {
    if (this.authority.isEmpty) {
      throw ArgumentError.value(authority, 'authority', 'Must not be empty.');
    }
  }

  /// Hijri month whose first day starts on [startsOn].
  final HijriMonth month;

  /// Date-only Gregorian start supplied by the authority.
  final GregorianDate startsOn;

  /// Identifies the authority or host integration that supplied this value.
  final String authority;

  /// Time when the authority considered this value verified, normalised to UTC.
  final DateTime verifiedAt;

  @override
  bool operator ==(Object other) =>
      other is VerifiedMonthStart &&
      month == other.month &&
      startsOn == other.startsOn &&
      authority == other.authority &&
      verifiedAt == other.verifiedAt;

  @override
  int get hashCode => Object.hash(month, startsOn, authority, verifiedAt);
}

/// A cache snapshot that a host can persist in its chosen storage system.
class VerifiedCalendarCache {
  /// Creates an immutable verified calendar cache snapshot.
  VerifiedCalendarCache({
    required DateTime? lastCheckedAt,
    Iterable<VerifiedMonthStart> monthStarts = const <VerifiedMonthStart>[],
  }) : lastCheckedAt = lastCheckedAt?.toUtc(),
       monthStarts = List<VerifiedMonthStart>.unmodifiable(monthStarts);

  /// Last time a provider refresh was attempted, in UTC.
  final DateTime? lastCheckedAt;

  /// Last known valid starts. Empty is a valid cache state.
  final List<VerifiedMonthStart> monthStarts;

  @override
  bool operator ==(Object other) =>
      other is VerifiedCalendarCache &&
      lastCheckedAt == other.lastCheckedAt &&
      _sameValues(monthStarts, other.monthStarts);

  @override
  int get hashCode => Object.hash(lastCheckedAt, Object.hashAll(monthStarts));
}

/// The explicit context passed to a host-supplied verified calendar provider.
class VerificationRequest {
  /// Creates a provider request. All times are normalised to UTC.
  VerificationRequest({required DateTime requestedAt, DateTime? lastCheckedAt})
    : requestedAt = requestedAt.toUtc(),
      lastCheckedAt = lastCheckedAt?.toUtc();

  /// Time at which the host explicitly requested this refresh.
  final DateTime requestedAt;

  /// Time of the preceding refresh attempt, if available.
  final DateTime? lastCheckedAt;
}

/// Supplies authorised verified starts when the host explicitly refreshes.
abstract interface class VerifiedMonthStartProvider {
  /// Fetches a finite set of authority-provided month starts.
  ///
  /// Throwing signals a request failure; `hijri_plus` will retain its last
  /// valid cache and the embedded table.
  Future<Iterable<VerifiedMonthStart>> fetch(VerificationRequest request);
}

/// Persists a validated remote calendar cache for a host application.
abstract interface class VerifiedCalendarStore {
  /// Reads the most recently stored cache, or `null` when no cache exists.
  Future<VerifiedCalendarCache?> read();

  /// Writes a complete cache snapshot atomically where the host can do so.
  Future<void> write(VerifiedCalendarCache cache);
}

/// An in-memory [VerifiedCalendarStore] suitable for the default resolver.
class InMemoryVerifiedCalendarStore implements VerifiedCalendarStore {
  VerifiedCalendarCache? _cache;

  @override
  Future<VerifiedCalendarCache?> read() async => _cache;

  @override
  Future<void> write(VerifiedCalendarCache cache) async {
    _cache = cache;
  }
}

/// Runtime policy for host-triggered online verification.
class VerificationSettings {
  /// Creates explicit verification settings. Verification is off by default.
  const VerificationSettings({this.enabled = false, this.refreshInterval});

  /// Whether explicit refresh calls may contact the configured provider.
  final bool enabled;

  /// Minimum time between ordinary refreshes, or `null` for never.
  final Duration? refreshInterval;

  /// Whether a refresh is due at [now] after [lastCheckedAt].
  bool isDue({required DateTime? lastCheckedAt, required DateTime now}) {
    if (refreshInterval == null || lastCheckedAt == null) {
      return refreshInterval != null;
    }
    return now.toUtc().difference(lastCheckedAt.toUtc()) >= refreshInterval!;
  }

  @override
  bool operator ==(Object other) =>
      other is VerificationSettings &&
      enabled == other.enabled &&
      refreshInterval == other.refreshInterval;

  @override
  int get hashCode => Object.hash(enabled, refreshInterval);
}

/// The outcome of a host-triggered verification refresh.
enum VerificationRefreshStatus {
  /// Verification was disabled, so no provider call was made.
  disabled,

  /// The configured interval has not elapsed, so no provider call was made.
  notDue,

  /// No provider was configured, so no provider call was made.
  noProvider,

  /// Valid starts were accepted and now take precedence over the table.
  refreshed,

  /// The provider responded but had no supported starts.
  noSupportedStarts,

  /// The provider response failed boundary or shape validation.
  rejected,

  /// The provider request failed; existing cache and table remain usable.
  failed,
}

/// Details of a [VerificationRefreshStatus] result.
class VerificationRefreshResult {
  /// Creates a refresh result.
  const VerificationRefreshResult({
    required this.status,
    this.acceptedStarts = 0,
    this.error,
    this.cachePersisted = true,
  });

  /// Result category.
  final VerificationRefreshStatus status;

  /// Number of newly accepted starts for a successful refresh.
  final int acceptedStarts;

  /// Provider or validation error retained for host logging, if any.
  final Object? error;

  /// Whether the resulting cache snapshot was written to the supplied store.
  final bool cachePersisted;
}

bool _sameValues<T>(List<T> left, List<T> right) {
  if (identical(left, right)) return true;
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}
