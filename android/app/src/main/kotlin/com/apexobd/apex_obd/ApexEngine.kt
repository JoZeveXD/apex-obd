package com.apexobd.apex_obd

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * The one Flutter engine the app runs on, shared by the phone screen
 * ([MainActivity]) and the Android Auto car screen ([car.DashCarScreen]).
 * Whichever opens first creates it, so the OBD connection and live data keep
 * running when only the car screen is open, and both screens show the same
 * session. Only one of them is drawn at a time (see [CarDisplay]).
 */
object ApexEngine {
    private const val ID = "apex"

    fun get(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ID)?.let { return it }
        val engine = FlutterEngine(context.applicationContext)
        // Listen before Dart starts, so its first message finds us.
        CarDisplay.bind(engine)
        val app = context.applicationContext
        MethodChannel(engine.dartExecutor.binaryMessenger, "apex/app").setMethodCallHandler { call, result ->
            if (call.method == "version") result.success(versionName(app)) else result.notImplemented()
        }
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ID, engine)
        return engine
    }

    /** The installed version, as Settings → Apps shows it ("0.4.0"). */
    private fun versionName(context: Context): String? = try {
        val pm = context.packageManager
        val info = if (Build.VERSION.SDK_INT >= 33) {
            pm.getPackageInfo(context.packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(context.packageName, 0)
        }
        info.versionName
    } catch (e: Exception) {
        null
    }
}
