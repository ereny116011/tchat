import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

/// Arama geçmişi cihazda saklanır (sunucuya gitmez).
class CallHistory {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static String get _key => 'tchatCallHistory_${Api.username ?? 'anon'}';

  static Future<List<Map<String, dynamic>>> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw) as List;
      return list.map((e) => Map<String, dynamic>.from(e as Map)).toList()
        ..sort((a, b) =>
            ((b['at'] as num?) ?? 0).compareTo((a['at'] as num?) ?? 0));
    } catch (_) {
      return [];
    }
  }

  static Future<void> add({
    required String peer,
    required bool video,
    required String direction, // outgoing | incoming
    required String status, // completed | no_answer | missed | rejected
    required int durationSec,
  }) async {
    try {
      final entries = await load();
      entries.insert(0, {
        'peer': peer,
        'video': video,
        'direction': direction,
        'status': status,
        'durationSec': durationSec,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
      final trimmed = entries.take(200).toList();
      await _storage.write(key: _key, value: jsonEncode(trimmed));
    } catch (_) {
      // Geçmiş yazılamazsa arama akışı bozulmaz.
    }
  }

  static Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }

  static Future<void> clearFor(String name) async {
    try {
      await _storage.delete(key: 'tchatCallHistory_$name');
    } catch (_) {}
  }

  /// Kullanıcı adı değişince geçmiş yeni ada taşınır (kaybolmaz).
  static Future<void> renameUser(String oldName, String newName) async {
    if (oldName == newName) return;
    try {
      final raw = await _storage.read(key: 'tchatCallHistory_$oldName');
      if (raw != null) {
        await _storage.write(key: 'tchatCallHistory_$newName', value: raw);
        await _storage.delete(key: 'tchatCallHistory_$oldName');
      }
    } catch (_) {}
  }
}
