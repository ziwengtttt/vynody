package app.vynody.player

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build

/**
 * Flyme status bar lyrics (notification ticker + private notification flags)
 * and a small broadcast bridge for MacroDroid.
 */
class StatusBarLyricsBridge(private val context: Context) {
    companion object {
        const val CHANNEL_ID = "app.vynody.player.channel.status_lyrics"
        const val NOTIFICATION_ID = 9101
        const val MACRODROID_PACKAGE = "com.arlosoft.macrodroid"
        const val ACTION_LYRIC_UPDATE = "app.vynody.player.LYRIC_UPDATE"
        const val ACTION_LYRIC_CLEAR = "app.vynody.player.LYRIC_CLEAR"
        const val ACTION_FLOATING_CLOCK_HIDE =
            "app.vynody.player.FLOATING_LYRICS_CLOCK_HIDE"
        const val ACTION_FLOATING_CLOCK_SHOW =
            "app.vynody.player.FLOATING_LYRICS_CLOCK_SHOW"
        private const val CLOCK_PREFS = "vynody_floating_clock"
        private const val KEY_CLOCK_HIDDEN = "clock_hidden"

        private const val CHANNEL_NAME = "Vynody 状态栏歌词"
        private const val CHANNEL_DESCRIPTION = "在魅族状态栏显示当前播放歌词"
    }

    private val notificationManager: NotificationManager?
        get() = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private val clockPrefs: SharedPreferences
        get() = context.getSharedPreferences(CLOCK_PREFS, Context.MODE_PRIVATE)

    private fun privateFlag(name: String): Int? {
        return try {
            Notification::class.java.getField(name).getInt(null)
        } catch (_: Throwable) {
            null
        }
    }

    private fun alwaysShowTickerFlag(): Int? = privateFlag("FLAG_ALWAYS_SHOW_TICKER")
    private fun onlyUpdateTickerFlag(): Int? = privateFlag("FLAG_ONLY_UPDATE_TICKER")

    fun isStatusBarLyricsSupported(): Boolean =
        alwaysShowTickerFlag() != null && onlyUpdateTickerFlag() != null

    fun isFlymeSystem(): Boolean {
        val brand = Build.BRAND.orEmpty().lowercase()
        val manufacturer = Build.MANUFACTURER.orEmpty().lowercase()
        val display = Build.DISPLAY.orEmpty().lowercase()
        return brand.contains("meizu") ||
            manufacturer.contains("meizu") ||
            display.contains("flyme")
    }

    private fun hasNotificationPermission(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = notificationManager ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            CHANNEL_NAME,
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = CHANNEL_DESCRIPTION
            setSound(null, null)
            enableVibration(false)
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    fun updateStatusBarLyric(text: String): Boolean {
        if (!isStatusBarLyricsSupported()) return false
        if (!hasNotificationPermission()) return false
        val alwaysFlag = alwaysShowTickerFlag() ?: return false
        val onlyUpdateFlag = onlyUpdateTickerFlag() ?: return false

        val manager = notificationManager ?: return false
        ensureChannel()

        val builder = Notification.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_status_bar_lyric_blank)
            .setContentTitle("Vynody")
            .setContentText(text)
            .setTicker(text)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setAutoCancel(false)
            .setShowWhen(false)
            .setCategory(Notification.CATEGORY_TRANSPORT)

        val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launchIntent != null) {
            val intent = launchIntent.apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            builder.setContentIntent(
                PendingIntent.getActivity(
                    context,
                    0,
                    intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
        }

        return try {
            val notification = builder.build()
            // These two private Flyme bits are not set by the platform builder.
            notification.flags = notification.flags + alwaysFlag + onlyUpdateFlag
            manager.notify(NOTIFICATION_ID, notification)
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun clearStatusBarLyric() {
        try {
            notificationManager?.cancel(NOTIFICATION_ID)
        } catch (_: Throwable) {
        }
    }

    private fun sendMacroDroidBroadcast(action: String, extras: Map<String, String>) {
        val intent = Intent(action).apply {
            setPackage(MACRODROID_PACKAGE)
            addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
            extras.forEach { (key, value) -> putExtra(key, value) }
        }
        try {
            context.sendBroadcast(intent)
        } catch (_: Throwable) {
        }
    }

    fun sendLyricBroadcast(extras: Map<String, String>) {
        sendMacroDroidBroadcast(ACTION_LYRIC_UPDATE, extras)
    }

    fun sendLyricClearBroadcast() {
        sendMacroDroidBroadcast(ACTION_LYRIC_CLEAR, emptyMap())
    }

    fun sendFloatingClockHideBroadcast() {
        clockPrefs.edit().putBoolean(KEY_CLOCK_HIDDEN, true).apply()
        sendMacroDroidBroadcast(ACTION_FLOATING_CLOCK_HIDE, emptyMap())
    }

    fun sendFloatingClockShowBroadcast() {
        clockPrefs.edit().putBoolean(KEY_CLOCK_HIDDEN, false).apply()
        sendMacroDroidBroadcast(ACTION_FLOATING_CLOCK_SHOW, emptyMap())
    }

    /**
     * 上滑移除任务时由原生侧直接补发恢复广播，避免等 Dart 异步链。
     * 只在之前确实由 Vynody 请求过隐藏时发送，避免误恢复用户自己隐藏的时钟。
     */
    fun restoreFloatingClockOnTaskRemoved() {
        if (!clockPrefs.getBoolean(KEY_CLOCK_HIDDEN, false)) return
        sendFloatingClockShowBroadcast()
    }
}
