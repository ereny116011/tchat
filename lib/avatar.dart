import 'dart:convert';

import 'package:flutter/material.dart';

import 'settings.dart';

/// Profil fotoğrafı (base64 data URI ya da http) varsa gösterir,
/// yoksa baş harfli avatar. Çevrimiçi noktası isteğe bağlıdır.
class UserAvatar extends StatelessWidget {
  final String name;
  final String? photo;
  final double radius;
  final bool online;
  final bool isGroup;
  const UserAvatar({
    super.key,
    required this.name,
    this.photo,
    this.radius = 26,
    this.online = false,
    this.isGroup = false,
  });

  ImageProvider? get _image {
    final p = photo;
    if (p == null || p.isEmpty) return null;
    if (p.startsWith('http')) return NetworkImage(p);
    if (p.startsWith('data:image')) {
      try {
        return MemoryImage(base64Decode(p.split(',').last));
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final seed = AppSettings.instance.seedColor;
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: seed.withValues(alpha: 0.16),
      foregroundImage: _image,
      child: isGroup
          ? Icon(Icons.group, color: seed, size: radius)
          : Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: TextStyle(
                  color: seed,
                  fontSize: radius * 0.73,
                  fontWeight: FontWeight.w800)),
    );
    if (!online) return avatar;
    return Stack(
      children: [
        avatar,
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: radius * 0.55,
            height: radius * 0.55,
            decoration: BoxDecoration(
              color: const Color(0xFF22C55E),
              shape: BoxShape.circle,
              border: Border.all(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  width: 2),
            ),
          ),
        ),
      ],
    );
  }
}
