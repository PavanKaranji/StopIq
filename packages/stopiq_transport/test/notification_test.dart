import 'package:flutter_test/flutter_test.dart';
import 'package:stopiq_transport/src/notifications/notification_client.dart';

void main() {
  test('notification identifiers replace the same event across isolates', () {
    expect(notificationId('event_1'), notificationId('event_1'));
    expect(notificationId('event_1'), isNot(notificationId('event_2')));
    expect(notificationId('group_trip'), isNot(notificationId('trip')));
    expect(notificationId('event_1'), inInclusiveRange(0, 0x7fffffff));
  });
}
