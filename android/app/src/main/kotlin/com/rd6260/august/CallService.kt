package com.rd6260.august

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

/// A call going on: a foreground service of the microphone (and camera)
/// type, so Android keeps them running while August is in the background,
/// and its ongoing notification: who, a running clock once connected, a
/// tap back to the call, and Hang up.
class CallService : Service() {
    companion object {
        const val CHANNEL = "calls_ongoing"
        const val ID = 41
        const val HANG_UP = "com.rd6260.august.HANG_UP"

        /// Told when Hang up is tapped (MainActivity passes it to Dart).
        var onHangUp: (() -> Unit)? = null

        fun start(context: Context, name: String, video: Boolean, since: Long?) {
            val intent = Intent(context, CallService::class.java)
                .putExtra("name", name)
                .putExtra("video", video)
                .putExtra("since", since ?: 0L)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, CallService::class.java))
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == HANG_UP) {
            onHangUp?.invoke()
            return START_NOT_STICKY
        }
        val name = intent?.getStringExtra("name") ?: "August"
        val video = intent?.getBooleanExtra("video", false) ?: false
        val since = intent?.getLongExtra("since", 0L) ?: 0L
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Ongoing call", NotificationManager.IMPORTANCE_LOW)
                    .apply { description = "While you're on a call" },
            )
        }
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val hangUp = PendingIntent.getService(
            this,
            1,
            Intent(this, CallService::class.java).setAction(HANG_UP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        builder
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(name)
            .setContentText(if (video) "Video call · tap to go back" else "Voice call · tap to go back")
            .setContentIntent(open)
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_CALL)
            .addAction(Notification.Action.Builder(null, "Hang up", hangUp).build())
        if (since > 0) {
            builder.setWhen(since).setUsesChronometer(true).setShowWhen(true)
        }
        val notification = builder.build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            if (video) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
            try {
                startForeground(ID, notification, type)
            } catch (e: Exception) {
                // Started from the background without the camera allowed:
                // the microphone alone, so the voice at least carries on.
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            }
        } else {
            startForeground(ID, notification)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        }
        super.onDestroy()
    }
}
