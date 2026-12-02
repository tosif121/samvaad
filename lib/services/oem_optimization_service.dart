import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'ringtone_service.dart';

class OemOptimizationService {
  static final OemOptimizationService _instance =
      OemOptimizationService._internal();
  factory OemOptimizationService() => _instance;
  OemOptimizationService._internal();

  static bool _promptedThisSession = false;

  /// Requests standard notification permissions (Android 13+ / iOS).
  Future<bool> requestNotificationPermission() async {
    final status = await Permission.notification.status;
    if (!status.isGranted) {
      final result = await Permission.notification.request();
      return result.isGranted;
    }
    return true;
  }

  /// Requests ignore battery optimization permission.
  Future<bool> requestIgnoreBatteryOptimization() async {
    if (!Platform.isAndroid) return true;
    final status = await Permission.ignoreBatteryOptimizations.status;
    if (!status.isGranted) {
      final result = await Permission.ignoreBatteryOptimizations.request();
      return result.isGranted;
    }
    return true;
  }

  /// Checks whether Android 14+ full-screen intent is permitted for lock-screen calls.
  Future<bool> canUseFullScreenIntent() =>
      RingtoneService().canUseFullScreenIntent();

  /// Opens Android's Full-Screen Notifications permission screen for this app.
  Future<void> openFullScreenIntentSettings() =>
      RingtoneService().openFullScreenIntentSettings();

  /// Requests Display Over Other Apps permission if not granted.
  Future<bool> requestSystemAlertWindow() async {
    if (!Platform.isAndroid) return true;
    if (!await Permission.systemAlertWindow.isGranted) {
      final result = await Permission.systemAlertWindow.request();
      return result.isGranted;
    }
    return true;
  }

  /// Returns a snapshot of all Android background/lock-screen call permissions.
  Future<Map<String, bool>> getBackgroundHealth() async {
    if (!Platform.isAndroid) {
      return {
        'notification': true,
        'fullScreenIntent': true,
        'systemAlertWindow': true,
        'batteryUnrestricted': true,
      };
    }
    final notif = await Permission.notification.isGranted;
    final fsi = await RingtoneService().canUseFullScreenIntent();
    final overlay = await Permission.systemAlertWindow.isGranted;
    final battery = await RingtoneService().isIgnoringBatteryOptimizations();
    return {
      'notification': notif,
      'fullScreenIntent': fsi,
      'systemAlertWindow': overlay,
      'batteryUnrestricted': battery,
    };
  }

  /// Returns the device manufacturer string in lowercase.
  Future<String> getDeviceManufacturer() async {
    if (!Platform.isAndroid) return '';
    try {
      final androidInfo = await DeviceInfoPlugin().androidInfo;
      return androidInfo.manufacturer.toLowerCase();
    } catch (_) {
      return '';
    }
  }

  /// Checks whether autostart / lock-screen guidance should be shown to the user.
  Future<bool> shouldShowOemGuidance() async {
    if (!Platform.isAndroid) return false;
    final prefs = await SharedPreferences.getInstance();
    final alreadyPrompted = prefs.getBool('oem_autostart_prompted_v2') ?? false;
    if (alreadyPrompted) return false;

    final health = await getBackgroundHealth();
    final anyMissing = health.values.any((ok) => !ok);
    if (anyMissing) return true;

    final manufacturer = await getDeviceManufacturer();
    final oemBrands = [
      'xiaomi',
      'redmi',
      'poco',
      'oppo',
      'realme',
      'vivo',
      'iqoo',
      'oneplus',
      'huawei',
      'honor',
      'motorola',
      'samsung',
    ];
    return oemBrands.any((brand) => manufacturer.contains(brand));
  }

  /// Marks that the guidance dialog was shown.
  Future<void> markOemGuidancePrompted() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('oem_autostart_prompted_v2', true);
  }

  /// Opens the device app settings.
  Future<void> openSettings() async {
    await openAppSettings();
  }

  /// Prompts ONCE on first setup for notification / battery / lock-screen
  /// permissions. Subsequent checks can be triggered manually from Settings.
  Future<void> checkAndShowOemGuidanceDialog(BuildContext context) async {
    if (!context.mounted || _promptedThisSession) return;
    _promptedThisSession = true;

    final prefs = await SharedPreferences.getInstance();
    final alreadyPrompted = prefs.getBool('oem_autostart_prompted_v2') ?? false;
    if (alreadyPrompted) return;

    // Mark prompted upfront so OS permission dialogs pausing/resuming the
    // activity never re-trigger this prompt in a loop.
    await markOemGuidancePrompted();

    // 1. Request Notification Permission
    await requestNotificationPermission();

    // 2. Request Battery Optimization Exemption (once)
    if (!(await RingtoneService().isIgnoringBatteryOptimizations())) {
      await requestIgnoreBatteryOptimization();
    }

    // 3. Check if lock-screen / OEM autostart guidance should be shown
    final health = await getBackgroundHealth();
    final needsFullScreen = !(health['fullScreenIntent'] ?? true);
    final anyMissing = health.values.any((ok) => !ok);
    final manufacturer = await getDeviceManufacturer();
    final oemBrands = [
      'xiaomi',
      'redmi',
      'poco',
      'oppo',
      'realme',
      'vivo',
      'iqoo',
      'oneplus',
      'huawei',
      'honor',
      'motorola',
      'samsung',
    ];
    final isOem = oemBrands.any((brand) => manufacturer.contains(brand));

    if (anyMissing || isOem) {
      final brandName = _formatBrandName(manufacturer);
      if (!context.mounted) return;

      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.notifications_active_rounded,
                color: Color(0xFF4299EB),
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Background & Lock-Screen Calls ($brandName)',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'To receive incoming call alerts reliably on $brandName phones when the app is minimized or the screen is locked:',
                style: TextStyle(fontSize: 14, color: Colors.grey.shade800),
              ),
              const SizedBox(height: 14),
              if (needsFullScreen)
                _buildStepItem(
                  '1. Allow "Full-screen notifications" for lock-screen calls.',
                ),
              _buildStepItem(
                '${needsFullScreen ? 2 : 1}. Set Battery Saver to "Unrestricted / No Restrictions".',
              ),
              _buildStepItem(
                '${needsFullScreen ? 3 : 2}. Allow "Display over other apps" & Autostart.',
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Later', style: TextStyle(color: Colors.grey)),
            ),
            if (needsFullScreen)
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4299EB),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () async {
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await openFullScreenIntentSettings();
                },
                child: const Text('Allow Lock-Screen Calls'),
              )
            else
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4299EB),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () async {
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  await openSettings();
                },
                child: const Text('Open Settings'),
              ),
          ],
        ),
      );
    }
  }

  Widget _buildStepItem(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.check_circle_outline_rounded,
            size: 16,
            color: Color(0xFF00C853),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  String _formatBrandName(String manufacturer) {
    if (manufacturer.contains('xiaomi') ||
        manufacturer.contains('redmi') ||
        manufacturer.contains('poco')) {
      return 'Xiaomi / Redmi / POCO';
    } else if (manufacturer.contains('realme') ||
        manufacturer.contains('oppo')) {
      return 'Realme / OPPO';
    } else if (manufacturer.contains('vivo') || manufacturer.contains('iqoo')) {
      return 'Vivo / iQOO';
    } else if (manufacturer.contains('oneplus')) {
      return 'OnePlus';
    } else if (manufacturer.contains('motorola')) {
      return 'Motorola';
    }
    return manufacturer.isNotEmpty
        ? manufacturer[0].toUpperCase() + manufacturer.substring(1)
        : 'Phone';
  }
}
