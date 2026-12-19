package app.vynody.player

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.provider.Settings
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.animation.AccelerateInterpolator
import android.view.animation.DecelerateInterpolator
import android.widget.LinearLayout
import android.widget.TextView
import kotlin.math.max

/**
 * Vynody 内置悬浮歌词窗。
 *
 * 普通模式使用 TYPE_APPLICATION_OVERLAY，位于其他应用上方、系统状态栏之下。
 * 无障碍模式使用 TYPE_ACCESSIBILITY_OVERLAY，可以拖动进入状态栏区域。
 */
object FloatingLyricsOverlay {
    private const val PREFS_NAME = "vynody_floating_lyrics"
    private const val KEY_X = "x"
    private const val KEY_Y = "y"
    private const val KEY_A11Y_Y_MIGRATED = "a11y_y_migrated"

    private var appContext: Context? = null
    private var windowContext: Context? = null
    private var windowManager: WindowManager? = null
    private var rootView: LinearLayout? = null
    private var contentView: LinearLayout? = null
    private var lyricView: TextView? = null
    private var translationView: TextView? = null
    private var backgroundDrawable: GradientDrawable? = null
    private var windowParams: WindowManager.LayoutParams? = null

    private var accessibilityService: AccessibilityService? = null
    private var usingAccessibilityOverlay = false

    private var currentLyric = ""
    private var currentTranslation = ""
    private var currentIsPlaying = true
    private var currentFontSize = 18f
    private var currentCompact = false
    private var currentBackgroundAlpha = 0.70f
    private var currentLocked = false
    private var currentMaxTextWidth = 0

    private var contentTargetAlpha = 1f
    private var lineAnimationToken = 0
    private var isHiding = false
    private var suppressUntilResume = false

    fun hasPermission(context: Context): Boolean = Settings.canDrawOverlays(context)

    fun isAccessibilityConnected(): Boolean = accessibilityService != null

    fun requestPermission(context: Context) {
        try {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:${context.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        } catch (_: Throwable) {
        }
    }

    fun onActivityResumed() {
        suppressUntilResume = false
    }

    fun onTaskRemoved() {
        suppressUntilResume = true
        hide()
    }

    fun onAccessibilityServiceConnected(service: FloatingLyricsAccessibilityService) {
        accessibilityService = service
        if (!suppressUntilResume && rootView != null && !usingAccessibilityOverlay) {
            recreateCurrentOverlay()
        }
    }

    fun onAccessibilityServiceDisconnected(service: FloatingLyricsAccessibilityService) {
        if (accessibilityService !== service) return
        accessibilityService = null
        if (rootView != null) {
            if (suppressUntilResume) {
                hideImmediate()
            } else {
                hide()
            }
        }
    }

    fun update(
        context: Context,
        text: String,
        translation: String,
        isPlaying: Boolean,
        fontSize: Float,
        compact: Boolean,
        backgroundAlpha: Float,
        locked: Boolean,
    ): Boolean {
        if (suppressUntilResume) return false

        val appCtx = context.applicationContext
        val service = accessibilityService
        // 悬浮歌词只使用无障碍悬浮窗层；未开启无障碍时不显示普通悬浮窗，
        // 避免出现“时钟隐藏了但窗口仍在状态栏下面”的状态。
        if (service == null) {
            hideImmediate()
            return false
        }
        val useAccessibility = true

        // If the platform mode changed (normal <-> accessibility), recreate the
        // window with the new type while preserving the saved position.
        if (rootView != null && usingAccessibilityOverlay != useAccessibility) {
            saveCurrentPosition()
            hideImmediate()
        }

        currentFontSize = fontSize.coerceIn(10f, 36f)
        currentCompact = compact
        currentBackgroundAlpha = backgroundAlpha.coerceIn(0f, 1f)
        currentLocked = locked
        currentIsPlaying = isPlaying

        val displayText = text.trim().ifEmpty { "♪" }
        val displayTranslation = if (currentCompact) "" else translation.trim()

        if (rootView == null) {
            if (!createOverlay(
                    appCtx,
                    service ?: appCtx,
                    useAccessibility,
                    displayText,
                    displayTranslation,
                    isPlaying,
                )
            ) {
                return false
            }
            animateIn()
        } else {
            if (isHiding) {
                rootView?.animate()?.cancel()
                rootView?.alpha = 1f
                rootView?.scaleX = 1f
                rootView?.scaleY = 1f
                rootView?.translationY = 0f
                isHiding = false
            }
            applyStyle()
            applyContent(displayText, displayTranslation, isPlaying, true)
        }
        return rootView != null
    }

    fun hide() {
        val view = rootView ?: return
        val ctx = appContext ?: return
        if (isHiding) return
        isHiding = true
        lineAnimationToken++
        contentView?.animate()?.cancel()
        view.animate()?.cancel()
        view.animate()
            .alpha(0f)
            .scaleX(0.96f)
            .scaleY(0.96f)
            .translationY(dp(ctx, 6).toFloat())
            .setDuration(180)
            .setInterpolator(AccelerateInterpolator())
            .withEndAction {
                if (rootView === view) {
                    removeOverlay(view)
                }
            }
            .start()
    }

    private fun hideImmediate() {
        rootView?.let { removeOverlay(it) } ?: run {
            isHiding = false
        }
    }

    private fun saveCurrentPosition() {
        val params = windowParams ?: return
        val prefs = appContext?.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            ?: return
        prefs.edit()
            .putInt(KEY_X, params.x)
            .putInt(KEY_Y, params.y)
            .apply()
    }

    private fun recreateCurrentOverlay() {
        val appCtx = appContext ?: return
        val oldView = rootView ?: return
        val text = currentLyric
        val translation = currentTranslation
        val isPlaying = currentIsPlaying
        val fontSize = currentFontSize
        val compact = currentCompact
        val backgroundAlpha = currentBackgroundAlpha
        val locked = currentLocked
        val wasHiding = isHiding

        saveCurrentPosition()
        removeOverlay(oldView)
        if (!wasHiding) {
            update(
                appCtx,
                text,
                translation,
                isPlaying,
                fontSize,
                compact,
                backgroundAlpha,
                locked,
            )
        }
    }

    private fun removeOverlay(view: View) {
        view.animate()?.cancel()
        contentView?.animate()?.cancel()
        try {
            windowManager?.removeView(view)
        } catch (_: Throwable) {
        }
        rootView = null
        contentView = null
        lyricView = null
        translationView = null
        backgroundDrawable = null
        windowParams = null
        currentLyric = ""
        currentTranslation = ""
        currentIsPlaying = true
        currentCompact = false
        currentMaxTextWidth = 0
        lineAnimationToken++
        isHiding = false
        usingAccessibilityOverlay = false
        appContext = null
        windowContext = null
        windowManager = null
    }

    private fun createOverlay(
        appCtx: Context,
        viewCtx: Context,
        useAccessibility: Boolean,
        text: String,
        translation: String,
        isPlaying: Boolean,
    ): Boolean {
        val wm = viewCtx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager
            ?: return false
        windowManager = wm
        appContext = appCtx
        windowContext = viewCtx
        usingAccessibilityOverlay = useAccessibility

        currentMaxTextWidth = max(
            dp(viewCtx, 120),
            viewCtx.resources.displayMetrics.widthPixels - dp(viewCtx, 40),
        )

        val content = LinearLayout(viewCtx).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        val lyric = TextView(viewCtx).apply {
            setTextColor(Color.WHITE)
            typeface = Typeface.DEFAULT_BOLD
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            maxWidth = currentMaxTextWidth
        }
        val trans = TextView(viewCtx).apply {
            setTextColor(0xD9FFFFFF.toInt())
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            maxWidth = currentMaxTextWidth
            visibility = View.GONE
            setPadding(0, dp(viewCtx, 2), 0, 0)
        }
        content.addView(lyric)
        content.addView(trans)

        val background = GradientDrawable().apply {
            shape = GradientDrawable.RECTANGLE
        }
        val root = LinearLayout(viewCtx).apply {
            orientation = LinearLayout.VERTICAL
            this.background = background
            elevation = dp(viewCtx, 6).toFloat()
            alpha = 0f
            scaleX = 0.94f
            scaleY = 0.94f
            translationY = dp(viewCtx, 8).toFloat()
        }
        root.addView(content)

        val prefs = appCtx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val defaultX = dp(viewCtx, 8)
        val defaultY = 0
        val baseFlags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        val flags = if (currentLocked) {
            baseFlags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        } else {
            baseFlags
        }
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            if (useAccessibility) {
                WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY
            } else {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            },
            flags,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.LEFT
            x = max(0, prefs.getInt(KEY_X, defaultX))
            val savedY = prefs.getInt(KEY_Y, defaultY)
            val hasA11yPosition = prefs.getBoolean(KEY_A11Y_Y_MIGRATED, false)
            y = if (useAccessibility) {
                // 旧版普通悬浮窗保存的位置在状态栏下方；首次切到无障碍层时
                // 从状态栏顶部开始，之后才沿用用户拖动后的位置。
                if (hasA11yPosition) max(0, savedY) else 0
            } else {
                // A position saved inside the status bar cannot be reached by a
                // normal application overlay; keep the fallback visible.
                max(savedY, statusBarHeight(viewCtx) + dp(viewCtx, 4))
            }
        }

        if (useAccessibility && !prefs.getBoolean(KEY_A11Y_Y_MIGRATED, false)) {
            prefs.edit()
                .putInt(KEY_Y, 0)
                .putBoolean(KEY_A11Y_Y_MIGRATED, true)
                .apply()
        }

        rootView = root
        contentView = content
        lyricView = lyric
        translationView = trans
        backgroundDrawable = background
        windowParams = params
        contentTargetAlpha = if (isPlaying) 1f else 0.68f
        lineAnimationToken = 0
        isHiding = false
        currentLyric = ""
        currentTranslation = ""

        applyStyle()
        applyContent(text, translation, isPlaying, false)

        var touchOffsetX = 0f
        var touchOffsetY = 0f
        var startX = 0
        var startY = 0
        root.setOnTouchListener(object : View.OnTouchListener {
            override fun onTouch(v: View, event: MotionEvent): Boolean {
                if (currentLocked) return false
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        startX = params.x
                        startY = params.y
                        touchOffsetX = event.rawX
                        touchOffsetY = event.rawY
                        return true
                    }

                    MotionEvent.ACTION_MOVE -> {
                        val metrics = viewCtx.resources.displayMetrics
                        val maxX = max(0, metrics.widthPixels - v.width)
                        val maxY = max(0, metrics.heightPixels - v.height)
                        params.x = (startX + (event.rawX - touchOffsetX)).toInt()
                            .coerceIn(0, maxX)
                        params.y = (startY + (event.rawY - touchOffsetY)).toInt()
                            .coerceIn(0, maxY)
                        try {
                            wm.updateViewLayout(v, params)
                        } catch (_: Throwable) {
                        }
                        return true
                    }

                    MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                        prefs.edit()
                            .putInt(KEY_X, params.x)
                            .putInt(KEY_Y, params.y)
                            .apply()
                        return true
                    }
                }
                return false
            }
        })

        return try {
            wm.addView(root, params)
            true
        } catch (_: Throwable) {
            rootView = null
            contentView = null
            lyricView = null
            translationView = null
            backgroundDrawable = null
            windowParams = null
            windowManager = null
            appContext = null
            windowContext = null
            usingAccessibilityOverlay = false
            false
        }
    }

    private fun applyStyle() {
        val ctx = windowContext ?: return
        val root = rootView ?: return
        val content = contentView ?: return
        val lyric = lyricView ?: return
        val trans = translationView ?: return
        val background = backgroundDrawable ?: return
        val params = windowParams ?: return

        val horizontalPadding = if (currentCompact) 10 else 14
        val verticalPadding = if (currentCompact) 6 else 8
        root.setPadding(
            dp(ctx, horizontalPadding),
            dp(ctx, verticalPadding),
            dp(ctx, horizontalPadding),
            dp(ctx, verticalPadding + 1),
        )
        background.cornerRadius = dp(ctx, if (currentCompact) 16 else 22).toFloat()
        background.setColor(
            Color.argb(
                (currentBackgroundAlpha * 255f).toInt().coerceIn(0, 255),
                0,
                0,
                0,
            ),
        )
        lyric.setTextSize(TypedValue.COMPLEX_UNIT_SP, currentFontSize)
        lyric.maxLines = if (currentCompact) 1 else 2
        lyric.maxWidth = currentMaxTextWidth
        trans.setTextSize(
            TypedValue.COMPLEX_UNIT_SP,
            max(10f, currentFontSize * 0.72f),
        )
        trans.maxLines = if (currentCompact) 1 else 2
        trans.maxWidth = currentMaxTextWidth
        if (currentCompact) {
            trans.visibility = View.GONE
        }

        val baseFlags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
            WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN or
            WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS
        val newFlags = if (currentLocked) {
            baseFlags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        } else {
            baseFlags
        }
        if (params.flags != newFlags) {
            params.flags = newFlags
            try {
                windowManager?.updateViewLayout(root, params)
            } catch (_: Throwable) {
            }
        }
        // 防止超大字号/翻译导致窗口超出屏幕；正常内容时仍由系统按 WRAP_CONTENT
        // 计算高度，超限时才钳制到屏幕高度。
        root.post {
            if (rootView !== root) return@post
            val maxHeight = ctx.resources.displayMetrics.heightPixels
            val measuredHeight = root.height
            if (measuredHeight > maxHeight && params.height != maxHeight) {
                params.height = maxHeight
                try {
                    windowManager?.updateViewLayout(root, params)
                } catch (_: Throwable) {
                }
            }
        }
        // Content is updated separately; keep reference used to avoid lint
        // warnings about an unused local during refactors.
        content.alpha = contentTargetAlpha
    }

    private fun animateIn() {
        val view = rootView ?: return
        view.animate()
            .alpha(1f)
            .scaleX(1f)
            .scaleY(1f)
            .translationY(0f)
            .setDuration(240)
            .setInterpolator(DecelerateInterpolator())
            .start()
    }

    private fun applyContent(
        text: String,
        translation: String,
        isPlaying: Boolean,
        animateLine: Boolean,
    ) {
        val ctx = appContext ?: return
        val content = contentView ?: return
        val lyric = lyricView ?: return
        val trans = translationView ?: return

        contentTargetAlpha = if (isPlaying) 1f else 0.68f
        currentIsPlaying = isPlaying
        val displayTranslation = if (currentCompact) "" else translation.trim()

        if (text == currentLyric && displayTranslation == currentTranslation) {
            content.animate().cancel()
            content.alpha = contentTargetAlpha
            content.translationY = 0f
            return
        }

        lineAnimationToken++
        val token = lineAnimationToken
        content.animate().cancel()

        if (!animateLine || currentLyric.isEmpty()) {
            currentLyric = text
            currentTranslation = displayTranslation
            setTexts(lyric, trans, text, displayTranslation)
            content.alpha = contentTargetAlpha
            content.translationY = 0f
            return
        }

        content.animate()
            .alpha(0f)
            .translationY(-dp(ctx, 5).toFloat())
            .setDuration(110)
            .setInterpolator(AccelerateInterpolator())
            .withEndAction {
                if (token != lineAnimationToken || contentView !== content) {
                    return@withEndAction
                }
                currentLyric = text
                currentTranslation = displayTranslation
                setTexts(lyric, trans, text, displayTranslation)
                content.translationY = dp(ctx, 10).toFloat()
                content.animate()
                    .alpha(contentTargetAlpha)
                    .translationY(0f)
                    .setDuration(220)
                    .setInterpolator(DecelerateInterpolator())
                    .start()
            }
            .start()
    }

    private fun setTexts(
        lyric: TextView,
        trans: TextView,
        text: String,
        translation: String,
    ) {
        lyric.text = text
        if (translation.isEmpty() || currentCompact) {
            trans.text = ""
            trans.visibility = View.GONE
        } else {
            trans.text = translation
            trans.visibility = View.VISIBLE
        }
    }

    private fun statusBarHeight(ctx: Context): Int {
        val id = ctx.resources.getIdentifier(
            "status_bar_height",
            "dimen",
            "android",
        )
        return if (id > 0) ctx.resources.getDimensionPixelSize(id) else 0
    }

    private fun dp(ctx: Context, value: Int): Int {
        return (value * ctx.resources.displayMetrics.density).toInt()
    }
}
