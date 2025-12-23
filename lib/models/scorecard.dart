import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// Represents a single hole score
class HoleScore {
  final int holeNumber;
  final int score; // Actual strokes taken
  final String? scoreType; // "birdie", "par", "bogey", "double bogey", "eagle", etc.

  HoleScore({
    required this.holeNumber,
    required this.score,
    this.scoreType,
  });

  Map<String, dynamic> toJson() {
    return {
      'holeNumber': holeNumber,
      'score': score,
      'scoreType': scoreType,
    };
  }

  factory HoleScore.fromJson(Map<String, dynamic> json) {
    return HoleScore(
      holeNumber: json['holeNumber'] as int,
      score: json['score'] as int,
      scoreType: json['scoreType'] as String?,
    );
  }
}

/// Manages scorecard data
class Scorecard {
  final Map<int, HoleScore> _scores = {};
  int? _currentHole;

  /// Get score for a specific hole
  HoleScore? getScore(int holeNumber) {
    return _scores[holeNumber];
  }

  /// Get all scores
  Map<int, HoleScore> getAllScores() {
    return Map.unmodifiable(_scores);
  }

  /// Add or update a score for a hole
  void addScore(int holeNumber, int score, {String? scoreType}) {
    _scores[holeNumber] = HoleScore(
      holeNumber: holeNumber,
      score: score,
      scoreType: scoreType,
    );
  }

  /// Get current hole number
  int? get currentHole => _currentHole;

  /// Set current hole number
  void setCurrentHole(int? hole) {
    _currentHole = hole;
  }

  /// Get total score
  int get totalScore {
    return _scores.values.fold(0, (sum, holeScore) => sum + holeScore.score);
  }

  /// Get number of holes played
  int get holesPlayed => _scores.length;

  /// Clear all scores
  void clear() {
    _scores.clear();
    _currentHole = null;
  }

  /// Save to SharedPreferences
  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    final scoresJson = _scores.values.map((s) => s.toJson()).toList();
    await prefs.setString('scorecard_scores', json.encode(scoresJson));
    if (_currentHole != null) {
      await prefs.setInt('scorecard_current_hole', _currentHole!);
    }
  }

  /// Load from SharedPreferences
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final scoresJsonString = prefs.getString('scorecard_scores');
    if (scoresJsonString != null) {
      final scoresJson = json.decode(scoresJsonString) as List<dynamic>;
      _scores.clear();
      for (final scoreJson in scoresJson) {
        final holeScore = HoleScore.fromJson(scoreJson as Map<String, dynamic>);
        _scores[holeScore.holeNumber] = holeScore;
      }
    }
    _currentHole = prefs.getInt('scorecard_current_hole');
  }

  /// Format score type from score and par
  static String? getScoreType(int score, int par) {
    final difference = score - par;
    if (difference <= -2) {
      return 'double eagle';
    } else if (difference == -1) {
      return 'eagle';
    } else if (difference == 0) {
      return 'par';
    } else if (difference == 1) {
      return 'bogey';
    } else if (difference == 2) {
      return 'double bogey';
    } else if (difference >= 3) {
      return 'triple bogey';
    }
    return null;
  }
}

