import 'package:flawless/update/updater.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object> release(String tag, {String? url}) => {
      'tag_name': tag,
      'assets': [
        {
          'name': 'Flawless-Setup.exe',
          'browser_download_url': url ??
              'https://github.com/appdamdeveloper/flawless-releases/releases/'
                  'download/$tag/Flawless-Setup.exe',
          'digest': 'sha256:abc',
        },
      ],
    };

void main() {
  test('only a newer version from our repository is offered', () {
    expect(parseRelease(release('v1.0.7'), 6)?.sha256, 'abc');
    expect(parseRelease(release('v1.0.7'), 7), isNull);
    expect(
      parseRelease(release('v1.0.9', url: 'https://example.com/x.exe'), 1),
      isNull,
    );
    expect(parseRelease({'message': 'Not Found'}, 1), isNull);
  });
}
