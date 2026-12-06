package com.apexobd.apex_obd

import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.view.Surface
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.renderer.FlutterRenderer
import io.flutter.plugin.common.MethodChannel

/**
 * Points the shared engine's drawing at the Android Auto screen while it is
 * open and the phone screen is not, and tells Dart (lib/car/car_bridge.dart)
 * which one it is drawing for over the "apex/car" channel.
 *
 * The phone wins: while [MainActivity] is visible the engine draws there, and
 * the car screen goes back to the dash as soon as the phone screen closes.
 */
object CarDisplay {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var channel: MethodChannel? = null

    private var surface: Surface? = null
    private var width = 0
    private var height = 0
    private var dpi = 160
    private var stable: Rect? = null
    private var drawing = false

    /** Whether the phone screen is open, and so has the dash instead of the car. */
    var phoneVisible = false
        private set

    /** The dash theme in use, as Dart last reported it ("classic", "street", ...). */
    var theme = "classic"
        private set

    /** How many displays the theme has for the car's "Display" button to step through. */
    var displays = 1
        private set

    /** Called when [theme] or [phoneVisible] changes, so the car screen can update. */
    var onChanged: (() -> Unit)? = null

    private val showing get() = surface != null && !phoneVisible

    fun bind(e: FlutterEngine) {
        engine = e
        channel = MethodChannel(e.dartExecutor.binaryMessenger, "apex/car").also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Dart asks once it is running: is the car screen showing?
                    "hello" -> result.success(showing)
                    "theme" -> {
                        val t = call.argument<String>("theme") ?: theme
                        val d = call.argument<Int>("displays") ?: 1
                        if (t != theme || d != displays) {
                            theme = t
                            displays = d
                            onChanged?.invoke()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun surfaceAvailable(s: Surface, w: Int, h: Int, d: Int) = onMain {
        if (drawing) stopDrawing()
        surface = s
        width = w
        height = h
        dpi = if (d > 0) d else 160
        update()
    }

    fun surfaceDestroyed() = onMain {
        if (drawing) stopDrawing()
        surface = null
        update()
    }

    /** The part of the car screen the car's own buttons never cover. */
    fun stableAreaChanged(r: Rect) = onMain {
        stable = Rect(r)
        if (drawing) sendMetrics()
    }

    fun setPhoneVisible(v: Boolean) = onMain {
        val changed = v != phoneVisible
        phoneVisible = v
        update()
        if (changed) onChanged?.invoke()
    }

    /** Draws on the car again after the phone screen let go of the renderer. */
    fun restart() = onMain {
        if (drawing) {
            drawing = false
            update()
        }
    }

    /** A car-screen button: "nextTheme" or "nextDisplay". */
    fun send(action: String) = onMain { channel?.invokeMethod("action", action) }

    private fun update() {
        if (showing && !drawing) startDrawing() else if (!showing && drawing) stopDrawing()
        channel?.invokeMethod("carMode", showing)
    }

    private fun startDrawing() {
        val e = engine ?: return
        val s = surface ?: return
        e.renderer.startRenderingToSurface(s, false)
        e.renderer.surfaceChanged(width, height)
        sendMetrics()
        // The phone screen may have paused the app when it closed; the car
        // screen needs frames.
        e.lifecycleChannel.appIsResumed()
        drawing = true
    }

    private fun stopDrawing() {
        engine?.renderer?.stopRenderingToSurface()
        drawing = false
    }

    private fun sendMetrics() {
        val e = engine ?: return
        val m = FlutterRenderer.ViewportMetrics()
        m.width = width
        m.height = height
        m.devicePixelRatio = dpi / 160f
        stable?.let {
            m.viewPaddingLeft = it.left.coerceAtLeast(0)
            m.viewPaddingTop = it.top.coerceAtLeast(0)
            m.viewPaddingRight = (width - it.right).coerceAtLeast(0)
            m.viewPaddingBottom = (height - it.bottom).coerceAtLeast(0)
        }
        e.renderer.setViewportMetrics(m)
    }

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) block() else main.post(block)
    }
}
