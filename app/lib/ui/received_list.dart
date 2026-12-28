import 'package:material_ui/material_ui.dart';

import '../files/received.dart';
import 'theme.dart';

/// The history of the files that arrived or were sent.
class ReceivedList extends StatelessWidget {
  const ReceivedList({super.key, required this.onOpen});

  final void Function(ReceivedFile file) onOpen;

  static String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final history = Received.history;
    return Panel(
      child: ListenableBuilder(
        listenable: history,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Sent and received',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (history.files.isNotEmpty)
                  TextButton(
                    onPressed: history.clear,
                    child: const Text('Clear list'),
                  ),
              ],
            ),
            if (history.files.isEmpty)
              const Text('Nothing yet.')
            else
              SizedBox(
                height: 240,
                child: ListView.builder(
                  itemCount: history.files.length,
                  itemBuilder: (context, i) {
                    final file = history.files[i];
                    final t = file.time;
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        file.sent ? Icons.north_east : Icons.south_west,
                        color: file.sent ? Colors.lightBlueAccent : Colors.green,
                      ),
                      title: Text(
                        file.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${file.sent ? 'Sent' : 'Received'}  •  '
                        '${t.year}-${_two(t.month)}-${_two(t.day)}  '
                        '${_two(t.hour)}:${_two(t.minute)}',
                      ),
                      onTap: file.sent ? null : () => onOpen(file),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
