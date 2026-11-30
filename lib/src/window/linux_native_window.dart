/// A [NativeWindow] that talks to GTK 3.
///
/// This uses `dart:ffi` against the GTK libraries the Flutter Linux embedder
/// already loads, so nothing is compiled or bundled for any platform. All
/// symbol lookups are lazy: importing this file is harmless on other platforms.
///
/// GTK may only be used from the thread running its main loop. Dart runs there
/// when Flutter merges the UI and platform threads; [LinuxNativeWindow.find]
/// returns null if that is not the case.
///
/// GTK sizes exclude window-manager decorations (server-side title bars), so
/// the title bar height is only non-zero for a client-side header bar. On
/// Wayland, windows cannot be positioned; only their size changes.
library;

import 'dart:ffi' hide Size;
import 'dart:ui' show Offset, Rect, Size;

import 'package:ffi/ffi.dart';

import 'native_window.dart';

/// The app's `GtkWindow`.
class LinuxNativeWindow implements NativeWindow {
  LinuxNativeWindow._(this._window);

  final Pointer<Void> _window;

  /// Returns the top-level window hosting the Flutter view, or null if there
  /// is none, or if called off the GTK main thread.
  static LinuxNativeWindow? find() {
    if (_gMainContextIsOwner(_gMainContextDefault()) == 0) return null;

    final viewType = _withUtf8('FlView', _gTypeFromName);
    if (viewType == 0) return null;

    final toplevels = _gtkWindowListToplevels();
    try {
      for (final window in _listItems(toplevels)) {
        if (_findDescendant(window, viewType, depth: 4) != null) {
          // The app's main window lives as long as the app does, so no
          // reference is taken here.
          return LinuxNativeWindow._(window);
        }
      }
      return null;
    } finally {
      _gListFree(toplevels);
    }
  }

  @override
  Future<double> getTitleBarHeight() async {
    // Measure the header bar itself rather than subtracting the view's height
    // from the window's: the window size updates when the window system
    // confirms a resize, but the view's allocation only on GTK's next layout
    // pass, so between the two the difference is wrong.
    final titlebar = _gtkWindowGetTitlebar(_window);
    if (titlebar == nullptr || _gtkWidgetGetVisible(titlebar) == 0) return 0;
    return _gtkWidgetGetAllocatedHeight(titlebar).toDouble();
  }

  @override
  Future<Rect> getBounds() async {
    final pair = calloc<Int32>(2);
    try {
      _gtkWindowGetPosition(_window, pair, pair + 1);
      return Offset(pair[0].toDouble(), pair[1].toDouble()) & _size;
    } finally {
      calloc.free(pair);
    }
  }

  @override
  Future<void> setBounds(Rect bounds) async {
    // Both calls are requests to the window system: GTK resizes, and the
    // Flutter view renders at the new size, from the main loop rather than
    // with Dart on the stack.
    _gtkWindowMove(_window, bounds.left.round(), bounds.top.round());
    _gtkWindowResize(_window, bounds.width.round(), bounds.height.round());
  }

  @override
  Future<void> setMinimumSize(Size size) async {
    final geometry = calloc<_GdkGeometry>();
    try {
      geometry.ref
        ..minWidth = size.width.round()
        ..minHeight = size.height.round();
      _gtkWindowSetGeometryHints(_window, nullptr, geometry, _gdkHintMinSize);
    } finally {
      calloc.free(geometry);
    }
  }

  Size get _size {
    final pair = calloc<Int32>(2);
    try {
      _gtkWindowGetSize(_window, pair, pair + 1);
      return Size(pair[0].toDouble(), pair[1].toDouble());
    } finally {
      calloc.free(pair);
    }
  }
}

/// Returns [widget] or the first descendant of it that is an instance of
/// [type], searching at most [depth] levels of containers.
Pointer<Void>? _findDescendant(
  Pointer<Void> widget,
  int type, {
  required int depth,
}) {
  if (_gTypeCheckInstanceIsA(widget, type) != 0) return widget;
  if (depth == 0 ||
      _gTypeCheckInstanceIsA(widget, _gtkContainerGetType()) == 0) {
    return null;
  }

  final children = _gtkContainerGetChildren(widget);
  try {
    for (final child in _listItems(children)) {
      final found = _findDescendant(child, type, depth: depth - 1);
      if (found != null) return found;
    }
    return null;
  } finally {
    _gListFree(children);
  }
}

/// The data pointers of a `GList`.
Iterable<Pointer<Void>> _listItems(Pointer<_GList> list) sync* {
  for (var node = list; node != nullptr; node = node.ref.next) {
    yield node.ref.data;
  }
}

T _withUtf8<T>(String value, T Function(Pointer<Utf8>) f) {
  final native = value.toNativeUtf8();
  try {
    return f(native);
  } finally {
    calloc.free(native);
  }
}

const _gdkHintMinSize = 1 << 1;

final class _GList extends Struct {
  external Pointer<Void> data;
  external Pointer<_GList> next;
  external Pointer<_GList> prev;
}

final class _GdkGeometry extends Struct {
  @Int32()
  external int minWidth;
  @Int32()
  external int minHeight;
  @Int32()
  external int maxWidth;
  @Int32()
  external int maxHeight;
  @Int32()
  external int baseWidth;
  @Int32()
  external int baseHeight;
  @Int32()
  external int widthInc;
  @Int32()
  external int heightInc;
  @Double()
  external double minAspect;
  @Double()
  external double maxAspect;
  @Int32()
  external int winGravity;
}

final _glib = DynamicLibrary.open('libglib-2.0.so.0');
final _gobject = DynamicLibrary.open('libgobject-2.0.so.0');
final _gtk = DynamicLibrary.open('libgtk-3.so.0');

final _gMainContextDefault = _glib
    .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
      'g_main_context_default',
    );

final _gMainContextIsOwner = _glib
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'g_main_context_is_owner',
    );

final _gListFree = _glib
    .lookupFunction<
      Void Function(Pointer<_GList>),
      void Function(Pointer<_GList>)
    >('g_list_free');

final _gTypeFromName = _gobject
    .lookupFunction<
      UintPtr Function(Pointer<Utf8>),
      int Function(Pointer<Utf8>)
    >('g_type_from_name');

final _gTypeCheckInstanceIsA = _gobject
    .lookupFunction<
      Int32 Function(Pointer<Void>, UintPtr),
      int Function(Pointer<Void>, int)
    >('g_type_check_instance_is_a');

final _gtkContainerGetType = _gtk
    .lookupFunction<UintPtr Function(), int Function()>(
      'gtk_container_get_type',
    );

final _gtkContainerGetChildren = _gtk
    .lookupFunction<
      Pointer<_GList> Function(Pointer<Void>),
      Pointer<_GList> Function(Pointer<Void>)
    >('gtk_container_get_children');

final _gtkWindowListToplevels = _gtk
    .lookupFunction<Pointer<_GList> Function(), Pointer<_GList> Function()>(
      'gtk_window_list_toplevels',
    );

final _gtkWindowGetTitlebar = _gtk
    .lookupFunction<
      Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)
    >('gtk_window_get_titlebar');

final _gtkWidgetGetVisible = _gtk
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'gtk_widget_get_visible',
    );

final _gtkWidgetGetAllocatedHeight = _gtk
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'gtk_widget_get_allocated_height',
    );

final _gtkWindowGetPosition = _gtk
    .lookupFunction<
      Void Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>),
      void Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>)
    >('gtk_window_get_position');

final _gtkWindowGetSize = _gtk
    .lookupFunction<
      Void Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>),
      void Function(Pointer<Void>, Pointer<Int32>, Pointer<Int32>)
    >('gtk_window_get_size');

final _gtkWindowMove = _gtk
    .lookupFunction<
      Void Function(Pointer<Void>, Int32, Int32),
      void Function(Pointer<Void>, int, int)
    >('gtk_window_move');

final _gtkWindowResize = _gtk
    .lookupFunction<
      Void Function(Pointer<Void>, Int32, Int32),
      void Function(Pointer<Void>, int, int)
    >('gtk_window_resize');

final _gtkWindowSetGeometryHints = _gtk
    .lookupFunction<
      Void Function(Pointer<Void>, Pointer<Void>, Pointer<_GdkGeometry>, Int32),
      void Function(Pointer<Void>, Pointer<Void>, Pointer<_GdkGeometry>, int)
    >('gtk_window_set_geometry_hints');
