import 'package:flutter_test/flutter_test.dart';

import 'package:kitchenlink_mobile/api/api_client.dart';
import 'package:kitchenlink_mobile/demo/demo_server.dart';

/// Settings → Admin approval, answered by the demo server like the website's.
void main() {
  test('admin approval: off by default, turned on and off again, refuses anything but on or off', () async {
    final demo = DemoServer();
    const token = 'demo-token-admin';
    final first = await demo.handle('GET', '/admin/settings/approvals', null, token) as Map;
    expect(first['required'], false);
    final on = await demo.handle('PUT', '/admin/settings/approvals', {'required': true}, token) as Map;
    expect(on['required'], true);
    expect((await demo.handle('GET', '/admin/settings/approvals', null, token) as Map)['required'], true);
    final off = await demo.handle('PUT', '/admin/settings/approvals', {'required': false}, token) as Map;
    expect(off['required'], false);
    expect(off['released'], isA<Map>());
    expect(() => demo.handle('PUT', '/admin/settings/approvals', {'required': 'yes'}, token), throwsA(isA<ApiException>()));
  });
}
