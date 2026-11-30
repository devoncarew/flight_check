# CLAUDE.md — flight_check

flight_check is a Flutter **debug-only** desktop tool that previews an app
against mobile device profiles. It spoofs device metrics at the binding layer
(no widget injection), shows a small floating UI for picking a device and
orientation, and resizes the desktop window to fit the emulated device.

---

## Docs: read when needed

Don't read these up front; open the one that matches the task. Each starts with
a short summary of what it covers.

| Doc                                                | Read when                                                                                  |
| -------------------------------------------------- | ------------------------------------------------------------------------------------------ |
| [docs/design.md](docs/design.md)                   | Changing how spoofing, DPR, window sizing, the cutout clip, or the overlay UI work         |
| [docs/native-window.md](docs/native-window.md)     | Touching `lib/src/window/`: the per-OS `dart:ffi` window code, threading and resize quirks |
| [docs/patterns.md](docs/patterns.md)               | Adding a device profile, changing what the binding spoofs, or writing tests                |
| [docs/devices.md](docs/devices.md)                 | Deciding which devices to add or drop; checking coverage and verification status           |
| [docs/cutout-research.md](docs/cutout-research.md) | Sourcing cutout or corner-radius geometry for a new or corrected profile                   |

Code layout follows the feature folders in `lib/src/` (`binding/`, `devices/`,
`frame/`, `ui/`, `window/`, `persistence/`); browse it directly.

---

## Architecture rules

**Never inject MediaQuery wrapper widgets.** Spoofing happens only in
`PreviewBinding` / `PreviewPlatformDispatcher` / `PreviewFlutterView`. Never add
`MediaQuery(data: ..., child: ...)` anywhere in the preview mechanism.

**`src/` is private.** Only `lib/flight_check.dart` is public API. Don't export
anything else from `src/`.

**`PreviewController` is the single source of truth** for the active device,
orientation and toolbar visibility. UI reads it via `ListenableBuilder`; the
binding holds a reference and reacts to changes.

**Debug-only.** All preview code must be unreachable in profile/release builds:
public entry points run their work inside `assert(() { ...; return true; }())`
(see `FlightCheck.configure` in `lib/flight_check.dart`), and web gets
`preview_stub.dart` through a conditional import.

---

## Constraints

- **Dependencies:** `ffi` is the only one. Add another only with a strong
  reason, and never one with native code or a native build hook: nothing may
  ship in consumers' release builds. Window control calls the OS through
  `dart:ffi` instead of a plugin (see docs/native-window.md).
- Dart only: no generated code, build_runner or macros. Follow the
  [Dart style guide](https://dart.dev/effective-dart/style).
- No Flutter Web support; the premise does not apply.
- No plugin/extension system. Keep the surface area small.
- No `BuildContext` in the binding layer.
- Persisted state is limited to the small settings file in
  `lib/src/persistence/device_persistence.dart` (last device, orientation,
  brightness). Don't add other storage or packages like shared_preferences.

---

## Build and test

```
# Before every commit — all three must pass (CI enforces them):
dart format .
flutter analyze
flutter test

# Real-window integration tests, on the host desktop OS:
cd example && flutter test integration_test -d macos    # or windows / linux

# Try changes manually:
cd example && flutter run -d macos                      # or windows / linux
```

Run `dart format` even for one-line changes; unformatted code fails CI.
