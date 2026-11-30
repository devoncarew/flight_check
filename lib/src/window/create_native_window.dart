import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/widgets.dart' show WidgetsBinding;

import 'linux_native_window.dart';
import 'macos_native_window.dart';
import 'native_window.dart';
import 'windows_native_window.dart';

/// Returns the [NativeWindow] for the host platform, once it is ready to be
/// resized, or null if the window cannot be controlled.
Future<NativeWindow?> createNativeWindow() async {
  // Resizing before the first frame, while the native window is still being
  // set up, can be overridden by the platform.
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized;

  final NativeWindow? window;
  if (Platform.isMacOS) {
    window = MacOSNativeWindow.find();
  } else if (Platform.isWindows) {
    window = WindowsNativeWindow.find();
  } else if (Platform.isLinux) {
    window = LinuxNativeWindow.find();
  } else {
    return null;
  }

  if (window == null) {
    debugPrint('flight_check: unable to access the window; not resizing.');
  }
  return window;
}
