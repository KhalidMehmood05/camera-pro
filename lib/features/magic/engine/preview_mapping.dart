import 'dart:ui';

/// Maps a normalised image-stream point to normalised preview space for a
/// portrait-locked device. The buffer is in sensor orientation; rotating
/// by the sensor orientation (clockwise) makes it upright for both lenses
/// in portrait. The front preview is mirrored horizontally while the
/// image stream is not, so front points are mirrored after rotation.
Offset imageToPreviewPoint(
  Offset p, {
  required int sensorOrientation,
  required bool isFront,
  required bool mirrorFront,
}) {
  final rotation = sensorOrientation % 360;
  var q = switch (rotation) {
    90 => Offset(1 - p.dy, p.dx),
    180 => Offset(1 - p.dx, 1 - p.dy),
    270 => Offset(p.dy, 1 - p.dx),
    _ => p,
  };
  if (isFront && mirrorFront) q = Offset(1 - q.dx, q.dy);
  return q;
}

/// Inverse of [imageToPreviewPoint]: normalised preview point to
/// normalised image-stream point. Used to sample the fixed performance
/// frame region out of each camera frame.
Offset previewToImagePoint(
  Offset q, {
  required int sensorOrientation,
  required bool isFront,
  required bool mirrorFront,
}) {
  var p = q;
  if (isFront && mirrorFront) p = Offset(1 - p.dx, p.dy);
  final rotation = sensorOrientation % 360;
  return switch (rotation) {
    90 => Offset(p.dy, 1 - p.dx),
    180 => Offset(1 - p.dx, 1 - p.dy),
    270 => Offset(1 - p.dy, p.dx),
    _ => p,
  };
}
