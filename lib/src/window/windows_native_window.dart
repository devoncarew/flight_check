/// A [NativeWindow] that talks to Win32 (`user32.dll` and `dwmapi.dll`).
///
/// This uses `dart:ffi` against system libraries, so nothing is compiled or
/// bundled for any platform. All symbol lookups are lazy: importing this file
/// is harmless on other platforms.
///
/// Bounds are the window's visible frame (`DWMWA_EXTENDED_FRAME_BOUNDS`),
/// which excludes the invisible resize borders Windows puts around a window.
/// That keeps right-edge docking flush with the screen edge, and makes the
/// title bar height the full difference between the frame and the content.
library;

import 'dart:ffi' hide Size;
import 'dart:io' show pid;
import 'dart:isolate';
import 'dart:ui' show Rect, Size;

import 'package:ffi/ffi.dart';

import 'native_window.dart';

/// The app's top-level window.
class WindowsNativeWindow implements NativeWindow {
  WindowsNativeWindow._(this._hwnd);

  final int _hwnd;

  /// Returns the top-level window of this process that hosts a Flutter view,
  /// or null if there is none.
  static WindowsNativeWindow? find() {
    final viewClass = 'FLUTTERVIEW'.toNativeUtf16();
    final processId = calloc<Uint32>();
    try {
      // With a null parent, FindWindowEx walks the top-level windows.
      var hwnd = _findWindowEx(0, 0, nullptr, nullptr);
      while (hwnd != 0) {
        _getWindowThreadProcessId(hwnd, processId);
        if (processId.value == pid &&
            _findWindowEx(hwnd, 0, viewClass, nullptr) != 0) {
          return WindowsNativeWindow._(hwnd);
        }
        hwnd = _findWindowEx(0, hwnd, nullptr, nullptr);
      }
      return null;
    } finally {
      calloc.free(viewClass);
      calloc.free(processId);
    }
  }

  /// Physical pixels per logical pixel for the window's current monitor.
  double get _scale {
    final dpi = _getDpiForWindow(_hwnd);
    return dpi == 0 ? 1.0 : dpi / 96.0;
  }

  @override
  Future<double> getTitleBarHeight() async {
    final client = _rect((r) => _getClientRect(_hwnd, r) != 0);
    return (_frame.height - client.height) / _scale;
  }

  @override
  Future<Rect> getBounds() async {
    final frame = _frame;
    final scale = _scale;
    return Rect.fromLTRB(
      frame.left / scale,
      frame.top / scale,
      frame.right / scale,
      frame.bottom / scale,
    );
  }

  @override
  Future<void> setBounds(Rect bounds) {
    final scale = _scale;
    final target = Rect.fromLTRB(
      (bounds.left * scale).roundToDouble(),
      (bounds.top * scale).roundToDouble(),
      (bounds.right * scale).roundToDouble(),
      (bounds.bottom * scale).roundToDouble(),
    );
    final window = windowRectForFrame(target, frame: _frame, window: _window);
    return _postSetWindowPos(
      _hwnd,
      window.left.round(),
      window.top.round(),
      window.width.round(),
      window.height.round(),
    );
  }

  @override
  Future<void> setMinimumSize(Size size) async {
    // Win32 has no minimum-size property: it is enforced by answering
    // WM_GETMINMAXINFO in the window procedure, which would mean calling into
    // Dart from the window procedure. The minimum only limits manual resizing,
    // so it is not applied on Windows.
  }

  /// The window rect, including the invisible resize borders, in physical
  /// pixels.
  Rect get _window => _rect((r) => _getWindowRect(_hwnd, r) != 0);

  /// The visible frame in physical pixels, or the window rect if DWM can't
  /// report it.
  Rect get _frame {
    final frame = _rect(
      (r) =>
          _dwmGetWindowAttribute(
            _hwnd,
            _dwmwaExtendedFrameBounds,
            r.cast(),
            sizeOf<_Rect>(),
          ) ==
          0,
    );
    return frame.isEmpty ? _window : frame;
  }

  /// Converts the visible frame [target] to the window rect to pass to
  /// `SetWindowPos`, keeping the current invisible borders: the difference
  /// between the current [frame] and [window] rects.
  ///
  /// Exposed for unit testing.
  static Rect windowRectForFrame(
    Rect target, {
    required Rect frame,
    required Rect window,
  }) {
    return Rect.fromLTRB(
      target.left - (frame.left - window.left),
      target.top - (frame.top - window.top),
      target.right + (window.right - frame.right),
      target.bottom + (window.bottom - frame.bottom),
    );
  }
}

/// Calls [get] with a RECT to fill; returns [Rect.zero] if it fails.
Rect _rect(bool Function(Pointer<_Rect>) get) {
  final r = calloc<_Rect>();
  try {
    if (!get(r)) return Rect.zero;
    final v = r.ref;
    return Rect.fromLTRB(
      v.left.toDouble(),
      v.top.toDouble(),
      v.right.toDouble(),
      v.bottom.toDouble(),
    );
  } finally {
    calloc.free(r);
  }
}

/// Moves and resizes [hwnd] without running Dart while the window resizes.
///
/// Resizing a Flutter window makes the engine render a frame at the new size
/// before returning, so `SetWindowPos` must not be called with Dart on the
/// stack (and, if the UI and platform threads are separate, calling it from
/// the UI thread can deadlock). Calling it from a helper isolate's thread with
/// `SWP_ASYNCWINDOWPOS` posts the change to the window's own thread instead,
/// which applies it from its message loop.
Future<void> _postSetWindowPos(int hwnd, int x, int y, int width, int height) {
  return Isolate.run(() {
    _setWindowPos(
      hwnd,
      0,
      x,
      y,
      width,
      height,
      _swpNoZOrder | _swpNoActivate | _swpAsyncWindowPos,
    );
  });
}

const _dwmwaExtendedFrameBounds = 9;
const _swpNoZOrder = 0x0004;
const _swpNoActivate = 0x0010;
const _swpAsyncWindowPos = 0x4000;

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final _user32 = DynamicLibrary.open('user32.dll');
final _dwmapi = DynamicLibrary.open('dwmapi.dll');

final _findWindowEx = _user32
    .lookupFunction<
      IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>),
      int Function(int, int, Pointer<Utf16>, Pointer<Utf16>)
    >('FindWindowExW');

final _getWindowThreadProcessId = _user32
    .lookupFunction<
      Uint32 Function(IntPtr, Pointer<Uint32>),
      int Function(int, Pointer<Uint32>)
    >('GetWindowThreadProcessId');

final _getDpiForWindow = _user32
    .lookupFunction<Uint32 Function(IntPtr), int Function(int)>(
      'GetDpiForWindow',
    );

final _getWindowRect = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_Rect>),
      int Function(int, Pointer<_Rect>)
    >('GetWindowRect');

final _getClientRect = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_Rect>),
      int Function(int, Pointer<_Rect>)
    >('GetClientRect');

final _setWindowPos = _user32
    .lookupFunction<
      Int32 Function(IntPtr, IntPtr, Int32, Int32, Int32, Int32, Uint32),
      int Function(int, int, int, int, int, int, int)
    >('SetWindowPos');

final _dwmGetWindowAttribute = _dwmapi
    .lookupFunction<
      Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32),
      int Function(int, int, Pointer<Void>, int)
    >('DwmGetWindowAttribute');
