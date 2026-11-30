package com.rd6260.august

import android.animation.ValueAnimator
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.RenderEffect
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.WindowManager
import android.view.animation.LinearInterpolator
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import java.io.File

/// A call ringing in, as its own small screen: shown at once over the lock
/// screen by NativePush's full-screen intent (or a tap on the ringing
/// notification), with nothing of August's behind it, so no chat shows
/// first and no Flutter has to start. The same look as August's ringing
/// call screen (call_page.dart): their picture in pulsing rings, the name
/// in dots, Decline (a soft circle) and Accept (a solid one). Accept opens
/// August straight on the call, answering; Decline declines it
/// (CallDecline). It goes when the ringing stops, however that is.
class RingActivity : Activity() {
    companion object {
        const val CALL_ID = "callId"
        const val VIDEO = "video"

        /// When the ring's up (System.currentTimeMillis()).
        const val UNTIL = "until"

        private var shown: RingActivity? = null

        /// The ringing stopped (answered, declined, ended, rung out).
        fun close() {
            Handler(Looper.getMainLooper()).post { shown?.finish() }
        }

        /// The ringing call's screen, for a notification to open.
        fun intent(context: Context, callId: String, video: Boolean, until: Long): Intent =
            Intent(context, RingActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(CALL_ID, callId)
                .putExtra(VIDEO, video)
                .putExtra(UNTIL, until)
    }

    private val main = Handler(Looper.getMainLooper())
    private val ringOut = Runnable { finish() }
    private var pulse: ValueAnimator? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        shown = this
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
        }
        show(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        show(intent)
    }

    override fun onDestroy() {
        pulse?.cancel()
        main.removeCallbacks(ringOut)
        if (shown === this) shown = null
        super.onDestroy()
    }

    /// Answer or decline: back doesn't dismiss it (as in August).
    @Deprecated("Back does nothing while it rings")
    override fun onBackPressed() {
    }

    private fun show(intent: Intent) {
        val callId = intent.getStringExtra(CALL_ID)
        val profile = PushProfile.load(this)
        val until = intent.getLongExtra(UNTIL, 0L)
        val left = until - System.currentTimeMillis()
        if (callId == null || profile == null || left <= 0) {
            finish()
            return
        }
        main.removeCallbacks(ringOut)
        main.postDelayed(ringOut, left)
        setContentView(build(profile, callId, intent.getBooleanExtra(VIDEO, false)))
    }

    private fun dp(v: Float): Int = (v * resources.displayMetrics.density).toInt()

    /// August's own fonts, from its Flutter assets: Doto (dots) for the
    /// name, Inter for the rest; at [weight] on their variable axis.
    private fun font(file: String, weight: Int): Typeface = try {
        val path = "flutter_assets/assets/fonts/$file"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Typeface.Builder(assets, path).setFontVariationSettings("'wght' $weight").build()
        } else {
            Typeface.createFromAsset(assets, path)
        }
    } catch (_: Throwable) {
        if (weight >= 600) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    private fun picture(path: String?): Bitmap? {
        if (path == null || !File(path).exists()) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var sample = 1
            while (bounds.outWidth / (sample * 2) >= 480 && bounds.outHeight / (sample * 2) >= 480) sample *= 2
            BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
        } catch (_: Throwable) {
            null
        }
    }

    private fun text(s: String, size: Float, face: Typeface, alpha: Float = 1f): TextView =
        TextView(this).apply {
            text = s
            setTextSize(TypedValue.COMPLEX_UNIT_SP, size)
            typeface = face
            setTextColor(Color.WHITE)
            this.alpha = alpha
            gravity = Gravity.CENTER
            includeFontPadding = false
        }

    private fun build(p: PushProfile.Profile, callId: String, video: Boolean): View {
        val inter = font("Inter.ttf", 500)
        val photo = picture(p.avatar)
        val root = FrameLayout(this).apply { setBackgroundColor(0xFF06070A.toInt()) }

        // Their picture, blurred behind everything, under a dark veil (the
        // night wallpaper's base without one).
        if (photo != null) {
            root.addView(
                ImageView(this).apply {
                    setImageBitmap(photo)
                    scaleType = ImageView.ScaleType.CENTER_CROP
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        setRenderEffect(RenderEffect.createBlurEffect(90f, 90f, Shader.TileMode.CLAMP))
                    } else {
                        alpha = 0.35f
                    }
                },
                FrameLayout.LayoutParams(-1, -1),
            )
            root.addView(View(this).apply { setBackgroundColor(0xB3000000.toInt()) }, FrameLayout.LayoutParams(-1, -1))
        }

        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        root.addView(column, FrameLayout.LayoutParams(-1, -1))
        root.setOnApplyWindowInsetsListener { _, insets ->
            @Suppress("DEPRECATION")
            column.setPadding(
                dp(24f),
                insets.systemWindowInsetTop + dp(48f),
                dp(24f),
                insets.systemWindowInsetBottom + dp(48f),
            )
            insets
        }

        column.addView(
            text(
                "${if (video) "VIDEO" else "VOICE"} CALL · DIRECT AND ENCRYPTED",
                11f,
                font("Inter.ttf", 600),
                alpha = 0.6f,
            ).apply { letterSpacing = 0.12f },
        )

        // Their picture in two rings pulsing out from it.
        val rings = Rings(this)
        val ringBox = FrameLayout(this)
        ringBox.addView(rings, FrameLayout.LayoutParams(-1, -1))
        val face = ImageView(this).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(view: View, outline: Outline) {
                    outline.setOval(0, 0, view.width, view.height)
                }
            }
            clipToOutline = true
            if (photo != null) {
                setImageBitmap(photo)
            } else {
                background = GradientDrawable().apply {
                    shape = GradientDrawable.OVAL
                    setColor(0x1AFFFFFF)
                }
            }
        }
        ringBox.addView(face, FrameLayout.LayoutParams(dp(130f), dp(130f), Gravity.CENTER))
        if (photo == null) {
            ringBox.addView(
                text(p.name.take(1).uppercase(), 48f, font("Doto.ttf", 900)),
                FrameLayout.LayoutParams(dp(130f), dp(130f), Gravity.CENTER),
            )
        }
        column.addView(
            ringBox,
            LinearLayout.LayoutParams(dp(220f), dp(220f)).apply { topMargin = dp(10f) },
        )
        pulse?.cancel()
        pulse = ValueAnimator.ofFloat(0f, 1f).apply {
            duration = 2400
            repeatCount = ValueAnimator.INFINITE
            interpolator = LinearInterpolator()
            addUpdateListener { rings.t = it.animatedValue as Float }
            start()
        }

        column.addView(
            text(p.name, 44f, font("Doto.ttf", 900)),
            LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(10f) },
        )
        column.addView(
            text("is calling you", 15f, inter, alpha = 0.7f),
            LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(10f) },
        )

        column.addView(View(this), LinearLayout.LayoutParams(0, 0, 1f))

        val buttons = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL }
        buttons.addView(
            control(R.drawable.ic_ring_phone, "Decline", on = false, turned = true, face = inter) {
                decline(callId)
            },
            LinearLayout.LayoutParams(0, -2, 1f),
        )
        buttons.addView(
            control(
                if (video) R.drawable.ic_ring_video else R.drawable.ic_ring_phone,
                "Accept",
                on = true,
                turned = false,
                face = inter,
            ) { accept(callId, video) },
            LinearLayout.LayoutParams(0, -2, 1f),
        )
        column.addView(buttons, LinearLayout.LayoutParams(-1, -2))
        return root
    }

    /// As call_page.dart's _Control: a 72 circle, soft (white at 10%) or,
    /// [on], solid white with a dark glyph; its label under it. [turned]:
    /// the phone hung up.
    private fun control(
        icon: Int,
        label: String,
        on: Boolean,
        turned: Boolean,
        face: Typeface,
        tap: () -> Unit,
    ): View {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        val circle = FrameLayout(this).apply {
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(if (on) Color.WHITE else 0x1AFFFFFF)
            }
            contentDescription = label
            isClickable = true
            setOnClickListener {
                performHapticFeedback(android.view.HapticFeedbackConstants.VIRTUAL_KEY)
                tap()
            }
        }
        circle.addView(
            ImageView(this).apply {
                setImageResource(icon)
                setColorFilter(if (on) Color.BLACK else Color.WHITE)
                if (turned) rotation = 135f
            },
            FrameLayout.LayoutParams(dp(28f), dp(28f), Gravity.CENTER),
        )
        box.addView(circle, LinearLayout.LayoutParams(dp(72f), dp(72f)))
        box.addView(
            text(label, 13f, face, alpha = 0.8f),
            LinearLayout.LayoutParams(-2, -2).apply { topMargin = dp(8f) },
        )
        return box
    }

    /// Straight to August's call, answering (MainActivity's Accept), over
    /// the lock screen.
    private fun accept(callId: String, video: Boolean) {
        NativePush.stopRinging(this)
        try {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra(MainActivity.CALL_CHOICE, "accept")
                    .putExtra(MainActivity.CALL_ID, callId)
                    .putExtra(MainActivity.CALL_VIDEO, video),
            )
        } catch (_: Exception) {
        }
        finish()
    }

    private fun decline(callId: String) {
        sendBroadcast(Intent(this, CallDecline::class.java).putExtra(CallDecline.CALL_ID, callId))
        finish()
    }

    /// Two rings swelling out from the picture and fading, half a beat
    /// apart (call_page.dart's _rings).
    private class Rings(context: Context) : View(context) {
        var t = 0f
            set(v) {
                field = v
                invalidate()
            }
        private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = Color.WHITE
            strokeWidth = context.resources.displayMetrics.density * 1.2f
        }

        override fun onDraw(canvas: Canvas) {
            val cx = width / 2f
            val cy = height / 2f
            val inner = width * 130f / 220f / 2f
            val outer = width / 2f - paint.strokeWidth
            for (offset in floatArrayOf(0f, 0.5f)) {
                val k = (t + offset) % 1f
                paint.alpha = ((1f - k) * 0.35f * 255).toInt()
                canvas.drawCircle(cx, cy, inner + (outer - inner) * k, paint)
            }
        }
    }
}
