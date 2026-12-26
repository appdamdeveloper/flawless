import 'dart:io';
import 'dart:typed_data';

import 'package:flawless/client/file_downloader.dart';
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
  String name = '';
  bool discarded = false;

  @override
  Future<void> create(String name) async => this.name = name;

  @override
  Future<void> write(Uint8List data) async => bytes.add(data);

  @override
  Future<String> finish() async => name;

  @override
  Future<void> discard() async => discarded = true;
}

void main() {
  final certificate = ServerCertificate.generate();

  test('sends a file from the computer to the phone', () async {
    final folder = await Directory.systemTemp.createTemp('flawless');
    final data = Uint8List.fromList(
      List.generate(3 * 1024 * 1024 + 7, (i) => i % 251),
    );
    final file = File('${folder.path}/video.mp4');
    await file.writeAsBytes(data);

    TransferProgress? sent;
    final server = DesktopServer(
      token: 'secret',
      deviceName: 'pc',
      certificate: certificate,
      receiveFolder: folder,
      onOutgoing: (p) => sent = p,
    );
    final info = PairingInfo(
      ips: ['127.0.0.1'],
      port: await server.start(port: 0),
      token: 'secret',
      fingerprint: certificate.fingerprint,
    );

    final sink = MemorySink();
    TransferProgress? received;
    late Future<void> download;
    final connection = await MobileConnection.connect(
      info,
      deviceName: 'phone',
      onFile: (id) {
        download = FileDownloader(info, ip: '127.0.0.1', deviceName: 'phone')
            .receive(id, sink, (p) => received = p);
      },
    );
    // Wait until the server lists the phone.
    await Future<void>.delayed(const Duration(milliseconds: 200));

    await server.sendFile(await DiskFile.open(file.path));
    await download;

    expect(sent?.done, isTrue);
    expect(received?.done, isTrue);
    expect(sink.name, 'video.mp4');
    expect(sink.bytes.takeBytes(), data);
    expect(sink.discarded, isFalse);

    connection.close();
    await server.stop();
    await folder.delete(recursive: true);
  });
}
