import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'screens/table_menu_screen.dart' show tableTokenFromQr;
import 'screens/taxi_shared_screen.dart' show sharedRideTokenFromUrl;

/// Website links opened from outside the app: a table's menu
/// (`https://igikoni.online/menu/<token>`, what its QR code holds) and a
/// shared taxi ride (`/taxi/shared/<token>`). The root ([KitchenLinkRoot])
/// hands the link here and the marketplace opens the matching screen.
class TableLinks {
  TableLinks._();

  /// The table token waiting to be opened by the marketplace.
  static final ValueNotifier<String?> pending = ValueNotifier(null);

  /// The shared ride token waiting to be opened by the marketplace.
  static final ValueNotifier<String?> pendingRide = ValueNotifier(null);

  /// Takes a link opened from outside the app. Returns false for any link
  /// the app has no screen for.
  static Future<bool> open(Uri uri) async {
    final ride = sharedRideTokenFromUrl(uri.toString());
    if (ride != null) {
      pendingRide.value = ride;
      return true;
    }
    final token = tableTokenFromQr(uri.toString());
    if (token == null) return false;
    await importKept(token, uri.fragment);
    pending.value = token;
    return true;
  }
}

/// "Keep this link" (the website's `importKeptLink`): the guest's orders and
/// seat session packed in the link's `#keep=` part are added to this phone's
/// list for that table. A damaged link is ignored.
Future<void> importKept(String token, String fragment, {FlutterSecureStorage storage = const FlutterSecureStorage()}) async {
  final match = RegExp(r'^keep=([A-Za-z0-9_-]+)$').firstMatch(fragment);
  if (match == null) return;
  try {
    final packed = match.group(1)!;
    final data = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(packed))));
    if (data is! Map) return;
    final ordersKey = 'ofk_table_orders_$token';
    final raw = await storage.read(key: ordersKey);
    final saved = raw == null ? <Map<String, dynamic>>[] : (jsonDecode(raw) as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
    final known = saved.map((o) => o['id']).toSet();
    final added = [
      for (final row in (data['o'] is List ? data['o'] as List : const []))
        if (row is List && row.length >= 2 && row[0] is String && row[1] is String && !known.contains(row[0]))
          {'id': row[0], 'key': row[1], 'number': row.length > 2 && row[2] is String ? row[2] : ''},
    ];
    final all = [...saved, ...added];
    await storage.write(key: ordersKey, value: jsonEncode(all.length > 10 ? all.sublist(all.length - 10) : all));
    final seatKey = data['s'];
    final sessionKey = 'ofk_table_session_$token';
    if (seatKey is String && seatKey.isNotEmpty && (await storage.read(key: sessionKey)) == null) {
      await storage.write(key: sessionKey, value: seatKey);
    }
  } catch (_) {
    // A damaged link: ignore it.
  }
}
