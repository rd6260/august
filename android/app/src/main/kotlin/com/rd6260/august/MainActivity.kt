package com.rd6260.august

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.rd6260.august.youtube.YouTubeChannel

class MainActivity : FlutterActivity() {
    /// The call channel (CallPlatform in Dart).
    private var calls: MethodChannel? = null

    /// A connected video call: leaving August shrinks it to picture in
    /// picture instead of hiding it.
    private var autoPip = false
    private var pipAspect = 1.5

    private fun pipParams(): android.app.PictureInPictureParams? {
        if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.O) return null
        val w = (pipAspect * 1000).toInt().coerceIn(420, 2390)
        val b = android.app.PictureInPictureParams.Builder()
            .setAspectRatio(android.util.Rational(w, 1000))
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
            b.setAutoEnterEnabled(autoPip).setSeamlessResizeEnabled(true)
        }
        return b.build()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        // Android 12+ enters by itself (setAutoEnterEnabled).
        if (autoPip &&
            android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O &&
            android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.S
        ) {
            pipParams()?.let { enterPictureInPictureMode(it) }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: android.content.res.Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        calls?.invokeMethod("pip", isInPictureInPictureMode)
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // First, so a crash on the Android side is written down and shown
        // on the next launch.
        CrashFiles.installCrashHandler(this)
        super.onCreate(savedInstanceState)
        // Opened by sharing photos or videos to August.
        ShareIntake.handle(this, intent)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        ShareIntake.handle(this, intent)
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
        // Calls: kept alive in the background, picture in picture, and the
        // ongoing notification's Hang up (call_platform.dart).
        val callChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "august/call")
        calls = callChannel
        CallService.onHangUp = { runOnUiThread { callChannel.invokeMethod("hangUp", null) } }
        var callName = "August"
        var callVideo = false
        callChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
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
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O_MR1) {
                        setShowWhenLocked(false)
                        setTurnScreenOn(false)
                    }
                    autoPip = false
                    pipParams()?.let { setPictureInPictureParams(it) }
                    result.success(null)
                }
                "autoPip" -> {
                    autoPip = call.argument<Boolean>("on") ?: false
                    pipAspect = call.argument<Double>("aspect") ?: 1.5
                    if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
                        pipParams()?.let { setPictureInPictureParams(it) }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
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
