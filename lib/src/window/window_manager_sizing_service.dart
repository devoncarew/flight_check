import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show Offset, WidgetsBinding;
import 'package:window_manager/window_manager.dart';

import '../devices/device_profile.dart';
import 'window_sizing_service.dart';

/// Minimum window dimensions — prevents the window from shrinking to a
/// non-interactive size when a very small device profile is selected.
const ui.Size _kMinWindowSize = ui.Size(300.0, 400.0);

/// Production [WindowSizingService] backed by `window_manager`.
///
/// Uses `window_manager`'s native [Window] API. The window is looked up
/// lazily, after the first frame has been rasterized, and on each later call
/// until found: a platform may not report a current window until it has been
/// shown (e.g. Windows hides the window until the first frame).
class WindowManagerSizingService implements WindowSizingService {
  WindowManagerSizingService();

  Window? _window;

  DeviceOrientation? _lastOrientation;

  /// Saved window positions, keyed by orientation.
  ///
  /// Populated when the user switches orientation so that switching back
  /// restores the window to where it was before.
  final Map<DeviceOrientation, Offset> _savedPositions = {};

  /// Returns the app's window, or null if the platform has none yet.
  Window? _resolveWindow() {
    if (_window != null) return _window;
    final manager = WindowManager.instance;
    return _window = manager.getCurrent() ?? manager.getAll().firstOrNull;
  }

  @override
  Future<void> applyProfile(
    DeviceProfile profile,
    DeviceOrientation orientation,
  ) async {
    if (_window == null) {
      // Defer the first resize until the first frame has been rasterized;
      // resizing earlier, while the native window is still being set up, can
      // be overridden by the platform.
      await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    }
    final window = _resolveWindow();
    if (window == null) return;

    // Window.setSize sets the full window height (title bar + content). The
    // emulator area is edge-to-edge with the content area, so only the title
    // bar needs to be added.
    final titleBarHeight = math.max(
      0.0,
      window.contentBounds.y - window.bounds.y,
    );

    final target = computeTargetSize(profile, orientation);
    final screen = _screenLogicalSize();
    final maxHeight = screen.height * 0.9;

    var actual = ui.Size(target.width, target.height + titleBarHeight);
    if (actual.height > maxHeight) {
      final availableDeviceHeight = maxHeight - titleBarHeight;
      actual = ui.Size(
        target.width * availableDeviceHeight / target.height,
        availableDeviceHeight + titleBarHeight,
      );
    }

    // Capture position and size before resizing so we can detect docking and
    // save position for orientation restore.
    final pos = window.position.toOffset();
    final oldSize = window.size.toSize();

    final orientationChanged =
        _lastOrientation != null && _lastOrientation != orientation;

    // Before switching orientation, save the current position so we can
    // restore it if the user switches back.
    if (orientationChanged) {
      _savedPositions[_lastOrientation!] = pos;
    }

    window.minimumSize = _kMinWindowSize.toNative();
    window.setSize(actual.toNative(), false);

    final maxLeft = screen.width - actual.width;
    final maxTop = screen.height - actual.height;

    final Offset newPos;
    final savedPos = orientationChanged ? _savedPositions[orientation] : null;
    if (savedPos != null) {
      // Restore the saved position for this orientation, clamped to screen.
      newPos = Offset(
        savedPos.dx.clamp(0.0, maxLeft),
        savedPos.dy.clamp(0.0, maxTop),
      );
    } else {
      // If the window's right edge was flush with the screen's right edge
      // (within a small tolerance), keep it docked there after the resize.
      const kDockTolerance = 2.0;
      final dockedRight =
          (pos.dx + oldSize.width - screen.width).abs() <= kDockTolerance;
      newPos = Offset(
        dockedRight ? maxLeft : pos.dx.clamp(0.0, maxLeft),
        pos.dy.clamp(0.0, maxTop),
      );
    }

    if (newPos != pos) {
      window.position = newPos.toNative();
    }

    _lastOrientation = orientation;
  }

  /// Computes the ideal window size for [profile] at [orientation] before
  /// screen-size clamping is applied.
  ///
  /// Window width matches the emulated logical width exactly (no bezel padding).
  /// Window dimensions match the emulated logical size exactly.
  ///
  /// Exposed for unit testing without a real window.
  static ui.Size computeTargetSize(
    DeviceProfile profile,
    DeviceOrientation orientation,
  ) {
    final emulated = profile.logicalSizeForOrientation(orientation);

    // We can scale this one of three ways:
    // - at 1.0: logical pixels on the device are logical pixels on the
    //   screen; this works, but large devices clamp and we lose proportionality
    // - at 0.9: device proportionality is retained; most large devices don't
    //   need to clamp
    // - at device physical size: calculate the pixels / inch for the host
    //   screen and pixels / inch for the target device

    const double scale = 0.9;

    return ui.Size(emulated.width * scale, emulated.height * scale);
  }

  /// Returns the logical size of the display the app is currently on.
  ///
  /// Falls back to a safe default if the display is unavailable.
  static ui.Size _screenLogicalSize() {
    final display =
        WidgetsBinding.instance.platformDispatcher.implicitView?.display;
    if (display == null) {
      return const ui.Size(1920, 1080);
    }

    // display.size is in physical pixels; divide by DPR to get logical.
    return display.size / display.devicePixelRatio;
  }
}
