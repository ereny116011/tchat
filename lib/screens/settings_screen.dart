import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../avatar.dart';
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
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                const _SectionTitle('Profil', Icons.person_outline),
                const _ProfileCard(),
                const _SectionTitle('Tema', Icons.palette_outlined),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 14,
                          runSpacing: 14,
                          children: [
                            for (final entry in AppSettings.presets.entries)
                              _PresetCircle(
                                name: entry.key,
                                color: entry.value,
                                selected:
                                    settings.seedColor == entry.value,
                                onTap: () =>
                                    settings.applyPreset(entry.value),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<ThemeMode>(
                            segments: const [
                              ButtonSegment(
                                  value: ThemeMode.system,
                                  icon: Icon(Icons.brightness_auto_outlined),
                                  label: Text('Sistem')),
                              ButtonSegment(
                                  value: ThemeMode.light,
                                  icon: Icon(Icons.light_mode_outlined),
                                  label: Text('Aydınlık')),
                              ButtonSegment(
                                  value: ThemeMode.dark,
                                  icon: Icon(Icons.dark_mode_outlined),
                                  label: Text('Karanlık')),
                            ],
                            selected: {settings.themeMode},
                            onSelectionChanged: (s) {
                              settings.themeMode = s.first;
                              settings.save();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const _SectionTitle(
                    'Kendi temanı oluştur', Icons.brush_outlined),
                Card(
                  child: Column(
                    children: [
                      _ColorRow(
                        icon: Icons.format_paint_outlined,
                        title: 'Tema rengi',
                        subtitle: 'Düğmeler ve vurgular',
                        color: settings.seedColor,
                        onPick: (c) {
                          settings.seedColor = c;
                          settings.save();
                        },
                      ),
                      const Divider(indent: 72),
                      _ColorRow(
                        icon: Icons.chat_bubble_outline,
                        title: 'Benim mesaj baloncuğum',
                        subtitle: 'Gönderdiğin mesajlar',
                        color: settings.myBubbleColor,
                        onPick: (c) {
                          settings.myBubbleColor = c;
                          settings.save();
                        },
                      ),
                      const Divider(indent: 72),
                      _ColorRow(
                        icon: Icons.chat_bubble,
                        title: 'Karşı tarafın baloncuğu',
                        subtitle: 'Gelen mesajlar',
                        color: settings.peerBubbleColor,
                        onPick: (c) {
                          settings.peerBubbleColor = c;
                          settings.peerBubbleCustom = true;
                          settings.save();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _ChatPreview(settings: settings),
                const _SectionTitle('Sesler', Icons.volume_up_outlined),
                Card(
                  child: Column(
                    children: [
                      _SoundRow(
                        icon: Icons.notifications_outlined,
                        title: 'Bildirim sesi',
                        value: settings.notificationSound,
                        onChanged: (v) {
                          settings.notificationSound = v;
                          settings.save();
                        },
                      ),
                      const Divider(indent: 72),
                      _SoundRow(
                        icon: Icons.call_outlined,
                        title: 'Arama sesi (zil)',
                        value: settings.ringtone,
                        onChanged: (v) {
                          settings.ringtone = v;
                          settings.save();
                        },
                      ),
                      const Divider(indent: 72),
                      _SoundRow(
                        icon: Icons.send_outlined,
                        title: 'Mesaj gönderme sesi',
                        value: settings.sendSound,
                        onChanged: (v) {
                          settings.sendSound = v;
                          settings.save();
                        },
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 28),
                  child: Center(
                    child: Text('TChat sürüm 2.0.2',
                        style: TextStyle(color: Colors.grey, fontSize: 12.5)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  final IconData icon;
  const _SectionTitle(this.text, this.icon);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 26, 4, 12),
      child: Row(
        children: [
          Icon(icon,
              size: 20, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Text(text,
              style:
                  const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

class _PresetCircle extends StatelessWidget {
  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _PresetCircle(
      {required this.name,
      required this.color,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 62,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(
                        color: Theme.of(context).colorScheme.onSurface,
                        width: 3)
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: selected
                  ? const Icon(Icons.check, color: Colors.white)
                  : null,
            ),
            const SizedBox(height: 6),
            Text(name,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight:
                        selected ? FontWeight.w800 : FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _LeadingIcon extends StatelessWidget {
  final IconData icon;
  const _LeadingIcon(this.icon);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, color: scheme.primary, size: 21),
    );
  }
}

class _ColorRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final ValueChanged<Color> onPick;
  const _ColorRow(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.color,
      required this.onPick});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _LeadingIcon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                  color: Theme.of(context)
                      .colorScheme
                      .outlineVariant),
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: Colors.grey),
        ],
      ),
      onTap: () async {
        final picked = await showModalBottomSheet<Color>(
          context: context,
          builder: (_) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final c in AppSettings.palette)
                        InkWell(
                          onTap: () => Navigator.pop(context, c),
                          borderRadius: BorderRadius.circular(24),
                          child: Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: c == color
                                    ? Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                    : Theme.of(context)
                                        .colorScheme
                                        .outlineVariant,
                                width: c == color ? 3 : 1,
                              ),
                            ),
                            child: c == color
                                ? Icon(Icons.check,
                                    color: c.computeLuminance() > 0.55
                                        ? Colors.black87
                                        : Colors.white)
                                : null,
                          ),
                        ),
                    ],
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

class _ChatPreview extends StatelessWidget {
  final AppSettings settings;
  const _ChatPreview({required this.settings});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0B141A) : const Color(0xFFECE5DD),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: _PreviewBubble(
              text: 'Merhaba! Nasılsın?',
              color: settings.peerBubbleCustom
                  ? settings.peerBubbleColor
                  : (isDark ? const Color(0xFF1F2C34) : Colors.white),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: _PreviewBubble(
              text: 'İyiyim, sen nasılsın?',
              color: settings.myBubbleColor,
              tick: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewBubble extends StatelessWidget {
  final String text;
  final Color color;
  final bool tick;
  const _PreviewBubble(
      {required this.text, required this.color, this.tick = false});

  @override
  Widget build(BuildContext context) {
    final textColor =
        color.computeLuminance() > 0.55 ? Colors.black87 : Colors.white;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: TextStyle(color: textColor, fontSize: 15)),
          if (tick) ...[
            const SizedBox(width: 8),
            Text('21:45',
                style: TextStyle(
                    color: textColor.withValues(alpha: 0.75), fontSize: 11)),
            const SizedBox(width: 3),
            const Icon(Icons.done_all, size: 16, color: Color(0xFF53BDEB)),
          ],
        ],
      ),
    );
  }
}

class _SoundRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final ValueChanged<String> onChanged;
  const _SoundRow(
      {required this.icon,
      required this.title,
      required this.value,
      required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: _LeadingIcon(icon),
      title: Text(title),
      subtitle: Text(Sounds.options[value] ?? value),
      trailing: const Icon(Icons.chevron_right, color: Colors.grey),
      onTap: () async {
        final picked = await showModalBottomSheet<String>(
          context: context,
          builder: (_) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                    child: Text(title,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  for (final e in Sounds.options.entries)
                    ListTile(
                      leading: Icon(
                        e.key == 'yok'
                            ? Icons.volume_off_outlined
                            : Icons.music_note_outlined,
                        color: e.key == value
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
                      title: Text(e.value),
                      trailing: e.key == value
                          ? Icon(Icons.check_circle,
                              color:
                                  Theme.of(context).colorScheme.primary)
                          : IconButton(
                              icon: const Icon(Icons.play_circle_outline),
                              tooltip: 'Dinle',
                              onPressed: () => Sounds.play(e.key),
                            ),
                      onTap: () => Navigator.pop(context, e.key),
                    ),
                ],
              ),
            ),
          ),
        );
        if (picked != null) {
          onChanged(picked);
          Sounds.play(picked);
        }
      },
    );
  }
}


/// Profil fotoğrafı ve durum yazısı (sunucuda chat:profile).
class _ProfileCard extends StatefulWidget {
  const _ProfileCard();

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  final _status = TextEditingController();
  String _photo = '';
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _status.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await Api.chatProfile();
      if (!mounted) return;
      setState(() {
        _status.text = profile['status']?.toString() ?? '';
        _photo = profile['photo']?.toString() ?? '';
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 256,
      maxHeight: 256,
      imageQuality: 70,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    if (bytes.length > 200000) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Fotoğraf çok büyük, daha küçük bir tane seç.')));
      }
      return;
    }
    final lower = picked.path.toLowerCase();
    final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
    final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
    await _save(photo: dataUri);
  }

  Future<void> _save({String? photo}) async {
    setState(() => _busy = true);
    try {
      await Api.saveChatProfile(
          status: _status.text.trim(), photo: photo);
      if (!mounted) return;
      if (photo != null) setState(() => _photo = photo);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profil kaydedildi.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          children: [
            Row(
              children: [
                UserAvatar(
                    name: Api.username ?? '?', photo: _photo, radius: 34),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(Api.username ?? '',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _pickPhoto,
                            icon: const Icon(Icons.photo_camera_outlined,
                                size: 18),
                            label: const Text('Fotoğraf seç'),
                          ),
                          if (_photo.isNotEmpty)
                            TextButton(
                              onPressed:
                                  _busy ? null : () => _save(photo: ''),
                              child: const Text('Kaldır'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _status,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Durum yazısı',
                hintText: 'Örn. Müsaitim',
                prefixIcon: Icon(Icons.short_text),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : () => _save(),
                child: Text(_busy ? 'Kaydediliyor...' : 'Profili kaydet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
