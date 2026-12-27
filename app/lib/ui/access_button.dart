import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../client/folder_list.dart';

/// Shown on the phone until the computer may browse its files.
class AccessButton extends StatefulWidget {
  const AccessButton({super.key});

  @override
  State<AccessButton> createState() => _AccessButtonState();
}

class _AccessButtonState extends State<AccessButton>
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
      final has = await hasFileAccess();
      if (mounted) setState(() => _missing = !has);
    } on MissingPluginException {
      // Not on Android.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_missing) return const SizedBox.shrink();
    return const Padding(
      padding: EdgeInsets.only(top: 12),
      child: OutlinedButton(
        onPressed: askFileAccess,
        child: Text('Allow file access'),
      ),
    );
  }
}
