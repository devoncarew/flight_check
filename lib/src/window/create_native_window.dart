import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:window_manager/window_manager.dart';

import 'macos_native_window.dart';
import 'native_window.dart';
import 'window_manager_native_window.dart';
import 'windows_native_window.dart';

/// Returns the [NativeWindow] for the host platform, once it is ready to be
/// resized, or null if the window cannot be controlled.
Future<NativeWindow?> createNativeWindow() async {
  if (Platform.isMacOS || Platform.isWindows) {
    // Resizing before the first frame, while the native window is still being
    // set up, can be overridden by the platform.
    await WidgetsBinding.instance.waitUntilFirstFrameRasterized;
    final NativeWindow? window = Platform.isMacOS
        ? MacOSNativeWindow.find()
        : WindowsNativeWindow.find();
    if (window == null) {
      debugPrint('flight_check: unable to access the window; not resizing.');
    }
    return window;
  }

  await windowManager.ensureInitialized();
  return WindowManagerNativeWindow();
}
