package com.rd6260.august

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/// Decline on NativePush's ringing notification. It stops ringing at once.
/// With August running (a screen open or a call's engine kept), the app
/// hangs up as if Decline were tapped in it. With August closed, a small
/// engine of its own runs push.dart's declineCallMain to tell the caller
/// (the app's own signed-in client and sealed channel), then goes.
class CallDecline : BroadcastReceiver() {
    companion object {
        const val CALL_ID = "callId"
        private const val TAG = "CallDecline"

        /// Long enough to start Dart, sign in and post; a broadcast gets
        /// ten seconds.
        private const val GIVE_UP_MS = 9_000L
    }

    override fun onReceive(context: Context, intent: Intent) {
        NativePush.stopRinging(context)
        val callId = intent.getStringExtra(CALL_ID) ?: return
        if (MainActivity.tellCall("decline")) return
        val app = context.applicationContext
        val pending = goAsync()
        var engine: FlutterEngine? = null
        var done = false
        val main = Handler(Looper.getMainLooper())
        fun finish() {
            if (done) return
            done = true
            try {
                engine?.destroy()
            } catch (_: Throwable) {
            }
            pending.finish()
        }
        try {
            val e = FlutterEngine(app)
            engine = e
            MethodChannel(e.dartExecutor.binaryMessenger, "august/decline").setMethodCallHandler { _, result ->
                result.success(null)
                main.post { finish() }
            }
            e.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    "package:august/net/push.dart",
                    "declineCallMain",
                ),
                listOf(callId),
            )
            main.postDelayed({ finish() }, GIVE_UP_MS)
        } catch (e: Throwable) {
            // It rings out on their side.
            Log.w(TAG, "couldn't tell the caller: $e")
            finish()
        }
    }
}
