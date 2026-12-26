import 'dart:async';
import '../../magic/engine/preview_mapping.dart';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../gallery/gallery_service.dart';
import '../../magic/engine/magic_controller.dart';
import '../../magic/rendering/card_overlay.dart';
import '../../settings/screens/settings_screen.dart';
import '../../settings/services/app_settings.dart';

/// The main camera. Looks and behaves like an ordinary professional camera
/// app; the concealed performance system, when enabled in hidden settings,
/// runs silently on the image stream underneath.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  late final MagicController _magic;
  int _cameraIndex = 0;
  FlashMode _flashMode = FlashMode.auto;
  double _zoom = 1;
  double _minZoom = 1;
  double _maxZoom = 1;
  double _baseZoom = 1;
  double _exposure = 0;
  double _minExposure = 0;
  double _maxExposure = 0;
  Offset? _focusIndicator;
  Timer? _focusTimer;
  String? _lastPhotoPath;
  String? _error;
  bool _capturing = false;
  bool _flashFeedback = false;
  bool _processingFrame = false;
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _appliedResolution = -1;
  bool _streamWanted = false;
  double _previewAspect = 0.46;

  static const _performanceChannel =
      MethodChannel('com.khalid.camerapro/performance');

  AppSettings get settings => widget.settings;

  static const _presets = [
    ResolutionPreset.medium,
    ResolutionPreset.high,
    ResolutionPreset.veryHigh,
    ResolutionPreset.ultraHigh,
    ResolutionPreset.max,
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _magic = MagicController(settings);
    _performanceChannel.setMethodCallHandler(_onPerformanceTrigger);
    settings.addListener(_onSettingsChanged);
    _initCameras();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    settings.removeListener(_onSettingsChanged);
    _performanceChannel.setMethodCallHandler(null);
    _syncPerformanceChannel(active: false);
    _focusTimer?.cancel();
    _controller?.dispose();
    _magic.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // Release the camera promptly when backgrounded.
      _streamWanted = false;
      controller.dispose();
      _controller = null;
      _magic.reset();
    } else if (state == AppLifecycleState.resumed) {
      _startCamera(_cameraIndex);
    }
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    if (settings.resolutionIndex != _appliedResolution &&
        _controller != null) {
      _startCamera(_cameraIndex);
      return;
    }
    _syncImageStream();
    _syncPerformanceChannel();
    setState(() {});
  }

  Future<dynamic> _onPerformanceTrigger(MethodCall call) async {
    if (!settings.magicEnabled) return null;
    switch (call.method) {
      case 'volumeUp':
        if (settings.volumeTriggerEnabled) _magic.advance();
      case 'volumeDown':
        if (settings.volumeTriggerEnabled) _magic.hide();
      case 'shake':
        if (settings.shakeTriggerEnabled) _magic.onShake();
    }
    return null;
  }

  Future<void> _syncPerformanceChannel({bool? active}) async {
    try {
      await _performanceChannel.invokeMethod<void>('setActive', {
        'active': active ?? settings.magicEnabled,
        'shake': settings.shakeTriggerEnabled,
      });
    } on MissingPluginException {
      // Non-Android host (tests): triggers simply unavailable.
    } on PlatformException {
      // Trigger channel failure must not break the camera.
    }
  }

  Future<void> _initCameras() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() => _error = 'No camera found on this device.');
        return;
      }
      final rear = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      await _startCamera(rear >= 0 ? rear : 0);
    } on CameraException catch (e) {
      setState(() => _error = _friendlyError(e));
    }
  }

  String _friendlyError(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
      case 'CameraAccessRestricted':
        return 'Camera permission was denied. Allow camera access in '
            'Android Settings > Apps > Camera Pro > Permissions, then '
            'tap Retry.';
      default:
        return 'The camera could not be started (${e.code}). '
            'Close other camera apps and tap Retry.';
    }
  }

  Future<void> _startCamera(int index) async {
    if (_cameras.isEmpty) return;
    _cameraIndex = index % _cameras.length;
    final old = _controller;
    _controller = null;
    _streamWanted = false;
    if (mounted) setState(() => _error = null);
    await old?.dispose();
    _magic.reset();

    final preset =
        _presets[settings.resolutionIndex.clamp(0, _presets.length - 1)];
    _appliedResolution = settings.resolutionIndex;
    final controller = CameraController(
      _cameras[_cameraIndex],
      preset,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    _controller = controller;
    try {
      await controller.initialize();
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      try {
        await controller.setFlashMode(_flashMode);
      } on CameraException {
        // Front cameras often have no flash; keep the UI state anyway.
      }
      _minZoom = await controller.getMinZoomLevel();
      _maxZoom = await controller.getMaxZoomLevel();
      _zoom = _minZoom.clamp(1.0, _maxZoom);
      _minExposure = await controller.getMinExposureOffset();
      _maxExposure = await controller.getMaxExposureOffset();
      _exposure = 0;
      if (!mounted) return;
      setState(() {});
      _syncImageStream();
    } on CameraException catch (e) {
      if (mounted) setState(() => _error = _friendlyError(e));
    }
  }

  /// The image stream only runs while the concealed system needs it, so
  /// ordinary camera use costs no extra battery or heat.
  Future<void> _syncImageStream() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final wanted = settings.magicEnabled;
    if (wanted == _streamWanted &&
        wanted == controller.value.isStreamingImages) {
      return;
    }
    _streamWanted = wanted;
    try {
      if (wanted && !controller.value.isStreamingImages) {
        await controller.startImageStream(_onFrame);
      } else if (!wanted && controller.value.isStreamingImages) {
        await controller.stopImageStream();
        _magic.reset();
      }
    } on CameraException {
      _streamWanted = false;
    }
  }

  void _onFrame(CameraImage image) {
    if (_processingFrame || image.planes.isEmpty) return;
    final now = DateTime.now();
    final intervalMs = 1000 ~/ settings.processingFps.clamp(1, 30);
    if (now.difference(_lastFrameAt).inMilliseconds < intervalMs) return;
    _lastFrameAt = now;
    _processingFrame = true;
    try {
      final plane = image.planes.first;
      _magic.processFrame(
        plane.bytes,
        image.width,
        image.height,
        plane.bytesPerRow,
        _previewToImagePoint,
        previewAspect: _previewAspect,
      );
    } catch (_) {
      // A malformed frame must never take the camera down.
    } finally {
      _processingFrame = false;
    }
  }

  /// Maps a normalised preview point to normalised image-stream space
  /// (portrait-locked; see preview_mapping.dart for the derivation).
  Offset _previewToImagePoint(Offset p) {
    final description = _cameras[_cameraIndex];
    return previewToImagePoint(
      p,
      sensorOrientation: description.sensorOrientation,
      isFront: description.lensDirection == CameraLensDirection.front,
      mirrorFront: settings.mirrorFrontCamera,
    );
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _capturing) {
      return;
    }
    setState(() => _capturing = true);
    final wasStreaming = controller.value.isStreamingImages;
    try {
      // Some devices cannot capture while streaming; pause and resume.
      if (wasStreaming) await controller.stopImageStream();
      final photo = await controller.takePicture();
      if (mounted) {
        setState(() {
          _lastPhotoPath = photo.path;
          _flashFeedback = true;
        });
        Future<void>.delayed(const Duration(milliseconds: 120), () {
          if (mounted) setState(() => _flashFeedback = false);
        });
      }
      if (settings.saveToGallery) {
        final saved = await GalleryService.savePhoto(photo.path);
        if (mounted && !saved) {
          _snack('Photo taken, but saving to the gallery was not allowed.');
        }
      }
    } on CameraException catch (e) {
      if (mounted) _snack(_friendlyError(e));
    } finally {
      if (mounted) setState(() => _capturing = false);
      _streamWanted = false;
      _syncImageStream();
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _cycleFlash() async {
    final next = switch (_flashMode) {
      FlashMode.auto => FlashMode.always,
      FlashMode.always => FlashMode.off,
      _ => FlashMode.auto,
    };
    setState(() => _flashMode = next);
    try {
      await _controller?.setFlashMode(next);
    } on CameraException {
      _snack('Flash is not available on this camera.');
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    await _startCamera(_cameraIndex + 1);
  }

  Future<void> _onTapFocus(TapDownDetails details, Size screen) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final point = Offset(
      (details.localPosition.dx / screen.width).clamp(0.0, 1.0),
      (details.localPosition.dy / screen.height).clamp(0.0, 1.0),
    );
    setState(() => _focusIndicator = details.localPosition);
    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _focusIndicator = null);
    });
    try {
      await controller.setFocusPoint(point);
      await controller.setExposurePoint(point);
    } on CameraException {
      // Tap-to-focus unsupported on this lens; ignore gracefully.
    }
  }

  Future<void> _setZoom(double value) async {
    final clamped = value.clamp(_minZoom, _maxZoom);
    setState(() => _zoom = clamped);
    try {
      await _controller?.setZoomLevel(clamped);
    } on CameraException {
      // Zoom unsupported; slider state remains harmless.
    }
  }

  Future<void> _setExposure(double value) async {
    setState(() => _exposure = value);
    try {
      await _controller?.setExposureOffset(value);
    } on CameraException {
      // Exposure offset unsupported on this lens.
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: _error != null
          ? _errorView()
          : controller == null || !controller.value.isInitialized
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                )
              : _cameraView(controller),
    );
  }

  Widget _errorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.no_photography_outlined,
                color: Colors.white54, size: 56),
            const SizedBox(height: 20),
            Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.45),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () {
                setState(() => _error = null);
                _initCameras();
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }

  /// Where the preview is drawn when cover-cropped to the screen. The
  /// overlay uses the same rect, keeping it registered with the preview.
  Rect _previewRect(Size screen, CameraController controller) {
    final aspect = 1 / controller.value.aspectRatio; // portrait w/h
    var w = screen.width;
    var h = w / aspect;
    if (h < screen.height) {
      h = screen.height;
      w = h * aspect;
    }
    return Rect.fromLTWH(
      (screen.width - w) / 2,
      (screen.height - h) / 2,
      w,
      h,
    );
  }

  Widget _cameraView(CameraController controller) {
    final screen = MediaQuery.sizeOf(context);
    final rect = _previewRect(screen, controller);
    _previewAspect = rect.width / rect.height;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fromRect(
          rect: rect,
          child: CameraPreview(controller),
        ),
        // Concealed replacement overlay (invisible unless enabled and
        // triggered; nothing on screen hints at it).
        Positioned.fill(
          child: CardOverlay(
            controller: _magic,
            settings: settings,
            previewRect: rect,
          ),
        ),
        if (settings.showDiagnostics)
          Positioned.fill(
            child: DiagnosticsOverlay(
              controller: _magic,
              previewRect: rect,
            ),
          ),
        if (settings.showGrid) const Positioned.fill(child: _GridLines()),
        // Gestures: tap to focus, pinch to zoom.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _onTapFocus(d, screen),
            onDoubleTap: () {
              if (settings.magicEnabled && settings.tapTriggerEnabled) {
                _magic.advance();
              }
            },
            onScaleStart: (_) => _baseZoom = _zoom,
            onScaleUpdate: (d) {
              if (d.pointerCount >= 2) _setZoom(_baseZoom * d.scale);
            },
            child: const SizedBox.expand(),
          ),
        ),
        if (_focusIndicator != null) _focusRing(),
        if (_flashFeedback)
          const Positioned.fill(
            child: IgnorePointer(child: ColoredBox(color: Colors.white)),
          ),
        _topBar(),
        _bottomBar(),
      ],
    );
  }

  Widget _focusRing() {
    final p = _focusIndicator!;
    return Positioned(
      left: p.dx - 34,
      top: p.dy - 34,
      child: IgnorePointer(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFFFC24B), width: 1.6),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            if (_maxExposure > _minExposure)
              SizedBox(
                height: 120,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: Slider(
                    value: _exposure.clamp(_minExposure, _maxExposure),
                    min: _minExposure,
                    max: _maxExposure,
                    onChanged: _setExposure,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _topBar() {
    final flashIcon = switch (_flashMode) {
      FlashMode.auto => Icons.flash_auto,
      FlashMode.always => Icons.flash_on,
      _ => Icons.flash_off,
    };
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              IconButton(
                icon: Icon(flashIcon, color: Colors.white),
                tooltip: 'Flash: ${_flashMode.name}',
                onPressed: _cycleFlash,
              ),
              const Spacer(),
              if (_maxZoom > _minZoom)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Text(
                    '${_zoom.toStringAsFixed(1)}×',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
              IconButton(
                icon: const Icon(Icons.settings_outlined, color: Colors.white),
                tooltip: 'Settings',
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SettingsScreen(settings: settings),
                    ),
                  );
                  _onSettingsChanged();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_maxZoom > _minZoom)
                Slider(
                  value: _zoom.clamp(_minZoom, math.min(_maxZoom, 8.0)),
                  min: _minZoom,
                  max: math.min(_maxZoom, 8.0),
                  onChanged: _setZoom,
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _galleryButton(),
                  _shutterButton(),
                  IconButton(
                    iconSize: 32,
                    icon: const Icon(Icons.cameraswitch_outlined,
                        color: Colors.white),
                    tooltip: 'Switch camera',
                    onPressed: _cameras.length > 1 ? _switchCamera : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _galleryButton() {
    final path = _lastPhotoPath;
    return GestureDetector(
      onTap: () {
        if (path != null && File(path).existsSync()) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => _PhotoPreview(path: path)),
          );
        } else {
          GalleryService.openSystemGallery();
        }
      },
      onLongPress: GalleryService.openSystemGallery,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white70, width: 1.4),
          color: Colors.black.withValues(alpha: 0.35),
        ),
        clipBehavior: Clip.antiAlias,
        child: path != null && File(path).existsSync()
            ? Image.file(File(path), fit: BoxFit.cover)
            : const Icon(Icons.photo_library_outlined,
                color: Colors.white, size: 24),
      ),
    );
  }

  Widget _shutterButton() {
    return GestureDetector(
      onTap: _capturing ? null : _capture,
      child: Container(
        width: 76,
        height: 76,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 4),
        ),
        padding: const EdgeInsets.all(4),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _capturing ? Colors.white54 : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _GridLines extends StatelessWidget {
  const _GridLines();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(painter: _GridPainter()),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    for (var i = 1; i <= 2; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

class _PhotoPreview extends StatelessWidget {
  const _PhotoPreview({required this.path});
  final String path;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        actions: [
          IconButton(
            icon: const Icon(Icons.photo_library_outlined),
            tooltip: 'Open gallery',
            onPressed: GalleryService.openSystemGallery,
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(child: Image.file(File(path))),
      ),
    );
  }
}
