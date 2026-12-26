import 'package:material_ui/material_ui.dart';

import '../server/computer_code.dart';
import 'theme.dart';
import '../server/pairing.dart';

/// Where the user types the address and the code of the other computer.
class ConnectForm extends StatefulWidget {
  const ConnectForm({super.key, required this.onConnect, this.error});

  final void Function(PairingInfo info) onConnect;

  /// Why the last attempt failed.
  final String? error;

  @override
  State<ConnectForm> createState() => _ConnectFormState();
}

class _ConnectFormState extends State<ConnectForm> {
  final _address = TextEditingController();
  final _code = TextEditingController();
  bool _invalid = false;

  void _submit() {
    final info = computerPairing(_address.text, _code.text);
    setState(() => _invalid = info == null);
    if (info != null) widget.onConnect(info);
  }

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = _invalid
        ? 'Check the IP address and the 20-character code.'
        : widget.error;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: 460,
          child: Panel(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Type the IP and the computer code shown on the other computer.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _address,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'IP address (add :port if it is not 45454)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _code,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Computer code',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _submit, child: const Text('Connect')),
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error, style: const TextStyle(color: Colors.red)),
              ],
            ],
          )),
        ),
      ),
    );
  }
}
