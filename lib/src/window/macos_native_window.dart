/// A [NativeWindow] that talks to AppKit through the Objective-C runtime.
///
/// This uses `dart:ffi` against libraries already loaded into the process, so
/// nothing is compiled or bundled for any platform. All symbol lookups are
/// lazy: importing this file is harmless on other platforms.
///
/// AppKit may only be used from the main thread. Dart runs there because
/// Flutter merges the UI and platform threads; [MacOSNativeWindow.find] returns
/// null if that is not the case.
library;

import 'dart:ffi' hide Size;
import 'dart:ui' show Rect, Size;

import 'package:ffi/ffi.dart';

import 'native_window.dart';

/// The app's `NSWindow`.
class MacOSNativeWindow implements NativeWindow {
  MacOSNativeWindow._(this._window);

  final Pointer<Void> _window;

  /// Returns the window hosting the Flutter view, or null if there is none, or
  /// if called off the main thread.
  static MacOSNativeWindow? find() {
    if (!_sendBool(_class('NSThread'), _sel('isMainThread'))) return null;

    final app = _send(_class('NSApplication'), _sel('sharedApplication'));
    final windows = _send(app, _sel('windows'));
    final flutterViewController = _class('FlutterViewController');

    final count = _sendInt(windows, _sel('count'));
    for (var i = 0; i < count; i++) {
      final window = _sendAtIndex(windows, _sel('objectAtIndex:'), i);
      final controller = _send(window, _sel('contentViewController'));
      if (controller != nullptr &&
          _sendIsKind(
            controller,
            _sel('isKindOfClass:'),
            flutterViewController,
          )) {
        // The app's main window lives as long as the app does, so the pointer
        // is not retained here.
        return MacOSNativeWindow._(window);
      }
    }
    return null;
  }

  @override
  Future<double> getTitleBarHeight() async {
    final frame = _frame;
    final content = _rectForRect(
      _window,
      _sel('contentRectForFrameRect:'),
      frame,
    );
    return frame.size.height - content.size.height;
  }

  @override
  Future<Rect> getBounds() async {
    final frame = _frame;
    return flipVertically(
      Rect.fromLTWH(
        frame.origin.x,
        frame.origin.y,
        frame.size.width,
        frame.size.height,
      ),
      _primaryScreenHeight,
    );
  }

  /// Queues `setFrame:display:` on the main run loop.
  ///
  /// Resizing makes Flutter render a frame synchronously, which must not happen
  /// while the calling Dart code is still on the stack. An `NSInvocation`
  /// performed later by the run loop calls AppKit with no Dart frames beneath.
  @override
  Future<void> setBounds(Rect bounds) async {
    final flipped = flipVertically(bounds, _primaryScreenHeight);
    final selector = _sel('setFrame:display:');
    final signature = _sendObject(
      _window,
      _sel('methodSignatureForSelector:'),
      selector,
    );
    final invocation = _sendObject(
      _class('NSInvocation'),
      _sel('invocationWithMethodSignature:'),
      signature,
    );
    _sendVoidObject(invocation, _sel('setTarget:'), _window);
    _sendVoidObject(invocation, _sel('setSelector:'), selector);

    // The invocation copies its arguments. Indices 0 and 1 are the target and
    // selector.
    using((arena) {
      final rect = arena<_NSRect>();
      rect.ref.origin
        ..x = flipped.left
        ..y = flipped.top;
      rect.ref.size
        ..width = flipped.width
        ..height = flipped.height;
      final display = arena<Bool>()..value = true;
      _setArgument(invocation, _sel('setArgument:atIndex:'), rect.cast(), 2);
      _setArgument(invocation, _sel('setArgument:atIndex:'), display.cast(), 3);
    });

    // The run loop retains the invocation until it has been performed.
    _perform(
      invocation,
      _sel('performSelectorOnMainThread:withObject:waitUntilDone:'),
      _sel('invoke'),
      nullptr,
      false,
    );
  }

  @override
  Future<void> setMinimumSize(Size size) async {
    using((arena) {
      final value = arena<_NSSize>();
      value.ref
        ..width = size.width
        ..height = size.height;
      _sendSize(_window, _sel('setMinSize:'), value.ref);
    });
  }

  /// Converts between AppKit screen coordinates (origin at the bottom left of
  /// the primary screen, y upwards) and top-left-origin coordinates. The
  /// conversion is its own inverse.
  static Rect flipVertically(Rect rect, double primaryScreenHeight) {
    return Rect.fromLTWH(
      rect.left,
      primaryScreenHeight - rect.top - rect.height,
      rect.width,
      rect.height,
    );
  }

  _NSRect get _frame => _sendRect(_window, _sel('frame'));

  static double get _primaryScreenHeight {
    final screens = _send(_class('NSScreen'), _sel('screens'));
    final primary = _sendAtIndex(screens, _sel('objectAtIndex:'), 0);
    return _sendRect(primary, _sel('frame')).size.height;
  }
}

// ---------------------------------------------------------------------------
// Objective-C runtime bindings.
//
// `objc_msgSend` must be called through a function type matching the target
// method exactly, hence one binding per signature.
// ---------------------------------------------------------------------------

final class _NSPoint extends Struct {
  @Double()
  external double x;

  @Double()
  external double y;
}

final class _NSSize extends Struct {
  @Double()
  external double width;

  @Double()
  external double height;
}

final class _NSRect extends Struct {
  external _NSPoint origin;
  external _NSSize size;
}

typedef _Id = Pointer<Void>;

final DynamicLibrary _process = DynamicLibrary.process();

final _Id Function(Pointer<Utf8>) _getClass = _process
    .lookupFunction<_Id Function(Pointer<Utf8>), _Id Function(Pointer<Utf8>)>(
      'objc_getClass',
    );

final _Id Function(Pointer<Utf8>) _registerName = _process
    .lookupFunction<_Id Function(Pointer<Utf8>), _Id Function(Pointer<Utf8>)>(
      'sel_registerName',
    );

_Id _class(String name) =>
    using((arena) => _getClass(name.toNativeUtf8(allocator: arena)));

_Id _sel(String name) =>
    using((arena) => _registerName(name.toNativeUtf8(allocator: arena)));

Pointer<NativeFunction<T>> _msgSend<T extends Function>([
  String symbol = 'objc_msgSend',
]) => _process.lookup<NativeFunction<T>>(symbol);

/// On x86_64, methods returning a large struct use a separate entry point.
final String _structReturnSymbol = Abi.current() == Abi.macosX64
    ? 'objc_msgSend_stret'
    : 'objc_msgSend';

final _Id Function(_Id, _Id) _send = _msgSend<_Id Function(_Id, _Id)>()
    .asFunction();

final bool Function(_Id, _Id) _sendBool = _msgSend<Bool Function(_Id, _Id)>()
    .asFunction();

final int Function(_Id, _Id) _sendInt = _msgSend<Int64 Function(_Id, _Id)>()
    .asFunction();

final _Id Function(_Id, _Id, int) _sendAtIndex =
    _msgSend<_Id Function(_Id, _Id, Uint64)>().asFunction();

final bool Function(_Id, _Id, _Id) _sendIsKind =
    _msgSend<Bool Function(_Id, _Id, _Id)>().asFunction();

final _NSRect Function(_Id, _Id) _sendRect =
    _msgSend<_NSRect Function(_Id, _Id)>(_structReturnSymbol).asFunction();

final _NSRect Function(_Id, _Id, _NSRect) _rectForRect =
    _msgSend<_NSRect Function(_Id, _Id, _NSRect)>(
      _structReturnSymbol,
    ).asFunction();

final void Function(_Id, _Id, _NSSize) _sendSize =
    _msgSend<Void Function(_Id, _Id, _NSSize)>().asFunction();

final _Id Function(_Id, _Id, _Id) _sendObject =
    _msgSend<_Id Function(_Id, _Id, _Id)>().asFunction();

final void Function(_Id, _Id, _Id) _sendVoidObject =
    _msgSend<Void Function(_Id, _Id, _Id)>().asFunction();

final void Function(_Id, _Id, _Id, int) _setArgument =
    _msgSend<Void Function(_Id, _Id, _Id, Int64)>().asFunction();

final void Function(_Id, _Id, _Id, _Id, bool) _perform =
    _msgSend<Void Function(_Id, _Id, _Id, _Id, Bool)>().asFunction();
