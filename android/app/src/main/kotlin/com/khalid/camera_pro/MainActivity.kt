package com.khalid.camera_pro

import android.content.Context
import android.content.Intent
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.provider.MediaStore
import android.view.KeyEvent
import kotlin.math.sqrt
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity(), SensorEventListener {
    private var performanceChannel: MethodChannel? = null
    private var performanceActive = false
    private var shakeEnabled = false
    private var lastShakeAt = 0L
    private var lastAccel = 0f

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, GALLERY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openGallery" -> {
                        openGallery()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Settings persistence in Android SharedPreferences. Uses the same
        // file name and "flutter." key prefix as the shared_preferences
        // plugin did, so settings saved by earlier builds carry over.
        MethodChannel(messenger, SETTINGS_CHANNEL)
            .setMethodCallHandler { call, result ->
                val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                when (call.method) {
                    "getString" -> {
                        val key = call.argument<String>("key")
                        result.success(
                            if (key == null) null
                            else prefs.getString("flutter.$key", null)
                        )
                    }
                    "setString" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null) {
                            prefs.edit().putString("flutter.$key", value).apply()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Performance triggers: volume keys + shake, only while the
        // concealed performance mode is active. Volume keys are consumed
        // so no volume UI appears on screen during a performance.
        performanceChannel = MethodChannel(messenger, PERFORMANCE_CHANNEL)
        performanceChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "setActive" -> {
                    performanceActive = call.argument<Boolean>("active") ?: false
                    shakeEnabled = call.argument<Boolean>("shake") ?: false
                    updateShakeListener()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun updateShakeListener() {
        val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        sm.unregisterListener(this)
        if (performanceActive && shakeEnabled) {
            sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
                sm.registerListener(this, it, SensorManager.SENSOR_DELAY_GAME)
            }
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        val x = event.values[0]; val y = event.values[1]; val z = event.values[2]
        val accel = sqrt(x * x + y * y + z * z)
        val delta = kotlin.math.abs(accel - lastAccel)
        lastAccel = accel
        val now = System.currentTimeMillis()
        if (delta > 12f && now - lastShakeAt > 900) {
            lastShakeAt = now
            performanceChannel?.invokeMethod("shake", null)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (performanceActive) {
            when (keyCode) {
                KeyEvent.KEYCODE_VOLUME_UP -> {
                    performanceChannel?.invokeMethod("volumeUp", null)
                    return true
                }
                KeyEvent.KEYCODE_VOLUME_DOWN -> {
                    performanceChannel?.invokeMethod("volumeDown", null)
                    return true
                }
            }
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onDestroy() {
        val sm = getSystemService(Context.SENSOR_SERVICE) as SensorManager
        sm.unregisterListener(this)
        super.onDestroy()
    }

    private fun openGallery() {
        // Prefer the device's gallery app; fall back to the image picker.
        val galleryIntent = Intent(Intent.ACTION_MAIN).apply {
            addCategory(Intent.CATEGORY_APP_GALLERY)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK
        }
        try {
            startActivity(galleryIntent)
        } catch (e: Exception) {
            val pickIntent = Intent(
                Intent.ACTION_PICK,
                MediaStore.Images.Media.EXTERNAL_CONTENT_URI
            ).apply { flags = Intent.FLAG_ACTIVITY_NEW_TASK }
            try {
                startActivity(pickIntent)
            } catch (ignored: Exception) {
                // No gallery app available; in-app preview still works.
            }
        }
    }

    companion object {
        private const val GALLERY_CHANNEL = "com.khalid.camerapro/gallery"
        private const val SETTINGS_CHANNEL = "com.khalid.camerapro/settings"
        private const val PERFORMANCE_CHANNEL = "com.khalid.camerapro/performance"
        private const val PREFS_NAME = "FlutterSharedPreferences"
    }
}
