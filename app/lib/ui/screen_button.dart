import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/app_link.dart';
import '../client/connection_session.dart';
import '../client/screen_share.dart';
import 'computer_screen_page.dart';

/// Starts and stops the screen sharing, on the phone.
class ScreenButton extends StatefulWidget {
  const ScreenButton({super.key, required this.session});

  final ConnectionSession session;

  @override
  State<ScreenButton> createState() => _ScreenButtonState();
}

class _ScreenButtonState extends State<ScreenButton> {
  ScreenShare? _share;
  bool _asking = false;
  final _requests = AppLink.instance.screenRequests;

  @override
  void initState() {
    super.initState();
    _requests.addListener(_asked);
  }

  /// The computer asked: nothing is shared until the user allows it.
  Future<void> _asked() async {
    if (!mounted || _asking || _share != null || ComputerScreenPage.open) return;
    _asking = true;
    // Out of the app, only a notification can reach the user.
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _notify('ask');
    }
    final allowed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Show your screen?'),
        content: Text(
          '${widget.session.serverName} wants to see this phone\'s screen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    _asking = false;
    _notify('asked');
    if (allowed == true &&
        mounted &&
        _share == null &&
        widget.session.state == LinkState.connected) {
      _toggle();
    }
  }

  void _notify(String method) {
    const MethodChannel('flawless/share')
        .invokeMethod<void>(method)
        .catchError((Object _) {});
  }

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
    _requests.removeListener(_asked);
    final share = _share;
    _share = null;
    share?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sharing = _share != null;
    final connected = widget.session.state == LinkState.connected;
    return FilledButton.tonalIcon(
      onPressed: sharing || connected ? _toggle : null,
      icon: Icon(sharing ? Icons.stop_screen_share : Icons.screen_share),
      label: Text(sharing ? 'Stop sharing' : 'Share screen'),
    );
  }
}
