package com.rd6260.august

import android.animation.ValueAnimator
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Outline
import android.graphics.PixelFormat
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import android.view.ScaleGestureDetector
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.view.animation.DecelerateInterpolator
import android.widget.FrameLayout
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.utils.EglUtils
import org.webrtc.RendererCommon
import org.webrtc.SurfaceViewRenderer
import org.webrtc.VideoTrack
import kotlin.math.abs

/// A minimised video call, as its own window over everything (Telegram's
/// way, not picture in picture): your person's video with yours in the
/// corner, over August and over other apps alike, where you left it.
/// Drag it to either side, pinch it bigger or smaller; a tap opens the
/// call in August again. No buttons. Needs "Display over other apps".
object CallOverlay {
    private var root: FrameLayout? = null
    private var remote: SurfaceViewRenderer? = null
    private var local: SurfaceViewRenderer? = null
    private var remoteTrack: VideoTrack? = null
    private var localTrack: VideoTrack? = null

    /// Where it sits and how wide; kept between showings, so it comes
    /// back there, that size.
    private var x: Int? = null
    private var y: Int? = null
    private var widthDp = 120f
    private const val MIN_DP = 90f
    private const val MAX_DP = 260f
    private const val TAG = "CallOverlay"

    private fun fail(why: String): String {
        Log.w(TAG, why)
        return why
    }

    /// Told when it's tapped (MainActivity passes it to Dart).
    var onTap: (() -> Unit)? = null

    /// flutter_webrtc in August's own engine, where the call is (set by
    /// MainActivity). Not its sharedSingleton: every engine makes one
    /// (the call service's, the widget's), and the last one made wins,
    /// with no call in it.
    var webrtc: FlutterWebRTCPlugin? = null

    fun allowed(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.M || Settings.canDrawOverlays(context)

    /// Opens August's "Display over other apps" switch in Settings.
    fun ask(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            context.startActivity(
                Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    Uri.parse("package:${context.packageName}"),
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        } catch (e: Exception) {
        }
    }

    /// Shows it with the call's video tracks (flutter_webrtc's ids): null
    /// when it's up, else why it isn't (also in the log, tag CallOverlay).
    fun show(context: Context, remoteId: String?, localId: String?): String? = try {
        showOrWhy(context, remoteId, localId)
    } catch (e: Throwable) {
        hide()
        fail("show threw: $e")
    }

    private fun showOrWhy(context: Context, remoteId: String?, localId: String?): String? {
        if (!allowed(context)) return fail("not allowed to draw over other apps")
        val plugin = webrtc ?: return fail("flutter_webrtc isn't in August's engine")
        val them = remoteId?.let { plugin.getTrackForId(it, null) } as? VideoTrack
        val me = localId?.let { plugin.getTrackForId(it, null) } as? VideoTrack
        if (them == null && me == null) {
            return fail("no video tracks (remote=$remoteId, local=$localId)")
        }
        if (root != null) {
            if (them == remoteTrack && me == localTrack) return null
            hide()
        }
        val app = context.applicationContext
        val wm = app.getSystemService(Context.WINDOW_SERVICE) as WindowManager
        val dp = app.resources.displayMetrics.density
        val w = (widthDp * dp).toInt()
        val h = w * 3 / 2
        val margin = (12 * dp).toInt()
        val screenW = app.resources.displayMetrics.widthPixels
        val screenH = app.resources.displayMetrics.heightPixels
        val egl = EglUtils.getRootEglBaseContext()

        val frame = FrameLayout(app).apply {
            setBackgroundColor(Color.BLACK)
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setRoundRect(0, 0, view.width, view.height, 16 * dp)
                }
            }
            clipToOutline = true
            elevation = 8 * dp
        }
        try {
            if (them != null) {
                val r = SurfaceViewRenderer(app)
                r.init(egl, null)
                r.setScalingType(RendererCommon.ScalingType.SCALE_ASPECT_FILL)
                r.setEnableHardwareScaler(true)
                frame.addView(r, FrameLayout.LayoutParams(-1, -1))
                them.addSink(r)
                remote = r
                remoteTrack = them
            }
            if (me != null) {
                val r = SurfaceViewRenderer(app)
                r.init(egl, null)
                r.setScalingType(RendererCommon.ScalingType.SCALE_ASPECT_FILL)
                r.setMirror(true)
                // Over their picture, which is a surface of its own.
                r.setZOrderMediaOverlay(true)
                val small = if (them == null) {
                    FrameLayout.LayoutParams(-1, -1)
                } else {
                    FrameLayout.LayoutParams((36 * dp).toInt(), (54 * dp).toInt()).apply {
                        gravity = Gravity.TOP or Gravity.END
                        topMargin = (6 * dp).toInt()
                        rightMargin = (6 * dp).toInt()
                    }
                }
                frame.addView(r, small)
                me.addSink(r)
                local = r
                localTrack = me
            }
        } catch (e: Throwable) {
            root = frame
            hide()
            return fail("couldn't draw the video: $e")
        }

        val params = WindowManager.LayoutParams(
            w,
            h,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            },
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.START
            // To start: the right side, a quarter of the way down.
            x = this@CallOverlay.x ?: (screenW - w - margin)
            y = this@CallOverlay.y ?: (screenH / 4)
        }

        val slop = ViewConfiguration.get(app).scaledTouchSlop
        fun clampY() {
            params.y = params.y.coerceIn(margin, maxOf(margin, screenH - params.height - margin))
        }
        fun relayout(v: View) {
            try {
                wm.updateViewLayout(v, params)
            } catch (_: Exception) {
            }
        }
        // To the nearer side.
        fun snap(v: View) {
            val to = if (params.x + params.width / 2 < screenW / 2) margin else screenW - params.width - margin
            clampY()
            this@CallOverlay.y = params.y
            ValueAnimator.ofInt(params.x, to).apply {
                duration = 220
                interpolator = DecelerateInterpolator()
                addUpdateListener {
                    params.x = it.animatedValue as Int
                    relayout(v)
                    this@CallOverlay.x = params.x
                }
                start()
            }
        }

        // Pinch: bigger or smaller about its middle, 2:3 always.
        var scaled = false
        val pinch = ScaleGestureDetector(
            app,
            object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
                override fun onScale(d: ScaleGestureDetector): Boolean {
                    scaled = true
                    val next = (widthDp * d.scaleFactor).coerceIn(MIN_DP, MAX_DP)
                    if (next == widthDp) return true
                    widthDp = next
                    val cx = params.x + params.width / 2
                    val cy = params.y + params.height / 2
                    params.width = (next * dp).toInt()
                    params.height = params.width * 3 / 2
                    params.x = cx - params.width / 2
                    params.y = cy - params.height / 2
                    relayout(frame)
                    return true
                }
            },
        )

        var downX = 0f
        var downY = 0f
        var startX = 0
        var startY = 0
        var moved = false
        frame.setOnTouchListener { v, e ->
            pinch.onTouchEvent(e)
            when (e.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    downX = e.rawX
                    downY = e.rawY
                    startX = params.x
                    startY = params.y
                    moved = false
                    scaled = false
                }
                MotionEvent.ACTION_MOVE -> {
                    // One finger drags; two pinch (and stop dragging till
                    // they all lift, so it doesn't jump).
                    if (!scaled && e.pointerCount == 1) {
                        val dx = e.rawX - downX
                        val dy = e.rawY - downY
                        if (abs(dx) > slop || abs(dy) > slop) moved = true
                        if (moved) {
                            params.x = startX + dx.toInt()
                            params.y = startY + dy.toInt()
                            clampY()
                            relayout(v)
                        }
                    }
                }
                MotionEvent.ACTION_UP -> {
                    if (!moved && !scaled) open(app) else snap(v)
                }
                MotionEvent.ACTION_CANCEL -> snap(v)
            }
            true
        }

        return try {
            wm.addView(frame, params)
            root = frame
            x = params.x
            y = params.y
            null
        } catch (e: Throwable) {
            root = frame
            hide()
            fail("couldn't add the window: $e")
        }
    }

    /// Back to August, the call full screen.
    private fun open(context: Context) {
        onTap?.invoke()
        try {
            context.startActivity(
                Intent(context, MainActivity::class.java).addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_REORDER_TO_FRONT,
                ),
            )
        } catch (_: Exception) {
        }
    }

    fun hide() {
        // The tracks may be gone already with the call: nothing to take
        // the renderers off then.
        remote?.let { r ->
            try { remoteTrack?.removeSink(r) } catch (_: Throwable) {}
            try { r.release() } catch (_: Throwable) {}
        }
        local?.let { r ->
            try { localTrack?.removeSink(r) } catch (_: Throwable) {}
            try { r.release() } catch (_: Throwable) {}
        }
        remote = null
        local = null
        remoteTrack = null
        localTrack = null
        val view = root ?: return
        root = null
        try {
            val wm = view.context.getSystemService(Context.WINDOW_SERVICE) as WindowManager
            if (view.isAttachedToWindow) wm.removeView(view)
        } catch (_: Exception) {
        }
    }
}
