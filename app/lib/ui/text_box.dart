import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../protocol/shared_text.dart';

/// The synchronized text box with its copy button. It fills its parent.
class TextBox extends StatefulWidget {
  const TextBox({super.key, required this.shared});

  final SharedText shared;

  @override
  State<TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<TextBox> {
  late final _controller = TextEditingController(text: widget.shared.text);

  @override
  void initState() {
    super.initState();
    widget.shared.onRemote = _showRemote;
  }

  /// Keeps the cursor next to the same letters when the text changes.
  void _showRemote() {
    final old = _controller.text;
    final next = widget.shared.text;
    var same = 0;
    while (same < min(old.length, next.length) && old[same] == next[same]) {
      same++;
    }
    var cursor = _controller.selection.baseOffset;
    if (cursor < 0) cursor = next.length;
    if (cursor > same) cursor += next.length - old.length;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: cursor.clamp(0, next.length),
      ),
    );
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _controller.text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  @override
  void dispose() {
    widget.shared.onRemote = null;
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            controller: _controller,
            onChanged: widget.shared.edit,
            expands: true,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            textAlignVertical: TextAlignVertical.top,
            inputFormatters: [
              LengthLimitingTextInputFormatter(SharedText.maxLength),
            ],
            decoration: const InputDecoration(
              hintText: 'Type or paste here…',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        if (defaultTargetPlatform == TargetPlatform.android)
          IconButton(
            tooltip: 'Copy',
            onPressed: _copy,
            iconSize: 18,
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy_outlined),
          )
        else ...[
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _copy,
            icon: const Icon(Icons.copy),
            label: const Text('Copy'),
          ),
        ],
      ],
    );
  }
}
