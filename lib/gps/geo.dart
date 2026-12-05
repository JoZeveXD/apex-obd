import 'dart:math' as math;

const double _earthRadius = 6371000.0;

double _rad(double deg) => deg * math.pi / 180;

/// One location reading, from the phone's GPS or the demo car.
class GpsFix {
  const GpsFix({
    required this.time,
    required this.lat,
    required this.lon,
    this.speedMps,
    this.headingDeg,
    this.accuracyM,
    this.altitudeM,
  });

  final DateTime time;
  final double lat;
  final double lon;
  final double? speedMps;

  /// Degrees clockwise from north. Unreliable when nearly stationary.
  final double? headingDeg;
  final double? accuracyM;
  final double? altitudeM;

  double? get speedKmh => speedMps == null ? null : speedMps! * 3.6;
}

/// Great-circle distance in metres.
double distanceM(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(_rad(lat1)) * math.cos(_rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * _earthRadius * math.asin(math.min(1, math.sqrt(a)));
}

/// Initial bearing from point 1 to point 2, degrees clockwise from north.
double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final y = math.sin(_rad(lon2 - lon1)) * math.cos(_rad(lat2));
  final x = math.cos(_rad(lat1)) * math.sin(_rad(lat2)) -
      math.sin(_rad(lat1)) * math.cos(_rad(lat2)) * math.cos(_rad(lon2 - lon1));
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Flat east/north projection around an origin. Accurate to well under a
/// metre over a race track, which is all it is used for.
class LocalFrame {
  LocalFrame(this.lat0, this.lon0)
      : _mPerDegLat = 111132.92 - 559.82 * math.cos(2 * _rad(lat0)),
        _mPerDegLon = 111412.84 * math.cos(_rad(lat0));

  final double lat0;
  final double lon0;
  final double _mPerDegLat;
  final double _mPerDegLon;

  /// Returns (east, north) in metres.
  (double, double) toXY(double lat, double lon) =>
      ((lon - lon0) * _mPerDegLon, (lat - lat0) * _mPerDegLat);

  (double, double) toLatLon(double x, double y) =>
      (lat0 + y / _mPerDegLat, lon0 + x / _mPerDegLon);
}
