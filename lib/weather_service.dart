import 'dart:convert';

import 'package:http/http.dart' as http;

/// Live weather from Open-Meteo (free, no API key).
class WeatherService {
  /// Current weather for [city] as a speakable sentence, or null on
  /// failure. [urdu] picks Roman Urdu wording, else English.
  static Future<String?> currentWeather(
    String city, {
    required bool urdu,
    required String callName,
  }) async {
    try {
      final geoUri = Uri.https(
        'geocoding-api.open-meteo.com',
        '/v1/search',
        {'name': city, 'count': '1', 'language': 'en', 'format': 'json'},
      );
      final geoResponse = await http
          .get(geoUri)
          .timeout(const Duration(seconds: 8));
      if (geoResponse.statusCode != 200) return null;
      final geo = jsonDecode(geoResponse.body) as Map<String, dynamic>;
      final results = geo['results'] as List<dynamic>?;
      if (results == null || results.isEmpty) return null;
      final place = results.first as Map<String, dynamic>;
      final lat = place['latitude'];
      final lon = place['longitude'];
      final placeName = place['name'] as String? ?? city;

      final forecastUri = Uri.https('api.open-meteo.com', '/v1/forecast', {
        'latitude': '$lat',
        'longitude': '$lon',
        'current': 'temperature_2m,weather_code,wind_speed_10m',
        'timezone': 'auto',
      });
      final forecastResponse = await http
          .get(forecastUri)
          .timeout(const Duration(seconds: 8));
      if (forecastResponse.statusCode != 200) return null;
      final forecast =
          jsonDecode(forecastResponse.body) as Map<String, dynamic>;
      final current = forecast['current'] as Map<String, dynamic>?;
      if (current == null) return null;
      final temp = (current['temperature_2m'] as num?)?.round();
      final code = (current['weather_code'] as num?)?.toInt() ?? 0;
      final wind = (current['wind_speed_10m'] as num?)?.round();
      if (temp == null) return null;

      final condition = _condition(code, urdu: urdu);
      if (urdu) {
        return '$callName, $placeName me abhi $temp degree hai, '
            '$condition${wind != null ? ', hawa $wind kilometer per ghanta' : ''}.';
      }
      return 'It is $temp degrees in $placeName right now, $callName — '
          '$condition${wind != null ? ', wind $wind kilometers per hour' : ''}.';
    } catch (_) {
      return null;
    }
  }

  static String _condition(int code, {required bool urdu}) {
    // WMO weather codes used by Open-Meteo.
    final (en, ur) = switch (code) {
      0 => ('clear sky', 'aasman saaf hai'),
      1 || 2 => ('mostly clear', 'halke badal hain'),
      3 => ('overcast', 'badal chhaye hue hain'),
      45 || 48 => ('foggy', 'dhund hai'),
      51 || 53 || 55 => ('light drizzle', 'halki boonda baandi hai'),
      56 || 57 => ('freezing drizzle', 'thandi boonda baandi hai'),
      61 || 63 || 65 => ('rain', 'barish ho rahi hai'),
      66 || 67 => ('freezing rain', 'thandi barish hai'),
      71 || 73 || 75 || 77 => ('snow', 'barf par rahi hai'),
      80 || 81 || 82 => ('rain showers', 'barish ke jhonke hain'),
      85 || 86 => ('snow showers', 'barf ke jhonke hain'),
      95 => ('thunderstorm', 'garaj chamak ke saath barish hai'),
      96 || 99 => ('thunderstorm with hail', 'olay par rahe hain'),
      _ => ('mixed conditions', 'mausam mila jula hai'),
    };
    return urdu ? ur : en;
  }
}
