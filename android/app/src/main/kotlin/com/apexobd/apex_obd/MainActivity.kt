package com.apexobd.apex_obd

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.View
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * The phone (or head unit) screen. It runs on the shared [ApexEngine], so the
 * Android Auto screen keeps the same connection, and hands the drawing back to
 * the car screen when it closes.
 */
class MainActivity : FlutterActivity() {
    private val main = Handler(Looper.getMainLooper())
    private var started = false

    override fun provideFlutterEngine(context: Context): FlutterEngine = ApexEngine.get(context)

    // The car screen may still be using it.
    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onStart() {
        started = true
        CarDisplay.setPhoneVisible(true)
        super.onStart()
        // The car screen may have set its own size meanwhile; have the phone
        // view send the phone's again.
        findViewById<View>(FLUTTER_VIEW_ID)?.requestApplyInsets()
    }

    override fun onStop() {
        super.onStop()
        started = false
        // Let the phone's drawing surface go first, then draw on the car again.
        main.postDelayed({ if (!started) CarDisplay.setPhoneVisible(false) }, 500)
    }

    override fun onDestroy() {
        super.onDestroy()
        // Closing the phone screen stops whatever the engine was drawing on.
        main.postDelayed({ if (!started) CarDisplay.restart() }, 500)
    }
}
