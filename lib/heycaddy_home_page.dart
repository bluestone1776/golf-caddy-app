import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'package:porcupine_flutter/porcupine_manager.dart';
import 'package:porcupine_flutter/porcupine_error.dart';
import 'config.dart';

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

  // Status chip data (placeholders for future implementation)
  String _courseName = 'Searching...';
  final String _gpsAccuracy = '±8m';
  final bool _isOnline = true;
  final bool _batteryMode = false;

  // Last spoken response (placeholder)
  String _lastResponse = '';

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
    _simulateStatusUpdates(); // Placeholder for real status updates
  }

  // Placeholder: Simulate status updates (replace with real GPS/network detection)
  void _simulateStatusUpdates() {
    // Simulate course detection after a delay
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        setState(() {
          _courseName = 'Pebble Beach';
        });
      }
    });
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

    // Simulate response (placeholder - replace with actual voice response)
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() {
          _lastResponse = 'Front 142 • Middle 155 • Back 168';
        });
      }
    });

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
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    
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
                    icon: Icons.location_on,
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
