package com.rd6260.august

import android.app.NotificationManager
import android.app.RemoteInput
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
import java.io.File

/// Reply or Mark as read on a message's notification (NativePush). The
/// notification goes at once. With August running, the app does it as if
/// from the chat; with August closed, a small engine of its own runs
/// native_push.dart's notifyActionMain (the app's own signed-in client,
/// sealed channel and store), then goes.
class NotifyAction : BroadcastReceiver() {
    companion object {
        const val ACTION = "action"
        const val REPLY = "reply"
        const val READ = "read"

        /// RemoteInput's key for the typed reply.
        const val TEXT = "text"
        private const val TAG = "NotifyAction"
        private const val GIVE_UP_MS = 9_000L
    }

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.getStringExtra(ACTION) ?: return
        val text = if (action == REPLY) {
            RemoteInput.getResultsFromIntent(intent)?.getCharSequence(TEXT)?.toString()?.trim()
        } else {
            null
        }
        if (action == REPLY && text.isNullOrEmpty()) return
        context.getSystemService(NotificationManager::class.java).cancel("messages", 1)
        if (MainActivity.tellApp("action", mapOf("action" to action, "text" to text))) {
            // The app marks them seen; what was shown starts again.
            File(context.filesDir, "notified.json").delete()
            return
        }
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
            MethodChannel(e.dartExecutor.binaryMessenger, "august/notify").setMethodCallHandler { _, result ->
                result.success(null)
                main.post { finish() }
            }
            e.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    "package:august/platform/native_push.dart",
                    "notifyActionMain",
                ),
                listOfNotNull(action, text),
            )
            main.postDelayed({ finish() }, GIVE_UP_MS)
        } catch (e: Throwable) {
            Log.w(TAG, "couldn't $action: $e")
            finish()
        }
    }
}
