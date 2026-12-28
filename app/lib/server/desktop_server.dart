import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../files/file_source.dart';
import '../files/resume.dart';
import '../files/transfer_progress.dart';
import '../protocol/frame_codec.dart';
import '../protocol/messages.dart';
import '../protocol/shared_text.dart';
import '../security/server_certificate.dart';
import 'computer_files.dart';
import 'file_receiver.dart';
import 'lane_room.dart';
import 'outgoing_file.dart';
import 'screen_monitor.dart';
import 'thumb_requests.dart';
import 'uploads.dart';

class DesktopServer {
  DesktopServer({
    required this.token,
    required this.deviceName,
    required this.certificate,
    this.onClientsChanged,
    this.idleTimeout = const Duration(seconds: 8),
    this.onTransfer,
    this.onOutgoing,
    this.onScreen,
    this.onFrame,
    Directory? receiveFolder,
    this.resumeWindow = defaultResumeWindow,
  }) : receiveFolder = receiveFolder ?? defaultReceiveFolder() {
    text.send = _broadcast;
  }

  final text = SharedText();

  /// This computer's folders, for the first connected phone.
  final files = ComputerFiles();

  /// This computer's screen, for the first connected phone.
  final screen = ComputerScreen();

  /// The phone's screen; null when sharing ends.
  final void Function(ScreenStats? stats)? onScreen;
  /// Every picture of the screen, starting with a key frame.
  final void Function(VideoFrame frame)? onFrame;
  late final _screen = ScreenMonitor((stats) {
    if (!_stopped) onScreen?.call(stats);
  });
  Socket? _video;

  /// Goes to the phone whose screen is shown.
  void sendInput(RemoteInput input) {
    final video = _video;
    if (video == null) return;
    final bytes = input.toFrame().encode();
    try {
      final address = video.remoteAddress;
      for (final client in _clients.keys) {
        if (client.remoteAddress == address) return client.add(bytes);
      }
    } on SocketException {
      // It is closing.
    }
  }

  /// Asks the first connected phone to share its screen. The user decides.
  void requestScreen() {
    if (_clients.isEmpty) return;
    _clients.keys.first.add(const RemoteInput('share').toFrame().encode());
  }

  /// Ends the screen sharing from this side.
  void stopScreen() {
    final video = _video;
    if (video != null) _drops[video]?.call();
  }

  /// How long an interrupted transfer waits for the phone.
  final Duration resumeWindow;
  late final _uploads = Uploads(resumeWindow);
  final _room = LaneRoom();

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
      resumeWindow: resumeWindow,
      onProgress: (progress) {
        saved = progress.done;
        if (!_stopped) onOutgoing?.call(progress);
      },
    );
    _clients.keys.first.add(FileReady(++_fileId).toFrame().encode());
    final timer = Timer(wait, () {
      if (!file.started) file.stop('The other device did not respond.');
    });
    await file.done;
    timer.cancel();
    _outgoing = null;
    return saved;
  }

  final _lists = <int, Completer<ListResult>>{};
  int _listId = 0;

  /// Asks the first connected phone what is in [path].
  Future<ListResult> listPhone(String path) {
    final id = ++_listId;
    if (_clients.isEmpty || _stopped) {
      return Future.value(ListResult(id, const [], 'No device is connected.'));
    }
    final answer = _lists[id] = Completer<ListResult>();
    _clients.keys.first.add(ListRequest(id, path).toFrame().encode());
    return answer.future
        .timeout(
          const Duration(seconds: 15),
          onTimeout: () =>
              ListResult(id, const [], 'The other device did not respond.'),
        )
        .whenComplete(() => _lists.remove(id));
  }

  final _thumbs = ThumbRequests();
  final _pullFolders = <int, Directory>{};
  int _pullId = 0;

  /// A small JPEG of a phone file; empty when there is none.
  Future<Uint8List> phoneThumb(String path) {
    if (_clients.isEmpty || _stopped) return Future.value(Uint8List(0));
    return _thumbs.ask(_clients.keys.first, path);
  }

  /// Asks the phone to upload [path]; it arrives like any sent file.
  /// It is saved in [into], or in the receive folder.
  bool pullFromPhone(String path, {Directory? into}) {
    if (_clients.isEmpty || _stopped) return false;
    final id = ++_pullId;
    if (into != null) _pullFolders[id] = into;
    _clients.keys.first.add(PullRequest(path, id).toFrame().encode());
    return true;
  }

  void cancelSend() => _outgoing?.stop('Cancelled.');

  Future<void> stop() async {
    _stopped = true;
    await _outgoing?.stop('Cancelled.');
    await _server?.close();
    for (final drop in _drops.values.toList()) {
      drop();
    }
    await _uploads.close();
    _screen.stop();
  }

  /// Small messages (mouse, requests for pictures) must not wait.
  static void _noDelay(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } on SocketException {
      // Already closed.
    }
  }

  void _handle(Socket socket) {
    _noDelay(socket);
    final decoder = FrameDecoder();
    var greeted = false;
    var closing = false;
    var isControl = false;
    Timer? idle;
    FileReceiver? receiver;
    OutgoingFile? sending;
    String? uploadId;

    /// Set on an extra connection of an upload.
    String? laneOf;
    var downloadLane = false;
    late final StreamSubscription<List<int>> subscription;
    final helloTimeout = Timer(const Duration(seconds: 10), socket.destroy);

    void drop() {
      helloTimeout.cancel();
      idle?.cancel();
      final id = uploadId;
      if (id == null || _stopped) {
        receiver?.abort();
      } else {
        _uploads.lost(id, socket);
      }
      sending?.lost(socket);
      if (downloadLane) _room.leave(socket);
      _drops.remove(socket);
      socket.destroy();
      if (_video == socket) {
        _video = null;
        _screen.stop();
      }
      if (_clients.remove(socket) != null) {
        // No phone is left, so its video connection is dead too.
        if (_clients.isEmpty) stopScreen();
        _notify();
      }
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
        // Null after a newer connection took over this upload.
        final current = receiver;
        if (current == null) break;
        final result = await current.add(message);
        if (!_drops.containsKey(socket)) break;
        if (result != null || (message is FileOffer && current.finished)) {
          // The phone closes the connection after it reads this.
          closing = true;
          send(result ?? FileResult(current.saved));
          break;
        }
        if (message is FileOffer) send(FileResume(current.bytes));
      }
      if (_drops.containsKey(socket)) watch(fileTimeout);
    }

    Future<void> feed(String id, List<FileChunk> chunks) async {
      idle?.cancel();
      for (final chunk in chunks) {
        await _uploads.add(id, chunk);
      }
      if (_drops.containsKey(socket)) watch(fileTimeout);
    }

    socket.done.then((_) {}, onError: (_) => drop());
    subscription = socket.listen(
      (chunk) {
        if (closing) return;
        if (isControl) watch();
        final fileMessages = <Message>[];
        final laneChunks = <FileChunk>[];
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
                receiver = FileReceiver(
                  receiveFolder,
                  onProgress: _transfer,
                  folderFor: (pull) => _pullFolders[pull],
                );
                watch(fileTimeout);
              } else {
                // A newer connection replaces a half-dead one.
                stopScreen();
                _video = socket;
              }
            } else if (_video == socket) {
              if (message is! VideoFrame) return drop();
              if (_screen.add(message)) onFrame?.call(message);
            } else if (downloadLane) {
              return drop();
            } else if (laneOf != null) {
              if (message is! FileChunk) return drop();
              laneChunks.add(message);
            } else if (sending != null) {
              final file = sending!;
              if (message is FileGo) {
                _room
                    .take(message.key, message.count)
                    .then((lanes) => file.go(socket, lanes));
              } else if (message is FileResult) {
                file.answer(message.ok);
                return drop();
              } else {
                return drop();
              }
            } else if (message is FileJoin && receiver != null) {
              receiver = null;
              if (_uploads.has(message.key)) {
                laneOf = message.key;
              } else {
                downloadLane = true;
                // The transfer closes it.
                idle?.cancel();
                _room.join(message.key, socket);
              }
            } else if (message is FileRequest && receiver != null) {
              // This files connection is for a download, not an upload.
              final file = _outgoing;
              if (file == null ||
                  file.finished ||
                  message.id != _fileId ||
                  message.offset > file.source.size) {
                return reject('gone');
              }
              receiver = null;
              sending = file;
              // The transfer has its own time limits.
              idle?.cancel();
              file.send(socket, message.offset).then((_) {
                // Now the phone has to answer in time.
                if (_drops.containsKey(socket)) watch(fileTimeout);
              });
            } else if (receiver != null) {
              if (message is FileOffer &&
                  uploadId == null &&
                  message.id.isNotEmpty) {
                uploadId = message.id;
                receiver = _uploads.claim(
                  message.id,
                  receiver!,
                  owner: socket,
                  release: () {
                    receiver = null;
                    drop();
                  },
                  reply: (result) {
                    if (!_drops.containsKey(socket)) return;
                    closing = true;
                    send(result);
                  },
                );
              }
              fileMessages.add(message);
            } else if (message is Ping) {
              send(Pong(message.id));
            } else if (message is ListResult && isControl) {
              final answer = _lists[message.id];
              if (answer != null && !answer.isCompleted) {
                answer.complete(message);
              }
            } else if (message is ListRequest && isControl) {
              // Pulled files go to the first device, so only it may ask.
              if (_clients.keys.first == socket) {
                files.list(message).then((result) {
                  if (_drops.containsKey(socket)) send(result);
                });
              } else {
                send(ListResult(message.id, const [], 'Another device is first.'));
              }
            } else if (message is PullRequest && isControl) {
              if (_clients.keys.first == socket) files.pull(message.path);
            } else if (message is ThumbRequest &&
                isControl &&
                (message.path == 'screen' || message.path == 'screenkey')) {
              // Not while the phone's screen is shown here.
              final first = _clients.keys.first == socket && _video == null;
              (first
                      ? screen.shot(key: message.path == 'screenkey')
                      : Future.value(Uint8List(0)))
                  .then((picture) {
                if (_drops.containsKey(socket)) {
                  send(ThumbResult(message.id, picture));
                }
              });
            } else if (message is RemoteInput && isControl) {
              if (_clients.keys.first == socket) screen.input(message);
            } else if (message is ThumbResult && isControl) {
              _thumbs.answer(message);
            } else if (message is TextUpdate && isControl) {
              if (text.accept(message, winsTie: false)) {
                _broadcast(message, except: socket);
              }
            }
          }
          // Stop reading until the disk is ready, to limit memory use.
          if (laneChunks.isNotEmpty) {
            subscription.pause(
              feed(laneOf!, laneChunks).onError<ProtocolException>((_, _) {
                drop();
              }),
            );
          }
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
