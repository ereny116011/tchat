import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Sohbet yönetimi tercihleri cihazda saklanır: sabitleme, arşiv, sessiz.
class ChatPrefs {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static final Set<String> pinned = {};
  static final Set<String> archived = {};
  static final Set<String> muted = {};
  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _storage.read(key: 'tchatChatPrefs');
      if (raw == null) return;
      final m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      void fill(Set<String> set, String key) {
        final v = m[key];
        if (v is List) set.addAll(v.map((e) => e.toString()));
      }

      fill(pinned, 'pinned');
      fill(archived, 'archived');
      fill(muted, 'muted');
    } catch (_) {}
  }

  static Future<void> _save() async {
    try {
      await _storage.write(
        key: 'tchatChatPrefs',
        value: jsonEncode({
          'pinned': pinned.toList(),
          'archived': archived.toList(),
          'muted': muted.toList(),
        }),
      );
    } catch (_) {}
  }

  static Future<void> toggle(Set<String> set, String id) async {
    if (!set.remove(id)) set.add(id);
    await _save();
  }

  /// Hesap silinince yerel tercihler de silinir.
  static Future<void> clearAll() async {
    pinned.clear();
    archived.clear();
    muted.clear();
    try {
      await _storage.delete(key: 'tchatChatPrefs');
    } catch (_) {}
  }
}
