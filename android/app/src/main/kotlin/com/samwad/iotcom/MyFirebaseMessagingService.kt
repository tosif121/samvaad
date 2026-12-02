package com.samwad.iotcom

import android.content.Intent
import android.util.Log
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService

class MyFirebaseMessagingService : FlutterFirebaseMessagingService() {

    override fun onMessageReceived(message: RemoteMessage) {
        super.onMessageReceived(message)
        Log.d(TAG, "Message received: ${message.messageId}, data=${message.data}")

        val type = message.data["type"]
        val notificationType = message.data["notification_type"]
        val isCallMessage = type == "incomingCall" ||
            type == "incoming_call" ||
            type == "call" ||
            notificationType == "call" ||
            message.notification != null

        if (isCallMessage) {
            if (MainActivity.isInForeground) {
                Log.d(TAG, "App is in foreground, skipping native handling")
                return
            }
            Log.d(TAG, "App is not in foreground, handling incoming call natively")
            handleIncomingCall(message)
        }
    }

    private fun handleIncomingCall(message: RemoteMessage) {
        val callerName = message.data["callerName"] ?: message.data["title"] ?: "Unknown Caller"
        val callerNumber = message.data["callerNumber"] ?: message.data["body"] ?: ""

        // Start foreground service (shows high-priority full-screen + heads-up notification & wakes lock screen)
        IncomingCallService.start(this, callerName, callerNumber)

        // Also try direct activity start (succeeds when SYSTEM_ALERT_WINDOW is granted or FCM whitelisted)
        try {
            val intent = Intent(this, MainActivity::class.java).apply {
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_REORDER_TO_FRONT
                )
                putExtra("fcm_number", callerNumber)
                putExtra("caller_name", callerName)
            }
            startActivity(intent)
            Log.d(TAG, "Direct activity start from FCM service")
        } catch (e: Exception) {
            Log.d(TAG, "Direct start deferred to foreground service: $e")
        }
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        Log.d(TAG, "New FCM Token: $token")
    }

    companion object {
        private const val TAG = "MyFCMService"
    }
}
