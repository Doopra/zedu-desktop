import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:screen_retriever/screen_retriever.dart' show screenRetriever;
import 'package:zedu/core/core.dart';

/// The size below which the sidebar, message list and composer stop fitting.
const kMinimumWindowSize = Size(960, 600);

const _boundsKeyPrefix = 'window_bounds.';
const _lastDisplayKey = 'window_bounds.last_display';

/// The key bounds were saved under before they were kept per display.
const _legacyBoundsKey = 'window_bounds';

/// A display's identity and the area a window may occupy on it.
class WindowDisplay {
  const WindowDisplay({
    required this.id,
    required this.area,
    this.scaleFactor = 1,
  });

  final String id;

  /// In this display's own logical units: physical pixels divided by
  /// [scaleFactor].
  final Rect area;

  /// Physical pixels per logical pixel on this display.
  final double scaleFactor;

  /// [area] in physical pixels.
  Rect get physicalArea => scaleRect(area, scaleFactor);
}

/// Multiplies every edge of [rect] by [factor].
Rect scaleRect(Rect rect, double factor) => Rect.fromLTRB(
  rect.left * factor,
  rect.top * factor,
  rect.right * factor,
  rect.bottom * factor,
);

/// Converts [rect], in the units of a display scaled by [displayScale], into
/// the units `window_manager` uses on Windows, which converts with the
/// window's current [viewScale] whatever display the rect is on.
Rect rectForViewScale(
  Rect rect, {
  required double displayScale,
  required double viewScale,
}) => scaleRect(rect, displayScale / viewScale);

/// Whether [physicalRect] overlaps the physical area of any of [displays].
bool isOnAnyDisplay(Rect physicalRect, List<WindowDisplay> displays) {
  for (final display in displays) {
    final overlap = physicalRect.intersect(display.physicalArea);
    if (overlap.width > 0 && overlap.height > 0) return true;
  }
  return false;
}

class SavedWindowBounds {
  const SavedWindowBounds({
    required this.rect,
    required this.isMaximized,
    this.displayId,
  });

  final Rect rect;
  final bool isMaximized;

  /// The display the window was last used on. Null in values saved before
  /// bounds were kept per display.
  final String? displayId;

  String toJson() => jsonEncode({
    'x': rect.left,
    'y': rect.top,
    'width': rect.width,
    'height': rect.height,
    'maximized': isMaximized,
    if (displayId != null) 'displayId': displayId,
  });

  /// Returns null for anything that is not a complete saved value.
  static SavedWindowBounds? tryParse(String? raw) {
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final displayId = json['displayId'];
      return SavedWindowBounds(
        rect: Rect.fromLTWH(
          (json['x'] as num).toDouble(),
          (json['y'] as num).toDouble(),
          (json['width'] as num).toDouble(),
          (json['height'] as num).toDouble(),
        ),
        isMaximized: json['maximized'] as bool? ?? false,
        displayId: displayId is String && displayId.isNotEmpty
            ? displayId
            : null,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Fits [bounds] onto [display]: the size is kept whenever it fits and is
/// shrunk only when the window is larger than the display.
Rect clampBoundsToDisplay(Rect bounds, Rect display) {
  final minWidth = display.width < kMinimumWindowSize.width
      ? display.width
      : kMinimumWindowSize.width;
  final minHeight = display.height < kMinimumWindowSize.height
      ? display.height
      : kMinimumWindowSize.height;
  final width = bounds.width.clamp(minWidth, display.width).toDouble();
  final height = bounds.height.clamp(minHeight, display.height).toDouble();
  final left = bounds.left
      .clamp(display.left, display.right - width)
      .toDouble();
  final top = bounds.top.clamp(display.top, display.bottom - height).toDouble();
  return Rect.fromLTWH(left, top, width, height);
}

Future<List<WindowDisplay>> _readDisplays() async {
  final displays = await screenRetriever.getAllDisplays();
  return [
    for (final display in displays)
      WindowDisplay(
        id: display.id,
        area:
            (display.visiblePosition ?? Offset.zero) &
            (display.visibleSize ?? display.size),
        scaleFactor: (display.scaleFactor ?? 1).toDouble(),
      ),
  ];
}

double _viewDevicePixelRatio() =>
    PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1;

bool _isWindows() => Platform.isWindows;

/// Enforces the minimum window size and remembers where the window was left,
/// per display, so it reopens on the monitor it was last used on.
class WindowBoundsController with WindowListener {
  WindowBoundsController({
    required WindowManager window,
    required SecureStorageService storage,
    Future<List<WindowDisplay>> Function() displays = _readDisplays,
    Duration saveDelay = const Duration(milliseconds: 500),
    double Function() devicePixelRatio = _viewDevicePixelRatio,
    bool Function() scalesBoundsByView = _isWindows,
    Duration scaleChangeTimeout = const Duration(seconds: 1),
  }) : _window = window,
       _storage = storage,
       _displays = displays,
       _saveDelay = saveDelay,
       _devicePixelRatio = devicePixelRatio,
       _scalesBoundsByView = scalesBoundsByView,
       _scaleChangeTimeout = scaleChangeTimeout;

  final WindowManager _window;
  final SecureStorageService _storage;
  final Future<List<WindowDisplay>> Function() _displays;
  final Duration _saveDelay;

  /// The window's current scale, which `window_manager` converts with.
  final double Function() _devicePixelRatio;

  /// True where `window_manager` converts bounds with the window's current
  /// scale (Windows). Elsewhere bounds are already in desktop-wide units.
  final bool Function() _scalesBoundsByView;
  final Duration _scaleChangeTimeout;

  Timer? _saveTimer;

  /// The last size and position outside the maximized state, so unmaximizing
  /// after a restart returns to it.
  Rect? _normalBounds;

  /// Runs before the first frame. A failure here must never stop the app
  /// from starting, so it falls back to the default window.
  Future<void> restore() async {
    try {
      await _window.setMinimumSize(kMinimumWindowSize);
      final displays = await _displays();
      final saved = await _readSavedBounds();
      final display = saved == null ? null : _displayForSaved(saved, displays);
      if (saved != null && display != null) {
        final bounds = clampBoundsToDisplay(saved.rect, display.area);
        _normalBounds = bounds;
        if (_scalesBoundsByView()) {
          if (!await _placeOnDisplay(bounds, display, displays)) return;
        } else {
          await _window.setBounds(bounds);
        }
        if (saved.isMaximized) await _window.maximize();
      }
    } catch (error) {
      debugPrint('Failed to restore window bounds: $error');
    } finally {
      _window.addListener(this);
    }
  }

  /// Places the window at [bounds], in [display]'s units, where
  /// `window_manager` converts with the window's current scale. The window
  /// starts on the main display, so a display with another scale would get
  /// the wrong conversion: move onto it first, let the window take its scale,
  /// then set the bounds. Returns false, after putting the window back where
  /// it started, if the result is not on any display.
  Future<bool> _placeOnDisplay(
    Rect bounds,
    WindowDisplay display,
    List<WindowDisplay> displays,
  ) async {
    final startScale = _devicePixelRatio();
    final startBounds = scaleRect(await _window.getBounds(), startScale);
    if (!_sameScale(startScale, display.scaleFactor)) {
      await _window.setPosition(
        rectForViewScale(
          bounds,
          displayScale: display.scaleFactor,
          viewScale: startScale,
        ).topLeft,
      );
      await _waitForScale(display.scaleFactor);
    }
    var viewScale = _devicePixelRatio();
    await _window.setBounds(
      rectForViewScale(
        bounds,
        displayScale: display.scaleFactor,
        viewScale: viewScale,
      ),
    );
    viewScale = _devicePixelRatio();
    final placed = scaleRect(await _window.getBounds(), viewScale);
    if (isOnAnyDisplay(placed, displays)) return true;
    debugPrint('Restored window bounds $placed are off-screen; resetting.');
    _normalBounds = null;
    await _window.setBounds(scaleRect(startBounds, 1 / viewScale));
    return false;
  }

  Future<void> _waitForScale(double scale) async {
    final deadline = DateTime.now().add(_scaleChangeTimeout);
    while (!_sameScale(_devicePixelRatio(), scale) &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  static bool _sameScale(double a, double b) => (a - b).abs() < 0.001;

  /// Reads the bounds kept for the display used last, falling back to the one
  /// value saved before bounds were kept per display.
  Future<SavedWindowBounds?> _readSavedBounds() async {
    final lastDisplay = await _storage.readData(_lastDisplayKey);
    if (lastDisplay != null && lastDisplay.isNotEmpty) {
      final saved = SavedWindowBounds.tryParse(
        await _storage.readData('$_boundsKeyPrefix$lastDisplay'),
      );
      if (saved != null) return saved;
    }
    return SavedWindowBounds.tryParse(
      await _storage.readData(_legacyBoundsKey),
    );
  }

  static WindowDisplay? _displayForSaved(
    SavedWindowBounds saved,
    List<WindowDisplay> displays,
  ) {
    for (final display in displays) {
      if (display.id == saved.displayId) return display;
    }
    // A per-display value whose display is gone falls back to the default
    // window; only an old single value is placed by where it was.
    if (saved.displayId != null) return null;
    return _displayForBounds(saved.rect, displays);
  }

  static WindowDisplay? _displayForBounds(
    Rect bounds,
    List<WindowDisplay> displays,
  ) {
    WindowDisplay? best;
    var bestArea = 0.0;
    for (final display in displays) {
      final overlap = bounds.intersect(display.area);
      final area = overlap.width > 0 && overlap.height > 0
          ? overlap.width * overlap.height
          : 0.0;
      if (best == null || area > bestArea) {
        best = display;
        bestArea = area;
      }
    }
    return bestArea > 0 ? best : null;
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, _save);
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    try {
      // A minimized window reports a position far off-screen on Windows.
      if (await _window.isMinimized()) return;
      final isMaximized = await _window.isMaximized();
      final bounds = await _window.getBounds();
      if (!isMaximized) _normalBounds = bounds;
      final rect = _normalBounds ?? bounds;
      final display = _displayForBounds(rect, await _displays());
      if (display == null) return;
      await _storage.writeData(
        '$_boundsKeyPrefix${display.id}',
        SavedWindowBounds(
          rect: rect,
          isMaximized: isMaximized,
          displayId: display.id,
        ).toJson(),
      );
      await _storage.writeData(_lastDisplayKey, display.id);
    } catch (error) {
      debugPrint('Failed to save window bounds: $error');
    }
  }

  @override
  void onWindowResize() => _scheduleSave();

  @override
  void onWindowMove() => _scheduleSave();

  @override
  void onWindowMaximize() => _scheduleSave();

  @override
  void onWindowUnmaximize() => _scheduleSave();

  @override
  void onWindowClose() => unawaited(_save());
}
