import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../api.dart';
import '../avatar.dart';
import '../settings.dart';
import '../sounds.dart';
import 'account_screen.dart';

class SettingsScreen extends StatelessWidget {
  final VoidCallback onLoggedOut;
  const SettingsScreen({super.key, required this.onLoggedOut});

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
                const _SectionTitle('Hesap', Icons.manage_accounts_outlined),
                Card(
                  child: Column(
                    children: [
                      ListTile(
                        leading: const _LeadingIcon(Icons.qr_code_scanner),
                        title: const Text("Web'de kullan"),
                        subtitle: const Text('QR kod okutarak web oturumu aç'),
                        trailing:
                            const Icon(Icons.chevron_right, color: Colors.grey),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => const QrLinkScreen()),
                        ),
                      ),
                      const Divider(indent: 72),
                      ListTile(
                        leading: const _LeadingIcon(Icons.alternate_email),
                        title: const Text('Kullanıcı adını değiştir'),
                        subtitle: Text(Api.username ?? ''),
                        trailing:
                            const Icon(Icons.chevron_right, color: Colors.grey),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => const ChangeUsernameScreen()),
                          );
                          // Yeni ad listede görünsün diye yenile.
                          settings.save();
                        },
                      ),
                      const Divider(indent: 72),
                      ListTile(
                        leading: const _LeadingIcon(Icons.logout),
                        title: const Text('Çıkış yap'),
                        onTap: () async {
                          await Api.logout();
                          if (context.mounted) {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                          }
                          onLoggedOut();
                        },
                      ),
                      const Divider(indent: 72),
                      ListTile(
                        leading: Icon(Icons.delete_outline,
                            color: Theme.of(context).colorScheme.error),
                        title: Text('Hesabı sil',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error)),
                        subtitle: const Text('Kalıcı olarak silinir'),
                        trailing:
                            const Icon(Icons.chevron_right, color: Colors.grey),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) =>
                                  DeleteAccountScreen(onDeleted: onLoggedOut)),
                        ),
                      ),
                    ],
                  ),
                ),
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
                                selected: settings.seedColor == entry.value,
                                onTap: () => settings.applyPreset(entry.value),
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
                    child: Text('TChat sürüm 2.1.0',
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
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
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
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(
                        color: Theme.of(context).colorScheme.onSurface,
                        width: 2.5)
                    : null,
              ),
              child: selected
                  ? const Icon(Icons.check, color: Colors.white)
                  : null,
            ),
            const SizedBox(height: 6),
            Text(name,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500)),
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
    return SizedBox(
      width: 40,
      child: Icon(icon,
          color: Theme.of(context).colorScheme.onSurfaceVariant, size: 22),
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
                  color: Theme.of(context).colorScheme.outlineVariant),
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
                          fontSize: 18, fontWeight: FontWeight.w600)),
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
                                    ? Theme.of(context).colorScheme.onSurface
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
        color: isDark ? const Color(0xFF111B21) : const Color(0xFFF0F0F0),
        borderRadius: BorderRadius.circular(12),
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
        borderRadius: BorderRadius.circular(12),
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
                            fontSize: 18, fontWeight: FontWeight.w600)),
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
                              color: Theme.of(context).colorScheme.primary)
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
  String _savedStatus = '';
  bool _loading = true;
  bool _busy = false;
  String? _loadError;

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
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final profile = await Api.chatProfile();
      if (!mounted) return;
      setState(() {
        _status.text = profile['status']?.toString() ?? '';
        _savedStatus = _status.text;
        _photo = profile['photo']?.toString() ?? '';
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = e.toString();
        });
      }
    }
  }

  void _snack(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Galeriden seç'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Kamerayla çek'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (source == null) return;
    try {
      final picked = await ImagePicker().pickImage(
        source: source,
        maxWidth: 256,
        maxHeight: 256,
        imageQuality: 70,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      if (bytes.length > 200000) {
        _snack('Fotoğraf çok büyük, daha küçük bir tane seç.');
        return;
      }
      final lower = picked.path.toLowerCase();
      final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      final dataUri = 'data:$mime;base64,${base64Encode(bytes)}';
      await _save(photo: dataUri);
    } catch (e) {
      _snack('Fotoğraf seçilemedi: $e');
    }
  }

  Future<void> _removePhoto() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Profil fotoğrafını kaldır'),
        content: const Text('Profil fotoğrafın kaldırılsın mı?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Kaldır')),
        ],
      ),
    );
    if (ok == true) await _save(photo: '');
  }

  Future<void> _save({String? photo}) async {
    final status = _status.text.trim();
    final statusChanged = photo == null && status != _savedStatus;
    if (photo == null && !statusChanged) {
      _snack('Değişiklik yok.');
      return;
    }
    setState(() => _busy = true);
    try {
      // Yalnızca değişen alan gönderilir; başka cihazda güncellenen
      // durum/fotoğraf sessizce ezilmez.
      await Api.saveChatProfile(
        status: statusChanged ? status : null,
        photo: photo,
      );
      if (!mounted) return;
      setState(() {
        if (photo != null) _photo = photo;
        if (statusChanged) _savedStatus = status;
      });
      _snack(
          photo == '' ? 'Profil fotoğrafı kaldırıldı.' : 'Profil kaydedildi.');
    } catch (e) {
      _snack(e.toString());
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
    if (_loadError != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Text('Profil yüklenemedi.\n$_loadError',
                  textAlign: TextAlign.center),
              const SizedBox(height: 10),
              OutlinedButton(
                  onPressed: _load, child: const Text('Tekrar dene')),
            ],
          ),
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
                              fontSize: 18, fontWeight: FontWeight.w600)),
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
                              onPressed: _busy ? null : _removePhoto,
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
              onChanged: (_) => setState(() {}),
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
                onPressed: _busy || _status.text.trim() == _savedStatus
                    ? null
                    : () => _save(),
                child: Text(_busy ? 'Kaydediliyor...' : 'Durumu kaydet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
