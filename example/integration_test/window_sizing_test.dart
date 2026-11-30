// Exercises flight_check's native window control against a real desktop
// window. Run on each desktop platform, e.g.:
//
//   flutter test integration_test -d macos
//
// These tests reach into flight_check's private implementation; they are
// internal tests that happen to need a host app, not an example of public API.

// ignore_for_file: implementation_imports

import 'package:flight_check/src/devices/device_database.dart';
import 'package:flight_check/src/devices/device_profile.dart';
import 'package:flight_check/src/window/create_native_window.dart';
import 'package:flight_check/src/window/desktop_window_sizing_service.dart';
import 'package:flight_check/src/window/native_window.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Window sizes are whole pixels on some platforms.
const _tolerance = 1.5;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late NativeWindow window;

  Future<void> setUpWindow(WidgetTester tester) async {
    await tester.pumpWidget(const ColoredBox(color: Color(0xFF336699)));
    final w = await createNativeWindow();
    expect(w, isNotNull, reason: 'createNativeWindow() found no window');
    window = w!;
  }

  testWidgets('reports window bounds', (tester) async {
    await setUpWindow(tester);

    final bounds = await window.getBounds();
    expect(bounds.width, greaterThan(0));
    expect(bounds.height, greaterThan(0));
    expect(await window.getTitleBarHeight(), greaterThanOrEqualTo(0));
  });

  testWidgets('setBounds moves and resizes the window', (tester) async {
    await setUpWindow(tester);

    const target = Rect.fromLTWH(60, 80, 420, 520);
    await window.setBounds(target);

    expect(await _settledBounds(window, target), _rectCloseTo(target));
  });

  testWidgets('title bar height does not change while resizing', (
    tester,
  ) async {
    await setUpWindow(tester);

    final titleBar = await window.getTitleBarHeight();
    final heights = <double>{};
    for (final target in const [
      Rect.fromLTWH(40, 60, 340, 600),
      Rect.fromLTWH(40, 60, 600, 340),
      Rect.fromLTWH(40, 60, 500, 500),
    ]) {
      await window.setBounds(target);
      // Sample throughout the resize, not just once it has settled.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(deadline)) {
        heights.add(await window.getTitleBarHeight());
        if (_rectsClose(await window.getBounds(), target)) break;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    expect(heights, {titleBar});
  });

  testWidgets('sizes the window to a device profile', (tester) async {
    await setUpWindow(tester);
    await window.setBounds(const Rect.fromLTWH(40, 60, 500, 500));
    await _settledBounds(window, const Rect.fromLTWH(40, 60, 500, 500));

    final service = DesktopWindowSizingService(Future.value(window));
    final titleBar = await window.getTitleBarHeight();
    final profile = iphone_se_3;

    Size expectedSize(DeviceOrientation orientation) {
      final target = DesktopWindowSizingService.computeTargetSize(
        profile,
        orientation,
      );
      return Size(target.width, target.height + titleBar);
    }

    // Portrait.
    await service.applyProfile(profile, DeviceOrientation.portrait);
    final portrait = await _settledBounds(
      window,
      const Offset(40, 60) & expectedSize(DeviceOrientation.portrait),
    );
    expect(
      portrait.size,
      _sizeCloseTo(expectedSize(DeviceOrientation.portrait)),
    );
    expect(portrait.topLeft, _offsetCloseTo(const Offset(40, 60)));

    // Landscape.
    await service.applyProfile(profile, DeviceOrientation.landscape);
    final landscape = await _settledBounds(
      window,
      const Offset(40, 60) & expectedSize(DeviceOrientation.landscape),
    );
    expect(
      landscape.size,
      _sizeCloseTo(expectedSize(DeviceOrientation.landscape)),
    );

    // Move the landscape window, then rotate back: the portrait position is
    // restored.
    final moved = const Offset(120, 90) & landscape.size;
    await window.setBounds(moved);
    await _settledBounds(window, moved);

    await service.applyProfile(profile, DeviceOrientation.portrait);
    final restored = await _settledBounds(window, portrait);
    expect(restored, _rectCloseTo(portrait));
  });

  testWidgets('keeps a window docked to the right edge', (tester) async {
    await setUpWindow(tester);

    final view = tester.view;
    final screen = view.display.size / view.display.devicePixelRatio;

    const startSize = Size(500, 500);
    final docked = Offset(screen.width - startSize.width, 60) & startSize;
    await window.setBounds(docked);
    final before = await _settledBounds(window, docked);
    expect(before.right, closeTo(screen.width, _tolerance));

    final service = DesktopWindowSizingService(Future.value(window));
    await service.applyProfile(iphone_se_3, DeviceOrientation.portrait);

    final titleBar = await window.getTitleBarHeight();
    final target = DesktopWindowSizingService.computeTargetSize(
      iphone_se_3,
      DeviceOrientation.portrait,
    );
    final expected =
        Offset(screen.width - target.width, 60) &
        Size(target.width, target.height + titleBar);
    final after = await _settledBounds(window, expected);
    expect(after.right, closeTo(screen.width, _tolerance));
    expect(after.width, closeTo(target.width, _tolerance));
  });
}

/// Polls the window until its bounds match [expected] or a timeout passes, and
/// returns the last bounds read.
///
/// `setBounds` may apply after its future completes, and window managers can
/// apply changes asynchronously.
Future<Rect> _settledBounds(NativeWindow window, Rect expected) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  var bounds = await window.getBounds();
  while (!_rectsClose(bounds, expected) && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    bounds = await window.getBounds();
  }
  return bounds;
}

bool _rectsClose(Rect a, Rect b) =>
    (a.left - b.left).abs() <= _tolerance &&
    (a.top - b.top).abs() <= _tolerance &&
    (a.width - b.width).abs() <= _tolerance &&
    (a.height - b.height).abs() <= _tolerance;

Matcher _rectCloseTo(Rect expected) => predicate<Rect>(
  (r) => _rectsClose(r, expected),
  'a rect within $_tolerance of $expected',
);

Matcher _sizeCloseTo(Size expected) => predicate<Size>(
  (s) =>
      (s.width - expected.width).abs() <= _tolerance &&
      (s.height - expected.height).abs() <= _tolerance,
  'a size within $_tolerance of $expected',
);

Matcher _offsetCloseTo(Offset expected) => predicate<Offset>(
  (o) =>
      (o.dx - expected.dx).abs() <= _tolerance &&
      (o.dy - expected.dy).abs() <= _tolerance,
  'an offset within $_tolerance of $expected',
);
