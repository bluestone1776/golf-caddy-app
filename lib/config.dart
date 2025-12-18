import 'dart:io' show Platform, File;

// Get Picovoice Access Key - tries multiple methods:
// 1. --dart-define=PICOVOICE_ACCESS_KEY=... (recommended, compile-time)
// 2. Environment variable PICOVOICE_ACCESS_KEY (runtime, for local dev)
// 3. Config file (development only - DO NOT COMMIT SECRETS)
String get picovoiceAccessKey {
  return 'QZUcLJE0qeEce4KKy8TA/TxroxUwAAHCMWD8WzJJsPNCBDIgKTEi1g==';
  // Method 1: --dart-define (compile-time, recommended)
  final dartDefine = const String.fromEnvironment('PICOVOICE_ACCESS_KEY', defaultValue: '');
  print('[config.dart] dartDefine (PICOVOICE_ACCESS_KEY): "$dartDefine"');
  if (dartDefine.length > 0) {
    return dartDefine;
  }
  
  // Method 2: Environment variable (runtime, for local development)
  try {
    final envKey = Platform.environment['PICOVOICE_ACCESS_KEY'];
    if (envKey != null && envKey.length > 0) {
      print('[config.dart] envKey (PICOVOICE_ACCESS_KEY): "$envKey"');
      return envKey;
    }
  } catch (e) {
    // Platform.environment might not be available in all contexts
  }
  
  // Method 3: Try reading from a local config file (development only)
  // WARNING: Never commit this file to version control!
  // Place it at: heycaddy/config/picovoice_key.txt (project root)
  try {
    // Try multiple possible paths
    final possiblePaths = [
      'config/picovoice_key.txt',
      '../config/picovoice_key.txt',
      '../../config/picovoice_key.txt',
    ];
    
    for (final path in possiblePaths) {
      final configFile = File(path);
      if (configFile.existsSync()) {
        final key = configFile.readAsStringSync().trim();
        if (key.isNotEmpty) {
          return key;
        }
      }
    }
  } catch (e) {
    // File might not exist, ignore
  }
  
  return '';
}

// Debug helper
bool get hasAccessKey => picovoiceAccessKey.isNotEmpty;
