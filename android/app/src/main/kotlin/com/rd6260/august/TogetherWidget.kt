package com.rd6260.august

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetPlugin
import es.antonborri.home_widget.HomeWidgetProvider
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/**
 * "Time together" on the home screen: days together in big Doto numbers,
 * "X years Y days" under them. August hands it the day to count from
 * (lib/platform/together_widget.dart); it counts and draws here, and wakes
 * itself just after each midnight (and when the clock or time zone
 * changes) to count the new day, August open or not. It counts as
 * lib/data/together.dart does: the first day is day 1.
 */
class TogetherWidget : HomeWidgetProvider() {
  override fun onUpdate(
    context: Context,
    appWidgetManager: AppWidgetManager,
    appWidgetIds: IntArray,
    widgetData: SharedPreferences,
  ) {
    for (id in appWidgetIds) draw(context, appWidgetManager, id, widgetData)
    atMidnight(context)
  }

  /// Resized: drawn again at its new size.
  override fun onAppWidgetOptionsChanged(
    context: Context,
    appWidgetManager: AppWidgetManager,
    appWidgetId: Int,
    newOptions: Bundle,
  ) {
    draw(context, appWidgetManager, appWidgetId, HomeWidgetPlugin.getData(context))
  }

  override fun onReceive(context: Context, intent: Intent) {
    when (intent.action) {
      // A new day, or the clock moved: count again.
      MIDNIGHT, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED ->
        redrawAll(context)
      else -> super.onReceive(context, intent)
    }
  }

  override fun onDisabled(context: Context) {
    // The last one went: no more midnights.
    val alarms = context.getSystemService(AlarmManager::class.java)
    alarms?.cancel(midnightIntent(context))
  }

  private fun redrawAll(context: Context) {
    val manager = AppWidgetManager.getInstance(context)
    val ids = manager.getAppWidgetIds(ComponentName(context, TogetherWidget::class.java))
    if (ids.isEmpty()) return
    onUpdate(context, manager, ids, HomeWidgetPlugin.getData(context))
  }

  /// Wakes this just after the next midnight (inexact is fine: a few
  /// minutes late at most, and it needs no permission).
  private fun atMidnight(context: Context) {
    val alarms = context.getSystemService(AlarmManager::class.java) ?: return
    val next = LocalDate.now().plusDays(1)
      .atStartOfDay(ZoneId.systemDefault())
      .toInstant().toEpochMilli() + 5_000
    alarms.setAndAllowWhileIdle(AlarmManager.RTC, next, midnightIntent(context))
  }

  private fun midnightIntent(context: Context): PendingIntent = PendingIntent.getBroadcast(
    context,
    0,
    Intent(context, TogetherWidget::class.java).setAction(MIDNIGHT),
    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
  )

  private fun draw(
    context: Context,
    manager: AppWidgetManager,
    id: Int,
    data: SharedPreferences,
  ) {
    val since = data.getString("together_since", null)?.let {
      try {
        LocalDate.parse(it)
      } catch (_: Exception) {
        null
      }
    }
    val light = data.getBoolean("together_light", false)
    val views = RemoteViews(context.packageName, R.layout.together_widget)
    views.setImageViewBitmap(R.id.together_image, picture(context, manager, id, since, light))
    views.setContentDescription(
      R.id.together_image,
      if (since == null) context.getString(R.string.together_widget_empty)
      else "${days(since)} days together, ${span(since)}",
    )
    views.setOnClickPendingIntent(
      R.id.together_root,
      HomeWidgetLaunchIntent.getActivity(
        context,
        MainActivity::class.java,
        Uri.parse("august://together"),
      ),
    )
    manager.updateAppWidget(id, views)
  }

  /// The widget drawn at its size on the home screen: its card, a quiet
  /// "DAYS TOGETHER", the count as big as fits, and the span under it.
  private fun picture(
    context: Context,
    manager: AppWidgetManager,
    id: Int,
    since: LocalDate?,
    light: Boolean,
  ): Bitmap {
    val options = manager.getAppWidgetOptions(id)
    val density = context.resources.displayMetrics.density
    // Upright, a widget is about its min width by its max height.
    val wDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 160
    val hDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: 160
    // Sharp, but small enough to always reach the launcher.
    val scale = minOf(density, 720f / maxOf(wDp, hDp))
    val w = (wDp * scale).toInt().coerceAtLeast(1)
    val h = (hDp * scale).toInt().coerceAtLeast(1)
    val bitmap = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val c = Canvas(bitmap)
    val ink = if (light) Color.BLACK else Color.WHITE
    val card = if (light) Color.WHITE else Color.rgb(0x06, 0x07, 0x0A)
    val radius = 22 * scale
    c.drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = card })

    val pad = minOf(w, h) * 0.1f
    val inter = font(context, "Inter.ttf", 500)
    val interBold = font(context, "Inter.ttf", 600)
    fun paint(face: Typeface, size: Float, alpha: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
      typeface = face
      textSize = size
      color = ink
      this.alpha = (alpha * 255).toInt()
    }

    if (since == null) {
      val empty = context.getString(R.string.together_widget_empty)
      val p = paint(inter, minOf(w, h) * 0.09f, 0.7f).apply { textAlign = Paint.Align.CENTER }
      while (p.measureText(empty) > w - pad * 2 && p.textSize > 8) p.textSize -= 1
      c.drawText(empty, w / 2f, h / 2f + p.textSize / 3, p)
      return bitmap
    }

    // Top: the eyebrow, small and faint: the count is what's read.
    val eyebrow = paint(interBold, minOf(w, h) * 0.056f, 0.32f).apply { letterSpacing = 0.14f }
    c.drawText("DAYS TOGETHER", pad, pad + eyebrow.textSize, eyebrow)

    // Bottom: "3 years 142 days".
    // Bottom: as quiet.
    val under = paint(inter, minOf(w, h) * 0.066f, 0.38f)
    val spanText = span(since)
    while (under.measureText(spanText) > w - pad * 2 && under.textSize > 8) under.textSize -= 1
    c.drawText(spanText, pad, h - pad, under)

    // The count: as big as fits between them, from the left.
    val count = "%,d".format(days(since))
    val big = paint(font(context, "Doto.ttf", 900), h * 0.5f, 1f)
    val room = h - pad * 2 - eyebrow.textSize - under.textSize * 1.6f
    big.textSize = minOf(big.textSize, room * 1.25f)
    while (big.measureText(count) > w - pad * 2 && big.textSize > 10) big.textSize -= 2
    val bounds = android.graphics.Rect()
    big.getTextBounds(count, 0, count.length, bounds)
    val top = pad + eyebrow.textSize
    val bottom = h - pad - under.textSize * 1.4f
    val y = (top + bottom) / 2f + bounds.height() / 2f
    c.drawText(count, pad - bounds.left, y, big)
    return bitmap
  }

  private fun font(context: Context, file: String, weight: Int): Typeface = try {
    val path = "flutter_assets/assets/fonts/$file"
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
      Typeface.Builder(context.assets, path).setFontVariationSettings("'wght' $weight").build()
    } else {
      Typeface.createFromAsset(context.assets, path)
    }
  } catch (_: Exception) {
    if (weight >= 600) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
  }

  companion object {
    private const val MIDNIGHT = "com.rd6260.august.TOGETHER_MIDNIGHT"

    /// Days together today, the first day being day 1.
    fun days(since: LocalDate, today: LocalDate = LocalDate.now()): Long =
      maxOf(0L, ChronoUnit.DAYS.between(since, today) + 1)

    /// "3 years 142 days", "1 year 1 day", "142 days".
    fun span(since: LocalDate, today: LocalDate = LocalDate.now()): String {
      if (today.isBefore(since)) return "0 days"
      // plusYears puts 29 Feb on 28 Feb off leap years, as together.dart.
      var years = (today.year - since.year).toLong()
      while (years > 0 && since.plusYears(years).isAfter(today)) years--
      val days = ChronoUnit.DAYS.between(since.plusYears(years), today) + 1
      val d = "$days ${if (days == 1L) "day" else "days"}"
      return if (years == 0L) d else "$years ${if (years == 1L) "year" else "years"} $d"
    }
  }
}
