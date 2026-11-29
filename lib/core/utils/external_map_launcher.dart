import 'package:surplus_share/features/location/domain/models/geo_point.dart';
import 'package:url_launcher/url_launcher.dart';

/// Launches external map navigation (Google Maps) for pickup or route delivery.
abstract final class ExternalMapLauncher {
  static Uri buildPinUri(GeoPoint destination) {
    return Uri.https('www.google.com', '/maps/search/', <String, String>{
      'api': '1',
      'query': '${destination.latitude},${destination.longitude}',
    });
  }

  static Uri buildDirectionsUri({
    required GeoPoint origin,
    required GeoPoint destination,
  }) {
    return Uri.https('www.google.com', '/maps/dir/', <String, String>{
      'api': '1',
      'origin': '${origin.latitude},${origin.longitude}',
      'destination': '${destination.latitude},${destination.longitude}',
      'travelmode': 'driving',
    });
  }

  static Future<bool> openPin(GeoPoint destination) async {
    if (!destination.isValid) return false;
    final uri = buildPinUri(destination);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }

  static Future<bool> openDirections({
    required GeoPoint origin,
    required GeoPoint destination,
  }) async {
    if (!origin.isValid || !destination.isValid) return false;
    final uri = buildDirectionsUri(origin: origin, destination: destination);
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}
