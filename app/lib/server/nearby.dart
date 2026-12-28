import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'desktop_server.dart';
import 'pairing.dart';

const _discoveryPort = 45455;

/// Another computer that runs Flawless on this network.
class Peer {
  Peer(this.id, this.name, this.address, this.pairPort);

  final String id;
  final String name;
  final String address;
  final int pairPort;
  DateTime seen = DateTime.now();
}

/// Says "I am here" to the network, and lists the others that say it.
class Nearby extends ChangeNotifier {
  Nearby({required this.name, required this.pairPort, this.listenOnly = false});

  /// The phone lists the others but does not announce itself.
  final bool listenOnly;

  final String name;
  final int pairPort;
  final _id = newToken();
  final _peers = <String, Peer>{};
  RawDatagramSocket? _listener;
  Timer? _timer;
  bool _stopped = false;

  List<Peer> get peers =>
      _peers.values.toList()..sort((a, b) => a.name.compareTo(b.name));

  Future<void> start() async {
    try {
      final listener = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _discoveryPort,
        reuseAddress: true,
      );
      if (_stopped) return listener.close();
      _listener = listener;
      listener.listen((event) {
        if (event == RawSocketEvent.read) _read(listener.receive());
      }, onError: (Object _) {});
    } on SocketException {
      // Others still see us; we just cannot list them.
    }
    if (_stopped) return;
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _tick());
    await _tick();
  }

  void _read(Datagram? datagram) {
    if (datagram == null) return;
    try {
      if (jsonDecode(utf8.decode(datagram.data))
          case {
            'flawless': 1,
            'id': final String id,
            'name': final String name,
            'port': final int port,
          }
          when id != _id && port > 0 && port < 65536) {
        final old = _peers[id];
        _peers[id] = Peer(id, name, datagram.address.address, port);
        if (old == null) notifyListeners();
      }
    } on FormatException {
      // Not ours.
    }
  }

  Future<void> _tick() async {
    final before = _peers.length;
    final limit = DateTime.now().subtract(const Duration(seconds: 7));
    _peers.removeWhere((_, peer) => peer.seen.isBefore(limit));
    if (before != _peers.length) notifyListeners();
    if (listenOnly) return;
    final data = utf8.encode(
      jsonEncode({'flawless': 1, 'id': _id, 'name': name, 'port': pairPort}),
    );
    // One socket per address: Windows sends a broadcast on one network only.
    for (final ip in await localIps()) {
      try {
        final sender = await RawDatagramSocket.bind(InternetAddress(ip), 0);
        sender.broadcastEnabled = true;
        final subnet = '${ip.substring(0, ip.lastIndexOf('.'))}.255';
        for (final to in ['255.255.255.255', subnet]) {
          sender.send(data, InternetAddress(to), _discoveryPort);
        }
        sender.close();
      } on SocketException {
        // This network is gone.
      }
    }
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _listener?.close();
  }
}
