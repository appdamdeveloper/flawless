import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Set by the release build; 0 (a test build) never updates.
const appBuild = int.fromEnvironment('APP_BUILD');

const _repo = 'appdamdeveloper/flawless-releases';
const _downloads = 'https://github.com/$_repo/releases/download/';

class Update {
  const Update(this.build, this.url, this.sha256);

  final int build;
  final Uri url;
  final String sha256;
}

/// The newer installer in GitHub's "latest release" answer, or null.
Update? parseRelease(Object? json, int current) {
  if (json case {'tag_name': String tag, 'assets': List<dynamic> assets}) {
    final build = int.tryParse(tag.split('.').last) ?? 0;
    if (build <= current) return null;
    for (final asset in assets) {
      if (asset case {
        'name': 'Flawless-Setup.exe',
        'browser_download_url': String url,
        'digest': String digest,
      } when url.startsWith(_downloads) && digest.startsWith('sha256:')) {
        return Update(build, Uri.parse(url), digest.substring(7));
      }
    }
  }
  return null;
}

Future<HttpClientResponse> _get(HttpClient client, Uri url) async {
  final request = await client.getUrl(url);
  request.headers.set(HttpHeaders.userAgentHeader, 'Flawless');
  final response = await request.close();
  if (response.statusCode != 200) {
    throw HttpException('status ${response.statusCode}', uri: url);
  }
  return response;
}

/// Null when there is nothing newer, or no internet.
Future<Update?> checkForUpdate() async {
  if (appBuild == 0 || !Platform.isWindows) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final response = await _get(
      client,
      Uri.parse('https://api.github.com/repos/$_repo/releases/latest'),
    );
    final body = await utf8.decodeStream(response);
    return parseRelease(jsonDecode(body), appBuild);
  } on IOException {
    return null;
  } on FormatException {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Downloads the installer and deletes it if it is not the published one.
Future<File> download(Update update) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  final folder = await Directory.systemTemp.createTemp('flawless-update');
  final file = File('${folder.path}${Platform.pathSeparator}Flawless-Setup.exe');
  try {
    final response = await _get(client, update.url);
    await response.timeout(const Duration(seconds: 30)).pipe(file.openWrite());
    final digest = await sha256.bind(file.openRead()).first;
    if (digest.toString() != update.sha256) {
      throw const HttpException('The downloaded file is damaged.');
    }
    return file;
  } on Exception {
    await folder.delete(recursive: true);
    rethrow;
  } finally {
    client.close(force: true);
  }
}

/// Starts the installer and closes the app, so its files can be replaced.
Future<void> install(File installer) async {
  await Process.start(
    installer.path,
    ['/SILENT', '/CLOSEAPPLICATIONS'],
    mode: ProcessStartMode.detached,
  );
  exit(0);
}
