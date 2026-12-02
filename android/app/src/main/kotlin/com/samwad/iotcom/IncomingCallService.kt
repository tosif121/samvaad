package com.samwad.iotcom

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.util.Log
import android.media.AudioAttributes
import android.media.RingtoneManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat

class IncomingCallService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    private fun cleanNumber(number: String): String {
        var n = number.trim()
        if (n.startsWith("+91")) n = n.substring(3)
        if (n.startsWith("0091")) n = n.substring(4)
        if (n.startsWith("91") && n.length == 12 && n.all { it.isDigit() }) n = n.substring(2)
        if (n.startsWith("+")) n = n.substring(1)
        return n.trim()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_DECLINE_CALL) {
            Log.d(TAG, "User declined call from incoming notification")
            MainActivity.rejectCallFromNative()
            stopSelfAndNotifications()
            return START_NOT_STICKY
        }

        val rawCallerName = intent?.getStringExtra("caller_name") ?: "Unknown Caller"
        val rawCallerNumber = intent?.getStringExtra("fcm_number") ?: ""
        val callerName = cleanNumber(rawCallerName)
        val callerNumber = cleanNumber(rawCallerNumber)

        Log.d(TAG, "IncomingCallService started for $callerName ($callerNumber)")

        // 1. MUST call startForeground() first, within the system's ~5s deadline.
        val fgNotification = createForegroundNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            try {
                startForeground(NOTIFICATION_ID, fgNotification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } catch (e: Exception) {
                Log.e(TAG, "Error starting foreground with DATA_SYNC: $e")
                startForeground(NOTIFICATION_ID, fgNotification)
            }
        } else {
            startForeground(NOTIFICATION_ID, fgNotification)
        }

        // 2. Show high-priority heads-up / full-screen incoming call notification (no action buttons; tapping/FSI opens app)
        showIncomingCallNotification(callerName, callerNumber)

        // 3. Wake device screen if locked and open MainActivity immediately when allowed
        wakeDevice()
        openApp(callerNumber, callerName)

        return START_NOT_STICKY
    }

    private fun stopSelfAndNotifications() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.cancel(CALL_NOTIFICATION_ID)
            notificationManager.cancel(NOTIFICATION_ID)
        } catch (e: Exception) {
            Log.e(TAG, "Error stopping IncomingCallService notifications: $e")
        }
        stopSelf()
    }

    @Suppress("DEPRECATION")
    private fun wakeDevice() {
        try {
            val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
            val wakeLock = powerManager.newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or
                        PowerManager.ACQUIRE_CAUSES_WAKEUP or
                        PowerManager.ON_AFTER_RELEASE,
                "Samwad:CallServiceWakeLock"
            )
            wakeLock.acquire(10000)
            wakeLock.release()
        } catch (e: Exception) {
            Log.e(TAG, "Error waking device: $e")
        }
    }

    private fun createForegroundNotification(): Notification {
        val channelId = "incoming_call_foreground"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                channelId,
                "Call Service",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Required for incoming call handling"
                setShowBadge(false)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
        return NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Samwad")
            .setContentText("Handling incoming call...")
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setOngoing(true)
            .build()
    }

    private fun showIncomingCallNotification(callerName: String, callerNumber: String) {
        val channelId = "incoming_call_channel_v2"
        val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val ringtoneUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val audioAttributes = AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .build()

            val channel = NotificationChannel(
                channelId,
                "Incoming Calls",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Notifications for incoming calls"
                setSound(ringtoneUri, audioAttributes)
                enableVibration(true)
                vibrationPattern = longArrayOf(0, 1000, 1000, 1000, 1000)
                enableLights(true)
                setShowBadge(true)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
            notificationManager.createNotificationChannel(channel)
        }

        val displayNumber = if (callerNumber.isNotEmpty()) callerNumber else callerName
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
            putExtra("fcm_number", displayNumber)
            putExtra("caller_name", callerName)
        }

        val pendingIntent = PendingIntent.getActivity(
            this, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or
                    PendingIntent.FLAG_IMMUTABLE
        )

        val callerDisplay = when {
            callerNumber.isNotEmpty() && callerName.isNotEmpty() && callerName != callerNumber ->
                "$callerName ($callerNumber)"
            callerNumber.isNotEmpty() -> callerNumber
            else -> callerName
        }

        val notification = NotificationCompat.Builder(this, channelId)
            .setSmallIcon(android.R.drawable.sym_call_incoming)
            .setContentTitle("Incoming Call")
            .setContentText("Call from $callerDisplay")
            .setContentIntent(pendingIntent)
            .setSound(ringtoneUri)
            .setAutoCancel(true)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setFullScreenIntent(pendingIntent, true)
            .build()

        notificationManager.notify(CALL_NOTIFICATION_ID, notification)
    }

    @Suppress("DEPRECATION")
    private fun openApp(callerNumber: String, callerName: String) {
        try {
            val intent = Intent(this, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT or
                    Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
                )
                putExtra("fcm_number", callerNumber)
                putExtra("caller_name", callerName)
            }
            startActivity(intent)
            Log.d(TAG, "App launched from foreground service")
        } catch (e: Exception) {
            Log.e(TAG, "Error opening app from service: $e")
        }
    }

    override fun onDestroy() {
        super.onDestroy()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
            val notificationManager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            notificationManager.cancel(1001)
            notificationManager.cancel(NOTIFICATION_ID)
        } catch (e: Exception) {
            Log.e(TAG, "Error cancelling notifications in onDestroy: $e")
        }
        Log.d(TAG, "IncomingCallService destroyed")
    }

    companion object {
        private const val TAG = "IncomingCallService"
        private const val CALL_NOTIFICATION_ID = 1001
        private const val NOTIFICATION_ID = 1002
        const val ACTION_DECLINE_CALL = "com.samwad.iotcom.action.DECLINE_CALL"

        fun start(context: Context, callerName: String, callerNumber: String) {
            try {
                val intent = Intent(context, IncomingCallService::class.java).apply {
                    putExtra("caller_name", callerName)
                    putExtra("fcm_number", callerNumber)
                }
                ContextCompat.startForegroundService(context, intent)
            } catch (e: Exception) {
                Log.e(TAG, "Error starting foreground service: $e")
            }
        }

        fun stop(context: Context) {
            try {
                val notificationManager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                notificationManager.cancel(CALL_NOTIFICATION_ID)
                notificationManager.cancel(NOTIFICATION_ID)
                val intent = Intent(context, IncomingCallService::class.java)
                context.stopService(intent)
                Log.d(TAG, "IncomingCallService stopped and notifications cancelled")
            } catch (e: Exception) {
                Log.e(TAG, "Error stopping IncomingCallService: $e")
            }
        }
    }
}
