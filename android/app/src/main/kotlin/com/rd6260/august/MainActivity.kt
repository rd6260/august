package com.rd6260.august

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.rd6260.august.youtube.YouTubeChannel

class MainActivity : FlutterActivity() {
    companion object {
        /// August's engine, made here rather than by FlutterActivity, so a
        /// call outlives the screen: swiped away or backed out of
        /// mid-call, the engine (and the call in it) runs on, kept alive
        /// by CallService; opened again, the screen joins it.
        private var engine: FlutterEngine? = null

        /// A call is on (CallPlatform's start till its stop).
        private var callOn = false

        /// The screen that's open now, if any.
        private var shown: MainActivity? = null

        /// The app lock is set (SecureWindow.lock): no picture of August in
        /// Recents, and a cover over it while it's away, so coming back
        /// shows the lock screen, never the chat first.
        private var locking = false

        /// The cover's colour: the theme's paper, behind the lock screen.
        private var coverColor = android.graphics.Color.BLACK

        /// "Hide in recent apps" (C36): FLAG_SECURE.
        private var secure = false

        /// August is on screen (resumed): NativePush stays quiet.
        @Volatile
        var visible = false
            private set

        /// The call ended with no screen open: the engine goes too.
        private fun endCall() {
            callOn = false
            if (shown != null) return
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                if (shown == null && !callOn) {
                    engine?.destroy()
                    engine = null
                    callChannel = null
                    pushChannel = null
                }
            }
        }

        /// Accept or Decline on NativePush's ringing notification, or
        /// "ring" (the notification itself, full screen or tapped), as an
        /// extra on the intent that opens August.
        const val CALL_CHOICE = "august.callChoice"
        const val CALL_ID = "august.callId"
        const val CALL_VIDEO = "august.callVideo"

        /// The call channel of the engine running now, if any.
        private var callChannel: MethodChannel? = null

        /// Accept that opened August before Dart was listening, with its
        /// call: Dart takes it as it starts (CallPlatform.launchedFrom) and
        /// opens the call answering.
        private var pendingChoice: Map<String, Any?>? = null

        /// The push channel of the engine running now, if any.
        private var pushChannel: MethodChannel? = null

        /// Tells the running app [method] on the push channel (a
        /// notification's Reply or Mark as read); false when August isn't
        /// running.
        fun tellApp(method: String, args: Any?): Boolean {
            val channel = pushChannel ?: return false
            if (engine == null) return false
            channel.invokeMethod(method, args)
            return true
        }

        /// Tells the running app [choice] ("accept" or "decline") for the
        /// call ringing; false when August isn't running.
        fun tellCall(choice: String): Boolean {
            val channel = callChannel ?: return false
            if (engine == null) return false
            channel.invokeMethod("choice", choice)
            return true
        }
    }

    /// The call channel (CallPlatform in Dart).
    private var calls: MethodChannel? = null

    override fun provideFlutterEngine(context: android.content.Context): FlutterEngine =
        engine ?: FlutterEngine(context.applicationContext).also { engine = it }

    /// Only with no call on: one going on keeps the engine (see [engine]).
    override fun shouldDestroyEngineWithHost(): Boolean = !callOn

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // First, so a crash on the Android side is written down and shown
        // on the next launch.
        CrashFiles.installCrashHandler(this)
        shown = this
        // A call's engine kept running: Dart is listening already.
        val running = engine != null
        super.onCreate(savedInstanceState)
        applyWindow()
        // Opened by sharing photos or videos to August.
        ShareIntake.handle(this, intent)
        callChoice(intent, running)
    }

    /// Opened by a ringing call's notification: over the lock screen at
    /// once (not when Dart gets there), and the call screen opens on it,
    /// ringing ("ring": the notification itself) or answering (Accept,
    /// which stops the ringing). Told now if Dart is running, else Dart
    /// takes it as it starts. Once per tap.
    private fun callChoice(intent: android.content.Intent, running: Boolean) {
        // push.dart's own ringing notification (flutter_local_notifications):
        // its payload is "call:<v|a>:<id>".
        val payload = intent.getStringExtra("payload")
            ?.takeIf { it.startsWith("call:") }
            ?.split(":", limit = 3)
        val action = intent.getStringExtra("actionId")
        // Its Accept: Dart answers (Push.launchedFrom); over the lock
        // screen from now.
        if (payload != null && action == "accept") return overLock(true)
        val choice = intent.getStringExtra(CALL_CHOICE)
            ?: (if (payload != null && action == null) "ring" else null)
            ?: return
        val callId = intent.getStringExtra(CALL_ID) ?: payload?.getOrNull(2)
        val video = if (intent.hasExtra(CALL_VIDEO)) {
            intent.getBooleanExtra(CALL_VIDEO, false)
        } else {
            payload?.getOrNull(1) == "v"
        }
        // Taken: not again if this screen is made anew (turned, say).
        intent.removeExtra(CALL_CHOICE)
        intent.removeExtra(CALL_ID)
        if (payload != null) intent.removeExtra("payload")
        if (choice != "ring") NativePush.stopRinging(this)
        if (choice != "decline") overLock(true)
        if (choice == "ring") {
            val ring = mapOf("id" to callId, "video" to video)
            val channel = callChannel
            if (running && engine != null && channel != null) {
                channel.invokeMethod("ring", ring)
            } else {
                pendingChoice = ring + ("choice" to "ring")
            }
            return
        }
        if (!(running && tellCall(choice))) {
            pendingChoice = mapOf("choice" to choice, "id" to callId, "video" to video)
        }
    }

    /// Over the lock screen, waking it: only while a call rings or goes on.
    private fun overLock(on: Boolean) {
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(on)
            setTurnScreenOn(on)
        } else {
            @Suppress("DEPRECATION")
            val flags = android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (on) window.addFlags(flags) else window.clearFlags(flags)
        }
    }

    /// Over August while it's away with the app lock set: put on as it
    /// leaves the screen, taken off once Dart has drawn what comes back
    /// (the lock screen, or the chat within "Lock after").
    private var cover: android.view.View? = null
    private val uncoverAnyway = Runnable { uncover() }

    /// Recents' picture and FLAG_SECURE, as the lock and "Hide in recent
    /// apps" say. Before Android 13 Recents can only be kept out by
    /// FLAG_SECURE (which blocks screenshots too).
    private fun applyWindow() {
        val modern = android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU
        if (modern) setRecentsScreenshotEnabled(!locking)
        val flag = android.view.WindowManager.LayoutParams.FLAG_SECURE
        if (secure || (locking && !modern)) window.addFlags(flag) else window.clearFlags(flag)
    }

    private fun uncover() {
        window.decorView.removeCallbacks(uncoverAnyway)
        val c = cover ?: return
        cover = null
        (c.parent as? android.view.ViewGroup)?.removeView(c)
    }

    override fun onResume() {
        super.onResume()
        visible = true
        // Dart takes it off once it has drawn; this only if it never says.
        if (cover != null) {
            window.decorView.removeCallbacks(uncoverAnyway)
            window.decorView.postDelayed(uncoverAnyway, 2000)
        }
    }

    override fun onStop() {
        super.onStop()
        // Flutter shows its last frame (the chat) again the moment August
        // is back, before Dart hears it's back and locks: covered till then.
        if (locking && cover == null) {
            val c = android.view.View(this).apply {
                setBackgroundColor(coverColor)
                // Taps meant for the lock screen don't reach the chat.
                isClickable = true
            }
            cover = c
            addContentView(
                c,
                android.view.ViewGroup.LayoutParams(
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                ),
            )
        }
    }

    override fun onPause() {
        visible = false
        super.onPause()
    }

    override fun onDestroy() {
        val destroying = shouldDestroyEngineWithHost()
        super.onDestroy()
        if (shown === this) shown = null
        if (destroying) {
            engine = null
            callChannel = null
            pushChannel = null
        }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        ShareIntake.handle(this, intent)
        callChoice(intent, running = true)
    }

    @Deprecated("The folder picker still answers here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (WhatsAppStickers.onResult(this, requestCode, resultCode, data)) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        CrashFiles.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // Song clips (C27, C28): NewPipe finds the stream (see youtube.dart).
        YouTubeChannel.register(flutterEngine.dartExecutor.binaryMessenger)
        // Over-the-air updates from GitHub Releases (lib/net/updater.dart).
        Updater.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // The dev flavor's storage permission and profile restarts.
        DevStorage.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // Photos and videos shared to August from other apps.
        ShareIntake.register(flutterEngine.dartExecutor.binaryMessenger)
        // The sticker tray's WhatsApp tab: WhatsApp's sticker folder.
        WhatsAppStickers.register(this, flutterEngine.dartExecutor.binaryMessenger)
        // Calls: kept alive in the background, the floating video window
        // (CallOverlay.kt), and the ongoing notification's Hang up
        // (call_platform.dart).
        val callChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "august/call")
        calls = callChannel
        MainActivity.callChannel = callChannel
        CallService.onHangUp = { runOnUiThread { callChannel.invokeMethod("hangUp", null) } }
        CallOverlay.onTap = { runOnUiThread { callChannel.invokeMethod("floatTap", null) } }
        CallOverlay.webrtc = flutterEngine.plugins
            .get(com.cloudwebrtc.webrtc.FlutterWebRTCPlugin::class.java)
            as? com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
        var callName = "August"
        var callVideo = false
        callChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    callOn = true
                    callName = call.argument<String>("name") ?: "August"
                    callVideo = call.argument<Boolean>("video") ?: false
                    try {
                        CallService.start(this, callName, callVideo, null)
                    } catch (e: Exception) {
                        // Not allowed now (in the background): the call
                        // still works while August is open.
                    }
                    result.success(null)
                }
                "connected" -> {
                    try {
                        CallService.start(this, callName, callVideo, System.currentTimeMillis())
                    } catch (e: Exception) {
                    }
                    result.success(null)
                }
                // Only while a call rings or goes on: over the lock screen,
                // and waking it.
                "overLock" -> {
                    overLock(call.arguments as? Boolean ?: false)
                    result.success(null)
                }
                // Leaving the call screen while the phone is locked: it
                // unlocks first (the chat isn't for anyone with the phone).
                // True once it is, or if it wasn't locked.
                "unlock" -> {
                    val keyguard = getSystemService(android.app.KeyguardManager::class.java)
                    if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.O ||
                        keyguard == null || !keyguard.isKeyguardLocked
                    ) {
                        result.success(true)
                    } else {
                        keyguard.requestDismissKeyguard(
                            this,
                            object : android.app.KeyguardManager.KeyguardDismissCallback() {
                                override fun onDismissSucceeded() = result.success(true)
                                override fun onDismissCancelled() = result.success(false)
                                override fun onDismissError() = result.success(false)
                            },
                        )
                    }
                }
                "stop" -> {
                    CallService.stop(this)
                    CallOverlay.hide()
                    endCall()
                    overLock(false)
                    result.success(null)
                }
                // Accept that opened August, for the call screen.
                "takeChoice" -> {
                    result.success(pendingChoice)
                    pendingChoice = null
                }
                // A minimised video call's own window (CallOverlay).
                "canFloat" -> result.success(CallOverlay.allowed(this))
                // A ringing call over the lock screen, full screen (its own
                // screen, RingActivity): Android 14 lets it be switched off.
                "canFullScreen" -> result.success(
                    android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
                        getSystemService(android.app.NotificationManager::class.java).canUseFullScreenIntent(),
                )
                // Its switch in Settings (August's notification settings,
                // where there's no page of its own).
                "askFullScreen" -> {
                    try {
                        startActivity(
                            android.content.Intent(
                                android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                                android.net.Uri.parse("package:$packageName"),
                            ),
                        )
                    } catch (e: Exception) {
                        try {
                            startActivity(
                                android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                    .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName),
                            )
                        } catch (_: Exception) {
                        }
                    }
                    result.success(null)
                }
                "askFloat" -> {
                    CallOverlay.ask(this)
                    result.success(null)
                }
                // Null when it's up, else why not.
                "float" -> result.success(
                    CallOverlay.show(
                        this,
                        call.argument<String>("remote"),
                        call.argument<String>("local"),
                    ),
                )
                "unfloat" -> {
                    CallOverlay.hide()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // What NativePush.kt needs to open and show a push as it lands
        // (native_push.dart).
        val pushChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "august/push")
        MainActivity.pushChannel = pushChannel
        pushChannel
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "profile" -> {
                            @Suppress("UNCHECKED_CAST")
                            PushProfile.save(this, org.json.JSONObject(call.arguments as Map<String, Any?>))
                            result.success(null)
                        }
                        "forget" -> {
                            PushProfile.forget(this)
                            result.success(null)
                        }
                        // push.dart's Push.ring and stopRinging, August
                        // running: the same ringing as a push's.
                        "ring" -> result.success(
                            NativePush.ringFromApp(
                                this,
                                call.argument<String>("id") ?: "",
                                call.argument<Boolean>("video") ?: false,
                            ),
                        )
                        "stopRinging" -> {
                            NativePush.stopRinging(this)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("push", e.toString(), null)
                }
            }
        // "Hide in recent apps" (C36): FLAG_SECURE blanks August in the
        // app switcher and blocks screenshots of it. The app lock keeps it
        // out of Recents too, and covers it while away.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "august/window")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The widget, redrawn by home_widget's background engine
                    // (widget_refresh.dart). The app's own engine reads the
                    // picture back from the GPU in a way that comes out
                    // sheared on some phones; that one doesn't.
                    "redrawWidget" -> {
                        val intent = android.content.Intent(
                            this,
                            es.antonborri.home_widget.HomeWidgetBackgroundReceiver::class.java,
                        )
                            .setAction("es.antonborri.home_widget.action.BACKGROUND")
                            .setData(android.net.Uri.parse("august://redraw"))
                        sendBroadcast(intent)
                        result.success(null)
                    }
                    "secure" -> {
                        secure = call.arguments as? Boolean ?: true
                        runOnUiThread { applyWindow() }
                        result.success(null)
                    }
                    "lock" -> {
                        locking = call.argument<Boolean>("on") ?: false
                        call.argument<Number>("color")?.let { coverColor = it.toInt() }
                        runOnUiThread {
                            applyWindow()
                            cover?.setBackgroundColor(coverColor)
                            if (!locking) uncover()
                        }
                        result.success(null)
                    }
                    "uncover" -> {
                        runOnUiThread { uncover() }
                        result.success(null)
                    }
                    // Settings › Notifications › Turn on, once Android
                    // stops asking: August's own notification settings.
                    "notificationSettings" -> {
                        val intent = android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                        startActivity(intent)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
