import 'dart:async';
import 'dart:io';

import '../files/file_source.dart';
import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../protocol/shared_text.dart';
import '../security/server_certificate.dart';
import 'file_receiver.dart';
import 'outgoing_file.dart';

class DesktopServer {
  DesktopServer({
    required this.token,
    required this.deviceName,
    required this.certificate,
    this.onClientsChanged,
    this.idleTimeout = const Duration(seconds: 8),
    this.onTransfer,
    this.onOutgoing,
    Directory? receiveFolder,
  }) : receiveFolder = receiveFolder ?? defaultReceiveFolder() {
    text.send = _broadcast;
  }

  final text = SharedText();

  /// Used for the next incoming file.
  Directory receiveFolder;
  final void Function(TransferProgress progress)? onTransfer;

  /// Progress of the file that goes to the phone.
  final void Function(TransferProgress progress)? onOutgoing;

  OutgoingFile? _outgoing;
  int _fileId = 0;

  static const int defaultPort = 45454;

  final String token;
  final String deviceName;
  final ServerCertificate certificate;
  final void Function(List<String> names)? onClientsChanged;

  /// A control connection that is silent this long is dead.
  final Duration idleTimeout;

  SecureServerSocket? _server;
  /// Every open connection, with the function that closes it.
  final _drops = <Socket, void Function()>{};
  final _clients = <Socket, String>{};
  bool _stopped = false;

  /// Returns the port that is really used.
  Future<int> start({int port = defaultPort}) async {
    final context = certificate.context();
    SecureServerSocket server;
    try {
      server = await SecureServerSocket.bind(
        InternetAddress.anyIPv4,
        port,
        context,
      );
    } on SocketException {
      // The port is busy: let the system choose one.
      server = await SecureServerSocket.bind(
        InternetAddress.anyIPv4,
        0,
        context,
      );
    }
    _server = server;
    // A failed TLS handshake arrives here as an error; keep listening.
    server.listen(_handle, onError: (Object _) {});
    return server.port;
  }

  /// Offers [source] to the first connected phone, one file at a time.
  /// Completes when the transfer ends. Returns true if the phone saved it.
  Future<bool> sendFile(
    FileSource source, {
    Duration wait = const Duration(seconds: 15),
  }) async {
    if (_outgoing != null || _clients.isEmpty || _stopped) {
      await source.close();
      return false;
    }
    var saved = false;
    final file = _outgoing = OutgoingFile(
      source,
      onProgress: (progress) {
        saved = progress.done;
        if (!_stopped) onOutgoing?.call(progress);
      },
    );
    _clients.keys.first.add(FileReady(++_fileId).toFrame().encode());
    final timer = Timer(wait, () {
      if (!file.started) file.stop('The phone did not respond.');
    });
    await file.done;
    timer.cancel();
    _outgoing = null;
    return saved;
  }

  void cancelSend() => _outgoing?.stop('Cancelled.');

  Future<void> stop() async {
    _stopped = true;
    await _outgoing?.stop('Cancelled.');
    await _server?.close();
    for (final drop in _drops.values.toList()) {
      drop();
    }
  }

  void _handle(Socket socket) {
    final decoder = FrameDecoder();
    var greeted = false;
    var closing = false;
    var isControl = false;
    Timer? idle;
    FileReceiver? receiver;
    OutgoingFile? sending;
    late final StreamSubscription<List<int>> subscription;
    final helloTimeout = Timer(const Duration(seconds: 10), socket.destroy);

    void drop() {
      helloTimeout.cancel();
      idle?.cancel();
      receiver?.abort();
      sending?.stop('The connection was lost.');
      _drops.remove(socket);
      socket.destroy();
      if (_clients.remove(socket) != null) _notify();
    }

    _drops[socket] = drop;

    void watch([Duration? timeout]) {
      idle?.cancel();
      idle = Timer(timeout ?? idleTimeout, drop);
    }

    void send(Message message) => socket.add(message.toFrame().encode());

    void reject(String reason) {
      closing = true;
      send(Reject(reason));
      socket.flush().then((_) => drop(), onError: (_) => drop());
    }

    // A file transfer can pause longer than the control channel.
    const fileTimeout = Duration(seconds: 30);

    Future<void> receive(List<Message> messages) async {
      idle?.cancel();
      for (final message in messages) {
        final result = await receiver!.add(message);
        if (result != null && _drops.containsKey(socket)) {
          // The phone closes the connection after it reads this.
          closing = true;
          send(result);
          break;
        }
      }
      if (_drops.containsKey(socket)) watch(fileTimeout);
    }

    socket.done.then((_) {}, onError: (_) => drop());
    subscription = socket.listen(
      (chunk) {
        if (closing) return;
        if (isControl) watch();
        final fileMessages = <Message>[];
        try {
          for (final frame in decoder.add(chunk)) {
            final message = Message.fromFrame(frame);
            if (!greeted) {
              if (message is! Hello) return drop();
              if (message.version != protocolVersion) {
                return reject('version');
              }
              if (message.token != token) return reject('token');
              greeted = true;
              helloTimeout.cancel();
              send(Welcome(deviceName));
              if (message.channel == ChannelKind.control) {
                isControl = true;
                watch();
                _clients[socket] = message.deviceName;
                _notify();
                if (text.isUsed) send(text.update);
              } else if (message.channel == ChannelKind.files) {
                receiver = FileReceiver(receiveFolder, onProgress: _transfer);
                watch(fileTimeout);
              }
            } else if (sending != null) {
              if (message is! FileResult) return drop();
              sending!.answer(message.ok);
            } else if (message is FileRequest && receiver != null) {
              // This files connection is for a download, not an upload.
              final file = _outgoing;
              if (file == null || file.started || message.id != _fileId) {
                return drop();
              }
              receiver = null;
              sending = file;
              // The transfer has its own time limits.
              idle?.cancel();
              file.send(socket).whenComplete(drop);
            } else if (receiver != null) {
              fileMessages.add(message);
            } else if (message is Ping) {
              send(Pong(message.id));
            } else if (message is TextUpdate && isControl) {
              if (text.accept(message, winsTie: false)) {
                _broadcast(message, except: socket);
              }
            }
          }
          // Stop reading until the disk is ready, to limit memory use.
          if (fileMessages.isNotEmpty) {
            subscription.pause(
              receive(fileMessages).onError<ProtocolException>((_, _) {
                drop();
              }),
            );
          }
        } on ProtocolException {
          drop();
        }
      },
      onError: (_) => drop(),
      onDone: drop,
    );
  }

  void _broadcast(Message message, {Socket? except}) {
    final bytes = message.toFrame().encode();
    for (final socket in _clients.keys) {
      if (socket != except) socket.add(bytes);
    }
  }

  void _transfer(TransferProgress progress) {
    if (!_stopped) onTransfer?.call(progress);
  }

  void _notify() {
    if (!_stopped) onClientsChanged?.call(_clients.values.toList());
  }
}

Future<List<String>> localIps() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  return [
    for (final i in interfaces)
      for (final a in i.addresses)
        if (!a.isLinkLocal && !a.isLoopback) a.address,
  ];
}
