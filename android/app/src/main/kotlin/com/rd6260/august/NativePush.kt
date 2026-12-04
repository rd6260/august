package com.rd6260.august

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Person
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.os.Build
import android.util.Base64
import android.util.Log
import com.google.crypto.tink.Aead
import com.google.crypto.tink.KeyTemplates
import com.google.crypto.tink.RegistryConfiguration
import com.google.crypto.tink.aead.AeadConfig
import com.google.crypto.tink.integration.android.AndroidKeysetManager
import com.google.crypto.tink.subtle.XChaCha20Poly1305
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/// A push opened and shown here, the moment it lands, with no Flutter to
/// start (Telegram's way). FCM's broadcast reaches this receiver as well as
/// firebase_messaging's. With the key the app left here ([PushProfile]) it
/// opens the sealed message and shows it as push.dart would: their name and
/// picture, the text (or "New message" with "Show message text" off), the
/// last few stacked in one conversation, moments on their own channel. The
/// shared record of what's shown (notified.json) makes the Dart handler, the
/// background check and the live socket skip it after. Without a key yet,
/// or with mail it can't open, it leaves it all to Dart, as before.
class NativePush : BroadcastReceiver() {
    companion object {
        private const val TAG = "NativePush"

        /// Push.show's: the same id and tag, so this and Dart's notification
        /// are one and the same.
        private const val MESSAGES_ID = 1
        private const val MOMENTS_ID = 2

        /// Push.ringId: one call rings at a time.
        const val RING_ID = 3
        private const val ACCENT = 0xFFF790B8.toInt() // VColors.notifyAccent

        /// How long a call rings, and how old an offer can be to ring at
        /// all (NeonCalls.ringFor).
        private const val RING_MS = 45_000L

        /// The call stopped ringing (answered, declined, ended).
        fun stopRinging(context: Context) {
            context.getSystemService(NotificationManager::class.java).cancel(RING_ID)
            RingActivity.close()
        }

        /// push.dart's Push.ring, August running (a call from the live
        /// socket): rings as a push would, its own screen and all. False
        /// with no profile yet (Dart rings then).
        fun ringFromApp(context: Context, callId: String, video: Boolean): Boolean {
            val p = PushProfile.load(context) ?: return false
            NativePush().ring(context, p, callId, video, RING_MS)
            return true
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        try {
            handle(context.applicationContext, intent)
        } catch (e: Throwable) {
            // Dart's handler shows it.
            Log.w(TAG, "left to Dart: $e")
        }
    }

    private fun handle(context: Context, intent: Intent) {
        val kind = intent.getStringExtra("kind") ?: return
        if (kind != "msg" && kind != "moment" && kind != "call") return
        // On screen: the chat shows it.
        if (MainActivity.visible) return
        val mail = intent.getStringExtra("id") ?: return
        // Too big to ride in the push: Dart fetches it.
        val sealed = intent.getStringExtra("body") ?: return
        val profile = PushProfile.load(context) ?: return
        val env = JSONObject(String(open(profile.key, sealed), Charsets.UTF_8))
        // Notifications off (Settings › Notifications): none; a call that
        // rang before still stops.
        if (!profile.notify) {
            if (env.optString("type") == "call" && env.optString("op") !in setOf("ring", "offer")) {
                stopRinging(context)
            }
            return
        }
        if (env.optString("type") == "call") return call(context, intent, profile, env)
        if (env.optString("type") != "msg") return
        val body = env.optJSONObject("body") ?: return
        val isCall = body.optString("t") == "call"
        // "Hide calls": nor a call's row.
        if (isCall && profile.hideCalls) return
        val hide = profile.hide && !isCall
        val notice = describe(body, profile)?.let {
            // Content hidden: who, what and what kind left out (a poke too:
            // its louder channel would give it away). Not a call's.
            if (hide) Notice("New message", moment = false, color = ACCENT) else it
        } ?: return
        val stack = Shown.remember(
            context,
            mail,
            notice.text,
            moment = notice.moment,
            msg = env.optString("id").takeIf { it.isNotEmpty() },
        ) ?: return
        show(context, profile, notice, stack, hide)
    }

    /// A call's set-up: its ring (or offer, if that fits in the push) rings
    /// if it's fresh; anything else (answered, declined, ended) stops it.
    private fun call(context: Context, intent: Intent, p: PushProfile.Profile, env: JSONObject) {
        val id = env.optString("id").takeIf { it.isNotEmpty() } ?: return
        val op = env.optString("op")
        if (op != "ring" && op != "offer") {
            stopRinging(context)
            return
        }
        // "Hide calls": August rings only when it's open.
        if (p.hideCalls) return
        // A push can come hours late (the phone was off): an offer older
        // than the ring has rung out on their side.
        val sent = when (val t = intent.extras?.get("google.sent_time")) {
            is Long -> t
            is String -> t.toLongOrNull() ?: 0L
            else -> 0L
        }
        val age = System.currentTimeMillis() - sent
        if (sent > 0 && age > RING_MS) return
        // Rung already (push.dart's ring, from the live socket).
        Shown.remember(context, "call:$id", "", call = true) ?: return
        ring(context, p, id, video = env.optBoolean("video"), left = RING_MS - maxOf(0L, if (sent > 0) age else 0L))
    }

    /// As Push.ring: a call notification over the lock screen, ringing
    /// (insistent) until answered, declined, ended, or the ring's up.
    private fun ring(context: Context, p: PushProfile.Profile, callId: String, video: Boolean, left: Long) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && manager.getNotificationChannel("calls") == null) {
            manager.createNotificationChannel(
                NotificationChannel("calls", "Calls", NotificationManager.IMPORTANCE_HIGH).apply {
                    description = "When your person calls"
                    setSound(
                        android.media.RingtoneManager.getDefaultUri(android.media.RingtoneManager.TYPE_RINGTONE),
                        android.media.AudioAttributes.Builder()
                            .setUsage(android.media.AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                            .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SONIFICATION)
                            .build(),
                    )
                },
            )
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        // Full screen (the phone locked or idle) or tapped: the ringing
        // call's own screen (RingActivity), over the lock screen at once.
        val show = PendingIntent.getActivity(
            context, 10,
            RingActivity.intent(context, callId, video, until = System.currentTimeMillis() + left),
            flags,
        )
        val accept = PendingIntent.getActivity(
            context, 11,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra(MainActivity.CALL_CHOICE, "accept")
                .putExtra(MainActivity.CALL_ID, callId)
                .putExtra(MainActivity.CALL_VIDEO, video),
            flags,
        )
        val decline = PendingIntent.getBroadcast(
            context, 12,
            Intent(context, CallDecline::class.java).putExtra(CallDecline.CALL_ID, callId),
            flags,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, "calls").setTimeoutAfter(left.coerceAtLeast(1000L))
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_MAX)
        }
        val avatar = p.avatar?.let { decode(it) }
        val name = p.name
        builder
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(ACCENT)
            .setContentTitle(name)
            .setContentText(if (video) "Video call" else "Voice call")
            .setCategory(Notification.CATEGORY_CALL)
            .setOngoing(true)
            .setAutoCancel(false)
            .setFullScreenIntent(show, true)
            .setContentIntent(show)
        // Android's own incoming call look: big Decline and Answer buttons,
        // ranked first. It needs the full-screen permission (or a
        // foreground service), so without it, plain buttons.
        val fullScreen = Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE ||
            manager.canUseFullScreenIntent()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && fullScreen) {
            val caller = Person.Builder()
                .setKey("partner")
                .setName(name)
                .setImportant(true)
                .apply { if (avatar != null) setIcon(Icon.createWithBitmap(avatar)) }
                .build()
            builder.setStyle(
                Notification.CallStyle.forIncomingCall(caller, decline, accept)
                    .setIsVideo(video),
            )
        } else {
            builder
                .addAction(Notification.Action.Builder(null, "Decline", decline).build())
                .addAction(Notification.Action.Builder(null, "Accept", accept).build())
        }
        avatar?.let { builder.setLargeIcon(it) }
        val n = builder.build()
        // Rings on until answered (FLAG_INSISTENT), as Push.ring.
        n.flags = n.flags or Notification.FLAG_INSISTENT
        manager.notify(RING_ID, n)
    }

    /// XChaCha20-Poly1305, as crypto.dart's Channel: base64(nonce ‖
    /// ciphertext ‖ mac), no associated data.
    private fun open(key: ByteArray, sealed: String): ByteArray =
        XChaCha20Poly1305(key).decrypt(Base64.decode(sealed, Base64.DEFAULT), ByteArray(0))

    private class Notice(val text: String, val moment: Boolean, val color: Int)

    /// As Push.describe says it (push.dart).
    private fun describe(body: JSONObject, p: PushProfile.Profile): Notice? =
        when (body.optString("t")) {
            "text", "photo", "video", "round", "voice", "music", "meme", "sticker", "system" -> Notice(
                said(body, p.name),
                moment = false,
                color = ACCENT,
            )
            "moment" -> {
                val m = p.moments.optJSONObject(body.optString("moment"))
                Notice(
                    m?.optString("text") ?: "Sent you something 💗",
                    moment = true,
                    color = m?.optInt("color", ACCENT) ?: ACCENT,
                )
            }
            "reminder" ->
                // One coming due is this phone's own, never sent.
                if (body.optBoolean("due")) {
                    null
                } else {
                    Notice("⏰ Set a reminder: ${body.optString("title")}", moment = false, color = ACCENT)
                }
            "call" -> Notice(
                if (body.optBoolean("video")) "Video call" else "Voice call",
                moment = true,
                color = ACCENT,
            )
            else -> Notice("New message", moment = false, color = ACCENT)
        }

    /// As Push.said (push.dart): what a message is. Kept the same.
    private fun said(body: JSONObject, name: String): String {
        fun time(ms: Long): String {
            if (ms <= 0) return ""
            val s = ms / 1000
            return " (${s / 60}:${(s % 60).toString().padStart(2, '0')})"
        }
        return when (body.optString("t")) {
            "text" -> body.optString("text")
            "photo" -> {
                val caption = body.optString("caption").trim()
                val n = body.optJSONArray("photos")?.length() ?: 1
                when {
                    caption.isNotEmpty() && caption != "null" -> "📷 $caption"
                    n > 1 -> "📷 $n photos"
                    else -> "📷 Photo"
                }
            }
            "video" -> "🎥 Video" + time(body.optJSONObject("video")?.optLong("ms") ?: 0)
            "round" -> "📹 Round video" + time(body.optJSONObject("video")?.optLong("ms") ?: 0)
            "voice" -> "🎤 Voice note" + time(body.optLong("ms"))
            "music" -> body.optJSONObject("song").let {
                "🎵 ${it?.optString("title") ?: ""} · ${it?.optString("artist") ?: ""}"
            }
            "meme" -> when (body.optString("kind")) {
                "gif" -> "GIF"
                "sticker" -> "Sticker"
                "clip" -> "🎬 Clip"
                else -> "🖼 Meme"
            }
            "sticker" -> "Sticker"
            "system" -> theirNote(body.optString("text"), name)
            else -> "New message"
        }
    }

    /// Their "You changed the wallpaper" by name here, and what's theirs
    /// as theirs: "You changed your name to …" is "Rohan changed their
    /// name to …". As theirNote in lib/data/models.dart.
    private fun theirNote(text: String, name: String): String {
        for (verb in listOf("changed", "removed")) {
            val mine = "You $verb your "
            if (text.startsWith(mine)) return "$name $verb their ${text.substring(mine.length)}"
        }
        return if (text.startsWith("You ")) "$name ${text.substring(4)}" else text
    }

    private fun show(
        context: Context,
        p: PushProfile.Profile,
        n: Notice,
        stack: List<Shown.Line>,
        hide: Boolean,
    ) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val channel = if (n.moment) "moments" else "messages"
        ensureChannel(manager, channel)
        val avatar = if (hide) null else p.avatar?.let { decode(it) }
        val title = if (hide) "August" else p.name
        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
        }
        builder
            .setSmallIcon(R.drawable.ic_notification)
            .setColor(n.color)
            .setContentTitle(title)
            .setContentText(n.text)
            .setCategory(if (n.moment) Notification.CATEGORY_SOCIAL else Notification.CATEGORY_MESSAGE)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .setAutoCancel(true)
            .setContentIntent(open)
        if (avatar != null) builder.setLargeIcon(avatar)
        if (n.moment || hide) {
            builder.setStyle(Notification.BigTextStyle().bigText(n.text))
            if (!n.moment) replyAndRead(context, builder)
        } else {
            builder.setStyle(conversation(p.name, avatar, stack))
            replyAndRead(context, builder)
        }
        manager.notify(if (n.moment) "moment" else "messages", if (n.moment) MOMENTS_ID else MESSAGES_ID, builder.build())
    }

    /// Reply (typed in the notification) and Mark as read (NotifyAction).
    private fun replyAndRead(context: Context, builder: Notification.Builder) {
        val reply = PendingIntent.getBroadcast(
            context,
            20,
            Intent(context, NotifyAction::class.java).putExtra(NotifyAction.ACTION, NotifyAction.REPLY),
            // Mutable: Android puts the typed text in it.
            PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
        )
        val read = PendingIntent.getBroadcast(
            context,
            21,
            Intent(context, NotifyAction::class.java).putExtra(NotifyAction.ACTION, NotifyAction.READ),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val icon = Icon.createWithResource(context, R.drawable.ic_notification)
        builder.addAction(
            Notification.Action.Builder(icon, "Reply", reply)
                .addRemoteInput(android.app.RemoteInput.Builder(NotifyAction.TEXT).setLabel("Reply").build())
                .apply {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        setSemanticAction(Notification.Action.SEMANTIC_ACTION_REPLY)
                    }
                }
                .build(),
        )
        builder.addAction(
            Notification.Action.Builder(icon, "Mark as read", read)
                .apply {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        setSemanticAction(Notification.Action.SEMANTIC_ACTION_MARK_AS_READ)
                    }
                }
                .build(),
        )
    }

    /// Their messages since August was last open, oldest first.
    private fun conversation(name: String, avatar: Bitmap?, stack: List<Shown.Line>): Notification.MessagingStyle =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val them = Person.Builder()
                .setKey("partner")
                .setName(name)
                .setImportant(true)
                .apply { if (avatar != null) setIcon(Icon.createWithBitmap(avatar)) }
                .build()
            Notification.MessagingStyle(Person.Builder().setKey("me").setName("You").build()).apply {
                isGroupConversation = false
                for (l in stack) addMessage(Notification.MessagingStyle.Message(l.text, l.at, them))
            }
        } else {
            @Suppress("DEPRECATION")
            Notification.MessagingStyle("You").apply {
                for (l in stack) addMessage(l.text, l.at, name)
            }
        }

    private fun decode(path: String): Bitmap? {
        val f = File(path)
        if (!f.exists()) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 192 && bounds.outHeight / (sample * 2) >= 192) sample *= 2
        return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
    }

    /// August hasn't made its channels yet (not opened since installing):
    /// the same ones push.dart makes.
    private fun ensureChannel(manager: NotificationManager, id: String) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || manager.getNotificationChannel(id) != null) return
        manager.createNotificationChannel(
            if (id == "moments") {
                NotificationChannel("moments", "Pokes and hugs", NotificationManager.IMPORTANCE_HIGH)
                    .apply { description = "Pokes, hugs, kisses and miss-yous, as they come" }
            } else {
                NotificationChannel("messages", "Messages", NotificationManager.IMPORTANCE_HIGH)
                    .apply { description = "New messages from your person" }
            },
        )
    }
}

/// What NativePush needs, left by the app (native_push.dart) whenever it
/// changes: the sealed channel's key, their name and picture, the
/// notification settings, and each moment's line and colour. Encrypted with a key that
/// stays in the Android Keystore.
object PushProfile {
    class Profile(
        val key: ByteArray,
        val name: String,
        val avatar: String?,
        val moments: JSONObject,
        /// Notifications on at all; content hidden ("August · New
        /// message", not a call's); calls not rung.
        val notify: Boolean,
        val hide: Boolean,
        val hideCalls: Boolean,
    )

    private const val PREFS = "august_push"
    private const val ENTRY = "profile"
    private val AD = "august/push/profile".toByteArray()

    @Volatile
    private var cached: Profile? = null

    private fun aead(context: Context): Aead {
        AeadConfig.register()
        return AndroidKeysetManager.Builder()
            .withSharedPref(context, "keyset", "august_push_keyset")
            .withKeyTemplate(KeyTemplates.get("AES256_GCM"))
            .withMasterKeyUri("android-keystore://august_push")
            .build()
            .keysetHandle
            .getPrimitive(RegistryConfiguration.get(), Aead::class.java)
    }

    @Synchronized
    fun save(context: Context, json: JSONObject) {
        val sealed = aead(context).encrypt(json.toString().toByteArray(), AD)
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(ENTRY, Base64.encodeToString(sealed, Base64.NO_WRAP))
            .commit()
        cached = parse(json)
    }

    @Synchronized
    fun forget(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(ENTRY).commit()
        cached = null
    }

    @Synchronized
    fun load(context: Context): Profile? {
        cached?.let { return it }
        val saved = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(ENTRY, null) ?: return null
        val plain = aead(context).decrypt(Base64.decode(saved, Base64.NO_WRAP), AD)
        return parse(JSONObject(String(plain))).also { cached = it }
    }

    private fun parse(j: JSONObject) = Profile(
        key = Base64.decode(j.getString("key"), Base64.DEFAULT),
        name = j.optString("name", "Your person"),
        avatar = j.optString("avatar").takeIf { it.isNotEmpty() && it != "null" },
        moments = j.optJSONObject("moments") ?: JSONObject(),
        notify = j.optBoolean("notify", true),
        hide = j.optBoolean("hide", false),
        hideCalls = j.optBoolean("hideCalls", false),
    )
}

/// What's been shown since August was last open (notified.json in the
/// app's files), shared with push.dart: whoever shows a message first
/// records it, and the other skips it. Messages stack from it.
object Shown {
    class Line(val text: String, val at: Long)

    private const val KEEP = 12
    private const val STACK = 6

    /// Records [key]; the messages to stack (oldest first), or null when
    /// it was shown already. A moment or a call rung isn't stacked.
    @Synchronized
    fun remember(
        context: Context,
        key: String,
        text: String,
        moment: Boolean = false,
        call: Boolean = false,
        msg: String? = null,
    ): List<Line>? {
        val f = File(context.filesDir, "notified.json")
        val list = try {
            if (f.exists()) JSONArray(f.readText()) else JSONArray()
        } catch (e: Exception) {
            JSONArray()
        }
        for (i in 0 until list.length()) {
            if (list.optJSONObject(i)?.optString("key") == key) return null
        }
        val now = System.currentTimeMillis()
        list.put(
            JSONObject()
                .put("key", key)
                .put("text", text)
                .put("at", SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS", Locale.US).format(Date(now)))
                .put("ms", now)
                .apply {
                    if (moment) put("moment", true)
                    if (call) put("call", true)
                    // The message's own id, for "Mark as read".
                    if (msg != null) put("msg", msg)
                },
        )
        val kept = JSONArray()
        for (i in maxOf(0, list.length() - KEEP) until list.length()) kept.put(list.get(i))
        try {
            f.writeText(kept.toString())
        } catch (e: Exception) {
            // Can't write: it shows just this one.
        }
        val lines = mutableListOf<Line>()
        for (i in 0 until kept.length()) {
            val e = kept.optJSONObject(i) ?: continue
            if (e.optBoolean("moment") || e.optBoolean("call")) continue
            lines += Line(e.optString("text"), e.optLong("ms", now))
        }
        return lines.takeLast(STACK)
    }
}
