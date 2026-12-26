import 'package:flawless/server/pairing.dart';
import 'package:flawless/ui/pairing_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the pairing details', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PairingView(
              info: PairingInfo(
                ips: ['192.168.137.1'],
                port: 45454,
                token: 'abc',
                fingerprint: 'ab' * 32,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Port: 45454'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
