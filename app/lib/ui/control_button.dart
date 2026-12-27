import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/remote_control.dart';

/// Shown on the phone until the computer may touch its screen.
class ControlButton extends StatefulWidget {
  const ControlButton({super.key});

  @override
  State<ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<ControlButton>
    with WidgetsBindingObserver {
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    try {
      final enabled = await controlEnabled();
      if (mounted) setState(() => _missing = !enabled);
    } on MissingPluginException {
      // Not on Android.
    }
  }

  // Google Play asks for this before the accessibility settings.
  Future<void> _explain() async {
    final agreed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Mouse control'),
        content: const SingleChildScrollView(
          child: Text(
            'Flawless uses the Android AccessibilityService API so that the '
            'computer you connected can tap, swipe and press Back, Home and '
            'Recent apps on this phone while you share your screen.\n\n'
            'It does not read the screen content through this service, and '
            'it does not collect or send any data with it.\n\n'
            'You can turn it off at any time in Accessibility settings.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No thanks'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('I agree'),
          ),
        ],
      ),
    );
    if (agreed == true) await askControl();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_missing) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: OutlinedButton(
        onPressed: _explain,
        child: const Text('Allow mouse control'),
      ),
    );
  }
}
