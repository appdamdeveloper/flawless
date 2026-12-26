import 'dart:io';

import 'package:flutter/services.dart';

import '../protocol/messages.dart';

const _channel = MethodChannel('flawless/access');
const _maxEntries = 5000;

Future<bool> hasFileAccess() async =>
    await _channel.invokeMethod<bool>('has') ?? false;

Future<void> askFileAccess() => _channel.invokeMethod<void>('ask');

/// Folders first, then files, both by name. Hidden ones are left out.
Future<ListResult> listPhoneFolder(
  ListRequest request, {
  String root = '/storage/emulated/0',
  Future<bool> Function() allowed = hasFileAccess,
}) async {
  ListResult fail(String why) => ListResult(request.id, const [], why);
  final parts = request.path.split('/').where((p) => p.isNotEmpty).toList();
  if (parts.contains('..')) return fail('Bad path.');
  try {
    if (!await allowed()) {
      return fail('Tap "Allow file access" on the phone, then try again.');
    }
    final entries = <PhoneEntry>[];
    final folder = Directory([root, ...parts].join('/'));
    await for (final item in folder.list(followLinks: false)) {
      final name = item.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (name.startsWith('.')) continue;
      final stat = await item.stat();
      final isFolder = stat.type == FileSystemEntityType.directory;
      entries.add(
        PhoneEntry(name, isFolder: isFolder, size: isFolder ? 0 : stat.size),
      );
      if (entries.length == _maxEntries) break;
    }
    entries.sort((a, b) {
      if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return ListResult(request.id, entries);
  } on FileSystemException {
    return fail('Cannot open this folder.');
  } on PlatformException {
    return fail('The phone could not check the permission.');
  }
}
