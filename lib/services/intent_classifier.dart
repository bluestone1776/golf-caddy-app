/// Voice command intent types
enum CommandIntent {
  yardage,
  clubSuggestion,
  weather,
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
}

