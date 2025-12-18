import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';

/// Weather data model
class WeatherData {
  final double temperature;
  final double windSpeed;
  final String? conditions;
  final bool isCached;

  const WeatherData({
    required this.temperature,
    required this.windSpeed,
    this.conditions,
    this.isCached = false,
  });

  String formatResponse({bool isOffline = false}) {
    if (isOffline || isCached) {
      return 'Weather unavailable offline.';
    }
    final tempF = (temperature * 9 / 5 + 32).round(); // Convert to Fahrenheit
    final windMph = (windSpeed * 2.237).round(); // Convert to mph
    return 'Weather: $tempF degrees, $windMph mph wind.';
  }
}

/// Weather service with online API and offline fallback
class WeatherService {
  // OpenWeatherMap API (free tier) - replace with your API key
  // For now, using a placeholder - user should add their own API key
  static const String _apiKey = 'YOUR_OPENWEATHER_API_KEY'; // TODO: Add API key
  static const String _apiUrl = 'https://api.openweathermap.org/data/2.5/weather';

  /// Get weather for a position
  /// Returns immediately with offline message if not online (no hanging)
  Future<WeatherData> getWeather(Position position, {bool online = true}) async {
    // If offline, return immediately (no network call, no hanging)
    if (!online || _apiKey == 'YOUR_OPENWEATHER_API_KEY') {
      return _getFallbackWeather();
    }

    // Online: try API with short timeout
    try {
      final weather = await _fetchWeatherFromAPI(position);
      if (weather != null) {
        return weather;
      }
    } catch (e) {
      // API failed, fall through to cached/fallback
    }

    // Fast fallback: return cached or default data
    return _getFallbackWeather();
  }

  /// Fetch weather from OpenWeatherMap API
  Future<WeatherData?> _fetchWeatherFromAPI(Position position) async {
    try {
      final url = Uri.parse(
        '$_apiUrl?'
        'lat=${position.latitude}&'
        'lon=${position.longitude}&'
        'appid=$_apiKey&'
        'units=metric',
      );

      final response = await http.get(url).timeout(
        const Duration(seconds: 3),
        onTimeout: () => throw TimeoutException('Weather API timeout'),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final main = data['main'] as Map<String, dynamic>;
        final wind = data['wind'] as Map<String, dynamic>;
        final weather = (data['weather'] as List<dynamic>).first as Map<String, dynamic>;

        return WeatherData(
          temperature: (main['temp'] as num).toDouble(),
          windSpeed: (wind['speed'] as num? ?? 0).toDouble(),
          conditions: weather['description'] as String?,
          isCached: false,
        );
      }
    } catch (e) {
      // API failed, return null to use fallback
    }
    return null;
  }

  /// Get fallback weather (cached or default)
  WeatherData _getFallbackWeather() {
    // In a real app, would load from cache
    // For now, return a default/placeholder
    return const WeatherData(
      temperature: 20.0, // 68°F
      windSpeed: 3.5, // ~8 mph
      conditions: 'Clear',
      isCached: true,
    );
  }
}

