import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'dart:async';
import 'package:porcupine_flutter/porcupine_manager.dart';
import 'package:porcupine_flutter/porcupine_error.dart';
import 'package:geolocator/geolocator.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'config.dart';
import 'models/course.dart';
import 'models/scorecard.dart';
import 'services/course_service.dart';
import 'services/intent_classifier.dart';
import 'services/club_suggestion_service.dart';
import 'services/weather_service.dart';

enum CaddieState {
  off,
  listening,
  wakeDetected,
  error,
}

class HeyCaddyHomePage extends StatefulWidget {
  const HeyCaddyHomePage({super.key});

  @override
  State<HeyCaddyHomePage> createState() => _HeyCaddyHomePageState();
}

class _HeyCaddyHomePageState extends State<HeyCaddyHomePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late AnimationController _pulseController;
  PorcupineManager? _porcupineManager;
  
  CaddieState _state = CaddieState.off;
  // Error message stored for debugging/logging (can be displayed in error state if needed)
  // ignore: unused_field
  String? _errorMessage;
  
  bool _wakeDetectedBoost = false;
  bool _isInitializing = false;
  bool _isStarting = false;
  bool _isStopping = false;

  // Status chip data
  String _courseName = 'Searching...';
  String _gpsAccuracy = '--';
  bool _isOnline = true;
  final bool _batteryMode = false;
  Timer? _connectivityTimer;

  // Last spoken response (placeholder)
  String _lastResponse = '';

  // Location tracking
  StreamSubscription<Position>? _positionStream;
  // Cached last known position for quick startup/offline fallback
  // ignore: unused_field
  Position? _lastKnownPosition;
  String? _locationError;

  // Course detection
  final CourseService _courseService = CourseService();
  Course? _activeCourse;
  bool _isDetectingCourse = false;

  // Voice command handling
  final stt.SpeechToText _speech = stt.SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _isListeningForCommand = false;
  bool _isSpeaking = false;
  double _currentVolume = 1.0; // Track current TTS volume
  String? _lastSpokenText; // Store last response for repeat command
  
  // Services
  final WeatherService _weatherService = WeatherService();
  
  // Scorecard
  final Scorecard _scorecard = Scorecard();

  @override
  void initState() {
    super.initState();
    debugPrint('🔵 [HeyCaddy] initState: App initializing...');
    WidgetsBinding.instance.addObserver(this);
    
    // Animation controller for pulsing orb
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
      lowerBound: 0.8,
      upperBound: 1.2,
    );
    
    debugPrint('🔵 [HeyCaddy] initState: Starting initialization sequence...');
    _initializePorcupine();
    _initializeLocation();
    _loadCachedCourse();
    _initializeTTS();
    _checkConnectivity();
    _startConnectivityMonitoring();
    _loadScorecard();
    debugPrint('🔵 [HeyCaddy] initState: Initialization sequence started');
  }
  
  /// Load scorecard from storage
  Future<void> _loadScorecard() async {
    debugPrint('🔵 [Scorecard] Loading scorecard from storage...');
    await _scorecard.load();
    debugPrint('✅ [Scorecard] Scorecard loaded: ${_scorecard.holesPlayed} holes played, total score: ${_scorecard.totalScore}');
  }

  Future<void> _initializeTTS() async {
    debugPrint('🔵 [TTS] Initializing Text-to-Speech...');
    try {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.5); // Slightly slower for clarity
      _currentVolume = 1.0;
      await _tts.setVolume(_currentVolume);
      await _tts.setPitch(1.0);
      
      _tts.setCompletionHandler(() {
        debugPrint('🔵 [TTS] Speech completed');
        if (mounted) {
          setState(() {
            _isSpeaking = false;
          });
        }
      });
      debugPrint('✅ [TTS] TTS initialized successfully');
    } catch (e) {
      debugPrint('❌ [TTS] Error initializing TTS: $e');
    }
  }

  /// Load cached course on startup for quick display
  Future<void> _loadCachedCourse() async {
    debugPrint('🔵 [Course] Loading cached course...');
    final cached = await _courseService.getCachedCourse();
    if (cached != null && mounted) {
      debugPrint('✅ [Course] Cached course loaded: ${cached.name}');
      setState(() {
        _activeCourse = cached;
        _courseName = cached.name;
      });
    } else {
      debugPrint('⚠️ [Course] No cached course found');
    }
  }

  /// Check connectivity with a simple HTTP HEAD request
  Future<void> _checkConnectivity() async {
    debugPrint('🔵 [Network] Checking connectivity...');
    try {
      final response = await http.head(
        Uri.parse('https://www.google.com'),
      ).timeout(const Duration(seconds: 3));
      
      final isOnline = response.statusCode == 200 || response.statusCode == 301 || response.statusCode == 302;
      debugPrint('✅ [Network] Connectivity check: ${isOnline ? "ONLINE" : "OFFLINE"} (status: ${response.statusCode})');
      if (mounted) {
        setState(() {
          _isOnline = isOnline;
        });
      }
    } catch (e) {
      // Network error - offline
      debugPrint('❌ [Network] Connectivity check failed: $e');
      if (mounted) {
        setState(() {
          _isOnline = false;
        });
      }
    }
  }

  /// Start periodic connectivity monitoring (every 30 seconds)
  void _startConnectivityMonitoring() {
    _connectivityTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      _checkConnectivity();
    });
  }

  Future<void> _initializeLocation() async {
    debugPrint('🔵 [GPS] Initializing location services...');
    
    // Check if location services are enabled
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    debugPrint('🔵 [GPS] Location services enabled: $serviceEnabled');
    if (!serviceEnabled) {
      debugPrint('❌ [GPS] Location services are disabled');
      setState(() {
        _locationError = 'Location Services Off';
        _gpsAccuracy = 'N/A';
      });
      return;
    }

    // Check location permission
    LocationPermission permission = await Geolocator.checkPermission();
    debugPrint('🔵 [GPS] Current permission: $permission');
    if (permission == LocationPermission.denied) {
      debugPrint('🔵 [GPS] Requesting location permission...');
      permission = await Geolocator.requestPermission();
      debugPrint('🔵 [GPS] Permission result: $permission');
      if (permission == LocationPermission.denied) {
        debugPrint('❌ [GPS] Location permission denied');
        setState(() {
          _locationError = 'Permission Denied';
          _gpsAccuracy = 'N/A';
        });
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
      debugPrint('❌ [GPS] Location permission denied forever');
      setState(() {
        _locationError = 'Permission Denied Forever';
        _gpsAccuracy = 'N/A';
      });
      // Optionally open app settings
      // await openAppSettings();
      return;
    }

    // Load last known position from cache
    try {
      debugPrint('🔵 [GPS] Loading last known position...');
      final cachedPosition = await Geolocator.getLastKnownPosition();
      if (cachedPosition != null && mounted) {
        debugPrint('✅ [GPS] Cached position found: lat=${cachedPosition.latitude}, lon=${cachedPosition.longitude}, accuracy=${cachedPosition.accuracy}m');
        _lastKnownPosition = cachedPosition;
        _updateLocationDisplay(cachedPosition);
      } else {
        debugPrint('🔵 [GPS] No cached position available');
      }
    } catch (e) {
      debugPrint('⚠️ [GPS] Error loading cached position: $e');
    }

    // Start location stream with battery-conscious settings
    debugPrint('🔵 [GPS] Starting location stream...');
    _startLocationStream();
    debugPrint('✅ [GPS] Location initialization complete');
  }

  void _startLocationStream() {
    // Battery-conscious location settings:
    // - distanceFilter: 10 meters (only update when moved 10m)
    // - accuracy: LocationAccuracy.medium (good balance of accuracy and battery)
    // - timeLimit: none (continuous tracking)
    final locationSettings = LocationSettings(
      accuracy: LocationAccuracy.medium, // Medium accuracy for battery efficiency
      distanceFilter: 10, // Update only when moved 10 meters
      // Optional: timeLimit for periodic updates
    );

    debugPrint('🔵 [GPS] Setting up position stream with settings: accuracy=medium, distanceFilter=10m');
    _positionStream = Geolocator.getPositionStream(locationSettings: locationSettings)
        .listen(
      (Position position) {
        debugPrint('📍 [GPS] Position update: lat=${position.latitude.toStringAsFixed(6)}, lon=${position.longitude.toStringAsFixed(6)}, accuracy=${position.accuracy.toStringAsFixed(1)}m');
        if (mounted) {
          _lastKnownPosition = position; // Cache last known position
          _updateLocationDisplay(position);
          _detectCourse(position); // Placeholder for course detection
        }
      },
      onError: (error) {
        debugPrint('❌ [GPS] Position stream error: $error');
        if (mounted) {
          setState(() {
            _locationError = error.toString();
            _gpsAccuracy = 'Error';
          });
        }
      },
    );

    setState(() {
      _locationError = null;
    });
    debugPrint('✅ [GPS] Position stream started');
  }

  void _updateLocationDisplay(Position position) {
    // Format accuracy: if accuracy is available, show it; otherwise show "Unknown"
    String accuracyText;
    if (position.accuracy > 0) {
      final accuracyMeters = position.accuracy.round();
      accuracyText = '±${accuracyMeters}m';
    } else {
      accuracyText = 'Unknown';
    }

    setState(() {
      _gpsAccuracy = accuracyText;
      _locationError = null;
    });
  }

  /// Course detection based on location
  Future<void> _detectCourse(Position position) async {
    // Don't detect if already detecting or if accuracy is too poor
    if (_isDetectingCourse || position.accuracy > 100) {
      if (position.accuracy > 100) {
        debugPrint('⚠️ [Course] Skipping detection: GPS accuracy too poor (${position.accuracy.toStringAsFixed(1)}m)');
      }
      return;
    }

    // Check if cached course is still valid
    final isCachedValid = await _courseService.isCachedCourseValid(position);
    if (isCachedValid && _activeCourse != null) {
      debugPrint('✅ [Course] Using cached course: ${_activeCourse!.name}');
      return; // Already have valid cached course
    }

    debugPrint('🔵 [Course] Starting course detection at lat=${position.latitude.toStringAsFixed(6)}, lon=${position.longitude.toStringAsFixed(6)}');
    setState(() {
      _isDetectingCourse = true;
    });

    try {
      // Try to find nearest course
      final course = await _courseService.findNearestCourse(
        position,
        online: _isOnline,
        maxDistanceMeters: 5000, // 5km max
      );

      if (course != null && mounted) {
        debugPrint('✅ [Course] Course detected: ${course.name} (${course.holes.length} holes)');
        // Cache the course locally
        await _courseService.cacheActiveCourse(course);

        setState(() {
          _activeCourse = course;
          _courseName = course.name;
          _isDetectingCourse = false;
        });
      } else if (mounted) {
        debugPrint('⚠️ [Course] No course found within 5km');
        // No course found nearby
        setState(() {
          _courseName = 'No Course Found';
          _isDetectingCourse = false;
        });
      }
    } catch (e) {
      debugPrint('❌ [Course] Error detecting course: $e');
      if (mounted) {
        setState(() {
          _courseName = 'Detection Error';
          _isDetectingCourse = false;
        });
      }
    }
  }

  /// Get yardages for current position (if course is active)
  Future<String?> getYardages(Position position, {int? holeNumber}) async {
    if (_activeCourse == null) return null;

    // Calculate distance to green
    // For now, use a simple calculation - in real app, would use hole-specific green coordinates
    final greenTarget = holeNumber != null 
        ? _activeCourse!.getGreenTarget(holeNumber)
        : _activeCourse!.holes.first.greenTarget;

    if (greenTarget == null) return null;

    // Return yardages for front, middle, and back of green
    // In real implementation, would calculate actual distance from current position to green coordinates
    return 'Front ${greenTarget.front.round()} • Middle ${greenTarget.middle.round()} • Back ${greenTarget.back.round()}';
  }

  Future<void> _initializePorcupine() async {
    if (_isInitializing) {
      debugPrint('⚠️ [Porcupine] Already initializing, skipping...');
      return;
    }
    
    debugPrint('🔵 [Porcupine] Initializing wake word detection...');
    
    // Check for empty access key
    if (picovoiceAccessKey.isEmpty) {
      debugPrint('❌ [Porcupine] ERROR: PICOVOICE_ACCESS_KEY is missing!');
      setState(() {
        _isInitializing = false;
        _state = CaddieState.error;
        _errorMessage = 'PICOVOICE_ACCESS_KEY is missing. Please provide it via --dart-define.';
      });
      return;
    }
    
    debugPrint('✅ [Porcupine] Access key found (length: ${picovoiceAccessKey.length})');
    debugPrint('🔵 [Porcupine] Loading keyword model: assets/heycaddy_ios.ppn');
    
    setState(() {
      _isInitializing = true;
      _state = CaddieState.off;
    });

    try {
      debugPrint('🔵 [Porcupine] Creating PorcupineManager...');
      _porcupineManager = await PorcupineManager.fromKeywordPaths(
        picovoiceAccessKey,
        ["assets/heycaddy_ios.ppn"],
        _onWakeWordDetected,
        sensitivities: [0.65],
        errorCallback: _onPorcupineError,
      );
      
      debugPrint('✅ [Porcupine] PorcupineManager created successfully');
      setState(() {
        _isInitializing = false;
        _state = CaddieState.off;
        _errorMessage = null;
      });
      debugPrint('✅ [Porcupine] Initialization complete. Ready to start listening.');
    } on PorcupineException catch (e) {
      debugPrint('❌ [Porcupine] PorcupineException: ${e.message}');
      setState(() {
        _isInitializing = false;
        _state = CaddieState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      debugPrint('❌ [Porcupine] Unexpected error: $e');
      setState(() {
        _isInitializing = false;
        _state = CaddieState.error;
        _errorMessage = e.toString();
      });
    }
  }

  void _onWakeWordDetected(int keywordIndex) {
    debugPrint('🎯 [WakeWord] WAKE WORD DETECTED! (keywordIndex: $keywordIndex)');
    if (!mounted) {
      debugPrint('⚠️ [WakeWord] Widget not mounted, ignoring wake word');
      return;
    }
    
    setState(() {
      _state = CaddieState.wakeDetected;
      _wakeDetectedBoost = true;
    });
    debugPrint('✅ [WakeWord] State updated to: wakeDetected');

    // Trigger haptic feedback
    debugPrint('🔵 [WakeWord] Triggering haptic feedback');
    HapticFeedback.lightImpact();

    // Trigger stronger pulse for ~1 second
    _pulseController.animateTo(
      1.2,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 800), () {
        if (mounted && _wakeDetectedBoost) {
          setState(() {
            _wakeDetectedBoost = false;
          });
          if (_state == CaddieState.listening) {
            // Resume pulsing animation if still listening
            _pulseController.repeat(reverse: true);
          } else {
            _pulseController.animateTo(
              1.0,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeIn,
            );
          }
        }
      });
    });

    // Start listening for voice command
    debugPrint('🔵 [WakeWord] Starting command listening...');
    _startListeningForCommand();
  }

  /// Start listening for voice command after wake word
  Future<void> _startListeningForCommand() async {
    if (_isListeningForCommand || _isSpeaking) {
      debugPrint('⚠️ [STT] Already listening or speaking, skipping...');
      return;
    }

    debugPrint('🔵 [STT] Initializing speech recognition...');
    final available = await _speech.initialize();
    debugPrint('🔵 [STT] Speech recognition available: $available');
    if (!available) {
      debugPrint('❌ [STT] Speech recognition not available, using default response');
      // Speech recognition not available, use default response
      _handleDefaultResponse();
      return;
    }

    setState(() {
      _isListeningForCommand = true;
    });
    debugPrint('✅ [STT] Starting to listen for command (3 second timeout)...');

    // Listen for command (3 second timeout)
    _speech.listen(
      onResult: (result) {
        debugPrint('🔵 [STT] Speech result: "${result.recognizedWords}" (final: ${result.finalResult})');
        if (result.finalResult) {
          _processCommand(result.recognizedWords);
        }
      },
      listenFor: const Duration(seconds: 3),
      pauseFor: const Duration(seconds: 1),
      listenOptions: stt.SpeechListenOptions(
        cancelOnError: true,
        partialResults: false,
      ),
    );

    // Timeout fallback
    Future.delayed(const Duration(seconds: 4), () {
      if (_isListeningForCommand && mounted) {
        debugPrint('⏱️ [STT] Command listening timeout, stopping...');
        _speech.stop();
        _handleDefaultResponse();
      }
    });
  }

  /// Process the recognized voice command
  Future<void> _processCommand(String command) async {
    debugPrint('🔵 [Command] Processing command: "$command"');
    if (!mounted) {
      debugPrint('⚠️ [Command] Widget not mounted, ignoring command');
      return;
    }

    setState(() {
      _isListeningForCommand = false;
    });

    _speech.stop();
    debugPrint('✅ [STT] Stopped listening');

    // Classify the intent
    final parsed = IntentClassifier.classify(command);
    debugPrint('🔵 [Command] Classified intent: ${parsed.intent}, parameters: ${parsed.parameters}');

    // Ignore non-golf commands
    if (parsed.intent == CommandIntent.unknown) {
      debugPrint('⚠️ [Command] Unknown intent, ignoring');
      _speak('I didn\'t understand that command.');
      return;
    }

    // Handle based on intent
    String response = '';
    
    switch (parsed.intent) {
      case CommandIntent.yardage:
        debugPrint('🔵 [Command] Handling yardage command...');
        response = await _handleYardageCommand(parsed.parameters);
        break;
      case CommandIntent.clubSuggestion:
        debugPrint('🔵 [Command] Handling club suggestion command...');
        response = await _handleClubCommand(parsed.parameters);
        break;
      case CommandIntent.weather:
        debugPrint('🔵 [Command] Handling weather command...');
        response = await _handleWeatherCommand();
        break;
      case CommandIntent.scorecard:
        debugPrint('🔵 [Command] Handling scorecard command...');
        response = await _handleScorecardCommand(parsed.parameters);
        break;
      case CommandIntent.repeat:
        debugPrint('🔵 [Command] Handling repeat command...');
        response = await _handleRepeatCommand();
        break;
      case CommandIntent.volume:
        debugPrint('🔵 [Command] Handling volume command...');
        response = await _handleVolumeCommand(parsed.parameters);
        break;
      case CommandIntent.unknown:
        _handleDefaultResponse();
        return;
    }

    debugPrint('✅ [Command] Response: "$response"');
    if (response.isNotEmpty) {
      _speak(response);
      setState(() {
        _lastResponse = response;
      });
    }
  }

  /// Handle yardage command
  Future<String> _handleYardageCommand(Map<String, dynamic> params) async {
    if (_activeCourse == null || _lastKnownPosition == null) {
      return 'No course detected. Please wait for GPS to locate a course.';
    }

    final yardages = await getYardages(_lastKnownPosition!);
    if (yardages == null) {
      return 'Unable to calculate yardages.';
    }

    final target = params['target'] as String?;
    
    // Format based on target preference
    if (target == 'front' && _activeCourse != null) {
      final greenTarget = _activeCourse!.holes.first.greenTarget;
      return 'Front ${greenTarget.front.round()} yards.';
    } else if (target == 'back' && _activeCourse != null) {
      final greenTarget = _activeCourse!.holes.first.greenTarget;
      return 'Back ${greenTarget.back.round()} yards.';
    } else if (target == 'middle' || target == 'pin') {
      final greenTarget = _activeCourse!.holes.first.greenTarget;
      return 'Middle ${greenTarget.middle.round()} yards.';
    } else {
      // Return all yardages
      return _formatYardageResponse(yardages);
    }
  }

  /// Format yardage response for TTS
  String _formatYardageResponse(String yardages) {
    // Convert "Front 142 • Middle 155 • Back 168" to "Front 142, middle 155, back 168."
    return '${yardages.replaceAll(' • ', ', ').toLowerCase()}.';
  }

  /// Handle club suggestion command
  Future<String> _handleClubCommand(Map<String, dynamic> params) async {
    int? distance = params['distance'] as int?;
    
    // If no distance specified, try to get from current position
    if (distance == null && _activeCourse != null && _lastKnownPosition != null) {
      final greenTarget = _activeCourse!.holes.first.greenTarget;
      distance = greenTarget.middle.round();
    }

    if (distance == null) {
      return 'Please specify a distance, or wait for course detection.';
    }

    return ClubSuggestionService.formatResponse(distance);
  }

  /// Handle weather command
  Future<String> _handleWeatherCommand() async {
    if (_lastKnownPosition == null) {
      return 'Unable to get weather. GPS location not available.';
    }

    final weather = await _weatherService.getWeather(
      _lastKnownPosition!,
      online: _isOnline,
    );

    return weather.formatResponse(isOffline: !_isOnline);
  }

  /// Handle scorecard command (e.g., "Add birdie on hole 5")
  Future<String> _handleScorecardCommand(Map<String, dynamic> params) async {
    final holeNumber = params['holeNumber'] as int?;
    final scoreType = params['scoreType'] as String?;
    final score = params['score'] as int?;

    if (holeNumber == null) {
      return 'Which hole? Please say the hole number.';
    }

    // If score type is provided, calculate score from par
    int? actualScore = score;
    if (actualScore == null && scoreType != null && _activeCourse != null) {
      // Find the hole's par
      try {
        final hole = _activeCourse!.holes.firstWhere((h) => h.number == holeNumber);
        final par = hole.par.toInt(); // Convert double to int
        
        // Calculate score from score type
        switch (scoreType.toLowerCase()) {
          case 'double eagle':
          case 'albatross':
            actualScore = par - 3;
            break;
          case 'eagle':
            actualScore = par - 2;
            break;
          case 'birdie':
            actualScore = par - 1;
            break;
          case 'par':
            actualScore = par;
            break;
          case 'bogey':
            actualScore = par + 1;
            break;
          case 'double bogey':
            actualScore = par + 2;
            break;
          case 'triple bogey':
            actualScore = par + 3;
            break;
          default:
            return 'I didn\'t understand that score type.';
        }
      } catch (e) {
        return 'Hole $holeNumber not found on this course.';
      }
    }

    if (actualScore == null) {
      return 'What was your score on hole $holeNumber?';
    }

    // Add score to scorecard
    _scorecard.addScore(holeNumber, actualScore, scoreType: scoreType);
    await _scorecard.save();

    // Format response
    final scoreTypeText = scoreType ?? '$actualScore strokes';
    final totalScore = _scorecard.totalScore;
    final holesPlayed = _scorecard.holesPlayed;

    return 'Added $scoreTypeText on hole $holeNumber. Total: $totalScore after $holesPlayed holes.';
  }

  /// Handle repeat command
  Future<String> _handleRepeatCommand() async {
    if (_lastSpokenText == null || _lastSpokenText!.isEmpty) {
      return 'Nothing to repeat.';
    }
    return _lastSpokenText!;
  }

  /// Handle volume command
  Future<String> _handleVolumeCommand(Map<String, dynamic> params) async {
    final action = params['action'] as String?;

    if (action == 'increase') {
      _currentVolume = (_currentVolume + 0.2).clamp(0.0, 1.0);
      await _tts.setVolume(_currentVolume);
      return 'Volume increased.';
    } else if (action == 'decrease') {
      _currentVolume = (_currentVolume - 0.2).clamp(0.0, 1.0);
      await _tts.setVolume(_currentVolume);
      return 'Volume decreased.';
    }

    return 'Volume adjusted.';
  }

  /// Handle default response when no command recognized
  void _handleDefaultResponse() {
    debugPrint('🔵 [Default] Handling default response...');
    if (_lastKnownPosition != null) {
      debugPrint('🔵 [Default] Getting yardages for last known position...');
      getYardages(_lastKnownPosition!).then((yardages) {
        if (yardages != null && mounted) {
          final response = _formatYardageResponse(yardages);
          debugPrint('✅ [Default] Yardages: $yardages');
          _speak(response);
          setState(() {
            _lastResponse = response;
          });
        } else {
          debugPrint('⚠️ [Default] No yardages available');
        }
      });
    } else {
      debugPrint('⚠️ [Default] No position available, using default message');
      _speak('Ready. What can I help you with?');
    }
  }

  /// Speak text using TTS
  Future<void> _speak(String text) async {
    debugPrint('🔵 [TTS] Speaking: "$text"');
    if (_isSpeaking) {
      debugPrint('⚠️ [TTS] Already speaking, stopping current speech...');
      await _tts.stop();
    }

    setState(() {
      _isSpeaking = true;
      _lastSpokenText = text; // Store for repeat command
    });

    try {
      await _tts.speak(text);
      debugPrint('✅ [TTS] Speech started');
    } catch (e) {
      debugPrint('❌ [TTS] Error speaking: $e');
      setState(() {
        _isSpeaking = false;
      });
    }
  }

  void _onPorcupineError(PorcupineException error) {
    debugPrint('❌ [Porcupine] ERROR: ${error.message}');
    if (!mounted) return;
    
    setState(() {
      _state = CaddieState.error;
      _errorMessage = error.message;
    });
  }

  Future<void> _toggleListening() async {
    debugPrint('🔵 [Toggle] Orb tapped, current state: $_state');
    if (_state == CaddieState.listening) {
      debugPrint('🔵 [Toggle] Stopping listening...');
      await _stopListening();
    } else if (_state == CaddieState.off) {
      debugPrint('🔵 [Toggle] Starting listening...');
      await _startListening();
    } else {
      debugPrint('⚠️ [Toggle] Cannot toggle from state: $_state');
    }
  }

  Future<void> _startListening() async {
    debugPrint('🔵 [Porcupine] Starting wake word listening...');
    // Guard: prevent double-start
    if (_isStarting || _state == CaddieState.listening || _porcupineManager == null) {
      debugPrint('⚠️ [Porcupine] Cannot start: isStarting=$_isStarting, state=$_state, manager=${_porcupineManager != null}');
      return;
    }
    
    setState(() {
      _isStarting = true;
    });

    try {
      debugPrint('🔵 [Porcupine] Calling manager.start()...');
      await _porcupineManager!.start();
      debugPrint('✅ [Porcupine] Manager started successfully');
      
      setState(() {
        _isStarting = false;
        _state = CaddieState.listening;
        _errorMessage = null;
      });
      debugPrint('✅ [Porcupine] State updated to: listening');

      // Start pulsing animation
      _pulseController.value = 0.8;
      _pulseController.repeat(reverse: true);
      debugPrint('✅ [Porcupine] Pulse animation started');
    } on PorcupineException catch (e) {
      debugPrint('❌ [Porcupine] PorcupineException while starting: ${e.message}');
      setState(() {
        _isStarting = false;
        _state = CaddieState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      debugPrint('❌ [Porcupine] Unexpected error while starting: $e');
      setState(() {
        _isStarting = false;
        _state = CaddieState.error;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _stopListening() async {
    debugPrint('🔵 [Porcupine] Stopping wake word listening...');
    // Guard: prevent double-stop
    if (_isStopping || _state != CaddieState.listening || _porcupineManager == null) {
      debugPrint('⚠️ [Porcupine] Cannot stop: isStopping=$_isStopping, state=$_state, manager=${_porcupineManager != null}');
      return;
    }
    
    setState(() {
      _isStopping = true;
    });

    try {
      debugPrint('🔵 [Porcupine] Calling manager.stop()...');
      await _porcupineManager!.stop();
      debugPrint('✅ [Porcupine] Manager stopped successfully');
      
      setState(() {
        _isStopping = false;
        _state = CaddieState.off;
        _errorMessage = null;
      });
      debugPrint('✅ [Porcupine] State updated to: off');

      // Stop pulsing animation
      _pulseController.stop();
      _pulseController.animateTo(1.0);
      debugPrint('✅ [Porcupine] Pulse animation stopped');
    } on PorcupineException catch (e) {
      debugPrint('❌ [Porcupine] PorcupineException while stopping: ${e.message}');
      setState(() {
        _isStopping = false;
        _state = CaddieState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      debugPrint('❌ [Porcupine] Unexpected error while stopping: $e');
      setState(() {
        _isStopping = false;
        _state = CaddieState.error;
        _errorMessage = e.toString();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    debugPrint('🔵 [Lifecycle] App lifecycle changed: $state');
    
    // Stop listening when app goes to background or becomes inactive
    if (state == AppLifecycleState.paused || 
        state == AppLifecycleState.inactive) {
      debugPrint('🔵 [Lifecycle] App going to background/inactive, stopping listening...');
      if (_state == CaddieState.listening) {
        _stopListening();
      }
      // Pause location stream to save battery
      _positionStream?.pause();
      debugPrint('✅ [Lifecycle] Location stream paused');
    } else if (state == AppLifecycleState.resumed) {
      debugPrint('🔵 [Lifecycle] App resumed, resuming services...');
      // Resume location stream when app comes back to foreground
      _positionStream?.resume();
      debugPrint('✅ [Lifecycle] Location stream resumed');
      // Re-check location services status
      _checkLocationServices();
    }
  }

  Future<void> _checkLocationServices() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled && mounted) {
      setState(() {
        _locationError = 'Location Services Off';
        _gpsAccuracy = 'N/A';
      });
      _positionStream?.cancel();
    }
  }

  @override
  void dispose() {
    debugPrint('🔵 [Dispose] Cleaning up resources...');
    WidgetsBinding.instance.removeObserver(this);
    
    // Stop location stream
    _positionStream?.cancel();
    debugPrint('✅ [Dispose] Location stream cancelled');
    
    // Stop connectivity monitoring
    _connectivityTimer?.cancel();
    debugPrint('✅ [Dispose] Connectivity timer cancelled');
    
    // Stop speech recognition
    _speech.stop();
    _speech.cancel();
    debugPrint('✅ [Dispose] Speech recognition stopped');
    
    // Stop TTS
    _tts.stop();
    debugPrint('✅ [Dispose] TTS stopped');
    
    // Stop listening if active
    if (_state == CaddieState.listening) {
      debugPrint('🔵 [Dispose] Stopping Porcupine manager...');
      _porcupineManager?.stop();
    }
    
    // Clean up Porcupine manager
    _porcupineManager?.delete();
    debugPrint('✅ [Dispose] Porcupine manager deleted');
    
    _pulseController.dispose();
    debugPrint('✅ [Dispose] Animation controller disposed');
    super.dispose();
    debugPrint('✅ [Dispose] Cleanup complete');
  }

  // Status chip widget
  Widget _buildStatusChip({
    required String label,
    required String value,
    Color? valueColor,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.grey[900]?.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.grey[800]!,
          width: 0.5,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: 10,
              color: Colors.grey[400],
            ),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              color: Colors.grey[500],
              fontSize: 10,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            value,
            style: TextStyle(
              color: valueColor ?? Colors.grey[300],
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isListening = _state == CaddieState.listening;
    
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // Top: Status chips (small, glanceable)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  _buildStatusChip(
                    label: 'Course:',
                    value: _courseName,
                    valueColor: _courseName == 'Searching...' 
                        ? Colors.amber[300] 
                        : Colors.green[300],
                    icon: Icons.golf_course,
                  ),
                  _buildStatusChip(
                    label: 'GPS:',
                    value: _gpsAccuracy,
                    valueColor: _locationError != null 
                        ? Colors.red[300] 
                        : (_gpsAccuracy == '--' ? Colors.amber[300] : Colors.green[300]),
                    icon: _locationError != null ? Icons.location_off : Icons.location_on,
                  ),
                  _buildStatusChip(
                    label: 'Network:',
                    value: _isOnline ? 'Online' : 'Offline',
                    valueColor: _isOnline ? Colors.green[300] : Colors.red[300],
                    icon: _isOnline ? Icons.wifi : Icons.wifi_off,
                  ),
                  if (_batteryMode)
                    _buildStatusChip(
                      label: 'Battery',
                      value: 'Mode',
                      valueColor: Colors.orange[300],
                      icon: Icons.battery_saver,
                    ),
                ],
              ),
            ),

            // Center: Large glowing orb (70% focus) - 3D Golf Ball Effect
            Expanded(
              child: Center(
                child: GestureDetector(
                  onTap: _toggleListening,
                  child: AnimatedBuilder(
                    animation: _pulseController,
                    builder: (context, child) {
                      final scale = _wakeDetectedBoost 
                          ? 1.2 
                          : _pulseController.value;
                      final glowIntensity = isListening 
                          ? 0.9 
                          : (_wakeDetectedBoost ? 1.0 : 0.4);
                      final glowSpread = isListening 
                          ? 50.0 * _pulseController.value 
                          : (_wakeDetectedBoost ? 70.0 : 20.0);
                      
                      final baseColor = isListening 
                          ? Colors.green 
                          : (_wakeDetectedBoost ? Colors.amber : Colors.grey[800]!);
                      
                      return Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 200,
                          height: 200,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              center: const Alignment(-0.3, -0.3),
                              radius: 1.2,
                              colors: [
                                baseColor.withValues(alpha: 1.0),
                                baseColor.withValues(alpha: 0.9),
                                baseColor.withValues(alpha: 0.7),
                                baseColor.withValues(alpha: 0.5),
                              ],
                              stops: const [0.0, 0.3, 0.6, 1.0],
                            ),
                            boxShadow: [
                              // Outer glow - main glow effect
                              BoxShadow(
                                color: (isListening 
                                    ? Colors.green 
                                    : (_wakeDetectedBoost ? Colors.amber : Colors.grey[600]!))
                                    .withValues(alpha: glowIntensity),
                                spreadRadius: glowSpread,
                                blurRadius: 60.0,
                              ),
                              // Secondary glow layer for depth
                              BoxShadow(
                                color: (isListening 
                                    ? Colors.greenAccent 
                                    : (_wakeDetectedBoost ? Colors.amberAccent : Colors.grey[500]!))
                                    .withValues(alpha: glowIntensity * 0.6),
                                spreadRadius: glowSpread * 0.7,
                                blurRadius: 40.0,
                              ),
                              // Inner highlight (3D top lighting effect)
                              BoxShadow(
                                color: Colors.white.withValues(alpha: 0.3),
                                spreadRadius: -30,
                                blurRadius: 30,
                                offset: const Offset(-15, -15),
                              ),
                              // Bottom shadow for 3D depth
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.5),
                                spreadRadius: 10,
                                blurRadius: 20,
                                offset: const Offset(0, 15),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              // Golf ball dimple pattern overlay
                              CustomPaint(
                                painter: GolfBallDimplePainter(
                                  color: baseColor.withValues(alpha: 0.3),
                                ),
                                size: const Size(200, 200),
                              ),
                              // Center icon
                              Center(
                                child: Icon(
                                  isListening ? Icons.mic : Icons.mic_none,
                                  color: Colors.white.withValues(alpha: 0.95),
                                  size: 60,
                                  shadows: [
                                    Shadow(
                                      color: Colors.black.withValues(alpha: 0.5),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),

            // Bottom: Last spoken response (minimal)
            if (_lastResponse.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: Text(
                  _lastResponse,
                  style: TextStyle(
                    color: Colors.grey[400],
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              const SizedBox(height: 40), // Spacing when no response
          ],
        ),
      ),
    );
  }
}

// Custom painter for golf ball dimple pattern
class GolfBallDimplePainter extends CustomPainter {
  final Color color;

  GolfBallDimplePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    // Create dimple pattern (concentric circles)
    final dimpleRadius = 3.0;
    final spacing = 12.0;

    // Draw dimples in a hexagonal pattern
    for (int row = -6; row <= 6; row++) {
      final y = center.dy + (row * spacing * 0.866); // Hexagonal spacing
      final rowWidth = math.sqrt(radius * radius - (y - center.dy) * (y - center.dy));
      final cols = (rowWidth / spacing).floor();

      for (int col = -cols; col <= cols; col++) {
        final x = center.dx + (col * spacing) + (row % 2 == 0 ? 0 : spacing / 2);
        final distance = math.sqrt(
          (x - center.dx) * (x - center.dx) + (y - center.dy) * (y - center.dy),
        );

        // Only draw dimples within the circle
        if (distance + dimpleRadius < radius) {
          // Create subtle dimple effect with gradient-like appearance
          final dimplePaint = Paint()
            ..color = color.withValues(alpha: 0.2)
            ..style = PaintingStyle.fill;

          canvas.drawCircle(
            Offset(x, y),
            dimpleRadius,
            dimplePaint,
          );

          // Add highlight on top-left of each dimple for 3D effect
          final highlightPaint = Paint()
            ..color = Colors.white.withValues(alpha: 0.1)
            ..style = PaintingStyle.fill;

          canvas.drawCircle(
            Offset(x - 1, y - 1),
            dimpleRadius * 0.4,
            highlightPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
