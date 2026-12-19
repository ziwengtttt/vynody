package app.vynody.player

import android.accessibilityservice.AccessibilityService
import android.content.Intent
import android.view.accessibility.AccessibilityEvent

/**
 * Enables TYPE_ACCESSIBILITY_OVERLAY windows for floating lyrics.
 *
 * The user enables this service once in system accessibility settings. It
 * only provides the status-bar-level overlay window and never inspects window
 * content or input events.
 */
class FloatingLyricsAccessibilityService : AccessibilityService() {
    override fun onServiceConnected() {
        super.onServiceConnected()
        FloatingLyricsOverlay.onAccessibilityServiceConnected(this)
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) {
        // No content access is requested; the service only supplies an
        // accessibility overlay window.
    }

    override fun onInterrupt() {
    }

    override fun onUnbind(intent: Intent?): Boolean {
        FloatingLyricsOverlay.onAccessibilityServiceDisconnected(this)
        return super.onUnbind(intent)
    }

    override fun onDestroy() {
        FloatingLyricsOverlay.onAccessibilityServiceDisconnected(this)
        super.onDestroy()
    }
}
