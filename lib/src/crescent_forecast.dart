/// Deterministic, forecast-only crescent visibility information.
library;

import 'dart:math' as math;

/// An explicit observer location for a crescent forecast.
class ObserverLocation {
  /// Creates a validated observer location.
  ///
  /// Longitude is positive east of Greenwich. [elevationMeters] defaults to
  /// sea level and is used only for a geometric horizon-dip adjustment.
  ObserverLocation({
    required this.latitude,
    required this.longitude,
    this.elevationMeters = 0,
  }) {
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      throw RangeError.range(latitude, -90, 90, 'latitude');
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      throw RangeError.range(longitude, -180, 180, 'longitude');
    }
    if (!elevationMeters.isFinite ||
        elevationMeters < -500 ||
        elevationMeters > 10000) {
      throw RangeError.range(elevationMeters, -500, 10000, 'elevationMeters');
    }
  }

  /// Geographic latitude in degrees, north positive.
  final double latitude;

  /// Geographic longitude in degrees, east positive.
  final double longitude;

  /// Elevation above mean sea level in metres.
  final double elevationMeters;

  @override
  bool operator ==(Object other) =>
      other is ObserverLocation &&
      latitude == other.latitude &&
      longitude == other.longitude &&
      elevationMeters == other.elevationMeters;

  @override
  int get hashCode => Object.hash(latitude, longitude, elevationMeters);
}

/// A forecast category, never a confirmation of a physical observation.
enum CrescentVisibilityEstimate {
  /// The Moon is below the observer's geometric horizon.
  belowHorizon('below-horizon'),

  /// The Sun is above the observer's geometric horizon.
  daylight('daylight'),

  /// The simplified geometry does not support visibility.
  notVisible('not-visible'),

  /// The simplified geometry suggests optical aid may be needed.
  opticalAidPossible('optical-aid-possible'),

  /// The simplified geometry suggests a naked-eye sighting may be possible.
  nakedEyePossible('naked-eye-possible');

  const CrescentVisibilityEstimate(this.id);

  /// Stable machine-readable category identifier.
  final String id;
}

/// Calculated indicators for a location and explicit observation time.
///
/// This is astronomical forecast data only. [visibility] and all other fields
/// must not be interpreted as a confirmed Moon sighting or as a calendar rule.
class CrescentForecast {
  /// Creates a forecast result.
  const CrescentForecast({
    required this.observationTime,
    required this.observer,
    required this.lunarAgeHours,
    required this.illuminationFraction,
    required this.elongationDegrees,
    required this.moonAltitudeDegrees,
    required this.moonAzimuthDegrees,
    required this.sunAltitudeDegrees,
    required this.sunAzimuthDegrees,
    required this.arcOfVisionDegrees,
    required this.crescentWidthArcMinutes,
    required this.visibilityScore,
    required this.horizonDipDegrees,
    required this.visibility,
  });

  /// UTC observation time used for the deterministic calculation.
  final DateTime observationTime;

  /// Explicit observer location used for the calculation.
  final ObserverLocation observer;

  /// Approximate hours since the preceding conjunction phase angle.
  final double lunarAgeHours;

  /// Approximate illuminated fraction in the inclusive range 0–1.
  final double illuminationFraction;

  /// Geocentric ecliptic Sun–Moon elongation in degrees, 0–180.
  final double elongationDegrees;

  /// Approximate geometric Moon altitude above a sea-level horizon, degrees.
  final double moonAltitudeDegrees;

  /// Approximate Moon azimuth in degrees clockwise from north.
  final double moonAzimuthDegrees;

  /// Approximate geometric Sun altitude above a sea-level horizon, degrees.
  final double sunAltitudeDegrees;

  /// Approximate Sun azimuth in degrees clockwise from north.
  final double sunAzimuthDegrees;

  /// Moon altitude minus Sun altitude, in degrees.
  final double arcOfVisionDegrees;

  /// Approximate illuminated crescent width in arc minutes.
  final double crescentWidthArcMinutes;

  /// A low-precision Odeh-like geometric score, not an observation result.
  final double visibilityScore;

  /// Geometric horizon dip from positive observer elevation, in degrees.
  final double horizonDipDegrees;

  /// Forecast-only visibility category derived from this simplified model.
  final CrescentVisibilityEstimate visibility;

  /// `false`: no calculated result can confirm a physical Moon sighting.
  bool get confirmsPhysicalSighting => false;

  /// Identifies the deterministic model used for this result.
  String get model => 'Low-precision analytical Sun–Moon geometry heuristic';

  /// Limitations that a UI or audit record should disclose with this forecast.
  String get limitations =>
      'Approximate analytical coordinates and a visibility heuristic; '
      'atmosphere, terrain, optics, local practice, and human observation are '
      'not modelled. This forecast never changes Umm al-Qura conversion.';
}

/// Produces an optional, deterministic crescent forecast.
///
/// Both [observationTime] and [observer] are required: this API intentionally
/// has no default location, no clock lookup, and no connection to calendar
/// conversion state.
CrescentForecast forecastCrescentVisibility({
  required DateTime observationTime,
  required ObserverLocation observer,
}) {
  final utc = observationTime.toUtc();
  final julianDay = _julianDay(utc);
  final sun = _sunCoordinates(julianDay);
  final moon = _moonCoordinates(julianDay);
  final moonHorizontal = _horizontalCoordinates(moon, julianDay, observer);
  final sunHorizontal = _horizontalCoordinates(sun, julianDay, observer);

  final phaseAngle = _normalizeDegrees(
    moon.eclipticLongitude - sun.eclipticLongitude,
  );
  final elongation = phaseAngle <= 180 ? phaseAngle : 360 - phaseAngle;
  final illumination = (1 - math.cos(_radians(elongation))) / 2;
  final ageHours = phaseAngle / 360 * _synodicMonthDays * 24;
  final arcOfVision = moonHorizontal.altitude - sunHorizontal.altitude;
  final width = 32 * illumination;
  final score = arcOfVision - _arcOfVisionMinimum(width);
  final horizonDip = _horizonDip(observer.elevationMeters);
  final visibility = _classifyVisibility(
    moonAltitude: moonHorizontal.altitude + horizonDip,
    sunAltitude: sunHorizontal.altitude + horizonDip,
    elongation: elongation,
    score: score,
  );

  return CrescentForecast(
    observationTime: utc,
    observer: observer,
    lunarAgeHours: ageHours,
    illuminationFraction: illumination,
    elongationDegrees: elongation,
    moonAltitudeDegrees: moonHorizontal.altitude,
    moonAzimuthDegrees: moonHorizontal.azimuth,
    sunAltitudeDegrees: sunHorizontal.altitude,
    sunAzimuthDegrees: sunHorizontal.azimuth,
    arcOfVisionDegrees: arcOfVision,
    crescentWidthArcMinutes: width,
    visibilityScore: score,
    horizonDipDegrees: horizonDip,
    visibility: visibility,
  );
}

const double _degreesPerRadian = 180 / math.pi;
const double _earthRadiusMeters = 6371008.8;
const double _synodicMonthDays = 29.530588853;

double _julianDay(DateTime utc) =>
    utc.microsecondsSinceEpoch / 86400000000 + 2440587.5;

_EquatorialCoordinates _sunCoordinates(double julianDay) {
  final days = julianDay - 2451543.5;
  final meanLongitude = _normalizeDegrees(280.460 + 0.9856474 * days);
  final meanAnomaly = _normalizeDegrees(357.528 + 0.9856003 * days);
  final longitude = _normalizeDegrees(
    meanLongitude +
        1.915 * _sinDegrees(meanAnomaly) +
        0.020 * _sinDegrees(2 * meanAnomaly),
  );
  return _eclipticToEquatorial(
    longitude: longitude,
    latitude: 0,
    obliquity: 23.4393 - 0.0000003563 * days,
  );
}

_EquatorialCoordinates _moonCoordinates(double julianDay) {
  final days = julianDay - 2451543.5;
  final node = _normalizeDegrees(125.1228 - 0.0529538083 * days);
  final inclination = 5.1454;
  final periapsis = _normalizeDegrees(318.0634 + 0.1643573223 * days);
  final semiMajorAxis = 60.2666;
  const eccentricity = 0.0549;
  final meanAnomaly = _normalizeDegrees(115.3654 + 13.0649929509 * days);
  final eccentricAnomaly =
      meanAnomaly +
      eccentricity *
          _degreesPerRadian *
          _sinDegrees(meanAnomaly) *
          (1 + eccentricity * _cosDegrees(meanAnomaly));
  final xOrbit = semiMajorAxis * (_cosDegrees(eccentricAnomaly) - eccentricity);
  final yOrbit =
      semiMajorAxis *
      math.sqrt(1 - eccentricity * eccentricity) *
      _sinDegrees(eccentricAnomaly);
  final trueAnomaly = _degrees(math.atan2(yOrbit, xOrbit));
  final radius = math.sqrt(xOrbit * xOrbit + yOrbit * yOrbit);
  final argument = trueAnomaly + periapsis;

  final x =
      radius *
      (_cosDegrees(node) * _cosDegrees(argument) -
          _sinDegrees(node) * _sinDegrees(argument) * _cosDegrees(inclination));
  final y =
      radius *
      (_sinDegrees(node) * _cosDegrees(argument) +
          _cosDegrees(node) * _sinDegrees(argument) * _cosDegrees(inclination));
  final z = radius * _sinDegrees(argument) * _sinDegrees(inclination);
  var longitude = _degrees(math.atan2(y, x));
  var latitude = _degrees(math.atan2(z, math.sqrt(x * x + y * y)));

  final sunMeanLongitude = _normalizeDegrees(280.460 + 0.9856474 * days);
  final sunMeanAnomaly = _normalizeDegrees(356.0470 + 0.9856002585 * days);
  final meanMoonLongitude = _normalizeDegrees(node + periapsis + meanAnomaly);
  final elongation = meanMoonLongitude - sunMeanLongitude;
  final latitudeArgument = meanMoonLongitude - node;

  longitude +=
      -1.274 * _sinDegrees(meanAnomaly - 2 * elongation) +
      0.658 * _sinDegrees(2 * elongation) -
      0.186 * _sinDegrees(sunMeanAnomaly) -
      0.059 * _sinDegrees(2 * meanAnomaly - 2 * elongation) -
      0.057 * _sinDegrees(meanAnomaly - 2 * elongation + sunMeanAnomaly) +
      0.053 * _sinDegrees(meanAnomaly + 2 * elongation) +
      0.046 * _sinDegrees(2 * elongation - sunMeanAnomaly) +
      0.041 * _sinDegrees(meanAnomaly - sunMeanAnomaly) -
      0.035 * _sinDegrees(elongation) -
      0.031 * _sinDegrees(meanAnomaly + sunMeanAnomaly) -
      0.015 * _sinDegrees(2 * latitudeArgument - 2 * elongation) +
      0.011 * _sinDegrees(meanAnomaly - 4 * elongation);
  latitude +=
      -0.173 * _sinDegrees(latitudeArgument - 2 * elongation) -
      0.055 * _sinDegrees(meanAnomaly - latitudeArgument - 2 * elongation) -
      0.046 * _sinDegrees(meanAnomaly + latitudeArgument - 2 * elongation) +
      0.033 * _sinDegrees(latitudeArgument + 2 * elongation) +
      0.017 * _sinDegrees(2 * meanAnomaly + latitudeArgument);

  return _eclipticToEquatorial(
    longitude: _normalizeDegrees(longitude),
    latitude: latitude,
    obliquity: 23.4393 - 0.0000003563 * days,
  );
}

_EquatorialCoordinates _eclipticToEquatorial({
  required double longitude,
  required double latitude,
  required double obliquity,
}) {
  final longitudeRadians = _radians(longitude);
  final latitudeRadians = _radians(latitude);
  final obliquityRadians = _radians(obliquity);
  final x = math.cos(longitudeRadians) * math.cos(latitudeRadians);
  final y = math.sin(longitudeRadians) * math.cos(latitudeRadians);
  final z = math.sin(latitudeRadians);
  final equatorialY =
      y * math.cos(obliquityRadians) - z * math.sin(obliquityRadians);
  final equatorialZ =
      y * math.sin(obliquityRadians) + z * math.cos(obliquityRadians);
  return _EquatorialCoordinates(
    rightAscension: _normalizeDegrees(_degrees(math.atan2(equatorialY, x))),
    declination: _degrees(math.asin(_clampUnit(equatorialZ))),
    eclipticLongitude: _normalizeDegrees(longitude),
  );
}

_HorizontalCoordinates _horizontalCoordinates(
  _EquatorialCoordinates coordinates,
  double julianDay,
  ObserverLocation observer,
) {
  final localSiderealTime = _normalizeDegrees(
    _greenwichSiderealTime(julianDay) + observer.longitude,
  );
  final hourAngle = _normalizeSignedDegrees(
    localSiderealTime - coordinates.rightAscension,
  );
  final latitude = _radians(observer.latitude);
  final declination = _radians(coordinates.declination);
  final hourAngleRadians = _radians(hourAngle);
  final altitude = math.asin(
    _clampUnit(
      math.sin(latitude) * math.sin(declination) +
          math.cos(latitude) *
              math.cos(declination) *
              math.cos(hourAngleRadians),
    ),
  );
  final azimuth = math.atan2(
    math.sin(hourAngleRadians),
    math.cos(hourAngleRadians) * math.sin(latitude) -
        math.tan(declination) * math.cos(latitude),
  );
  return _HorizontalCoordinates(
    altitude: _degrees(altitude),
    azimuth: _normalizeDegrees(_degrees(azimuth) + 180),
  );
}

double _greenwichSiderealTime(double julianDay) {
  final centuries = (julianDay - 2451545.0) / 36525;
  return _normalizeDegrees(
    280.46061837 +
        360.98564736629 * (julianDay - 2451545.0) +
        0.000387933 * centuries * centuries -
        centuries * centuries * centuries / 38710000,
  );
}

double _arcOfVisionMinimum(double widthArcMinutes) =>
    11.8371 -
    6.3226 * widthArcMinutes +
    0.7319 * widthArcMinutes * widthArcMinutes -
    0.1018 * widthArcMinutes * widthArcMinutes * widthArcMinutes;

CrescentVisibilityEstimate _classifyVisibility({
  required double moonAltitude,
  required double sunAltitude,
  required double elongation,
  required double score,
}) {
  if (moonAltitude <= 0) return CrescentVisibilityEstimate.belowHorizon;
  if (sunAltitude > 0) return CrescentVisibilityEstimate.daylight;
  if (elongation < 7 || score < -0.96) {
    return CrescentVisibilityEstimate.notVisible;
  }
  if (score < 5.65) return CrescentVisibilityEstimate.opticalAidPossible;
  return CrescentVisibilityEstimate.nakedEyePossible;
}

double _horizonDip(double elevationMeters) {
  if (elevationMeters <= 0) return 0;
  return _degrees(math.sqrt(2 * elevationMeters / _earthRadiusMeters));
}

double _radians(double degrees) => degrees * math.pi / 180;

double _degrees(double radians) => radians * _degreesPerRadian;

double _sinDegrees(double degrees) => math.sin(_radians(degrees));

double _cosDegrees(double degrees) => math.cos(_radians(degrees));

double _normalizeDegrees(double degrees) => (degrees % 360 + 360) % 360;

double _normalizeSignedDegrees(double degrees) {
  final normalized = _normalizeDegrees(degrees);
  return normalized >= 180 ? normalized - 360 : normalized;
}

double _clampUnit(double value) {
  if (value < -1) return -1;
  if (value > 1) return 1;
  return value;
}

class _EquatorialCoordinates {
  const _EquatorialCoordinates({
    required this.rightAscension,
    required this.declination,
    required this.eclipticLongitude,
  });

  final double rightAscension;
  final double declination;
  final double eclipticLongitude;
}

class _HorizontalCoordinates {
  const _HorizontalCoordinates({required this.altitude, required this.azimuth});

  final double altitude;
  final double azimuth;
}
