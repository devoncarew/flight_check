import 'dart:ui' show Rect, Size;

/// The few operations flight_check needs on the app's desktop window.
///
/// All values are in logical screen pixels, with the origin at the top left of
/// the primary display and y increasing downwards. Sizes and bounds describe
/// the whole window, including its title bar.
abstract interface class NativeWindow {
  /// The height of the title bar.
  Future<double> getTitleBarHeight();

  /// The window's position and size.
  Future<Rect> getBounds();

  /// Moves and resizes the window.
  ///
  /// The change may be applied after the returned future completes.
  Future<void> setBounds(Rect bounds);

  /// Sets the smallest size the user can resize the window to.
  Future<void> setMinimumSize(Size size);
}
