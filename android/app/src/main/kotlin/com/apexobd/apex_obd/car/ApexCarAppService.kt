package com.apexobd.apex_obd.car

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Rect
import androidx.car.app.CarAppService
import androidx.car.app.CarContext
import androidx.car.app.AppManager
import androidx.car.app.Screen
import androidx.car.app.Session
import androidx.car.app.SurfaceCallback
import androidx.car.app.SurfaceContainer
import androidx.car.app.model.Action
import androidx.car.app.model.ActionStrip
import androidx.car.app.model.Template
import androidx.car.app.navigation.model.MessageInfo
import androidx.car.app.navigation.model.NavigationTemplate
import androidx.car.app.validation.HostValidator
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import com.apexobd.apex_obd.ApexEngine
import com.apexobd.apex_obd.CarDisplay

/**
 * Apex OBD on Android Auto: the dash theme in use, drawn live on the car
 * screen. Gauge apps have no Android Auto category, so this uses the
 * navigation category for its drawing surface; it is not for the Play Store,
 * and Android Auto shows it only with "Unknown sources" on in its developer
 * settings.
 */
class ApexCarAppService : CarAppService() {
    override fun createHostValidator(): HostValidator =
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
            HostValidator.ALLOW_ALL_HOSTS_VALIDATOR
        } else {
            // Android Auto and Android Automotive hosts, as listed by the library.
            HostValidator.Builder(applicationContext)
                .addAllowedHosts(androidx.car.app.R.array.hosts_allowlist_sample)
                .build()
        }

    override fun onCreateSession(): Session = ApexCarSession()
}

class ApexCarSession : Session() {
    override fun onCreateScreen(intent: Intent): Screen {
        // Starts the app (and its reconnect to the last adapter) if the phone
        // screen was never opened.
        ApexEngine.get(carContext)
        return DashCarScreen(carContext)
    }
}

/**
 * The car screen: a full-screen drawing surface the shared engine draws the
 * dash on, plus the car's own buttons to change theme and Street spec display.
 */
class DashCarScreen(carContext: CarContext) : Screen(carContext), SurfaceCallback {
    init {
        carContext.getCarService(AppManager::class.java).setSurfaceCallback(this)
        CarDisplay.onChanged = { invalidate() }
        lifecycle.addObserver(object : DefaultLifecycleObserver {
            override fun onDestroy(owner: LifecycleOwner) {
                CarDisplay.onChanged = null
                CarDisplay.surfaceDestroyed()
            }
        })
    }

    override fun onGetTemplate(): Template {
        val buttons = ActionStrip.Builder()
            .addAction(
                Action.Builder()
                    .setTitle("Theme")
                    .setOnClickListener { CarDisplay.send("nextTheme") }
                    .build(),
            )
        // Street spec's three displays, Premium MFD's three pages.
        if (CarDisplay.displays > 1) {
            buttons.addAction(
                Action.Builder()
                    .setTitle("Display")
                    .setOnClickListener { CarDisplay.send("nextDisplay") }
                    .build(),
            )
        }
        val template = NavigationTemplate.Builder().setActionStrip(buttons.build())
        // One engine draws one screen at a time, and the phone wins.
        if (CarDisplay.phoneVisible) {
            template.setNavigationInfo(
                MessageInfo.Builder("Open on your phone")
                    .setText("Leave Apex OBD on the phone to see the dash here.")
                    .build(),
            )
        }
        return template.build()
    }

    override fun onSurfaceAvailable(surfaceContainer: SurfaceContainer) {
        val s = surfaceContainer.surface ?: return
        CarDisplay.surfaceAvailable(s, surfaceContainer.width, surfaceContainer.height, surfaceContainer.dpi)
    }

    override fun onSurfaceDestroyed(surfaceContainer: SurfaceContainer) {
        CarDisplay.surfaceDestroyed()
    }

    override fun onStableAreaChanged(stableArea: Rect) {
        CarDisplay.stableAreaChanged(stableArea)
    }

    override fun onVisibleAreaChanged(visibleArea: Rect) {}
}
