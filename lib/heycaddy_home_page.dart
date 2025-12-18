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
  
  // Services
  final WeatherService _weatherService = WeatherService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    // Animation controller for pulsing orb
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
      lowerBound: 0.8,
      upperBound: 1.2,
    );
    
    _initializePorcupine();
    _initializeLocation();
    _loadCachedCourse();
    _initializeTTS();
    _checkConnectivity();
    _startConnectivityMonitoring();
  }

  Future<void> _initializeTTS() async {
    await _tts.setLanguage('en-US');
    await _tts.setSpeechRate(0.5); // Slightly slower for clarity
    await _tts.setVolume(1.0);
    await _tts.setPitch(1.0);
    
    _tts.setCompletionHandler(() {
      if (mounted) {
        setState(() {
          _isSpeaking = false;
        });
      }
    });
  }

  /// Load cached course on startup for quick display
  Future<void> _loadCachedCourse() async {
    final cached = await _courseService.getCachedCourse();
    if (cached != null && mounted) {
      setState(() {
        _activeCourse = cached;
        _courseName = cached.name;
      });
    }
  }

  /// Check connectivity with a simple HTTP HEAD request
  Future<void> _checkConnectivity() async {
    try {
      final response = await http.head(
        Uri.parse('https://www.google.com'),
      ).timeout(const Duration(seconds: 3));
      
      if (mounted) {
        setState(() {
          _isOnline = response.statusCode == 200 || response.statusCode == 301 || response.statusCode == 302;
        });
      }
    } catch (e) {
      // Network error - offline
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
    // Check if location services are enabled
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      setState(() {
        _locationError = 'Location Services Off';
        _gpsAccuracy = 'N/A';
      });
      return;
    }

    // Check location permission
    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        setState(() {
          _locationError = 'Permission Denied';
          _gpsAccuracy = 'N/A';
        });
        return;
      }
    }

    if (permission == LocationPermission.deniedForever) {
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
      final cachedPosition = await Geolocator.getLastKnownPosition();
      if (cachedPosition != null && mounted) {
        _lastKnownPosition = cachedPosition;
        _updateLocationDisplay(cachedPosition);
      }
    } catch (e) {
      // No cached position available
    }

    // Start location stream with battery-conscious settings
    _startLocationStream();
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

    _positionStream = Geolocator.getPositionStream(locationSettings: locationSettings)
        .listen(
      (Position position) {
        if (mounted) {
          _lastKnownPosition = position; // Cache last known position
          _updateLocationDisplay(position);
          _detectCourse(position); // Placeholder for course detection
        }
      },
      onError: (error) {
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
      return;
    }

    // Check if cached course is still valid
    final isCachedValid = await _courseService.isCachedCourseValid(position);
    if (isCachedValid && _activeCourse != null) {
      return; // Already have valid cached course
    }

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
        // Cache the course locally
        await _courseService.cacheActiveCourse(course);

        setState(() {
          _activeCourse = course;
          _courseName = course.name;
          _isDetectingCourse = false;
        });
      } else if (mounted) {
        // No course found nearby
        setState(() {
          _courseName = 'No Course Found';
          _isDetectingCourse = false;
        });
      }
    } catch (e) {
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
    if (_isInitializing) return;
    
    // Check for empty access key
    if (picovoiceAccessKey.isEmpty) {
      setState(() {
        _isInitializing = false;
        _state = CaddieState.error;
        _errorMessage = 'PICOVOICE_ACCESS_KEY is missing. Please provide it via --dart-define.';
      });
      return;
    }
    
    setState(() {
      _isInitializing = true;
      _state = CaddieState.off;
    });

    try {
      _porcupineManager = await PorcupineManager.fromKeywordPaths(
        picovoiceAccessKey,
        ["assets/heycaddy_ios.ppn"],
        _onWakeWordDetected,
        sensitivities: [0.65],
        errorCallback: _onPorcupineError,
      );
      
      setState(() {
        _isInitializing = false;
        _state = CaddieState.off;
        _errorMessage = null;
      });
    } on PorcupineException catch (e) {
      setState(() {
        _isInitializing = false;
        _state = CaddieState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      setState(() {
        _isInitializing = false;
        _state = CaddieState.error;
        _errorMessage = e.toString();
      });
    }
  }

  void _onWakeWordDetected(int keywordIndex) {
    if (!mounted) return;
    
    setState(() {
      _state = CaddieState.wakeDetected;
      _wakeDetectedBoost = true;
    });

    // Trigger haptic feedback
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
    _startListeningForCommand();
  }

  /// Start listening for voice command after wake word
  Future<void> _startListeningForCommand() async {
    if (_isListeningForCommand || _isSpeaking) return;

    final available = await _speech.initialize();
    if (!available) {
      // Speech recognition not available, use default response
      _handleDefaultResponse();
      return;
    }

    setState(() {
      _isListeningForCommand = true;
    });

    // Listen for command (3 second timeout)
    _speech.listen(
      onResult: (result) {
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
        _speech.stop();
        _handleDefaultResponse();
      }
    });
  }

  /// Process the recognized voice command
  Future<void> _processCommand(String command) async {
    if (!mounted) return;

    setState(() {
      _isListeningForCommand = false;
    });

    _speech.stop();

    // Classify the intent
    final parsed = IntentClassifier.classify(command);

    // Ignore non-golf commands
    if (parsed.intent == CommandIntent.unknown) {
      _speak('I didn\'t understand that command.');
      return;
    }

    // Handle based on intent
    String response = '';
    
    switch (parsed.intent) {
      case CommandIntent.yardage:
        response = await _handleYardageCommand(parsed.parameters);
        break;
      case CommandIntent.clubSuggestion:
        response = await _handleClubCommand(parsed.parameters);
        break;
      case CommandIntent.weather:
        response = await _handleWeatherCommand();
        break;
      case CommandIntent.unknown:
        _handleDefaultResponse();
        return;
    }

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

  /// Handle default response when no command recognized
  void _handleDefaultResponse() {
    if (_lastKnownPosition != null) {
      getYardages(_lastKnownPosition!).then((yardages) {
        if (yardages != null && mounted) {
          final response = _formatYardageResponse(yardages);
          _speak(response);
          setState(() {
            _lastResponse = response;
          });
        }
      });
    } else {
      _speak('Ready. What can I help you with?');
    }
  }

  /// Speak text using TTS
  Future<void> _speak(String text) async {
    if (_isSpeaking) {
      await _tts.stop();
    }

    setState(() {
      _isSpeaking = true;
    });

    await _tts.speak(text);
  }

  void _onPorcupineError(PorcupineException error) {
    if (!mounted) return;
    
    setState(() {
      _state = CaddieState.error;
      _errorMessage = error.message;
    });
  }

  Future<void> _toggleListening() async {
    if (_state == CaddieState.listening) {
      await _stopListening();
    } else if (_state == CaddieState.off) {
      await _startListening();
    }
  }

  Future<void> _startListening() async {
    // Guard: prevent double-start
    if (_isStarting || _state == CaddieState.listening || _porcupineManager == null) {
      return;
    }
    
    setState(() {
      _isStarting = true;
    });

    try {
      await _porcupineManager!.start();
      
      setState(() {
        _isStarting = false;
        _state = CaddieState.listening;
        _errorMessage = null;
      });

      // Start pulsing animation
      _pulseController.value = 0.8;
      _pulseController.repeat(reverse: true);
    } on PorcupineException catch (e) {
      setState(() {
        _isStarting = false;
        _state = CaddieState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
      setState(() {
        _isStarting = false;
        _state = CaddieState.error;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _stopListening() async {
    // Guard: prevent double-stop
    if (_isStopping || _state != CaddieState.listening || _porcupineManager == null) {
      return;
    }
    
    setState(() {
      _isStopping = true;
    });

    try {
      await _porcupineManager!.stop();
      
      setState(() {
        _isStopping = false;
        _state = CaddieState.off;
        _errorMessage = null;
      });

      // Stop pulsing animation
      _pulseController.stop();
      _pulseController.animateTo(1.0);
    } on PorcupineException catch (e) {
      setState(() {
        _isStopping = false;
        _state = CaddieState.error;
        _errorMessage = e.message;
      });
    } catch (e) {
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
    
    // Stop listening when app goes to background or becomes inactive
    if (state == AppLifecycleState.paused || 
        state == AppLifecycleState.inactive) {
      if (_state == CaddieState.listening) {
        _stopListening();
      }
      // Pause location stream to save battery
      _positionStream?.pause();
    } else if (state == AppLifecycleState.resumed) {
      // Resume location stream when app comes back to foreground
      _positionStream?.resume();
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
    WidgetsBinding.instance.removeObserver(this);
    
    // Stop location stream
    _positionStream?.cancel();
    
    // Stop connectivity monitoring
    _connectivityTimer?.cancel();
    
    // Stop speech recognition
    _speech.stop();
    _speech.cancel();
    
    // Stop TTS
    _tts.stop();
    
    // Stop listening if active
    if (_state == CaddieState.listening) {
      _porcupineManager?.stop();
    }
    
    // Clean up Porcupine manager
    _porcupineManager?.delete();
    
    _pulseController.dispose();
    super.dispose();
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
