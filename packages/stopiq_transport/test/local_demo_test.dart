import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:stopiq_transport/src/integration/local_demo.dart';
import 'package:stopiq_transport/src/maps/local_route_diagram.dart';

void main() {
  test('demo HTTP host must be exactly configured and private', () {
    expect(localDemoHost('10.0.2.2', '10.0.2.2'), isTrue);
    expect(localDemoHost('192.168.1.5', '192.168.1.5'), isTrue);
    expect(localDemoHost('172.31.1.2', '172.31.1.2'), isTrue);
    for (final host in [
      '8.8.8.8',
      '192.168.1.999',
      '172.32.1.1',
      'example.com',
    ]) {
      expect(localDemoHost(host, host), isFalse);
    }
    expect(localDemoHost('192.168.1.5', '192.168.1.6'), isFalse);
  });
  testWidgets(
    'local route diagram renders real coordinates without a platform map',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(
            width: 400,
            height: 300,
            child: LocalRouteDiagram(
              path: [LatLng(13, 77), LatLng(13.1, 77.1)],
              stops: [LatLng(13.1, 77.1)],
              bus: LatLng(13.05, 77.05),
            ),
          ),
        ),
      );
      expect(find.text('LOCAL DEMO · Route diagram'), findsOneWidget);
      expect(find.byType(GoogleMap), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
