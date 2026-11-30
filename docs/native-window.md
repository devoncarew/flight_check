# flight_check — Native Window Access

How flight_check moves and resizes the desktop window on macOS, Windows and
Linux by calling each OS through `dart:ffi`, and the threading and re-entrancy
rules that code must follow. Read it before changing anything in
`lib/src/window/`, or when window sizing misbehaves on one platform. The sizing
policy itself (target size, clamping, docking) is in
[design.md](design.md#window-sizing).

---

## Layers

- `DesktopWindowSizingService` — platform-independent sizing policy. Unit-tested
  against a fake `NativeWindow`.
- `NativeWindow` — the four operations the policy needs: title bar height, get
  and set bounds, minimum size. All values are logical pixels, origin at the top
  left of the primary display, y down. Bounds include the title bar.
- `createNativeWindow()` — waits for the first rasterized frame (earlier resizes
  can be overridden by the platform), then returns the implementation for the
  host OS, or null if the window can't be controlled.
- `MacOSNativeWindow`, `WindowsNativeWindow`, `LinuxNativeWindow` — `dart:ffi`
  against libraries already loaded into the process. Nothing is compiled or
  bundled, and symbol lookups are lazy, so importing any of them is harmless on
  other platforms.

Why `dart:ffi` and not a plugin: see "Dependencies" in [design.md](design.md).

## Rules for all platforms

- **Never resize with Dart on the stack.** On macOS and Windows, resizing a
  Flutter window renders a frame before the OS call returns; called directly
  from Dart, a whole frame runs nested inside our code. Hand the resize to the
  OS to apply after the current Dart code returns. `setBounds` may therefore
  complete before the change is applied.
- **Main-thread toolkits.** AppKit and GTK may only be used from the main
  thread. This relies on Flutter running Dart on the platform thread (merged UI
  and platform threads, the default). `find()` returns null otherwise, and the
  window is left alone.
- **Read back asynchronously.** Bounds read right after `setBounds` may be
  stale. Tests poll until the window settles.

## macOS (AppKit)

- Calls AppKit through the Objective-C runtime (`objc_msgSend` and friends). On
  x86_64, struct returns use `objc_msgSend_stret`; this path is untested.
- The window is the first `NSWindow` whose `contentViewController` is a
  `FlutterViewController`.
- `setFrame:display:` is queued on the run loop with an `NSInvocation` and
  `performSelectorOnMainThread:withObject:waitUntilDone:NO`.
- Cocoa's origin is bottom-left; `flipVertically` converts using the primary
  screen height.

## Windows (Win32)

- Calls `user32` and `dwmapi`. The window is this process's top-level window
  with a `FLUTTERVIEW` child. Values are converted with `GetDpiForWindow`.
- Bounds are the visible frame (`DWMWA_EXTENDED_FRAME_BOUNDS`), not
  `GetWindowRect`, which includes invisible resize borders. Docking stays flush
  with the screen edge, and the title bar height covers the whole non-client
  height.
- `SetWindowPos` is called from a helper isolate's thread with
  `SWP_ASYNCWINDOWPOS`, which posts the change to the window's thread. This also
  avoids a deadlock if the UI and platform threads are separate.
- No minimum window size: Win32 enforces it only through `WM_GETMINMAXINFO` in
  the window procedure, which would need Dart callbacks (fragile, and unsafe
  across hot restart).

## Linux (GTK 3)

- Calls GTK, GLib and GObject. The window is the top-level `GtkWindow`
  containing an `FlView`; `find()` checks that Dart owns the GLib main context.
- `gtk_window_move` and `gtk_window_resize` are requests handled from the main
  loop, so no frame renders with Dart on the stack.
- GTK sizes exclude window-manager (server-side) decorations, so the title bar
  height is the height of the client-side header bar, if any. It is measured
  directly, not as window height minus `FlView` height: the window size updates
  when the window system confirms a resize but the view's allocation only on
  GTK's next layout pass, so the difference is briefly wrong after a resize.
- Minimum size is set with `gtk_window_set_geometry_hints`; GTK also applies it
  to programmatic resizes, which is why the sizing service never sets a minimum
  larger than the target size.
- Wayland has no global window positions: the window is resized but not moved.

## Testing

`example/integration_test/window_sizing_test.dart` drives a real window through
`NativeWindow` and `DesktopWindowSizingService`. CI runs it on macOS, Windows
and Linux (Xvfb, no window manager), and it is the main check for platforms you
can't run locally:

```
cd example && flutter test integration_test -d macos    # or windows / linux
```

Not covered by CI: Intel Macs, mixed-DPI multi-monitor setups, Wayland, and real
Linux window managers.

## Flutter's windowing APIs

Flutter's own multi-window APIs are experimental and offer no global window
positioning, so they aren't used (see issue #123).
