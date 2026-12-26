import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/messages.dart';
import '../server/desktop_server.dart';
import '../server/outbox.dart';

/// A simple look into the phone's folders.
class PhoneFiles extends StatefulWidget {
  const PhoneFiles({super.key, required this.server, required this.outbox});

  final DesktopServer server;
  final Outbox outbox;

  @override
  State<PhoneFiles> createState() => _PhoneFilesState();
}

class _PhoneFilesState extends State<PhoneFiles> {
  String _path = '';
  String _note = '';
  bool _dragging = false;
  late Future<ListResult> _list = widget.server.listPhone(_path);

  void _open(String path) => setState(() {
    _path = path;
    _list = widget.server.listPhone(path);
  });

  String _child(String name) => _path.isEmpty ? name : '$_path/$name';

  void _download(String name) {
    final sent = widget.server.pullFromPhone(_child(name));
    setState(
      () => _note = sent
          ? 'Downloading $name. Close this window to see the progress.'
          : 'No phone is connected.',
    );
  }

  void _drop(DropDoneDetails details) {
    final paths = [for (final item in details.files) item.path];
    if (paths.isEmpty) return;
    widget.outbox.add(paths, into: _path);
    setState(
      () => _note = 'Sending to this folder. Press Refresh when it is done.',
    );
  }

  void _up() {
    final cut = _path.lastIndexOf('/');
    _open(cut < 0 ? '' : _path.substring(0, cut));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_path.isEmpty ? 'Phone storage' : _path),
      content: DropTarget(
        onDragEntered: (_) => setState(() => _dragging = true),
        onDragExited: (_) => setState(() => _dragging = false),
        onDragDone: _drop,
        child: Container(
        width: 500,
        height: 420,
        foregroundDecoration: _dragging
            ? BoxDecoration(border: Border.all(color: Colors.blue, width: 4))
            : null,
        child: FutureBuilder<ListResult>(
          future: _list,
          builder: (context, snapshot) {
            final result = snapshot.data;
            if (result == null ||
                snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (result.error.isNotEmpty) {
              return Center(child: Text(result.error));
            }
            if (result.entries.isEmpty) {
              return const Center(child: Text('Empty folder.'));
            }
            return ListView.builder(
              itemCount: result.entries.length,
              itemBuilder: (context, i) {
                final entry = result.entries[i];
                final mb = (entry.size / (1024 * 1024)).toStringAsFixed(1);
                return ListTile(
                  leading: Icon(
                    entry.isFolder ? Icons.folder : Icons.insert_drive_file,
                  ),
                  title: Text(entry.name),
                  subtitle: entry.isFolder ? null : Text('$mb MB'),
                  trailing: IconButton(
                    onPressed: () => _download(entry.name),
                    tooltip: 'Download',
                    icon: const Icon(Icons.download),
                  ),
                  onTap: entry.isFolder
                      ? () => _open(_child(entry.name))
                      : null,
                );
              },
            );
          },
        ),
        ),
      ),
      actions: [
        if (_note.isNotEmpty) Text(_note),
        TextButton(
          onPressed: _path.isEmpty ? null : _up,
          child: const Text('Up'),
        ),
        TextButton(onPressed: () => _open(_path), child: const Text('Refresh')),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
