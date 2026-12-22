import 'package:flutter/services.dart';
import 'package:gal/gal.dart';

/// Saving to / opening the device gallery (Android MediaStore via `gal`,
/// plus a small platform channel to open the system gallery app).
class GalleryService {
  static const _channel = MethodChannel('com.khalid.camerapro/gallery');

  /// Saves [path] into the "Camera Pro" album. Returns true on success.
  static Future<bool> savePhoto(String path) async {
    try {
      final hasAccess = await Gal.hasAccess(toAlbum: true);
      if (!hasAccess) {
        final granted = await Gal.requestAccess(toAlbum: true);
        if (!granted) return false;
      }
      await Gal.putImage(path, album: 'Camera Pro');
      return true;
    } on GalException {
      return false;
    }
  }

  static Future<void> openSystemGallery() async {
    try {
      await _channel.invokeMethod<void>('openGallery');
    } on PlatformException {
      // No gallery app resolved; the in-app preview remains available.
    } on MissingPluginException {
      // Non-Android host (tests).
    }
  }
}
