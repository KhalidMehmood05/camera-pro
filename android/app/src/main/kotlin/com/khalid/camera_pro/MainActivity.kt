package com.khalid.camera_pro

import android.content.Intent
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, GALLERY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openGallery" -> {
                        openGallery()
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
    }
}
