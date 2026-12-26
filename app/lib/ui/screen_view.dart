import 'package:material_ui/material_ui.dart';

import '../protocol/messages.dart';
import '../server/screen_monitor.dart';
import 'screen_input.dart';
import 'screen_player.dart';

/// The phone's screen, on the computer.
class ScreenView extends StatefulWidget {
  const ScreenView({
    super.key,
    required this.player,
    required this.stats,
    required this.onStop,
    required this.onInput,
  });

  final ScreenPlayer player;
  final ScreenStats stats;
  final VoidCallback onStop;
  final void Function(RemoteInput input) onInput;

  @override
  State<ScreenView> createState() => _ScreenViewState();
}

class _ScreenViewState extends State<ScreenView> {
  double _milliseconds = 0;
  String _error = '';

  // New stats arrive every second.
  @override
  void didUpdateWidget(ScreenView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stats != widget.stats) _refresh();
  }

  Future<void> _refresh() async {
    final (milliseconds, error) = await widget.player.status();
    if (!mounted) return;
    setState(() {
      _milliseconds = milliseconds;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                aspectRatio: stats.width / stats.height,
                child: ValueListenableBuilder<int?>(
                  valueListenable: widget.player.textureId,
                  builder: (context, id, _) => id == null
                      ? const Center(child: CircularProgressIndicator())
                      : ScreenInput(
                          onInput: widget.onInput,
                          child: Texture(textureId: id),
                        ),
                ),
              ),
            ),
          ),
          if (_error.isNotEmpty) Text(_error),
          Text(
            '${stats.width}×${stats.height} · ${stats.fps} fps · '
            '${stats.mbps.toStringAsFixed(1)} Mbps · '
            'PC ${_milliseconds.toStringAsFixed(0)} ms',
            textAlign: TextAlign.center,
          ),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => widget.onInput(const RemoteInput('back')),
                icon: const Icon(Icons.arrow_back),
              ),
              IconButton(
                tooltip: 'Home',
                onPressed: () => widget.onInput(const RemoteInput('home')),
                icon: const Icon(Icons.circle_outlined),
              ),
              IconButton(
                tooltip: 'Recent apps',
                onPressed: () => widget.onInput(const RemoteInput('recents')),
                icon: const Icon(Icons.crop_square),
              ),
              TextButton(
                onPressed: widget.onStop,
                child: const Text('Stop screen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
