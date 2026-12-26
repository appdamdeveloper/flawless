import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../client/screen_share.dart';

/// Starts and stops the screen sharing, on the phone.
class ScreenButton extends StatefulWidget {
  const ScreenButton({super.key, required this.session});

  final ConnectionSession session;

  @override
  State<ScreenButton> createState() => _ScreenButtonState();
}

class _ScreenButtonState extends State<ScreenButton> {
  ScreenShare? _share;

  void _toggle() {
    final current = _share;
    if (current != null) return current.stop();
    final share = ScreenShare(
      widget.session,
      onEnded: (error) {
        if (!mounted) return;
        setState(() => _share = null);
        if (error.isEmpty) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
      },
    );
    setState(() => _share = share);
    share.start();
  }

  @override
  void dispose() {
    final share = _share;
    _share = null;
    share?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sharing = _share != null;
    final connected = widget.session.state == LinkState.connected;
    return TextButton.icon(
      onPressed: sharing || connected ? _toggle : null,
      icon: Icon(sharing ? Icons.stop_screen_share : Icons.screen_share),
      label: Text(sharing ? 'Stop sharing' : 'Share screen'),
    );
  }
}
