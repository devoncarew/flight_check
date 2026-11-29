import 'dart:ui' show Rect, Size;

import 'package:window_manager/window_manager.dart';

import 'native_window.dart';

/// A [NativeWindow] backed by `window_manager`, used on Windows and Linux.
class WindowManagerNativeWindow implements NativeWindow {
  @override
  Future<double> getTitleBarHeight() async =>
      (await windowManager.getTitleBarHeight()).toDouble();

  @override
  Future<Rect> getBounds() => windowManager.getBounds();

  @override
  Future<void> setBounds(Rect bounds) => windowManager.setBounds(bounds);

  @override
  Future<void> setMinimumSize(Size size) => windowManager.setMinimumSize(size);
}
