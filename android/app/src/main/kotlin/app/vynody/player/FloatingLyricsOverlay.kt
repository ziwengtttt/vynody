package app.vynody.player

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
 * 使用 TYPE_APPLICATION_OVERLAY，因此位于其他应用上方，但仍在系统状态栏之下。
 * 窗口支持拖动、位置记忆、透明圆角背景、歌词换行动画和显示/隐藏动画。
 */
object FloatingLyricsOverlay {
    private const val PREFS_NAME = "vynody_floating_lyrics"
    private const val KEY_X = "x"
    private const val KEY_Y = "y"

    private var appContext: Context? = null
    private var windowManager: WindowManager? = null
    private var rootView: LinearLayout? = null
    private var contentView: LinearLayout? = null
    private var lyricView: TextView? = null
    private var translationView: TextView? = null
    private var windowParams: WindowManager.LayoutParams? = null

    private var currentLyric = ""
    private var currentTranslation = ""
    private var contentTargetAlpha = 1f
    private var lineAnimationToken = 0
    private var isHiding = false
    private var suppressUntilResume = false

    fun hasPermission(context: Context): Boolean = Settings.canDrawOverlays(context)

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

    fun update(
        context: Context,
        text: String,
        translation: String,
        isPlaying: Boolean,
    ): Boolean {
        if (suppressUntilResume) return false
        if (!hasPermission(context)) {
            hideImmediate()
            return false
        }

        val ctx = context.applicationContext
        appContext = ctx
        val displayText = text.trim().ifEmpty { "♪" }
        val displayTranslation = translation.trim()

        if (rootView == null) {
            if (!createOverlay(ctx, displayText, displayTranslation, isPlaying)) {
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
        windowParams = null
        currentLyric = ""
        currentTranslation = ""
        lineAnimationToken++
        isHiding = false
        appContext = null
        windowManager = null
    }

    private fun createOverlay(
        ctx: Context,
        text: String,
        translation: String,
        isPlaying: Boolean,
    ): Boolean {
        val wm = ctx.getSystemService(Context.WINDOW_SERVICE) as? WindowManager ?: return false
        windowManager = wm

        val maxTextWidth = max(
            dp(ctx, 120),
            ctx.resources.displayMetrics.widthPixels - dp(ctx, 40),
        )

        val content = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }
        val lyric = TextView(ctx).apply {
            setTextColor(Color.WHITE)
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 18f)
            typeface = Typeface.DEFAULT_BOLD
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            maxWidth = maxTextWidth
        }
        val trans = TextView(ctx).apply {
            setTextColor(0xD9FFFFFF.toInt())
            setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f)
            maxLines = 2
            ellipsize = TextUtils.TruncateAt.END
            includeFontPadding = false
            maxWidth = maxTextWidth
            visibility = View.GONE
            setPadding(0, dp(ctx, 2), 0, 0)
        }
        content.addView(lyric)
        content.addView(trans)

        val root = LinearLayout(ctx).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(ctx, 14), dp(ctx, 8), dp(ctx, 14), dp(ctx, 9))
            background = GradientDrawable().apply {
                shape = GradientDrawable.RECTANGLE
                cornerRadius = dp(ctx, 22).toFloat()
                setColor(0xB3000000.toInt())
            }
            elevation = dp(ctx, 6).toFloat()
            alpha = 0f
            scaleX = 0.94f
            scaleY = 0.94f
            translationY = dp(ctx, 8).toFloat()
        }
        root.addView(content)

        val prefs = ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val defaultX = dp(ctx, 8)
        val defaultY = statusBarHeight(ctx) + dp(ctx, 8)
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.WRAP_CONTENT,
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE or
                WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL or
                WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN,
            PixelFormat.TRANSLUCENT,
        ).apply {
            gravity = Gravity.TOP or Gravity.LEFT
            x = prefs.getInt(KEY_X, defaultX)
            y = prefs.getInt(KEY_Y, defaultY)
        }

        rootView = root
        contentView = content
        lyricView = lyric
        translationView = trans
        windowParams = params
        appContext = ctx
        currentLyric = ""
        currentTranslation = ""
        contentTargetAlpha = if (isPlaying) 1f else 0.68f
        lineAnimationToken = 0
        isHiding = false

        applyContent(text, translation, isPlaying, false)

        var touchOffsetX = 0f
        var touchOffsetY = 0f
        var startX = 0
        var startY = 0
        root.setOnTouchListener(object : View.OnTouchListener {
            override fun onTouch(v: View, event: MotionEvent): Boolean {
                when (event.actionMasked) {
                    MotionEvent.ACTION_DOWN -> {
                        startX = params.x
                        startY = params.y
                        touchOffsetX = event.rawX
                        touchOffsetY = event.rawY
                        return true
                    }

                    MotionEvent.ACTION_MOVE -> {
                        val metrics = ctx.resources.displayMetrics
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
            windowParams = null
            windowManager = null
            appContext = null
            false
        }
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
        val displayTranslation = translation.trim()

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
        if (translation.isEmpty()) {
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
