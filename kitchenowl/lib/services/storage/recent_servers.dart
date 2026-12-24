import 'dart:convert';

import 'package:kitchenowl/config.dart';
import 'package:kitchenowl/services/storage/storage.dart';

/// The own servers the app was connected to, newest first, stored on the device.
class RecentServers {
  static const String _key = 'recentServers';
  static const int maxEntries = 5;

  static String _normalize(String url) =>
      url.trim().replaceAll(RegExp(r'/+$'), '');

  static List<String> added(List<String> servers, String url) {
    final entry = _normalize(url);
    // the official server has its own fixed entry
    if (entry.isEmpty || entry == Config.defaultServer) return servers;

    return [entry, ...servers.where((s) => s != entry)]
        .take(maxEntries)
        .toList();
  }

  static Future<List<String>> load() async {
    final value = await PreferenceStorage.getInstance().read(key: _key);
    if (value == null) return [];

    try {
      return List<String>.from(jsonDecode(value));
    } on FormatException {
      return [];
    }
  }

  static Future<void> add(String url) async =>
      _save(added(await load(), url));

  static Future<void> remove(String url) async =>
      _save((await load()).where((s) => s != url).toList());

  static Future<void> _save(List<String> servers) =>
      PreferenceStorage.getInstance()
          .write(key: _key, value: jsonEncode(servers));
}
