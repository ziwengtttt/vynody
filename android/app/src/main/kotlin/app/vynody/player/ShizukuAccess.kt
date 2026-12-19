package app.vynody.player

import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import rikka.shizuku.Shizuku

/**
 * Direct Shizuku integration for the floating lyric feature.
 *
 * - Enables/disables Vynody's AccessibilityService only while the floating
 *   lyrics feature is in use (so the overlay can use TYPE_ACCESSIBILITY_OVERLAY).
 * - Hides/restores the status bar clock by editing secure icon_blacklist.
 *
 * No MacroDroid broadcast is involved.
 */
object ShizukuAccess {
    private val mainHandler = Handler(Looper.getMainLooper())

    fun isBinderAvailable(): Boolean {
        return try {
            Shizuku.pingBinder()
        } catch (_: Throwable) {
            false
        }
    }

    fun isAuthorized(): Boolean {
        return try {
            isBinderAvailable() &&
                !Shizuku.isPreV11() &&
                Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
        } catch (_: Throwable) {
            false
        }
    }

    private fun post(callback: (Boolean) -> Unit, value: Boolean) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            callback(value)
        } else {
            mainHandler.post { callback(value) }
        }
    }

    private fun runScript(script: String, callback: (Boolean) -> Unit) {
        if (!isAuthorized()) {
            callback(false)
            return
        }
        Thread {
            var ok = false
            try {
                val process = Shizuku.newProcess(
                    arrayOf("sh", "-c", script),
                    null,
                    null,
                )
                // These scripts produce very little output; draining both pipes
                // avoids a blocked writer while still waiting for completion.
                process.inputStream.use { it.readBytes() }
                process.errorStream.use { it.readBytes() }
                ok = process.waitFor() == 0
            } catch (_: Throwable) {
                ok = false
            }
            post(callback, ok)
        }.start()
    }

    private fun accessibilityComponent(context: Context): String {
        return "${context.packageName}/${FloatingLyricsAccessibilityService::class.java.name}"
    }

    fun setAccessibilityEnabled(
        context: Context,
        enabled: Boolean,
        callback: (Boolean) -> Unit,
    ) {
        val component = accessibilityComponent(context.applicationContext)
        val script = if (enabled) {
            listOf(
                "svc='$component'",
                "cur=\$(/system/bin/settings get secure enabled_accessibility_services 2>/dev/null)",
                "[ \"\$cur\" = \"null\" ] && cur=\"\"",
                "case \":\$cur:\" in",
                "  *\":\$svc:\"*) ;;",
                "  *) if [ -n \"\$cur\" ]; then /system/bin/settings put secure enabled_accessibility_services \"\$cur:\$svc\"; else /system/bin/settings put secure enabled_accessibility_services \"\$svc\"; fi ;;",
                "esac",
                "/system/bin/settings put secure accessibility_enabled 1",
            ).joinToString("\n")
        } else {
            listOf(
                "svc='$component'",
                "cur=\$(/system/bin/settings get secure enabled_accessibility_services 2>/dev/null)",
                "[ \"\$cur\" = \"null\" ] && cur=\"\"",
                "new=\$(printf '%s' \"\$cur\" | tr ':' '\\n' | grep -vxF \"\$svc\" | tr '\\n' ':' | sed 's/:\$//')",
                "if [ -z \"\$new\" ]; then",
                "  /system/bin/settings delete secure enabled_accessibility_services",
                "  /system/bin/settings put secure accessibility_enabled 0",
                "else",
                "  /system/bin/settings put secure enabled_accessibility_services \"\$new\"",
                "fi",
            ).joinToString("\n")
        }
        runScript(script, callback)
    }

    fun setClockHidden(hidden: Boolean, callback: (Boolean) -> Unit) {
        val script = if (hidden) {
            listOf(
                "cur=\$(/system/bin/settings get secure icon_blacklist)",
                "if [ \"\$cur\" = \"null\" ] || [ -z \"\$cur\" ]; then",
                "  /system/bin/settings put secure icon_blacklist clock",
                "else",
                "  case \",\$cur,\" in",
                "    *,clock,*) ;;",
                "    *) /system/bin/settings put secure icon_blacklist \"\$cur,clock\" ;;",
                "  esac",
                "fi",
            ).joinToString("\n")
        } else {
            listOf(
                "cur=\$(/system/bin/settings get secure icon_blacklist)",
                "if [ \"\$cur\" = \"null\" ] || [ -z \"\$cur\" ]; then exit 0; fi",
                "new=\$(echo \"\$cur\" | tr ',' '\\n' | grep -vx clock | tr '\\n' ',' | sed 's/,\$//')",
                "if [ -z \"\$new\" ]; then /system/bin/settings delete secure icon_blacklist; else /system/bin/settings put secure icon_blacklist \"\$new\"; fi",
            ).joinToString("\n")
        }
        runScript(script, callback)
    }
}
