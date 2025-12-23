/// Voice command intent types
enum CommandIntent {
  yardage,
  clubSuggestion,
  weather,
  scorecard,
  repeat,
  volume,
  unknown,
}

/// Parsed command with intent and parameters
class ParsedCommand {
  final CommandIntent intent;
  final Map<String, dynamic> parameters;

  const ParsedCommand({
    required this.intent,
    this.parameters = const {},
  });
}

/// Classifies voice commands into intents
class IntentClassifier {
  /// Classify a voice command text into an intent
  static ParsedCommand classify(String command) {
    final lowerCommand = command.toLowerCase().trim();

    // Yardage commands
    if (_matchesYardage(lowerCommand)) {
      return ParsedCommand(
        intent: CommandIntent.yardage,
        parameters: _extractYardageParams(lowerCommand),
      );
    }

    // Club suggestion commands
    if (_matchesClubSuggestion(lowerCommand)) {
      return ParsedCommand(
        intent: CommandIntent.clubSuggestion,
        parameters: _extractClubParams(lowerCommand),
      );
    }

    // Weather commands
    if (_matchesWeather(lowerCommand)) {
      return ParsedCommand(
        intent: CommandIntent.weather,
        parameters: {},
      );
    }

    // Scorecard commands
    if (_matchesScorecard(lowerCommand)) {
      return ParsedCommand(
        intent: CommandIntent.scorecard,
        parameters: _extractScorecardParams(lowerCommand),
      );
    }

    // Repeat command
    if (_matchesRepeat(lowerCommand)) {
      return const ParsedCommand(
        intent: CommandIntent.repeat,
        parameters: {},
      );
    }

    // Volume control commands
    if (_matchesVolume(lowerCommand)) {
      return ParsedCommand(
        intent: CommandIntent.volume,
        parameters: _extractVolumeParams(lowerCommand),
      );
    }

    // Unknown/not golf-related
    return const ParsedCommand(intent: CommandIntent.unknown);
  }

  /// Check if command is yardage-related
  static bool _matchesYardage(String command) {
    final yardageKeywords = [
      'yardage',
      'yards',
      'yard',
      'distance',
      'how far',
      'to the pin',
      'to the green',
      'front',
      'middle',
      'back',
      'center',
    ];

    return yardageKeywords.any((keyword) => command.contains(keyword));
  }

  /// Extract yardage parameters (front/middle/back)
  static Map<String, dynamic> _extractYardageParams(String command) {
    final params = <String, dynamic>{};

    if (command.contains('front')) {
      params['target'] = 'front';
    } else if (command.contains('back')) {
      params['target'] = 'back';
    } else if (command.contains('middle') || command.contains('center')) {
      params['target'] = 'middle';
    } else if (command.contains('pin')) {
      params['target'] = 'pin'; // Default to middle for pin
    } else {
      params['target'] = 'all'; // Show all yardages
    }

    return params;
  }

  /// Check if command is club suggestion-related
  static bool _matchesClubSuggestion(String command) {
    final clubKeywords = [
      'club',
      'what club',
      'which club',
      'should i hit',
      'recommend',
      'suggest',
      'iron',
      'wood',
      'wedge',
    ];

    return clubKeywords.any((keyword) => command.contains(keyword));
  }

  /// Extract club suggestion parameters (distance if mentioned)
  static Map<String, dynamic> _extractClubParams(String command) {
    final params = <String, dynamic>{};

    // Try to extract distance from command (e.g., "for 150 yards")
    final distanceMatch = RegExp(r'(\d+)\s*(yards?|yds?)').firstMatch(command);
    if (distanceMatch != null) {
      params['distance'] = int.tryParse(distanceMatch.group(1) ?? '');
    }

    return params;
  }

  /// Check if command is weather-related
  static bool _matchesWeather(String command) {
    final weatherKeywords = [
      'weather',
      'temperature',
      'temp',
      'wind',
      'windy',
      'conditions',
    ];

    return weatherKeywords.any((keyword) => command.contains(keyword));
  }

  /// Check if command is scorecard-related
  static bool _matchesScorecard(String command) {
    final scorecardKeywords = [
      'add',
      'score',
      'scored',
      'birdie',
      'eagle',
      'par',
      'bogey',
      'double bogey',
      'triple bogey',
      'hole',
    ];

    return scorecardKeywords.any((keyword) => command.contains(keyword));
  }

  /// Extract scorecard parameters (hole number, score type)
  static Map<String, dynamic> _extractScorecardParams(String command) {
    final params = <String, dynamic>{};

    // Extract hole number (e.g., "hole 5", "on hole 5", "hole five")
    final holeMatch = RegExp(r'hole\s+(\d+)').firstMatch(command);
    if (holeMatch != null) {
      params['holeNumber'] = int.tryParse(holeMatch.group(1) ?? '');
    } else {
      // Try spelled out numbers (one, two, three, etc.)
      final spelledNumbers = {
        'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5,
        'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
        'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14,
        'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18,
      };
      for (final entry in spelledNumbers.entries) {
        if (command.contains('hole ${entry.key}') || command.contains('${entry.key} hole')) {
          params['holeNumber'] = entry.value;
          break;
        }
      }
    }

    // Extract score type (birdie, par, bogey, etc.)
    if (command.contains('birdie')) {
      params['scoreType'] = 'birdie';
    } else if (command.contains('eagle')) {
      params['scoreType'] = 'eagle';
    } else if (command.contains('double eagle') || command.contains('albatross')) {
      params['scoreType'] = 'double eagle';
    } else if (command.contains('par')) {
      params['scoreType'] = 'par';
    } else if (command.contains('bogey')) {
      if (command.contains('double bogey')) {
        params['scoreType'] = 'double bogey';
      } else if (command.contains('triple bogey')) {
        params['scoreType'] = 'triple bogey';
      } else {
        params['scoreType'] = 'bogey';
      }
    }

    // Extract numeric score if mentioned (e.g., "scored 4")
    final scoreMatch = RegExp(r'scored?\s+(\d+)').firstMatch(command);
    if (scoreMatch != null) {
      params['score'] = int.tryParse(scoreMatch.group(1) ?? '');
    }

    return params;
  }

  /// Check if command is repeat-related
  static bool _matchesRepeat(String command) {
    final repeatKeywords = [
      'repeat',
      'say again',
      'what did you say',
      'again',
      'replay',
    ];

    return repeatKeywords.any((keyword) => command.contains(keyword));
  }

  /// Check if command is volume-related
  static bool _matchesVolume(String command) {
    final volumeKeywords = [
      'louder',
      'volume up',
      'increase volume',
      'quieter',
      'softer',
      'volume down',
      'decrease volume',
      'turn up',
      'turn down',
    ];

    return volumeKeywords.any((keyword) => command.contains(keyword));
  }

  /// Extract volume parameters (louder/quieter)
  static Map<String, dynamic> _extractVolumeParams(String command) {
    final params = <String, dynamic>{};

    if (command.contains('louder') || 
        command.contains('volume up') || 
        command.contains('increase volume') ||
        command.contains('turn up')) {
      params['action'] = 'increase';
    } else if (command.contains('quieter') || 
               command.contains('softer') ||
               command.contains('volume down') || 
               command.contains('decrease volume') ||
               command.contains('turn down')) {
      params['action'] = 'decrease';
    }

    return params;
  }
}

