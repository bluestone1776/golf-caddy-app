import 'package:geolocator/geolocator.dart';

/// Green target points for yardage calculations
class GreenTarget {
  final double front;
  final double middle;
  final double back;

  const GreenTarget({
    required this.front,
    required this.middle,
    required this.back,
  });

  factory GreenTarget.fromJson(Map<String, dynamic> json) {
    return GreenTarget(
      front: (json['front'] ?? json['middle']).toDouble(),
      middle: json['middle'].toDouble(),
      back: (json['back'] ?? json['middle']).toDouble(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'front': front,
      'middle': middle,
      'back': back,
    };
  }
}

/// Represents a single hole on a golf course
class Hole {
  final int number;
  final double par;
  final GreenTarget greenTarget;

  const Hole({
    required this.number,
    required this.par,
    required this.greenTarget,
  });

  factory Hole.fromJson(Map<String, dynamic> json) {
    return Hole(
      number: json['number'] as int,
      par: (json['par'] ?? 4).toDouble(),
      greenTarget: GreenTarget.fromJson(json['green'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'number': number,
      'par': par,
      'green': greenTarget.toJson(),
    };
  }
}

/// Represents a golf course with location and hole data
class Course {
  final String id;
  final String name;
  final String? city;
  final String? state;
  final double latitude;
  final double longitude;
  final List<Hole> holes;
  final DateTime? lastUpdated;

  const Course({
    required this.id,
    required this.name,
    this.city,
    this.state,
    required this.latitude,
    required this.longitude,
    required this.holes,
    this.lastUpdated,
  });

  factory Course.fromJson(Map<String, dynamic> json) {
    return Course(
      id: json['id'] as String,
      name: json['name'] as String,
      city: json['city'] as String?,
      state: json['state'] as String?,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      holes: (json['holes'] as List<dynamic>)
          .map((h) => Hole.fromJson(h as Map<String, dynamic>))
          .toList(),
      lastUpdated: json['lastUpdated'] != null
          ? DateTime.parse(json['lastUpdated'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'city': city,
      'state': state,
      'latitude': latitude,
      'longitude': longitude,
      'holes': holes.map((h) => h.toJson()).toList(),
      'lastUpdated': lastUpdated?.toIso8601String(),
    };
  }

  /// Calculate distance from a position to this course
  double distanceFrom(Position position) {
    return Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      latitude,
      longitude,
    );
  }

  /// Get display name with location
  String get displayName {
    if (city != null && state != null) {
      return '$name, $city, $state';
    } else if (city != null) {
      return '$name, $city';
    }
    return name;
  }

  /// Get green target for a specific hole
  GreenTarget? getGreenTarget(int holeNumber) {
    try {
      return holes.firstWhere((h) => h.number == holeNumber).greenTarget;
    } catch (e) {
      return null;
    }
  }
}

