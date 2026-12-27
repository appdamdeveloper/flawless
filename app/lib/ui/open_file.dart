import 'dart:io';

/// Only these are opened on a click: a phone file must never run a program.
const _viewable = {
  'jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp', 'heic', //
  'mp3', 'm4a', 'wav', 'flac', 'ogg', 'aac', 'opus', 'amr', //
  'mp4', 'mkv', 'mov', 'avi', 'webm', '3gp', //
  'txt', 'log', 'csv', 'md', 'pdf', 'docx', 'xlsx', 'pptx',
};

/// Where files go that are downloaded only to be looked at.
Directory openFolder() => Directory(
  '${Directory.systemTemp.path}${Platform.pathSeparator}Flawless open',
);

bool canOpen(String name) =>
    _viewable.contains(name.split('.').last.toLowerCase());

/// Opens [path] with the program that Windows uses for its type.
Future<void> openWithWindows(String path) async {
  if (!canOpen(path)) return;
  try {
    await Process.start('explorer.exe', [path]);
  } on ProcessException {
    // Nothing to open it with.
  }
}

/// Removes the copies of the last run; a file that is still open stays.
void clearOpenFolder() {
  try {
    openFolder().deleteSync(recursive: true);
  } on FileSystemException {
    // Nothing there, or in use.
  }
}
