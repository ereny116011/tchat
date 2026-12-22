import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

/// Ses efektleri uygulama içinde sentezlenir (dosya gerekmez).
class Sounds {
  static const Map<String, String> options = {
    'yok': 'Yok',
    'ding': 'Ding',
    'pop': 'Pop',
    'can': 'Çan',
    'melodi': 'Melodi',
    'klasik': 'Klasik zil',
    'kus': 'Kuş',
    'discord-mesaj': 'Discord mesajı',
    'discord-zil': 'Discord zili',
    'discord-katil': 'Discord katılma',
    'discord-ayril': 'Discord ayrılma',
  };

  // Nota dizileri: (frekans Hz, süre sn)
  static const Map<String, List<(double, double)>> _melodies = {
    'ding': [(1318.5, 0.18)],
    'pop': [(523.25, 0.07), (783.99, 0.12)],
    'can': [(1046.5, 0.35), (783.99, 0.45)],
    'melodi': [
      (659.25, 0.16),
      (783.99, 0.16),
      (1046.5, 0.16),
      (783.99, 0.28),
    ],
    'klasik': [
      (880, 0.22),
      (0, 0.08),
      (880, 0.22),
      (0, 0.08),
      (880, 0.35),
    ],
    'kus': [
      (1567.98, 0.09),
      (2093, 0.09),
      (1567.98, 0.09),
      (2637, 0.16),
    ],
    // Discord tarzı sesler (benzeri sentezlenir, özgün dosyalar değil).
    'discord-mesaj': [(659.25, 0.09), (987.77, 0.16)],
    'discord-zil': [
      (783.99, 0.18),
      (659.25, 0.18),
      (783.99, 0.18),
      (1046.5, 0.3),
      (0, 0.35),
    ],
    'discord-katil': [(523.25, 0.1), (783.99, 0.1), (1046.5, 0.18)],
    'discord-ayril': [(1046.5, 0.1), (783.99, 0.1), (523.25, 0.18)],
  };

  static final AudioPlayer _player = AudioPlayer();
  static final AudioPlayer _ringPlayer = AudioPlayer();
  static final Map<String, String> _cache = {};

  static Uint8List _wav(String id) {
    const sampleRate = 22050;
    final notes = _melodies[id] ?? _melodies['ding']!;
    final totalSec = notes.fold<double>(0, (sum, n) => sum + n.$2) + 0.05;
    final samples = (sampleRate * totalSec).round();
    final data = ByteData(44 + samples * 2);
    void writeString(int offset, String s) {
      for (var i = 0; i < s.length; i++) {
        data.setUint8(offset + i, s.codeUnitAt(i));
      }
    }

    writeString(0, 'RIFF');
    data.setUint32(4, 36 + samples * 2, Endian.little);
    writeString(8, 'WAVEfmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little); // PCM
    data.setUint16(22, 1, Endian.little); // mono
    data.setUint32(24, sampleRate, Endian.little);
    data.setUint32(28, sampleRate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    writeString(36, 'data');
    data.setUint32(40, samples * 2, Endian.little);

    var cursor = 0;
    for (final (freq, dur) in notes) {
      final count = (sampleRate * dur).round();
      for (var i = 0; i < count && cursor < samples; i++, cursor++) {
        double value = 0;
        if (freq > 0) {
          final t = i / sampleRate;
          final envelope = exp(-3.5 * i / count);
          value = sin(2 * pi * freq * t) * envelope * 0.55 +
              sin(2 * pi * freq * 2 * t) * envelope * 0.18;
        }
        data.setInt16(44 + cursor * 2, (value * 32767).round(), Endian.little);
      }
    }
    return data.buffer.asUint8List();
  }

  static Future<String?> _fileFor(String id) async {
    if (id == 'yok' || !_melodies.containsKey(id)) return null;
    if (_cache.containsKey(id)) return _cache[id];
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/tchat-sound-$id.wav');
      if (!await file.exists()) {
        await file.writeAsBytes(_wav(id), flush: true);
      }
      _cache[id] = file.path;
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<void> play(String id) async {
    final path = await _fileFor(id);
    if (path == null) return;
    try {
      await _player.stop();
      await _player.play(DeviceFileSource(path));
    } catch (_) {}
  }

  static Future<void> startRing(String id) async {
    final path = await _fileFor(id);
    if (path == null) return;
    try {
      await _ringPlayer.setReleaseMode(ReleaseMode.loop);
      await _ringPlayer.play(DeviceFileSource(path));
    } catch (_) {}
  }

  static Future<void> stopRing() async {
    try {
      await _ringPlayer.stop();
    } catch (_) {}
  }
}
