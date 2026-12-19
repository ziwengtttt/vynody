package app.vynody.player

import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import android.view.KeyEvent
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku

class MainActivity : AudioServiceActivity() {
    private companion object {
        const val SHIZUKU_PERMISSION_REQUEST_CODE = 0x5348
    }

    private val MEDIA_OBSERVER_CHANNEL = "app.vynody.player/media_observer"
    private val BATTERY_CHANNEL = "app.vynody.player/battery"
    private val VOLUME_KEY_CHANNEL = "app.vynody.player/volume_key"
    private val STATUS_BAR_LYRICS_CHANNEL = "app.vynody.player/status_bar_lyrics"

    private var eventSink: EventChannel.EventSink? = null
    private var contentObserver: ContentObserver? = null
    private var volumeKeyChannel: MethodChannel? = null
    @Volatile
    private var interceptVolumeKeys: Boolean = false

    private var pendingShizukuPermissionResult: MethodChannel.Result? = null

    private val shizukuPermissionListener =
        Shizuku.OnRequestPermissionResultListener { requestCode, grantResult ->
            if (requestCode == SHIZUKU_PERMISSION_REQUEST_CODE) {
                val pending = pendingShizukuPermissionResult
                pendingShizukuPermissionResult = null
                pending?.success(grantResult == PackageManager.PERMISSION_GRANTED)
            }
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        try {
            Shizuku.addRequestPermissionResultListener(shizukuPermissionListener)
        } catch (_: Throwable) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, MEDIA_OBSERVER_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    registerMediaObserver()
                }

                override fun onCancel(arguments: Any?) {
                    unregisterMediaObserver()
                    eventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BATTERY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openBatterySettings" -> {
                        try {
                            val intent = Intent().apply {
                                action = Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ERROR", e.message, null)
                        }
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            val intent = Intent().apply {
                                action = Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS
                                data = Uri.parse("package:$packageName")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ERROR", e.message, null)
                        }
                    }
                    "openAppSettings" -> {
                        try {
                            val intent = Intent().apply {
                                action = Settings.ACTION_APPLICATION_DETAILS_SETTINGS
                                data = Uri.parse("package:$packageName")
                                flags = Intent.FLAG_ACTIVITY_NEW_TASK
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("ERROR", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        val volChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VOLUME_KEY_CHANNEL)
        volumeKeyChannel = volChannel
        volChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setInterceptVolumeKeys" -> {
                    interceptVolumeKeys = call.argument<Boolean>("enabled") ?: false
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        val statusBarLyricsBridge = StatusBarLyricsBridge(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            STATUS_BAR_LYRICS_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isStatusBarLyricsSupported" -> {
                    result.success(statusBarLyricsBridge.isStatusBarLyricsSupported())
                }
                "updateStatusBarLyric" -> {
                    val text = call.argument<String>("text") ?: ""
                    result.success(statusBarLyricsBridge.updateStatusBarLyric(text))
                }
                "clearStatusBarLyric" -> {
                    statusBarLyricsBridge.clearStatusBarLyric()
                    result.success(null)
                }
                "sendLyricBroadcast" -> {
                    val extras = (call.arguments as? Map<*, *>)?.entries?.associate {
                        it.key.toString() to (it.value?.toString() ?: "")
                    } ?: emptyMap()
                    statusBarLyricsBridge.sendLyricBroadcast(extras)
                    result.success(null)
                }
                "sendLyricClearBroadcast" -> {
                    statusBarLyricsBridge.sendLyricClearBroadcast()
                    result.success(null)
                }
                "isFlymeDevice" -> {
                    result.success(statusBarLyricsBridge.isFlymeSystem())
                }
                "hasOverlayPermission" -> {
                    result.success(FloatingLyricsOverlay.hasPermission(this))
                }
                "requestOverlayPermission" -> {
                    FloatingLyricsOverlay.requestPermission(this)
                    result.success(true)
                }
                "updateFloatingLyric" -> {
                    val text = call.argument<String>("text") ?: ""
                    val translation = call.argument<String>("translation") ?: ""
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: true
                    val fontSize = (call.argument<Number>("fontSize") ?: 18).toFloat()
                    val compact = call.argument<Boolean>("compact") ?: false
                    val backgroundAlpha =
                        (call.argument<Number>("backgroundAlpha") ?: 0.70).toFloat()
                    val locked = call.argument<Boolean>("locked") ?: false
                    result.success(
                        FloatingLyricsOverlay.update(
                            this,
                            text,
                            translation,
                            isPlaying,
                            fontSize,
                            compact,
                            backgroundAlpha,
                            locked,
                        ),
                    )
                }
                "hideFloatingLyric" -> {
                    FloatingLyricsOverlay.hide()
                    result.success(null)
                }
                "notifyAppTaskRemoved" -> {
                    FloatingLyricsOverlay.onTaskRemoved()
                    result.success(null)
                }
                "isShizukuAvailable" -> {
                    result.success(ShizukuAccess.isBinderAvailable())
                }
                "isShizukuAuthorized" -> {
                    result.success(ShizukuAccess.isAuthorized())
                }
                "requestShizukuPermission" -> {
                    if (!ShizukuAccess.isBinderAvailable() || Shizuku.isPreV11()) {
                        result.success(false)
                    } else if (ShizukuAccess.isAuthorized()) {
                        result.success(true)
                    } else if (pendingShizukuPermissionResult != null) {
                        result.success(false)
                    } else {
                        pendingShizukuPermissionResult = result
                        try {
                            Shizuku.requestPermission(SHIZUKU_PERMISSION_REQUEST_CODE)
                        } catch (_: Throwable) {
                            pendingShizukuPermissionResult = null
                            result.success(false)
                        }
                    }
                }
                "setFloatingAccessibility" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    ShizukuAccess.setAccessibilityEnabled(this, enabled) { ok ->
                        result.success(ok)
                    }
                }
                "setStatusBarClockHidden" -> {
                    val hidden = call.argument<Boolean>("hidden") ?: false
                    ShizukuAccess.setClockHidden(hidden) { ok ->
                        result.success(ok)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onResume() {
        super.onResume()
        FloatingLyricsOverlay.onActivityResumed()
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (interceptVolumeKeys) {
            val keyCode = event.keyCode
            if (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
                if (event.action == KeyEvent.ACTION_DOWN) {
                    val direction = if (keyCode == KeyEvent.KEYCODE_VOLUME_UP) 1 else -1
                    volumeKeyChannel?.invokeMethod("onVolumeKey", mapOf("direction" to direction))
                }
                return true
            }
        }
        return super.dispatchKeyEvent(event)
    }

    private fun registerMediaObserver() {
        if (contentObserver != null) return

        val handler = Handler(Looper.getMainLooper())
        contentObserver = object : ContentObserver(handler) {
            override fun onChange(selfChange: Boolean, uri: Uri?) {
                super.onChange(selfChange, uri)
                // Avoid flooding with multiple changes in short time
                handler.removeCallbacksAndMessages(null)
                handler.postDelayed({
                    eventSink?.success("media_changed")
                }, 1000)
            }
        }

        try {
            contentResolver.registerContentObserver(
                MediaStore.Audio.Media.EXTERNAL_CONTENT_URI,
                true,
                contentObserver!!
            )
        } catch (e: Exception) {
            // Log error or notify flutter if needed
        }
    }

    private fun unregisterMediaObserver() {
        contentObserver?.let {
            contentResolver.unregisterContentObserver(it)
            contentObserver = null
        }
    }

    override fun onDestroy() {
        unregisterMediaObserver()
        try {
            Shizuku.removeRequestPermissionResultListener(shizukuPermissionListener)
        } catch (_: Throwable) {
        }
        pendingShizukuPermissionResult?.let {
            pendingShizukuPermissionResult = null
            try {
                it.success(false)
            } catch (_: Throwable) {
            }
        }
        super.onDestroy()
    }
}
