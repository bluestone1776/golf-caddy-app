/// Simple static distance table for club suggestions
class ClubSuggestionService {
  // Static club distance table (yards)
  // These are average distances for a typical golfer
  static const Map<String, int> _clubDistances = {
    'Driver': 250,
    '3 Wood': 220,
    '5 Wood': 200,
    '3 Iron': 180,
    '4 Iron': 170,
    '5 Iron': 160,
    '6 Iron': 150,
    '7 Iron': 140,
    '8 Iron': 130,
    '9 Iron': 120,
    'PW': 110,
    'SW': 90,
    'LW': 60,
  };

  /// Get club suggestion for a given distance
  static String suggestClub(int distanceYards) {
    // Find the club closest to the target distance
    String? bestClub;
    int minDifference = 1000;

    _clubDistances.forEach((club, avgDistance) {
      final difference = (distanceYards - avgDistance).abs();
      if (difference < minDifference) {
        minDifference = difference;
        bestClub = club;
      }
    });

    // If distance is very short, suggest wedge
    if (distanceYards < 50) {
      return 'LW';
    }

    // If distance is very long, suggest driver
    if (distanceYards > 280) {
      return 'Driver';
    }

    return bestClub ?? '7 Iron'; // Default fallback
  }

  /// Format club suggestion response
  static String formatResponse(int distanceYards) {
    final club = suggestClub(distanceYards);
    return 'For $distanceYards yards: $club.';
  }
}

