import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import '../camera/camera_controller.dart';
import '../camera/camera_models.dart';
import '../canvas/ink_baker.dart';
import '../canvas/ink_models.dart';
import '../canvas/viewport_controller.dart';
import '../gallery/photo_models.dart';
import '../gallery/photo_store.dart';

/// Active interactive tool on the bottom center dock.
enum StageTool {
  select,
  pen,
  eraser,
}

/// Which floating MD3 popover is currently open above the bottom dock.
enum StagePopover {
  none,
  pen,
  eraser,
  settings,
}

/// Central controller coordinating StageView camera, photos, ink, and UI state.
class StageController extends ChangeNotifier {
  StageController({
    StageCameraController? cameraController,
    PhotoDiskStore? photoStore,
    PhotoTextureLruPool? photoTexturePool,
    InkCacheLruPool? inkCachePool,
    this.inkLogicalSize = const ui.Size(1920, 1080),
    Future<void> Function()? onMinimizeWindow,
    Future<void> Function()? onExitApp,
  }) : camera = cameraController ?? StageCameraController(),
       _photoStore = photoStore ?? PhotoDiskStore(),
       photoTextures = photoTexturePool ?? PhotoTextureLruPool(),
       inkCaches =
           inkCachePool ?? InkCacheLruPool(logicalSize: inkLogicalSize),
       _onMinimizeWindow = onMinimizeWindow,
       _onExitApp = onExitApp {
    camera.addListener(_handleCameraChanged);
  }

  static const String liveDocId = '__live__';

  static const List<int> defaultPenColors = <int>[
    0xFFE53935, // Classroom Crimson Red
    0xFF1E88E5, // Cobalt Blue
    0xFF111827, // Deep Ink Black
    0xFF2E7D32, // Chalkboard Emerald
    0xFFF59E0B, // Warm Amber
    0xFF8E24AA, // Vivid Purple
  ];

  static const List<double> defaultStrokeWidths = <double>[
    3.0,
    5.5,
    9.5,
    14.0,
  ];

  final StageCameraController camera;
  final PhotoDiskStore _photoStore;
  final PhotoTextureLruPool photoTextures;
  final InkCacheLruPool inkCaches;
  final ui.Size inkLogicalSize;
  final Future<void> Function()? _onMinimizeWindow;
  final Future<void> Function()? _onExitApp;

  /// Separate notifier for the currently active live stroke so pointer moves
  /// repaint ONLY Layer 2 without rebuilding the Scaffold or dock!
  final ValueNotifier<ActiveStrokeDraft?> activeStrokeNotifier =
      ValueNotifier<ActiveStrokeDraft?>(null);

  /// Separate notifier for baked ink updates on the active document.
  final ValueNotifier<int> inkLayerTick = ValueNotifier<int>(0);

  /// Separate notifier for transient toast feedback.
  final ValueNotifier<String?> toastMessage = ValueNotifier<String?>(null);

  final InkDocument _liveInkDocument = InkDocument();
  ViewportState _liveViewport = const ViewportState();
  final List<CapturedPhoto> _photos = <CapturedPhoto>[];

  StageTool _activeTool = StageTool.select;
  StagePopover _activePopover = StagePopover.none;
  bool _isDrawerOpen = false;
  String? _selectedPhotoId;

  int _penColorValue = defaultPenColors.first;
  double _penStrokeWidth = 5.5;
  InkStrokeTool _penSubTool = InkStrokeTool.pen;

  bool _mirrorHorizontal = false;
  ImageEnhanceMode _enhanceMode = ImageEnhanceMode.normal;
  bool _shutterFlashVisible = false;
  int _captureCounter = 0;
  bool _disposed = false;
  Timer? _toastTimer;
  Timer? _flashTimer;

  // --- Read-only getters ---
  StageTool get activeTool => _activeTool;
  StagePopover get activePopover => _activePopover;
  bool get isDrawerOpen => _isDrawerOpen;
  String? get selectedPhotoId => _selectedPhotoId;
  bool get isReviewingPhoto => _selectedPhotoId != null;
  List<CapturedPhoto> get photos => List<CapturedPhoto>.unmodifiable(_photos);
  int get photoCount => _photos.length;

  int get penColorValue => _penColorValue;
  double get penStrokeWidth => _penStrokeWidth;
  InkStrokeTool get penSubTool => _penSubTool;

  bool get mirrorHorizontal => _mirrorHorizontal;
  ImageEnhanceMode get enhanceMode => _enhanceMode;
  bool get shutterFlashVisible => _shutterFlashVisible;

  CapturedPhoto? get selectedPhoto {
    final id = _selectedPhotoId;
    if (id == null) return null;
    for (final p in _photos) {
      if (p.id == id) return p;
    }
    return null;
  }

  String get activeDocId => _selectedPhotoId ?? liveDocId;

  InkDocument get activeInkDocument =>
      selectedPhoto?.inkDocument ?? _liveInkDocument;

  InkDocument get liveInkDocument => _liveInkDocument;

  ViewportState get activeViewport => selectedPhoto?.viewport ?? _liveViewport;

  ui.Image? get activeBakedInkImage =>
      inkCaches.peek(activeDocId)?.bakedImage;

  ui.Image? get activePhotoImage {
    final id = _selectedPhotoId;
    if (id == null) return null;
    return photoTextures.getCached(id);
  }

  Future<void> initialize() async {
    await camera.initialize();
  }

  void _handleCameraChanged() {
    if (!_disposed) notifyListeners();
  }

  void showToast(String message) {
    if (_disposed) return;
    toastMessage.value = message;
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!_disposed) toastMessage.value = null;
    });
  }

  // --- Bottom Dock Actions ---

  void selectTool(StageTool tool) {
    final alreadyActive = _activeTool == tool;
    _activeTool = tool;
    switch (tool) {
      case StageTool.select:
        _activePopover = StagePopover.none;
      case StageTool.pen:
        // First click activates pen; clicking again toggles color/size popover.
        _activePopover = alreadyActive
            ? (_activePopover == StagePopover.pen
                  ? StagePopover.none
                  : StagePopover.pen)
            : StagePopover.none;
      case StageTool.eraser:
        // Clicking eraser toggles the Seewo-style slide-to-clear popover on
        // re-tap, or keeps it discoverable via dedicated re-tap.
        _activePopover = alreadyActive
            ? (_activePopover == StagePopover.eraser
                  ? StagePopover.none
                  : StagePopover.eraser)
            : StagePopover.eraser;
    }
    notifyListeners();
  }

  void toggleSettingsPopover() {
    _activePopover = _activePopover == StagePopover.settings
        ? StagePopover.none
        : StagePopover.settings;
    notifyListeners();
  }

  void openPopover(StagePopover popover) {
    _activePopover = popover;
    notifyListeners();
  }

  void closePopovers() {
    if (_activePopover == StagePopover.none) return;
    _activePopover = StagePopover.none;
    notifyListeners();
  }

  void toggleDrawer() {
    _isDrawerOpen = !_isDrawerOpen;
    notifyListeners();
  }

  void setPenColor(int colorValue) {
    _penColorValue = colorValue;
    _activeTool = StageTool.pen;
    notifyListeners();
  }

  void setPenStrokeWidth(double width) {
    _penStrokeWidth = width;
    _activeTool = StageTool.pen;
    notifyListeners();
  }

  void setPenSubTool(InkStrokeTool subTool) {
    _penSubTool = subTool;
    _activeTool = StageTool.pen;
    notifyListeners();
  }

  // --- Viewport & Settings ---

  void _updateActiveViewport(ViewportState next) {
    final photo = selectedPhoto;
    if (photo != null) {
      photo.viewport = next;
    } else {
      _liveViewport = next;
    }
    notifyListeners();
  }

  void panActiveViewport(ui.Offset delta) {
    _updateActiveViewport(activeViewport.panBy(delta));
  }

  void zoomActiveViewport({
    required double factor,
    required ui.Offset focalPoint,
    required ui.Size viewportSize,
  }) {
    _updateActiveViewport(
      activeViewport.zoomAt(
        factor: factor,
        focalPoint: focalPoint,
        viewportSize: viewportSize,
      ),
    );
  }

  void rotateActiveViewport(int quarterTurnsDelta) {
    _updateActiveViewport(activeViewport.rotateBy(quarterTurnsDelta));
  }

  void resetActiveViewport({bool includeRotation = false}) {
    _updateActiveViewport(
      includeRotation
          ? activeViewport.resetAll()
          : activeViewport.resetViewOnly(),
    );
  }

  void setMirrorHorizontal(bool mirror) {
    if (_mirrorHorizontal == mirror) return;
    _mirrorHorizontal = mirror;
    notifyListeners();
  }

  void setEnhanceMode(ImageEnhanceMode mode) {
    if (_enhanceMode == mode) return;
    _enhanceMode = mode;
    notifyListeners();
  }

  // --- Ink Drawing / Erasing / Baking ---

  void beginStroke(ui.Offset logicalPoint) {
    closePopovers();
    final doc = activeInkDocument;
    activeStrokeNotifier.value = ActiveStrokeDraft(
      id: doc.allocateStrokeId(),
      tool: _penSubTool,
      colorValue: _penColorValue,
      strokeWidth: _penStrokeWidth,
      initialPoint: logicalPoint,
    );
  }

  void appendStrokePoint(ui.Offset logicalPoint) {
    final draft = activeStrokeNotifier.value;
    if (draft == null) return;
    if (draft.addPoint(logicalPoint)) {
      // Trigger isolated Layer-2 repaint without rebuilding widget tree.
      activeStrokeNotifier.value = draft;
      // ValueNotifier skips identical reference; bump tick for Layer 2.
      inkLayerTick.value++;
    }
  }

  Future<void> endStroke() async {
    final draft = activeStrokeNotifier.value;
    if (draft == null) return;
    final stroke = draft.finalize();
    activeStrokeNotifier.value = null;

    final docId = activeDocId;
    final doc = activeInkDocument;
    doc.addStroke(stroke);

    await _bakeDocument(docId, doc);
    notifyListeners();
  }

  Future<void> eraseAtPoint(ui.Offset logicalPoint, {double radius = 22.0}) async {
    final docId = activeDocId;
    final doc = activeInkDocument;
    if (!doc.eraseAt(logicalPoint, radius: radius)) return;
    await _bakeDocument(docId, doc);
    notifyListeners();
  }

  Future<void> clearActiveInk() async {
    final docId = activeDocId;
    final doc = activeInkDocument;
    if (!doc.clearAll()) {
      closePopovers();
      return;
    }
    await _bakeDocument(docId, doc);
    closePopovers();
    showToast('已清空当前画面全部笔迹');
    notifyListeners();
  }

  Future<void> undoInk() async {
    final docId = activeDocId;
    final doc = activeInkDocument;
    if (!doc.undo()) return;
    await _bakeDocument(docId, doc);
    notifyListeners();
  }

  Future<void> redoInk() async {
    final docId = activeDocId;
    final doc = activeInkDocument;
    if (!doc.redo()) return;
    await _bakeDocument(docId, doc);
    notifyListeners();
  }

  Future<void> _bakeDocument(String docId, InkDocument doc) async {
    final cache = inkCaches.acquire(docId);
    await cache.sync(doc);
    if (!_disposed) {
      inkLayerTick.value++;
    }
  }

  // --- Photo Capture & Instant Review Switching ---

  /// Captures a clean raw frame (without baking screen ink into the snapshot).
  ///
  /// When no physical UVC camera is active, uses [fallbackImageBuilder] to
  /// snapshot the clean demo document sheet cleanly.
  Future<CapturedPhoto?> capturePhoto({
    Future<ui.Image?> Function()? fallbackImageBuilder,
  }) async {
    closePopovers();
    _triggerShutterFlash();

    final seq = ++_captureCounter;
    final id = 'shot_${DateTime.now().millisecondsSinceEpoch}_$seq';

    CapturedPhoto? created;
    final rawFrame = await camera.captureRawFrame();
    if (rawFrame != null) {
      created = await _photoStore.saveFromRgba(
        id: id,
        sequenceNumber: seq,
        rgbaBytes: rawFrame.rgbaBytes,
        width: rawFrame.width,
        height: rawFrame.height,
      );
    } else if (fallbackImageBuilder != null) {
      final fallbackImage = await fallbackImageBuilder();
      if (fallbackImage != null) {
        try {
          created = await _photoStore.saveFromImage(
            id: id,
            sequenceNumber: seq,
            image: fallbackImage,
          );
        } finally {
          fallbackImage.dispose();
        }
      }
    }

    if (created == null || _disposed) return null;

    _photos.insert(0, created);
    // Warm up the newly captured photo lazily in the LRU pool.
    unawaited(photoTextures.load(created));
    showToast('已拍摄 ${created.displayTitle}');
    notifyListeners();
    return created;
  }

  /// Adds an already-prepared photo (useful for tests or imported images).
  void insertPhotoForTest(CapturedPhoto photo, {ui.Image? preDecodedImage}) {
    _photos.insert(0, photo);
    if (preDecodedImage != null) {
      photoTextures.put(photo.id, preDecodedImage);
    }
    notifyListeners();
  }

  /// Click a photo in the right drawer to replace the main canvas immediately;
  /// clicking the already-selected photo returns straight to live camera!
  Future<void> toggleSelectPhoto(String photoId) async {
    closePopovers();

    if (_selectedPhotoId == photoId) {
      await returnToLiveCamera();
      return;
    }

    final targetIndex = _photos.indexWhere((p) => p.id == photoId);
    if (targetIndex < 0) return;

    _selectedPhotoId = photoId;
    // Pause native camera texture upload while inspecting static photo.
    unawaited(camera.pauseUpload());
    notifyListeners();

    final photo = _photos[targetIndex];
    // Hydrate target photo & its baked ink layer asynchronously if evicted.
    await Future.wait<void>(<Future<void>>[
      photoTextures.load(photo).then((_) {}),
      _bakeDocument(photo.id, photo.inkDocument),
    ]);
    photoTextures.prewarmNeighbors(_photos, targetIndex);

    if (!_disposed) {
      inkLayerTick.value++;
      notifyListeners();
    }
  }

  Future<void> returnToLiveCamera() async {
    if (_selectedPhotoId == null) return;
    _selectedPhotoId = null;
    unawaited(camera.resumeUpload());
    notifyListeners();

    await _bakeDocument(liveDocId, _liveInkDocument);
    if (!_disposed) {
      inkLayerTick.value++;
      notifyListeners();
    }
  }

  Future<void> deletePhoto(String photoId) async {
    final idx = _photos.indexWhere((p) => p.id == photoId);
    if (idx < 0) return;
    final removed = _photos.removeAt(idx);
    photoTextures.remove(photoId);
    inkCaches.remove(photoId);
    unawaited(_photoStore.deleteFileIfExists(removed.filePath));

    if (_selectedPhotoId == photoId) {
      _selectedPhotoId = null;
      unawaited(camera.resumeUpload());
    }
    notifyListeners();
  }

  void _triggerShutterFlash() {
    _shutterFlashVisible = true;
    notifyListeners();
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(milliseconds: 140), () {
      if (_disposed) return;
      _shutterFlashVisible = false;
      notifyListeners();
    });
  }

  // --- Window Actions ---

  Future<void> minimizeWindow() async {
    closePopovers();
    await camera.pauseUpload();
    if (_onMinimizeWindow != null) {
      await _onMinimizeWindow();
    }
  }

  Future<void> handleWindowRestored() async {
    if (!isReviewingPhoto) {
      await camera.resumeUpload();
    }
  }

  Future<void> exitApplication() async {
    await camera.shutdown();
    if (_onExitApp != null) {
      await _onExitApp();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _toastTimer?.cancel();
    _flashTimer?.cancel();
    camera.removeListener(_handleCameraChanged);
    camera.dispose();
    photoTextures.disposeAll();
    inkCaches.disposeAll();
    activeStrokeNotifier.dispose();
    inkLayerTick.dispose();
    toastMessage.dispose();
    super.dispose();
  }
}
