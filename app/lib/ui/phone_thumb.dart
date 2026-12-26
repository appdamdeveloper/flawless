import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

const _types = {
  'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'heic', //
  'mp4', 'mkv', 'mov', 'webm', '3gp',
};

bool hasThumb(String name) =>
    _types.contains(name.split('.').last.toLowerCase());

/// The picture of one row. Shows an icon until it arrives.
class PhoneThumb extends StatefulWidget {
  const PhoneThumb({
    super.key,
    required this.path,
    required this.load,
    required this.cache,
  });

  final String path;
  final Future<Uint8List> Function(String path) load;
  final Map<String, Uint8List> cache;

  @override
  State<PhoneThumb> createState() => _PhoneThumbState();
}

class _PhoneThumbState extends State<PhoneThumb> {
  Timer? _delay;
  late Uint8List? _data = widget.cache[widget.path];

  @override
  void initState() {
    super.initState();
    if (_data != null) return;
    // Rows that fly past while scrolling do not ask the phone.
    _delay = Timer(const Duration(milliseconds: 200), () async {
      final data = await widget.load(widget.path);
      if (data.isEmpty) return;
      widget.cache[widget.path] = data;
      if (mounted) setState(() => _data = data);
    });
  }

  @override
  void dispose() {
    _delay?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return SizedBox.square(
      dimension: 48,
      child: data == null
          ? const Icon(Icons.insert_drive_file)
          : Image.memory(
              data,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => const Icon(Icons.insert_drive_file),
            ),
    );
  }
}
