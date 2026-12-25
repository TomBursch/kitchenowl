import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenowl/config.dart';
import 'package:kitchenowl/services/storage/recent_servers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('RecentServers.added', () {
    test('puts the newest server first without duplicates', () {
      expect(
        RecentServers.added(['https://a', 'https://b'], 'https://b/'),
        ['https://b', 'https://a'],
      );
    });

    test('keeps at most five entries', () {
      var servers = <String>[];
      for (var i = 0; i < 8; i++) {
        servers = RecentServers.added(servers, 'https://$i');
      }
      expect(servers, [
        'https://7',
        'https://6',
        'https://5',
        'https://4',
        'https://3',
      ]);
    });

    test('ignores the official server and empty input', () {
      expect(RecentServers.added([], Config.defaultServer), isEmpty);
      expect(RecentServers.added([], ' '), isEmpty);
    });
  });

  test('stores and removes servers on the device', () async {
    SharedPreferences.setMockInitialValues({});
    await RecentServers.add('https://a');
    await RecentServers.add('https://b');
    expect(await RecentServers.load(), ['https://b', 'https://a']);

    await RecentServers.remove('https://b');
    expect(await RecentServers.load(), ['https://a']);
  });
}
