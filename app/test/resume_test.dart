import 'dart:io';
import 'dart:typed_data';

import 'package:flawless/client/file_downloader.dart';
import 'package:flawless/client/file_sender.dart';
import 'package:flawless/client/mobile_client.dart';
import 'package:flawless/files/disk_file.dart';
import 'package:flawless/files/file_sink.dart';
import 'package:flawless/files/transfer_progress.dart';
import 'package:flawless/security/server_certificate.dart';
import 'package:flawless/server/desktop_server.dart';
import 'package:flawless/server/pairing.dart';
import 'package:flutter_test/flutter_test.dart';

class MemorySink implements FileSink {
  final bytes = BytesBuilder();
  int created = 0;

  @override
  Future<void> create(String name) async => created++;

  @override
  Future<void> write(Uint8List data) async => bytes.add(data);

  @override
  Future<String> finish() async => 'f';

  @override
  Future<void> discard() async {}
}

/// Forwards to the server and, once, cuts every connection after [limit]
/// bytes in total.
Future<ServerSocket> cuttingProxy(int port, int limit) async {
  final proxy = await ServerSocket.bind('127.0.0.1', 0);
  final open = <Socket>[];
  var total = 0;
  var cut = false;
  proxy.listen((client) async {
    final server = await Socket.connect('127.0.0.1', port);
    open.addAll([client, server]);

    void forward(Socket from, Socket to) {
      void close() {
        from.destroy();
        to.destroy();
      }

      from.done.then((_) {}, onError: (Object _) {});
      from.listen(
        (data) {
          total += data.length;
          if (!cut && total > limit) {
            cut = true;
            for (final socket in open) {
              socket.destroy();
            }
            return;
          }
          to.add(data);
        },
        onError: (Object _) => close(),
        onDone: close,
      );
    }

    forward(client, server);
    forward(server, client);
  });
  return proxy;
}

void main() {
  final certificate = ServerCertificate.generate();
  final data = Uint8List.fromList(
    List.generate(12 * 1024 * 1024 + 11, (i) => i % 251),
  );
  late Directory folder;
  late DesktopServer server;
  late ServerSocket proxy;
  late int port;

  PairingInfo info(int port) => PairingInfo(
    ips: const ['127.0.0.1'],
    port: port,
    token: 'secret',
    fingerprint: certificate.fingerprint,
  );

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('flawless');
    server = DesktopServer(
      token: 'secret',
      deviceName: 'pc',
      certificate: certificate,
      receiveFolder: Directory('${folder.path}/in'),
    );
    port = await server.start(port: 0);
    proxy = await cuttingProxy(port, 6 * 1024 * 1024 + 500);
  });

  tearDown(() async {
    await proxy.close();
    await server.stop();
    await folder.delete(recursive: true);
  });

  test('continues an upload after the link drops', () async {
    final source = File('${folder.path}/a.bin')..writeAsBytesSync(data);
    final states = <TransferProgress>[];
    await FileSender(
      info(proxy.port),
      ip: '127.0.0.1',
      deviceName: 'phone',
      retryDelay: const Duration(milliseconds: 100),
    ).send(await DiskFile.open(source.path), states.add);

    expect(states.any((p) => p.waiting), isTrue);
    expect(states.last.done, isTrue);
    expect(File('${folder.path}/in/a.bin').readAsBytesSync(), data);
    expect(Directory('${folder.path}/in').listSync(), hasLength(1));
  });

  test('continues a download after the link drops', () async {
    final source = File('${folder.path}/b.bin')..writeAsBytesSync(data);
    final sink = MemorySink();
    final states = <TransferProgress>[];
    late Future<void> download;
    final connection = await MobileConnection.connect(
      info(port),
      deviceName: 'phone',
      onFile: (id) {
        download = FileDownloader(
          info(proxy.port),
          ip: '127.0.0.1',
          deviceName: 'phone',
          retryDelay: const Duration(milliseconds: 100),
        ).receive(id, sink, states.add);
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(await server.sendFile(await DiskFile.open(source.path)), isTrue);
    await download;

    expect(states.any((p) => p.waiting), isTrue);
    expect(states.last.done, isTrue);
    expect(sink.created, 1);
    expect(sink.bytes.takeBytes(), data);
    connection.close();
  });
}
