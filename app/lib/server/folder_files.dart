import 'dart:io';

/// A file to send, with the name that the other side saves it as.
class LocalFile {
  const LocalFile(this.path, this.name);

  final String path;

  /// Uses "/" between folders, and starts at the chosen folder.
  final String name;
}

/// [path] itself if it is a file, or every file inside it if it is a folder.
/// Links are skipped, so a folder cannot lead back to itself.
Future<List<LocalFile>> listFiles(
  String path, {
  void Function(String folder)? onSkipped,
}) async {
  if (!await FileSystemEntity.isDirectory(path)) {
    return [LocalFile(path, _leaf(path))];
  }
  final files = <LocalFile>[];

  Future<void> walk(Directory folder, String prefix) async {
    try {
      final items = await folder.list(followLinks: false).toList();
      items.sort((a, b) => a.path.compareTo(b.path));
      for (final item in items) {
        final name = '$prefix/${_leaf(item.path)}';
        if (item is Directory) {
          await walk(item, name);
        } else if (item is File) {
          files.add(LocalFile(item.path, name));
        }
      }
    } on FileSystemException {
      onSkipped?.call(folder.path);
    }
  }

  await walk(Directory(path), _leaf(path));
  return files;
}

String _leaf(String path) =>
    path.split(RegExp(r'[/\\]')).lastWhere((part) => part.isNotEmpty);
