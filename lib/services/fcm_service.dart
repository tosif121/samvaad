import 'package:flutter/widgets.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'dart:io' show Platform;
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'ringtone_service.dart';
import 'toast_service.dart';
import 'user_data.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint(
    '[FCM_SERVICE] Background message received: ${message.messageId}, data: ${message.data}',
  );

  // On Android, MyFirebaseMessagingService.kt natively starts IncomingCallService
  // (with full-screen lock-screen intent + ringtone channel) and wakes MainActivity.
  // Do NOT open a competing SIP WebSocket in this headless isolate or post a
  // duplicate local notification here.
  if (Platform.isAndroid) {
    return;
  }

  final type = message.data['type'];
  final callerName =
      message.data['callerName'] ?? message.data['title'] ?? 'Incoming Call';
  final callerNumber = message.data['callerNumber'] ?? message.data['body'] ?? '';

  final isVideo = message.data['isVideo'] == 'true' ||
      message.data['mediaType'] == 'video' ||
      type == 'video_call';
  final titleText = isVideo ? 'Incoming Video Call' : callerName;
  final bodyText = callerNumber.isNotEmpty
      ? '${isVideo ? "Video call" : "Call"} from $callerNumber'
      : (isVideo ? 'Incoming video call' : 'Incoming call');

  if (type == 'incomingCall' ||
      type == 'incoming_call' ||
      type == 'call' ||
      type == 'video_call') {
    final flutterLocalNotificationsPlugin = FlutterLocalNotificationsPlugin();
    const iosDetails = DarwinNotificationDetails(presentSound: true);
    const notificationDetails = NotificationDetails(iOS: iosDetails);
    await flutterLocalNotificationsPlugin.show(
      0,
      titleText,
      bodyText,
      notificationDetails,
      payload: jsonEncode(message.data),
    );
  }
}

class FcmService with WidgetsBindingObserver {
  static final FcmService _instance = FcmService._internal();
  factory FcmService() => _instance;
  FcmService._internal();

  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotificationsPlugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<Map<String, String>> _getDeviceInfo() async {
    final DeviceInfoPlugin deviceInfo = DeviceInfoPlugin();
    try {
      if (Platform.isAndroid) {
        final AndroidDeviceInfo androidInfo = await deviceInfo.androidInfo;
        return {
          "deviceId": androidInfo.id,
          "deviceName": "${androidInfo.brand} ${androidInfo.model}",
        };
      } else if (Platform.isIOS) {
        final IosDeviceInfo iosInfo = await deviceInfo.iosInfo;
        return {
          "deviceId": iosInfo.identifierForVendor ?? "unknown_ios_device",
          "deviceName": iosInfo.name,
        };
      }
    } catch (e) {
      debugPrint('[FCM_SERVICE] Error getting device info: $e');
    }
    return {"deviceId": "unknown_device", "deviceName": "Unknown Device"};
  }

  Future<void> sendTokenToBackend([String? token]) async {
    try {
      if (token == null || token.isEmpty) {
        token = await _messaging.getToken();
      }
      if (token == null || token.isEmpty) {
        debugPrint('[FCM_SERVICE] FCM token is null, cannot send to backend.');
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final credsStr = prefs.getString('sip_credentials');
      if (credsStr == null) {
        debugPrint(
          '[FCM_SERVICE] No SIP credentials found, skipping token registration.',
        );
        return;
      }

      final creds = jsonDecode(credsStr);
      // Mirror the webphone: register under `userid` (e.g. demo@surya) so the
      // backend finds the token when it sends a push for an incoming call.
      final username = UserData.userId().isNotEmpty
          ? UserData.userId()
          : UserData.username().isNotEmpty
          ? UserData.username()
          : (creds['extension'] ?? creds['username'] ?? '');

      String adminuser = UserData.adminUser();
      if (adminuser.isEmpty) {
        await UserData.init();
        adminuser = UserData.adminUser();
      }
      if (adminuser.isEmpty) {
        adminuser = "devapp";
      }
      if (username.isEmpty) return;

      final deviceInfo = await _getDeviceInfo();

      final payload = {
        "username": username,
        "adminuser": adminuser,
        "token": token,
        "platform": Platform.isAndroid ? "android" : "ios",
        "deviceId": deviceInfo["deviceId"],
        "deviceName": deviceInfo["deviceName"],
        "appSecret": "samvaad_mobile_secret_123",
      };

      debugPrint(
        '[FCM_SERVICE] Sending payload to backend: ${jsonEncode(payload)}',
      );

      final url = Uri.parse(
        'https://app.samvaad.io/storeFirebaseTokenMobile',
      );
      final response = await http
          .post(
            url,
            headers: {"Content-Type": "application/json"},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        debugPrint(
          '[FCM_SERVICE] Token securely stored in MongoDB! Response: ${response.body}',
        );
      } else {
        debugPrint(
          '[FCM_SERVICE] Failed to store token: ${response.statusCode} - ${response.body}',
        );
        ToastService.show('Failed to register push token');
      }
    } catch (e) {
      debugPrint('[FCM_SERVICE] Error sending token to backend: $e');
      ToastService.show('Failed to register push token');
    }
  }

  Future<void> removeTokenFromBackend() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final credsStr = prefs.getString('sip_credentials');
      if (credsStr == null) return;

      final creds = jsonDecode(credsStr);
      // Mirror the webphone: register under `userid` (e.g. demo@surya).
      final username = UserData.userId().isNotEmpty
          ? UserData.userId()
          : UserData.username().isNotEmpty
          ? UserData.username()
          : (creds['extension'] ?? creds['username'] ?? '');

      String adminuser = UserData.adminUser();
      if (adminuser.isEmpty) {
        await UserData.init();
        adminuser = UserData.adminUser();
      }
      if (adminuser.isEmpty) {
        adminuser = "devapp";
      }
      if (username.isEmpty) return;

      String? token = await _messaging.getToken();
      if (token == null) return;

      final payload = {
        "username": username,
        "adminuser": adminuser,
        "token": token,
        "appSecret": "samvaad_mobile_secret_123",
      };

      final url = Uri.parse(
        'https://app.samvaad.io/removeFirebaseTokenMobile',
      );
      final response = await http
          .post(
            url,
            headers: {"Content-Type": "application/json"},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        debugPrint('[FCM_SERVICE] Token removed from backend successfully!');
      } else {
        debugPrint('[FCM_SERVICE] Failed to remove token: ${response.body}');
        ToastService.show('Failed to remove push token');
      }
    } catch (e) {
      debugPrint('[FCM_SERVICE] Error removing token from backend: $e');
      ToastService.show('Failed to remove push token');
    }
  }

  Future<void> init() async {
    if (_initialized) {
      try {
        final token = await _messaging.getToken();
        if (token != null && token.isNotEmpty) {
          unawaitedTokenSync(token);
        }
      } catch (e) {
        debugPrint('[FCM_SERVICE] Error refreshing FCM token on re-init: $e');
      }
      return;
    }
    _initialized = true;

    WidgetsBinding.instance.addObserver(this);

    // Initialize local notifications
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const DarwinInitializationSettings initializationSettingsIOS =
        DarwinInitializationSettings();
    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          iOS: initializationSettingsIOS,
        );

    await _localNotificationsPlugin.initialize(
      initializationSettings,
      onDidReceiveNotificationResponse: (details) {
        debugPrint('[FCM_SERVICE] Local notification tapped: ${details.payload}');
        RingtoneService().bringAppToForeground();
        _localNotificationsPlugin.cancel(0);
      },
    );

    // Register high priority Android Notification Channel
    const AndroidNotificationChannel channel = AndroidNotificationChannel(
      'incoming_calls_channel',
      'Incoming Calls',
      description: 'Notifications for incoming call alerts',
      importance: Importance.max,
      playSound: true,
    );

    const AndroidNotificationChannel ongoingChannel =
        AndroidNotificationChannel(
      'ongoing_calls_channel',
      'Active Calls',
      description: 'Notifications while a call is active',
      importance: Importance.low,
      playSound: false,
    );

    final androidPlugin = _localNotificationsPlugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.createNotificationChannel(channel);
      await androidPlugin.createNotificationChannel(ongoingChannel);
    }

    // Ensure notification permission is requested if not yet granted
    final NotificationSettings settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
      provisional: false,
    );
    debugPrint(
      '[FCM_SERVICE] Notification permission status: ${settings.authorizationStatus}',
    );

    if (Platform.isAndroid) {
      if (!await Permission.notification.isGranted) {
        await Permission.notification.request();
      }

      // Request microphone & display-over-apps on initial launch
      final prefs = await SharedPreferences.getInstance();
      final hasRequestedAll =
          prefs.getBool('has_requested_all_permissions') ?? false;
      if (!hasRequestedAll) {
        await prefs.setBool('has_requested_all_permissions', true);
        if (!await Permission.microphone.isGranted) {
          await Permission.microphone.request();
        }
        if (!await Permission.systemAlertWindow.isGranted) {
          await Permission.systemAlertWindow.request();
        }
      }
    }

    // Fetch and send FCM token immediately on init
    try {
      String? token = await _messaging.getToken();
      if (token != null) {
        debugPrint('[FCM_SERVICE] FCM Token retrieved: $token');
        unawaitedTokenSync(token);
      }
    } catch (e) {
      debugPrint('[FCM_SERVICE] Error getting FCM token: $e');
    }

    _messaging.onTokenRefresh.listen((newToken) {
      debugPrint('[FCM_SERVICE] FCM Token refreshed: $newToken');
      unawaitedTokenSync(newToken);
    });

    // Foreground messages (app is already open): DialpadScreen handles ringing
    // and IncomingCallScreen once the SIP INVITE or queue call arrives, so do
    // not start an unguarded looping ringtone here that could keep ringing if
    // the caller hangs up before SIP connects or while on Break / On Call.
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      debugPrint(
        '[FCM_SERVICE] Foreground message received: ${message.messageId}, data: ${message.data}',
      );
    });

    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  }

  void unawaitedTokenSync(String token) {
    sendTokenToBackend(token);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Cleanup of incoming call notifications is coordinated by DialpadScreen
    // after consuming any pending push call intent.
  }
}
