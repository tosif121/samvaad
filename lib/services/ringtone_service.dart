import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class RingtoneService {
  static final RingtoneService _instance = RingtoneService._internal();
  factory RingtoneService() => _instance;
  RingtoneService._internal() {
    _initMethodCallHandler();
  }

  static const _channel = MethodChannel('com.example.samvaad/ringtone');
  Timer? _fallbackTimer;
  static bool _channelCreated = false;
  VoidCallback? onNativeEndCall;
  VoidCallback? onNativeRejectCall;
  VoidCallback? onNativeAppClosed;
  void Function(String number, String callerName)? onIncomingPushIntent;

  void _initMethodCallHandler() {
    if (!kIsWeb && Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'nativeEndCall') {
          debugPrint('[RingtoneService] Received nativeEndCall from notification');
          onNativeEndCall?.call();
        } else if (call.method == 'nativeRejectCall') {
          debugPrint('[RingtoneService] Received nativeRejectCall from notification');
          onNativeRejectCall?.call();
        } else if (call.method == 'nativeAppClosed') {
          debugPrint('[RingtoneService] Received nativeAppClosed — disconnecting SIP for FCM push');
          onNativeAppClosed?.call();
        } else if (call.method == 'onIncomingPushIntent') {
          final args = call.arguments;
          if (args is Map) {
            final number = (args['number'] ?? '').toString();
            final callerName = (args['callerName'] ?? '').toString();
            debugPrint('[RingtoneService] Received onIncomingPushIntent: $number ($callerName)');
            if (number.isNotEmpty) {
              onIncomingPushIntent?.call(number, callerName);
            }
          }
        }
        return null;
      });
    }
  }

  Future<void> createRingtoneChannel() async {
    if (_channelCreated) return;
    _channelCreated = true;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('createRingtoneChannel');
      } catch (_) {}
    }
  }

  Future<void> startRinging() async {
    await stopRinging();
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('playRingtone');
        return;
      } catch (_) {}
    }
    _fallbackTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    });
  }

  Future<void> bringAppToForeground() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('bringAppToForeground');
      } catch (e) {
        debugPrint('Error bringing app to foreground: $e');
      }
    }
  }

  Future<void> clearNotification() async {
    try {
      final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
      await flutterLocalNotificationsPlugin.cancelAll();
    } catch (_) {}
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('clearNotification');
      } catch (e) {
        debugPrint('Error clearing notification: $e');
      }
    }
  }

  Future<void> clearAllCallNotifications() async {
    await clearNotification();
    await stopCallForeground();
  }

  Future<void> stopRinging() async {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('stopRingtone');
      } catch (_) {}
    }
  }

  Future<void> startOnlineService({String username = 'Agent'}) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('startOnlineService', {'username': username});
      } catch (e) {
        debugPrint('Error starting online foreground service: $e');
      }
    }
  }

  Future<void> startCallForeground({
    String callerName = 'Active Call',
    String callerNumber = '',
  }) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('startCallForeground', {
          'callerName': callerName,
          'callerNumber': callerNumber,
        });
      } catch (e) {
        debugPrint('Error starting CallForegroundService: $e');
      }
    }
  }

  Future<void> endCallForeground() async {
    try {
      final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
      await flutterLocalNotificationsPlugin.cancelAll();
    } catch (_) {}
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('endCallForeground');
      } catch (e) {
        debugPrint('Error ending call foreground service: $e');
      }
    }
  }

  Future<void> stopCallForeground() async {
    await endCallForeground();
  }

  Future<void> stopForegroundService() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('stopForegroundService');
      } catch (e) {
        debugPrint('Error stopping foreground service: $e');
      }
    }
  }

  bool kIsWebPlatform() => kIsWeb;

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
      } catch (e) {
        debugPrint('Error requesting ignore battery optimizations: $e');
      }
    }
  }

  Future<void> cleanupForegroundService() async {
    await stopIncomingCallService();
  }

  /// Stops only the incoming-call heads-up notification & service (IDs 1001/1002)
  /// without killing the persistent [CallForegroundService] online keep-alive.
  Future<void> stopIncomingCallService() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _channel.invokeMethod('stopIncomingCallService');
      } catch (e) {
        debugPrint('Error stopping IncomingCallService: $e');
      }
    }
  }

  /// Consumes and returns any pending incoming push call payload saved on launch.
  Future<Map<String, String>?> consumePendingIncomingCall() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final raw = await _channel.invokeMethod<dynamic>('getPendingIncomingCall');
      if (raw is Map) {
        final number = (raw['number'] ?? '').toString();
        final callerName = (raw['callerName'] ?? '').toString();
        if (number.isNotEmpty) {
          return {'number': number, 'callerName': callerName};
        }
      }
    } catch (e) {
      debugPrint('Error reading pending incoming call: $e');
    }
    return null;
  }

  Future<bool> canUseFullScreenIntent() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<void> openFullScreenIntentSettings() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('openFullScreenIntentSettings');
    } catch (e) {
      debugPrint('Error opening full-screen intent settings: $e');
    }
  }

  Future<bool> isIgnoringBatteryOptimizations() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
          true;
    } catch (_) {
      return true;
    }
  }
}
