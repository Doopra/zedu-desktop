import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zedu/core/core.dart';

class _MockWindowManager extends Mock implements WindowManager {}

class _MockStorage extends Mock implements SecureStorageService {}

class _FakeWindowListener extends Fake implements WindowListener {}

/// Behaves like `window_manager` on Windows: bounds are converted with the
/// window's current scale, and the window takes the scale of the display its
/// top-left corner lands on once [dpiChangesOnMove] lets it.
class _WindowsWindow extends Fake implements WindowManager {
  _WindowsWindow({
    required this.displays,
    required this.physical,
    this.dpiChangesOnMove = true,
  }) : scale = _scaleAt(displays, physical.topLeft);

  final List<WindowDisplay> displays;
  final bool dpiChangesOnMove;
  Rect physical;
  double scale;
  final calls = <String>[];

  static double _scaleAt(List<WindowDisplay> displays, Offset point) {
    for (final display in displays) {
      if (display.physicalArea.contains(point)) return display.scaleFactor;
    }
    return 1;
  }

  void _moved() {
    if (!dpiChangesOnMove) return;
    final newScale = _scaleAt(displays, physical.topLeft);
    if (newScale == scale) return;
    // Like WM_DPICHANGED's suggested rect: the size follows the new scale.
    physical = physical.topLeft & physical.size * (newScale / scale);
    scale = newScale;
  }

  @override
  Future<void> setMinimumSize(Size size) async {}

  @override
  Future<Rect> getBounds() async => scaleRect(physical, 1 / scale);

  @override
  Future<void> setPosition(Offset position, {bool animate = false}) async {
    calls.add('setPosition');
    physical = position * scale & physical.size;
    _moved();
  }

  @override
  Future<void> setBounds(
    Rect? bounds, {
    Offset? position,
    Size? size,
    bool animate = false,
  }) async {
    calls.add('setBounds');
    physical = scaleRect(bounds!, scale);
    _moved();
  }

  @override
  Future<void> maximize({bool vertically = false}) async {
    calls.add('maximize');
  }

  @override
  void addListener(WindowListener listener) {}
}

const _primary = WindowDisplay(
  id: 'display-1',
  area: Rect.fromLTWH(0, 0, 1920, 1040),
);
const _secondary = WindowDisplay(
  id: 'display-2',
  area: Rect.fromLTWH(1920, 0, 1920, 1040),
);
const _saved = Rect.fromLTWH(100, 80, 1200, 700);
const _savedOnSecondary = Rect.fromLTWH(2200, 120, 1200, 700);

void main() {
  setUpAll(() {
    registerFallbackValue(Size.zero);
    registerFallbackValue(Rect.zero);
    registerFallbackValue(_FakeWindowListener());
  });

  late _MockWindowManager window;
  late _MockStorage storage;

  WindowBoundsController controller({
    List<WindowDisplay> displays = const [_primary],
  }) {
    return WindowBoundsController(
      window: window,
      storage: storage,
      displays: () async => displays,
      saveDelay: Duration.zero,
      scalesBoundsByView: () => false,
    );
  }

  void stubStored(Map<String, String?> values) {
    when(() => storage.readData(any())).thenAnswer(
      (invocation) async => values[invocation.positionalArguments.first],
    );
  }

  String storedBounds({
    Rect rect = _saved,
    bool isMaximized = false,
    String? displayId = 'display-1',
  }) {
    return SavedWindowBounds(
      rect: rect,
      isMaximized: isMaximized,
      displayId: displayId,
    ).toJson();
  }

  setUp(() {
    window = _MockWindowManager();
    storage = _MockStorage();
    when(() => window.setMinimumSize(any())).thenAnswer((_) async {});
    when(() => window.setBounds(any())).thenAnswer((_) async {});
    when(() => window.maximize()).thenAnswer((_) async {});
    when(() => window.addListener(any())).thenReturn(null);
    when(() => window.isMinimized()).thenAnswer((_) async => false);
    when(() => window.isMaximized()).thenAnswer((_) async => false);
    when(() => window.getBounds()).thenAnswer((_) async => _saved);
    when(() => storage.writeData(any(), any())).thenAnswer((_) async {});
  });

  group('restore', () {
    test('always sets the minimum size', () async {
      stubStored({});

      await controller().restore();

      verify(() => window.setMinimumSize(kMinimumWindowSize)).called(1);
      verifyNever(() => window.setBounds(any()));
    });

    test('applies the bounds saved for the last display used', () async {
      stubStored({
        'window_bounds.last_display': 'display-1',
        'window_bounds.display-1': storedBounds(),
      });

      await controller().restore();

      verify(() => window.setBounds(_saved)).called(1);
      verifyNever(() => window.maximize());
    });

    test('maximizes again when it was closed maximized', () async {
      stubStored({
        'window_bounds.last_display': 'display-1',
        'window_bounds.display-1': storedBounds(isMaximized: true),
      });

      await controller().restore();

      verify(() => window.setBounds(_saved)).called(1);
      verify(() => window.maximize()).called(1);
    });

    test('uses the bounds of the display used last, not another one', () async {
      stubStored({
        'window_bounds.last_display': 'display-2',
        'window_bounds.display-1': storedBounds(),
        'window_bounds.display-2': storedBounds(
          rect: _savedOnSecondary,
          displayId: 'display-2',
        ),
      });

      await controller(displays: const [_primary, _secondary]).restore();

      verify(() => window.setBounds(_savedOnSecondary)).called(1);
    });

    test('keeps the default when the saved display is gone', () async {
      stubStored({
        'window_bounds.last_display': 'display-1',
        'window_bounds.display-1': storedBounds(),
      });

      await controller(displays: const [_secondary]).restore();

      verifyNever(() => window.setBounds(any()));
    });

    test('clamps a saved window that no longer fits its display', () async {
      stubStored({
        'window_bounds.last_display': 'display-1',
        'window_bounds.display-1': storedBounds(
          rect: const Rect.fromLTWH(500, 300, 3500, 2200),
        ),
      });

      await controller().restore();

      verify(
        () => window.setBounds(const Rect.fromLTWH(0, 0, 1920, 1040)),
      ).called(1);
    });

    test(
      'places a value saved before per-display keys on its display',
      () async {
        stubStored({'window_bounds': storedBounds(displayId: null)});

        await controller().restore();

        verify(() => window.setBounds(_saved)).called(1);
      },
    );

    test('ignores saved data it cannot read', () async {
      stubStored({
        'window_bounds.last_display': 'display-1',
        'window_bounds.display-1': '{"x": "not a number"}',
      });

      await controller().restore();

      verifyNever(() => window.setBounds(any()));
    });

    test('still listens when restoring fails', () async {
      when(() => storage.readData(any())).thenThrow(Exception('locked'));

      await controller().restore();

      verify(() => window.addListener(any())).called(1);
    });
  });

  group('restore across displays with different scales', () {
    // Physical layout: a 100% display on each side of a 200% main display.
    const left = WindowDisplay(
      id: 'left',
      area: Rect.fromLTWH(-1920, 0, 1920, 1040),
    );
    const main = WindowDisplay(
      id: 'main',
      area: Rect.fromLTWH(0, 0, 1280, 1400),
      scaleFactor: 2,
    );
    const right = WindowDisplay(
      id: 'right',
      area: Rect.fromLTWH(2560, 0, 1920, 1040),
    );
    const displays = [left, main, right];
    // Where the runner creates the window: on the main display.
    const startPhysical = Rect.fromLTWH(10, 10, 2560, 1600);

    WindowBoundsController windowsController(_WindowsWindow fake) {
      return WindowBoundsController(
        window: fake,
        storage: storage,
        displays: () async => displays,
        saveDelay: Duration.zero,
        devicePixelRatio: () => fake.scale,
        scalesBoundsByView: () => true,
        scaleChangeTimeout: const Duration(milliseconds: 50),
      );
    }

    Future<_WindowsWindow> restoreOn(
      WindowDisplay display,
      Rect saved, {
      bool dpiChangesOnMove = true,
      bool isMaximized = false,
    }) async {
      stubStored({
        'window_bounds.last_display': display.id,
        'window_bounds.${display.id}': storedBounds(
          rect: saved,
          displayId: display.id,
          isMaximized: isMaximized,
        ),
      });
      final fake = _WindowsWindow(
        displays: displays,
        physical: startPhysical,
        dpiChangesOnMove: dpiChangesOnMove,
      );
      await windowsController(fake).restore();
      return fake;
    }

    test('reopens on a 100% display to the right of a 200% one', () async {
      const saved = Rect.fromLTWH(3000, 76, 1058, 956);

      final fake = await restoreOn(right, saved);

      expect(fake.physical, saved);
      expect(fake.scale, 1);
      expect(fake.calls, ['setPosition', 'setBounds']);
    });

    test('reopens on a 100% display to the left of a 200% one', () async {
      const saved = Rect.fromLTWH(-1500, 50, 1058, 956);

      final fake = await restoreOn(left, saved);

      expect(fake.physical, saved);
      expect(fake.scale, 1);
    });

    test('reopens on the 200% main display without a move', () async {
      const saved = Rect.fromLTWH(100, 80, 1000, 700);

      final fake = await restoreOn(main, saved);

      expect(fake.physical, scaleRect(saved, 2));
      expect(fake.calls, ['setBounds']);
    });

    test('maximizes after reaching the saved display', () async {
      final fake = await restoreOn(
        right,
        const Rect.fromLTWH(3000, 76, 1058, 956),
        isMaximized: true,
      );

      expect(fake.calls.last, 'maximize');
    });

    test('still converts right when the scale does not follow', () async {
      const saved = Rect.fromLTWH(3000, 76, 1058, 956);

      final fake = await restoreOn(right, saved, dpiChangesOnMove: false);

      expect(fake.physical, saved);
    });
  });

  group('rectForViewScale', () {
    test('converts a 100% display rect for a 200% window', () {
      expect(
        rectForViewScale(
          const Rect.fromLTWH(3000, 76, 1058, 956),
          displayScale: 1,
          viewScale: 2,
        ),
        const Rect.fromLTWH(1500, 38, 529, 478),
      );
    });

    test('leaves a rect alone when the scales match', () {
      expect(
        rectForViewScale(_saved, displayScale: 1.5, viewScale: 1.5),
        _saved,
      );
    });
  });

  group('isOnAnyDisplay', () {
    const scaled = WindowDisplay(
      id: 'scaled',
      area: Rect.fromLTWH(0, 0, 1280, 720),
      scaleFactor: 2,
    );

    test('finds a rect on a display in physical pixels', () {
      expect(
        isOnAnyDisplay(const Rect.fromLTWH(2000, 100, 400, 300), [scaled]),
        isTrue,
      );
    });

    test('rejects a rect past every display', () {
      expect(
        isOnAnyDisplay(const Rect.fromLTWH(6000, 152, 2116, 1912), [
          scaled,
          _secondary,
        ]),
        isFalse,
      );
    });
  });

  group('clampBoundsToDisplay', () {
    const display = Rect.fromLTWH(0, 0, 1920, 1040);

    test('keeps a window that already fits unchanged', () {
      expect(clampBoundsToDisplay(_saved, display), _saved);
    });

    test('pulls an off-screen window back onto the display', () {
      final clamped = clampBoundsToDisplay(
        const Rect.fromLTWH(5000, 4000, 1000, 700),
        display,
      );

      expect(clamped.left, 920);
      expect(clamped.top, 340);
      expect(clamped.size, const Size(1000, 700));
    });

    test('shrinks a window that is larger than the display', () {
      final clamped = clampBoundsToDisplay(
        const Rect.fromLTWH(0, 0, 3000, 2000),
        display,
      );

      expect(clamped, display);
    });

    test('raises a window smaller than the minimum to it', () {
      final clamped = clampBoundsToDisplay(
        const Rect.fromLTWH(100, 80, 400, 300),
        display,
      );

      expect(clamped.size, kMinimumWindowSize);
    });
  });

  group('saving', () {
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test('stores the bounds under the display that holds them', () async {
      controller().onWindowResize();
      await settle();
      await settle();

      final raw =
          verify(
                () =>
                    storage.writeData('window_bounds.display-1', captureAny()),
              ).captured.single
              as String;
      final saved = SavedWindowBounds.tryParse(raw);
      expect(saved?.rect, _saved);
      expect(saved?.isMaximized, isFalse);
      expect(saved?.displayId, 'display-1');
      verify(
        () => storage.writeData('window_bounds.last_display', 'display-1'),
      ).called(1);
    });

    test('stores on the second display when the window moved there', () async {
      when(() => window.getBounds()).thenAnswer((_) async => _savedOnSecondary);

      controller(displays: const [_primary, _secondary]).onWindowMove();
      await settle();
      await settle();

      final raw =
          verify(
                () =>
                    storage.writeData('window_bounds.display-2', captureAny()),
              ).captured.single
              as String;
      expect(SavedWindowBounds.tryParse(raw)?.rect, _savedOnSecondary);
      verify(
        () => storage.writeData('window_bounds.last_display', 'display-2'),
      ).called(1);
    });

    test('does not store a minimized window', () async {
      when(() => window.isMinimized()).thenAnswer((_) async => true);

      controller().onWindowMove();
      await settle();
      await settle();

      verifyNever(() => storage.writeData(any(), any()));
    });

    test('keeps the normal size while maximized', () async {
      stubStored({
        'window_bounds.last_display': 'display-1',
        'window_bounds.display-1': storedBounds(),
      });
      final bounds = controller();
      await bounds.restore();
      when(() => window.isMaximized()).thenAnswer((_) async => true);
      when(
        () => window.getBounds(),
      ).thenAnswer((_) async => const Rect.fromLTWH(0, 0, 1920, 1040));

      bounds.onWindowMaximize();
      await settle();
      await settle();

      final raw =
          verify(
                () =>
                    storage.writeData('window_bounds.display-1', captureAny()),
              ).captured.single
              as String;
      final saved = SavedWindowBounds.tryParse(raw);
      expect(saved?.rect, _saved);
      expect(saved?.isMaximized, isTrue);
    });
  });

  group('SavedWindowBounds', () {
    test('reads a value without a display as a legacy value', () {
      final saved = SavedWindowBounds.tryParse(
        '{"x":100,"y":80,"width":1200,"height":700,"maximized":true}',
      );

      expect(saved?.rect, _saved);
      expect(saved?.isMaximized, isTrue);
      expect(saved?.displayId, isNull);
    });

    test('round-trips the display it was saved on', () {
      final saved = SavedWindowBounds.tryParse(storedBounds());

      expect(saved?.displayId, 'display-1');
      expect(saved?.rect, _saved);
    });
  });
}
