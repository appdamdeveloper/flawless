import 'package:material_ui/material_ui.dart';

/// On the computer that was clicked: shows the number and asks to allow.
class AllowPairDialog extends StatefulWidget {
  const AllowPairDialog({
    super.key,
    required this.name,
    required this.number,
    required this.typed,
  });

  final String name;
  final String number;
  final Future<bool> typed;

  @override
  State<AllowPairDialog> createState() => _AllowPairDialogState();
}

class _AllowPairDialogState extends State<AllowPairDialog> {
  bool _typed = false;

  @override
  void initState() {
    super.initState();
    widget.typed.then((ok) {
      if (!mounted) return;
      if (ok) {
        setState(() => _typed = true);
      } else {
        // The other side cancelled or typed a wrong number.
        Navigator.of(context).pop(false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('${widget.name} wants to connect'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.number,
            style: Theme.of(context).textTheme.displayMedium,
          ),
          const SizedBox(height: 8),
          Text(
            _typed
                ? 'The number was typed. Allow this computer?'
                : 'Type this number on the other computer.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Reject'),
        ),
        FilledButton(
          onPressed: _typed ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Allow'),
        ),
      ],
    );
  }
}

/// On the computer that asks: returns the typed number, or null.
class TypeNumberDialog extends StatefulWidget {
  const TypeNumberDialog({super.key, required this.name});

  final String name;

  @override
  State<TypeNumberDialog> createState() => _TypeNumberDialogState();
}

class _TypeNumberDialogState extends State<TypeNumberDialog> {
  final _controller = TextEditingController();

  void _done() => Navigator.of(context).pop(_controller.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Pair with ${widget.name}'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 6,
        keyboardType: TextInputType.number,
        onSubmitted: (_) => _done(),
        decoration: const InputDecoration(
          labelText: 'Number shown on that computer',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _done, child: const Text('Pair')),
      ],
    );
  }
}
