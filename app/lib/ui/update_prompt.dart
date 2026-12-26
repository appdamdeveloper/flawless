import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../update/updater.dart';

/// Looks for a new version; nothing is downloaded without a "yes".
Future<void> offerUpdate(BuildContext context) async {
  final update = await checkForUpdate();
  if (update == null || !context.mounted) return;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Update available'),
      content: const Text(
        'A new version of Flawless is ready. The app will close and open '
        'again, and running transfers will stop.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Later'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Update'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    const SnackBar(
      content: Text('Downloading the update…'),
      duration: Duration(days: 1),
    ),
  );
  try {
    await install(await download(update));
  } on Exception {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('The update failed. Try again later.')),
      );
  }
}
