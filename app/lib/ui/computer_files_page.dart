import 'package:material_ui/material_ui.dart';

import '../client/connection_session.dart';
import '../protocol/messages.dart';

/// The computer's folders, seen from the phone.
class ComputerFilesPage extends StatefulWidget {
  const ComputerFilesPage({super.key, required this.session});

  final ConnectionSession session;

  @override
  State<ComputerFilesPage> createState() => _ComputerFilesPageState();
}

class _ComputerFilesPageState extends State<ComputerFilesPage> {
  /// The folders that were entered; empty is the list of drives.
  final _path = <String>[];
  late Future<ListResult> _list = widget.session.listComputer('');

  String get _folder => _path.join('\\');

  String _child(String name) => _path.isEmpty ? name : '$_folder\\$name';

  void _reload() => setState(() {
    _list = widget.session.listComputer(_folder);
  });

  void _download(String name) {
    widget.session.pullFromComputer(_child(name));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Downloading ${name.split('\\').last}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _path.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        _path.removeLast();
        _reload();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_path.isEmpty ? 'Computer files' : _path.last),
          actions: [
            IconButton(onPressed: _reload, icon: const Icon(Icons.refresh)),
          ],
        ),
        body: FutureBuilder<ListResult>(
          future: _list,
          builder: (context, snapshot) {
            final result = snapshot.data;
            if (snapshot.connectionState != ConnectionState.done ||
                result == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (result.error.isNotEmpty || result.entries.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    result.error.isEmpty ? 'Empty folder.' : result.error,
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }
            return ListView.builder(
              itemCount: result.entries.length,
              itemBuilder: (context, i) {
                final entry = result.entries[i];
                return ListTile(
                  leading: Icon(
                    entry.isFolder ? Icons.folder : Icons.insert_drive_file,
                  ),
                  title: Text(entry.name.split('\\').last),
                  trailing: IconButton(
                    onPressed: () => _download(entry.name),
                    tooltip: 'Download',
                    icon: const Icon(Icons.download),
                  ),
                  onTap: entry.isFolder
                      ? () {
                          _path.add(entry.name);
                          _reload();
                        }
                      : () => _download(entry.name),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
