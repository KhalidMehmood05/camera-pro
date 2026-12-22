package com.khalid.camera_pro

import android.content.Context
import android.content.Intent
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
        private const val PREFS_NAME = "FlutterSharedPreferences"
    }
}
