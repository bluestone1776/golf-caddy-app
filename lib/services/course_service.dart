import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import '../models/course.dart';

class CourseService {
  static const String _cacheKey = 'active_course';
  static const String _cacheTimestampKey = 'active_course_timestamp';
  static const String _coursesJsonPath = 'assets/courses.json';
  
  // API endpoint (placeholder - replace with actual API)
  static const String _apiBaseUrl = 'https://api.golfcourses.example.com'; // TODO: Replace with real API

  /// Find nearest course to a position
  /// Returns null if no course found within reasonable distance
  Future<Course?> findNearestCourse(
    Position position, {
    double maxDistanceMeters = 5000, // 5km max distance
    bool online = true,
  }) async {
    List<Course> candidates = [];

    // Try online lookup first if available
    if (online) {
      try {
        candidates = await _fetchCoursesFromAPI(position, maxDistanceMeters);
      } catch (e) {
        // Fall back to local if API fails
        print('API lookup failed: $e');
      }
    }

    // Fall back to local JSON database
    if (candidates.isEmpty) {
      candidates = await _loadCoursesFromLocal();
    }

    if (candidates.isEmpty) {
      return null;
    }

    // Calculate distances and sort
    final coursesWithDistance = candidates.map((course) {
      final distance = course.distanceFrom(position);
      return MapEntry(course, distance);
    }).toList();

    coursesWithDistance.sort((a, b) => a.value.compareTo(b.value));

    // Filter by max distance
    final nearbyCourses = coursesWithDistance
        .where((entry) => entry.value <= maxDistanceMeters)
        .toList();

    if (nearbyCourses.isEmpty) {
      return null;
    }

    // Auto-resolve ambiguity: pick closest course
    // If multiple courses are very close (within 100m), prefer the one with more complete data
    if (nearbyCourses.length > 1) {
      final closestDistance = nearbyCourses.first.value;
      final veryCloseCourses = nearbyCourses
          .where((entry) => entry.value - closestDistance < 100)
          .toList();

      if (veryCloseCourses.length > 1) {
        // Prefer course with more holes (more complete data)
        veryCloseCourses.sort((a, b) {
          final holeCountDiff = b.key.holes.length.compareTo(a.key.holes.length);
          if (holeCountDiff != 0) return holeCountDiff;
          return a.value.compareTo(b.value); // Then by distance
        });
      }
    }

    return nearbyCourses.first.key;
  }

  /// Fetch courses from API (online)
  Future<List<Course>> _fetchCoursesFromAPI(
    Position position,
    double maxDistanceMeters,
  ) async {
    try {
      final url = Uri.parse(
        '$_apiBaseUrl/courses/nearby?'
        'lat=${position.latitude}&'
        'lon=${position.longitude}&'
        'radius=${maxDistanceMeters / 1000}', // Convert to km
      );

      final response = await http.get(url).timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('API request timeout'),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final coursesList = data['courses'] as List<dynamic>;
        return coursesList
            .map((c) => Course.fromJson(c as Map<String, dynamic>))
            .toList();
      }
    } catch (e) {
      print('API fetch error: $e');
    }
    return [];
  }

  /// Load courses from local JSON file (offline)
  Future<List<Course>> _loadCoursesFromLocal() async {
    try {
      final jsonString = await rootBundle.loadString(_coursesJsonPath);
      final data = json.decode(jsonString) as Map<String, dynamic>;
      final coursesList = data['courses'] as List<dynamic>;
      return coursesList
          .map((c) => Course.fromJson(c as Map<String, dynamic>))
          .toList();
    } catch (e) {
      print('Failed to load local courses: $e');
      return [];
    }
  }

  /// Cache active course locally
  Future<void> cacheActiveCourse(Course course) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, json.encode(course.toJson()));
      await prefs.setString(
        _cacheTimestampKey,
        DateTime.now().toIso8601String(),
      );
    } catch (e) {
      print('Failed to cache course: $e');
    }
  }

  /// Get cached active course
  Future<Course?> getCachedCourse() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final courseJson = prefs.getString(_cacheKey);
      if (courseJson != null) {
        final data = json.decode(courseJson) as Map<String, dynamic>;
        return Course.fromJson(data);
      }
    } catch (e) {
      print('Failed to load cached course: $e');
    }
    return null;
  }

  /// Clear cached course
  Future<void> clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheKey);
      await prefs.remove(_cacheTimestampKey);
    } catch (e) {
      print('Failed to clear cache: $e');
    }
  }

  /// Check if cached course is still valid (within reasonable distance)
  Future<bool> isCachedCourseValid(Position position, {double maxDistanceMeters = 1000}) async {
    final cached = await getCachedCourse();
    if (cached == null) return false;
    
    final distance = cached.distanceFrom(position);
    return distance <= maxDistanceMeters;
  }
}

