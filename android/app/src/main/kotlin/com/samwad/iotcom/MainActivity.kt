package com.samwad.iotcom

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.util.Log
import android.view.WindowManager
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val CHANNEL = "com.example.samvaad/ringtone"
    private var mediaPlayer: MediaPlayer? = null
    private val ringtoneHandler = Handler(Looper.getMainLooper())
    private val ringtoneTimeoutRunnable = Runnable {
        Log.d(TAG, "Auto-stopping ringtone after 35s safety timeout")
        stopRingtone()
    }

    companion object {
        private const val TAG = "MainActivity"
        var isAlive = false
        var isInForeground = false
        var methodChannel: MethodChannel? = null
        var pendingIncomingCall: Map<String, String>? = null

        fun endCallFromNative() {
            try {
                methodChannel?.invokeMethod("nativeEndCall", null)
            } catch (e: Exception) {
                Log.e(TAG, "Error invoking nativeEndCall: $e")
            }
        }

        fun rejectCallFromNative() {
            try {
                pendingIncomingCall = null
                methodChannel?.invokeMethod("nativeRejectCall", null)
            } catch (e: Exception) {
                Log.e(TAG, "Error invoking nativeRejectCall: $e")
            }
        }

        fun appTaskRemovedFromNative() {
            try {
                methodChannel?.invokeMethod("nativeAppClosed", null)
            } catch (e: Exception) {
                Log.e(TAG, "Error invoking nativeAppClosed: $e")
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)
        isAlive = true
        isInForeground = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
            WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD or
            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON
        )

        // Handle incoming call intent for cold start (app was killed)
        handleIncomingCallIntent(intent, notifyFlutter = false)

    }

    override fun onResume() {
        super.onResume()
        isInForeground = true
        // Clear any incoming/alert notifications as soon as the app opens, while
        // preserving `pendingIncomingCall` in memory for Flutter to consume.
        try {
            IncomingCallService.stop(this)
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.cancel(0)
            manager.cancel(1001)
            manager.cancel(1002)
            manager.cancel(8889)
        } catch (e: Exception) {
            Log.e(TAG, "Error clearing notifications in onResume: $e")
        }
    }

    override fun onPause() {
        super.onPause()
        isInForeground = false
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        io.flutter.plugins.GeneratedPluginRegistrant.registerWith(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startOnlineService" -> {
                    val username = call.argument<String>("username") ?: "Agent"
                    CallForegroundService.startOnline(this@MainActivity, username)
                    result.success(true)
                }
                "startCallForeground" -> {
                    val callerName = call.argument<String>("callerName") ?: "Active Call"
                    val callerNumber = call.argument<String>("callerNumber") ?: ""
                    CallForegroundService.startCall(this@MainActivity, callerName, callerNumber)
                    result.success(true)
                }
                "endCallForeground" -> {
                    CallForegroundService.stop(this@MainActivity)
                    IncomingCallService.stop(this@MainActivity)
                    val manager = getSystemService(android.content.Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    manager.cancelAll()
                    result.success(true)
                }
                "stopCallForeground" -> {
                    CallForegroundService.stop(this@MainActivity)
                    IncomingCallService.stop(this@MainActivity)
                    val manager = getSystemService(android.content.Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    manager.cancelAll()
                    result.success(true)
                }
                "stopForegroundService" -> {
                    CallForegroundService.stop(this@MainActivity)
                    val manager = getSystemService(android.content.Context.NOTIFICATION_SERVICE) as android.app.NotificationManager
                    manager.cancel(2001)
                    result.success(true)
                }
                "requestIgnoreBatteryOptimizations" -> {
                    requestBatteryOptimizationExemption()
                    result.success(true)
                }
                "playRingtone" -> {
                    playDefaultRingtone()
                    result.success(true)
                }
                "stopRingtone" -> {
                    stopRingtone()
                    result.success(true)
                }
                "bringAppToForeground" -> {
                    bringToForeground()
                    result.success(true)
                }
                "clearNotification" -> {
                    IncomingCallService.stop(this@MainActivity)
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    manager.cancel(0)
                    manager.cancel(1001)
                    manager.cancel(1002)
                    manager.cancel(8889)
                    result.success(true)
                }
                "stopIncomingCallService" -> {
                    IncomingCallService.stop(this@MainActivity)
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    manager.cancel(0)
                    manager.cancel(1001)
                    manager.cancel(1002)
                    result.success(true)
                }
                "clearCallNotification" -> {
                    IncomingCallService.stop(this@MainActivity)
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    manager.cancel(0)
                    manager.cancel(1001)
                    manager.cancel(1002)
                    result.success(true)
                }
                "cleanupForeground" -> {
                    IncomingCallService.stop(this@MainActivity)
                    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    manager.cancel(0)
                    manager.cancel(1001)
                    manager.cancel(1002)
                    result.success(true)
                }
                "getPendingIncomingCall" -> {
                    val data = pendingIncomingCall
                    pendingIncomingCall = null
                    result.success(data)
                }
                "canUseFullScreenIntent" -> {
                    result.success(canUseFullScreenIntentCompat())
                }
                "openFullScreenIntentSettings" -> {
                    openFullScreenIntentSettingsCompat()
                    result.success(true)
                }
                "isIgnoringBatteryOptimizations" -> {
                    result.success(isIgnoringBatteryOptimizationsCompat())
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun bringToForeground() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
            WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD or
            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
        )
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        launchIntent?.addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_CLEAR_TOP or
            Intent.FLAG_ACTIVITY_SINGLE_TOP or
            Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
            Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
        )
        try {
            startActivity(launchIntent)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun playDefaultRingtone() {
        stopRingtone()
        try {
            val uri = RingtoneManager.getActualDefaultRingtoneUri(this, RingtoneManager.TYPE_RINGTONE)
            val audioAttributes = android.media.AudioAttributes.Builder()
                .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()

            mediaPlayer = MediaPlayer().apply {
                setAudioAttributes(audioAttributes)
                setDataSource(this@MainActivity, uri)
                isLooping = true
                setVolume(1.0f, 1.0f)
                prepare()
                start()
            }
            ringtoneHandler.postDelayed(ringtoneTimeoutRunnable, 35_000L)
        } catch (e: Exception) {
            e.printStackTrace()
        }
    }

    private fun stopRingtone() {
        ringtoneHandler.removeCallbacks(ringtoneTimeoutRunnable)
        try {
            mediaPlayer?.apply {
                if (isPlaying) stop()
                release()
            }
        } catch (e: Exception) {
            Log.e(TAG, "Error stopping ringtone: $e")
        }
        mediaPlayer = null
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        }
        @Suppress("DEPRECATION")
        window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
            WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD or
            WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
            WindowManager.LayoutParams.FLAG_ALLOW_LOCK_WHILE_SCREEN_ON
        )
        // Handle incoming call intent from notification
        handleIncomingCallIntent(intent, notifyFlutter = true)
    }

    private fun handleIncomingCallIntent(intent: Intent, notifyFlutter: Boolean) {
        val number = intent.getStringExtra("fcm_number")
        val callerName = intent.getStringExtra("caller_name") ?: ""
        if (number != null && number.isNotEmpty()) {
            Log.d(TAG, "Incoming call from notification for: $number ($callerName)")
            val payload = mapOf(
                "number" to number,
                "callerName" to callerName
            )
            pendingIncomingCall = payload
            intent.removeExtra("fcm_number")
            intent.removeExtra("caller_name")
            if (notifyFlutter && methodChannel != null) {
                try {
                    methodChannel?.invokeMethod("onIncomingPushIntent", payload)
                    pendingIncomingCall = null
                } catch (e: Exception) {
                    Log.e(TAG, "Error invoking onIncomingPushIntent: $e")
                }
            }
        }
    }

    private fun canUseFullScreenIntentCompat(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            return manager.canUseFullScreenIntent()
        }
        return true
    }

    private fun openFullScreenIntentSettingsCompat() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val intent = Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                    data = Uri.parse("package:$packageName")
                }
                startActivity(intent)
                return
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open full-screen intent settings: $e")
        }
        try {
            val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(fallback)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to open app details settings: $e")
        }
    }

    private fun isIgnoringBatteryOptimizationsCompat(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
            return powerManager?.isIgnoringBatteryOptimizations(packageName) == true
        }
        return true
    }

    private fun requestBatteryOptimizationExemption() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val powerManager = getSystemService(Context.POWER_SERVICE) as? PowerManager
            if (powerManager != null && !powerManager.isIgnoringBatteryOptimizations(packageName)) {
                try {
                    val intent = Intent(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                        data = android.net.Uri.parse("package:$packageName")
                    }
                    startActivity(intent)
                } catch (e: Exception) {
                    Log.e(TAG, "Failed to request ignore battery optimizations: $e")
                }
            }
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        isAlive = false
        stopRingtone()
    }
}
