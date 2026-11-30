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

        /// Accept or Decline on NativePush's ringing notification, as an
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
        // Opened by sharing photos or videos to August.
        ShareIntake.handle(this, intent)
        callChoice(intent, running)
    }

    /// Opened by Accept on NativePush's ringing notification: it stops
    /// ringing, and the call screen answers (told now if Dart is running,
    /// else Dart takes it as it starts). Once per tap.
    private fun callChoice(intent: android.content.Intent, running: Boolean) {
        val choice = intent.getStringExtra(CALL_CHOICE) ?: return
        val callId = intent.getStringExtra(CALL_ID)
        val video = intent.getBooleanExtra(CALL_VIDEO, false)
        intent.removeExtra(CALL_CHOICE)
        NativePush.stopRinging(this)
        if (!(running && tellCall(choice))) {
            pendingChoice = mapOf("choice" to choice, "id" to callId, "video" to video)
        }
    }

    override fun onResume() {
        super.onResume()
        visible = true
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
                    val on = call.arguments as? Boolean ?: false
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
                        setShowWhenLocked(on)
                        setTurnScreenOn(on)
                    }
                    result.success(null)
                }
                "stop" -> {
                    CallService.stop(this)
                    CallOverlay.hide()
                    endCall()
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
                        setShowWhenLocked(false)
                        setTurnScreenOn(false)
                    }
                    result.success(null)
                }
                // Accept that opened August, for the call screen.
                "takeChoice" -> {
                    result.success(pendingChoice)
                    pendingChoice = null
                }
                // A minimised video call's own window (CallOverlay).
                "canFloat" -> result.success(CallOverlay.allowed(this))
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
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("push", e.toString(), null)
                }
            }
        // "Hide in recent apps" (C36): FLAG_SECURE blanks August in the
        // app switcher and blocks screenshots of it.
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
                        val on = call.arguments as? Boolean ?: true
                        runOnUiThread {
                            if (on) {
                                window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                            } else {
                                window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                            }
                        }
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
