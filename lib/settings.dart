import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Uygulama ayarları: tema renkleri ve ses seçimleri cihazda saklanır.
class AppSettings extends ChangeNotifier {
  static final AppSettings instance = AppSettings._();
  AppSettings._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  Color seedColor = const Color(0xFF16A34A);
  Color myBubbleColor = const Color(0xFF16A34A);
  Color peerBubbleColor = const Color(0xFFE8E8E8);
  bool peerBubbleCustom = false;
  ThemeMode themeMode = ThemeMode.system;
  String notificationSound = 'ding';
  String ringtone = 'melodi';
  String sendSound = 'pop';

  static const Map<String, Color> presets = {
    'Yeşil': Color(0xFF16A34A),
    'Mavi': Color(0xFF2563EB),
    'Mor': Color(0xFF7C3AED),
    'Pembe': Color(0xFFDB2777),
    'Turuncu': Color(0xFFEA580C),
    'Kırmızı': Color(0xFFDC2626),
    'Turkuaz': Color(0xFF0D9488),
    'Sarı': Color(0xFFCA8A04),
    'Lacivert': Color(0xFF1E3A8A),
    'Kahve': Color(0xFF92400E),
  };

  static const List<Color> palette = [
    Color(0xFF16A34A), Color(0xFF22C55E), Color(0xFF65A30D),
    Color(0xFF0D9488), Color(0xFF0891B2), Color(0xFF0284C7),
    Color(0xFF2563EB), Color(0xFF4F46E5), Color(0xFF7C3AED),
    Color(0xFF9333EA), Color(0xFFC026D3), Color(0xFFDB2777),
    Color(0xFFE11D48), Color(0xFFDC2626), Color(0xFFEA580C),
    Color(0xFFF59E0B), Color(0xFFCA8A04), Color(0xFF78716C),
    Color(0xFF475569), Color(0xFF1E293B), Color(0xFF000000),
    Color(0xFFFFFFFF), Color(0xFFFDE68A), Color(0xFFFBCFE8),
    Color(0xFFBFDBFE), Color(0xFFBBF7D0), Color(0xFFE9D5FF),
    Color(0xFFFED7AA), Color(0xFFE8E8E8), Color(0xFF334155),
  ];

  Future<void> load() async {
    try {
      final raw = await _storage.read(key: 'tchatSettings');
      if (raw == null) return;
      final m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      seedColor = Color((m['seed'] as num?)?.toInt() ?? seedColor.toARGB32());
      myBubbleColor =
          Color((m['myBubble'] as num?)?.toInt() ?? myBubbleColor.toARGB32());
      peerBubbleColor = Color(
          (m['peerBubble'] as num?)?.toInt() ?? peerBubbleColor.toARGB32());
      peerBubbleCustom = m['peerBubbleCustom'] == true;
      themeMode = switch (m['themeMode']) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      notificationSound = m['notificationSound']?.toString() ?? 'ding';
      ringtone = m['ringtone']?.toString() ?? 'melodi';
      sendSound = m['sendSound']?.toString() ?? 'pop';
      notifyListeners();
    } catch (_) {}
  }

  Future<void> save() async {
    notifyListeners();
    try {
      await _storage.write(
        key: 'tchatSettings',
        value: jsonEncode({
          'seed': seedColor.toARGB32(),
          'myBubble': myBubbleColor.toARGB32(),
          'peerBubble': peerBubbleColor.toARGB32(),
          'peerBubbleCustom': peerBubbleCustom,
          'themeMode': themeMode.name,
          'notificationSound': notificationSound,
          'ringtone': ringtone,
          'sendSound': sendSound,
        }),
      );
    } catch (_) {}
  }

  void applyPreset(Color color) {
    seedColor = color;
    myBubbleColor = color;
    save();
  }
}
