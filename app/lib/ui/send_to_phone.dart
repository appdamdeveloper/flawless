import 'package:material_ui/material_ui.dart';

/// The send buttons on the computer, to a phone or another computer.
class SendToPhone extends StatelessWidget {
  const SendToPhone({
    super.key,
    required this.enabled,
    required this.waiting,
    required this.onFiles,
    required this.onFolder,
  });

  final bool enabled;
  final int waiting;
  final VoidCallback onFiles;
  final VoidCallback onFolder;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: enabled ? onFiles : null,
              icon: const Icon(Icons.upload_file),
              label: const Text('Send files'),
            ),
            FilledButton.icon(
              onPressed: enabled ? onFolder : null,
              icon: const Icon(Icons.drive_folder_upload),
              label: const Text('Send folder'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text('Or drag files and folders onto this window.'),
        if (waiting > 0) Text('Waiting: $waiting'),
      ],
    );
  }
}
