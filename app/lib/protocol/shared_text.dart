import 'messages.dart';

/// The text box that both devices see. The higher revision wins; when both
/// sides edited at the same moment, the computer wins.
class SharedText {
  /// A JSON frame of this many characters stays well under maxBodyBytes.
  static const int maxLength = 200000;

  String get text => _text;
  String _text = '';
  int _revision = 0;

  /// True after the first edit on any side.
  bool get isUsed => _revision > 0;

  TextUpdate get update => TextUpdate(text: _text, revision: _revision);

  /// Sends a local edit to the other side.
  void Function(TextUpdate update)? send;

  /// Set by the screen, to show what the other side wrote.
  void Function()? onRemote;

  void edit(String value) {
    if (value == _text) return;
    _text = value;
    _revision++;
    send?.call(update);
  }

  /// Returns false if [remote] is older than what we have.
  bool accept(TextUpdate remote, {required bool winsTie}) {
    final newer = remote.revision > _revision;
    if (!newer && !(winsTie && remote.revision == _revision)) return false;
    _text = remote.text;
    _revision = remote.revision;
    onRemote?.call();
    return true;
  }
}
