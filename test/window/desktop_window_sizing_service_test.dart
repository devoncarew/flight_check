import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:flight_check/src/devices/device_database.dart';
import 'package:flight_check/src/devices/device_profile.dart';
import 'package:flight_check/src/window/desktop_window_sizing_service.dart';
import 'package:flight_check/src/window/macos_native_window.dart';
import 'package:flight_check/src/window/native_window.dart';
import 'package:flight_check/src/window/windows_native_window.dart';

class _FakeWindow implements NativeWindow {
  Rect bounds = const Rect.fromLTWH(10, 20, 300, 400);
  Size? minimumSize;

  @override
  Future<double> getTitleBarHeight() async => 30;

  @override
  Future<Rect> getBounds() async => bounds;

  @override
  Future<void> setBounds(Rect value) async => bounds = value;

  @override
  Future<void> setMinimumSize(Size size) async => minimumSize = size;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  group('DesktopWindowSizingService.applyProfile', () {
    final profile = DeviceDatabase.defaultProfile;

    test('sizes the window to the device plus the title bar', () async {
      // A display large enough not to need clamping.
      final display = binding.platformDispatcher.implicitView!.display;
      display.size = const Size(6000, 4800);
      addTearDown(display.resetSize);

      final window = _FakeWindow();
      final service = DesktopWindowSizingService(Future.value(window));

      await service.applyProfile(profile, DeviceOrientation.portrait);

      final target = DesktopWindowSizingService.computeTargetSize(
        profile,
        DeviceOrientation.portrait,
      );
      expect(window.minimumSize, const Size(300, 400));
      expect(window.bounds.width, target.width);
      expect(window.bounds.height, target.height + 30);
    });

    test('never sets a minimum size larger than the window', () async {
      final display = binding.platformDispatcher.implicitView!.display;
      display.size = const Size(6000, 4800);
      addTearDown(display.resetSize);

      final window = _FakeWindow();
      final service = DesktopWindowSizingService(Future.value(window));

      // A small phone in landscape is shorter than the default minimum.
      await service.applyProfile(iphone_se_3, DeviceOrientation.landscape);

      final target = DesktopWindowSizingService.computeTargetSize(
        iphone_se_3,
        DeviceOrientation.landscape,
      );
      expect(target.height + 30, lessThan(400));
      expect(window.minimumSize, Size(300, target.height + 30));
      expect(window.bounds.height, target.height + 30);
    });

    test('does nothing without a window', () async {
      final service = DesktopWindowSizingService(Future.value(null));

      await service.applyProfile(profile, DeviceOrientation.portrait);
    });
  });

  test('MacOSNativeWindow.flipVertically is its own inverse', () {
    const appKit = Rect.fromLTWH(100, 50, 400, 700);

    final topLeft = MacOSNativeWindow.flipVertically(appKit, 1000);

    expect(topLeft, const Rect.fromLTWH(100, 250, 400, 700));
    expect(MacOSNativeWindow.flipVertically(topLeft, 1000), appKit);
  });

  test(
    'WindowsNativeWindow.windowRectForFrame keeps the invisible borders',
    () {
      // A typical Windows 11 window: 7px invisible borders left, right and
      // bottom, none at the top.
      const window = Rect.fromLTRB(93, 50, 607, 657);
      const frame = Rect.fromLTRB(100, 50, 600, 650);

      expect(
        WindowsNativeWindow.windowRectForFrame(
          const Rect.fromLTRB(200, 80, 500, 700),
          frame: frame,
          window: window,
        ),
        const Rect.fromLTRB(193, 80, 507, 707),
      );
    },
  );
}
