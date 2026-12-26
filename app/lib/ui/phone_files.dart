import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/messages.dart';
import '../server/desktop_server.dart';
import '../server/outbox.dart';
import 'phone_thumb.dart';

const _dropChannel = MethodChannel('flawless/drop');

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
  final _thumbs = <String, Uint8List>{};
  late Future<ListResult> _list = widget.server.listPhone(_path);

  void _open(String path) => setState(() {
    _path = path;
    _list = widget.server.listPhone(path);
  });

  void _refresh() {
    _thumbs.clear();
    _open(_path);
  }

  String _child(String name) => _path.isEmpty ? name : '$_path/$name';

  void _download(String name) {
    final sent = widget.server.pullFromPhone(_child(name));
    setState(
      () => _note = sent
          ? 'Downloading $name. Close this window to see the progress.'
          : 'No phone is connected.',
    );
  }

  /// A row was released: download into the Explorer folder under the mouse.
  Future<void> _dragOut(String name, String path) async {
    final folder = await _dropChannel.invokeMethod<String>('folder');
    // Null: released on this app.
    if (folder == null || !mounted) return;
    if (folder.isEmpty || !Directory(folder).existsSync()) {
      setState(() => _note = 'Drop it on a File Explorer folder or desktop.');
      return;
    }
    final sent = widget.server.pullFromPhone(path, into: Directory(folder));
    setState(
      () => _note = sent
          ? 'Downloading $name to $folder'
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
                final tile = ListTile(
                  leading: !entry.isFolder && hasThumb(entry.name)
                      ? PhoneThumb(
                          // A row that shows another file starts again.
                          key: ValueKey(_child(entry.name)),
                          path: _child(entry.name),
                          load: widget.server.phoneThumb,
                          cache: _thumbs,
                        )
                      : SizedBox.square(
                          dimension: 48,
                          child: Icon(
                            entry.isFolder
                                ? Icons.folder
                                : Icons.insert_drive_file,
                          ),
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
                final path = _child(entry.name);
                return Draggable<String>(
                  data: path,
                  dragAnchorStrategy: pointerDragAnchorStrategy,
                  feedback: Material(
                    elevation: 4,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(entry.name),
                    ),
                  ),
                  onDraggableCanceled: (_, _) => _dragOut(entry.name, path),
                  child: tile,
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
        TextButton(onPressed: _refresh, child: const Text('Refresh')),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
