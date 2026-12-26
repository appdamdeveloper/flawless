/// Counts the files that are moving, so that the screen video can make room.
class Transfers {
  static int _active = 0;

  static bool get busy => _active > 0;

  /// Called when [busy] changes.
  static void Function(bool busy)? onChanged;

  static void begin() {
    if (_active++ == 0) onChanged?.call(true);
  }

  static void end() {
    if (--_active == 0) onChanged?.call(false);
  }
}
