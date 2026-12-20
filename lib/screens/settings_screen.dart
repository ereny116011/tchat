import 'package:flutter/material.dart';

import '../settings.dart';
import '../sounds.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppSettings.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: AnimatedBuilder(
        animation: settings,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const _SectionTitle('Tema'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final entry in AppSettings.presets.entries)
                  _PresetChip(
                    name: entry.key,
                    color: entry.value,
                    selected: settings.seedColor == entry.value,
                    onTap: () => settings.applyPreset(entry.value),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                    value: ThemeMode.system, label: Text('Sistem')),
                ButtonSegment(
                    value: ThemeMode.light, label: Text('Aydınlık')),
                ButtonSegment(
                    value: ThemeMode.dark, label: Text('Karanlık')),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) {
                settings.themeMode = s.first;
                settings.save();
              },
            ),
            const _SectionTitle('Kendi temanı oluştur'),
            _ColorRow(
              title: 'Tema rengi',
              color: settings.seedColor,
              onPick: (c) {
                settings.seedColor = c;
                settings.save();
              },
            ),
            _ColorRow(
              title: 'Benim mesaj baloncuğum',
              color: settings.myBubbleColor,
              onPick: (c) {
                settings.myBubbleColor = c;
                settings.save();
              },
            ),
            _ColorRow(
              title: 'Karşı tarafın baloncuğu',
              color: settings.peerBubbleColor,
              onPick: (c) {
                settings.peerBubbleColor = c;
                settings.peerBubbleCustom = true;
                settings.save();
              },
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Önizleme',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: _PreviewBubble(
                text: 'Merhaba! Nasılsın?',
                color: settings.peerBubbleCustom
                    ? settings.peerBubbleColor
                    : Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: _PreviewBubble(
                text: 'İyiyim, sen nasılsın? ✓✓',
                color: settings.myBubbleColor,
                mine: true,
              ),
            ),
            const _SectionTitle('Sesler'),
            _SoundRow(
              title: 'Bildirim sesi',
              value: settings.notificationSound,
              onChanged: (v) {
                settings.notificationSound = v;
                settings.save();
                Sounds.play(v);
              },
            ),
            _SoundRow(
              title: 'Arama sesi (zil)',
              value: settings.ringtone,
              onChanged: (v) {
                settings.ringtone = v;
                settings.save();
                Sounds.play(v);
              },
            ),
            _SoundRow(
              title: 'Mesaj gönderme sesi',
              value: settings.sendSound,
              onChanged: (v) {
                settings.sendSound = v;
                settings.save();
                Sounds.play(v);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 24, 0, 12),
      child: Text(text,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _PresetChip(
      {required this.name,
      required this.color,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(24),
          border: selected
              ? Border.all(
                  color: Theme.of(context).colorScheme.onSurface, width: 3)
              : null,
        ),
        child: Text(name, style: const TextStyle(color: Colors.white)),
      ),
    );
  }
}

class _ColorRow extends StatelessWidget {
  final String title;
  final Color color;
  final ValueChanged<Color> onPick;
  const _ColorRow(
      {required this.title, required this.color, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      trailing: CircleAvatar(backgroundColor: color, radius: 16),
      onTap: () async {
        final picked = await showDialog<Color>(
          context: context,
          builder: (_) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 300,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final c in AppSettings.palette)
                    InkWell(
                      onTap: () => Navigator.pop(context, c),
                      child: CircleAvatar(
                        backgroundColor: c,
                        radius: 20,
                        child: c == color
                            ? const Icon(Icons.check,
                                color: Colors.white, size: 18)
                            : null,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        if (picked != null) onPick(picked);
      },
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  final String text;
  final Color color;
  final bool mine;
  const _PreviewBubble(
      {required this.text, required this.color, this.mine = false});

  @override
  Widget build(BuildContext context) {
    final textColor =
        color.computeLuminance() > 0.55 ? Colors.black87 : Colors.white;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text, style: TextStyle(color: textColor)),
    );
  }
}

class _SoundRow extends StatelessWidget {
  final String title;
  final String value;
  final ValueChanged<String> onChanged;
  const _SoundRow(
      {required this.title, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      trailing: DropdownButton<String>(
        value: Sounds.options.containsKey(value) ? value : 'ding',
        items: [
          for (final e in Sounds.options.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}
