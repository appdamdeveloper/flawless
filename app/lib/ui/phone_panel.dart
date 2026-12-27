import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// The place of the phone's screen while it is not shared.
class PhonePanel extends StatefulWidget {
  const PhonePanel({super.key, required this.connected, required this.onAsk});

  final bool connected;

  /// Asks the phone to show its screen.
  final VoidCallback onAsk;

  @override
  State<PhonePanel> createState() => _PhonePanelState();
}

class _PhonePanelState extends State<PhonePanel> {
  Timer? _waiting;

  void _tap() {
    widget.onAsk();
    setState(() {
      _waiting = Timer(const Duration(seconds: 30), () {
        if (mounted) setState(() => _waiting = null);
      });
    });
  }

  @override
  void didUpdateWidget(PhonePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.connected) {
      _waiting?.cancel();
      _waiting = null;
    }
  }

  @override
  void dispose() {
    _waiting?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ready = widget.connected && _waiting == null;
    final text = !widget.connected
        ? 'No phone connected.\nScan the code to connect.'
        : _waiting != null
        ? 'Approve on your phone…'
        : 'Tap to connect';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: AspectRatio(
          aspectRatio: 9 / 19,
          child: Material(
            color: colors.surfaceContainerLowest,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(32),
              side: BorderSide(
                color: ready ? colors.primary : colors.outlineVariant,
                width: 2,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: ready ? _tap : null,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.smartphone,
                    size: 56,
                    color: ready ? colors.primary : colors.outline,
                  ),
                  const SizedBox(height: 16),
                  Text(text, textAlign: TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
