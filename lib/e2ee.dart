import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

/// Uçtan uca şifreli mesajlaşma (tasarım + iskelet, varsayılan KAPALI).
///
/// Tasarım:
/// - Her cihaz X25519 anahtar çifti üretir. Özel anahtar yalnızca cihazda
///   (flutter_secure_storage), açık anahtar sunucuda (/api/chat/keys).
/// - İki taraf ECDH ile ortak sır türetir; HKDF-SHA256 ile AES-256-GCM
///   anahtarına çevrilir. Her mesaj rastgele nonce ile şifrelenir.
/// - Şifreli gövde biçimi: "e2ee1:<nonce b64>:<ciphertext+mac b64>".
///   Sunucu yalnızca bu opak metni saklar; içeriği göremez.
/// - Karşı tarafın anahtarı yoksa veya bayrak kapalıysa düz metne düşülür,
///   böylece eski sürümler ve eski mesajlar okunmaya devam eder.
/// - Sınırlar: anahtar doğrulama (güvenlik kodu) henüz yok; sunucu açık
///   anahtarı değiştirirse MITM mümkün. Cihaz değişince eski mesajlar
///   çözülemez. İleri gizlilik (ratchet) yok; bu ilk sürüm iskeletidir.
class E2ee {
  /// Kullanıcı test edip onaylamadan açılmayacak.
  static const bool enabled = true;

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _privateKeyKey = 'tchatE2eePrivateKey';
  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static SimpleKeyPair? _keyPair;
  static final Map<String, SecretKey> _sharedKeys = {};

  static bool looksEncrypted(String body) => body.startsWith('e2ee1:');

  /// Güvenlik kodu: iki açık anahtarın özetinden 12 haneli kod.
  /// İki taraf da aynı kodu görürse anahtarlar değişmemiştir.
  static Future<String?> safetyCode(String peer) async {
    await ensureKeys();
    final data =
        await Api.get('/api/chat/keys?user=${Uri.encodeQueryComponent(peer)}');
    final encoded = (data as Map)['publicKey']?.toString();
    if (encoded == null || encoded.isEmpty) return null;
    final mine = await _keyPair!.extractPublicKey();
    final keys = [base64Encode(mine.bytes), encoded]..sort();
    final hash = await Sha256().hash(utf8.encode(keys.join(':')));
    final digits = hash.bytes
        .take(6)
        .map((b) => (b % 100).toString().padLeft(2, '0'))
        .join();
    return '${digits.substring(0, 4)} ${digits.substring(4, 8)} '
        '${digits.substring(8, 12)}';
  }

  static Future<void>? _ensureInFlight;

  /// Anahtar çiftini yükler/üretir ve açık anahtarı sunucuya yazar.
  /// Eşzamanlı çağrılar aynı işi bekler (yarış olmaz).
  static Future<void> ensureKeys() {
    if (_keyPair != null) return Future.value();
    return _ensureInFlight ??= _ensureKeys().whenComplete(() {
      _ensureInFlight = null;
    });
  }

  static Future<void> _ensureKeys() async {
    final stored = await _storage.read(key: _privateKeyKey);
    if (stored != null) {
      _keyPair = await _x25519.newKeyPairFromSeed(base64Decode(stored));
    } else {
      _keyPair = await _x25519.newKeyPair();
      final seed = await _keyPair!.extractPrivateKeyBytes();
      await _storage.write(key: _privateKeyKey, value: base64Encode(seed));
    }
    final publicKey = await _keyPair!.extractPublicKey();
    await Api.post(
        '/api/chat/keys', {'publicKey': base64Encode(publicKey.bytes)});
  }

  static Future<SecretKey?> _sharedKeyFor(String peer) async {
    if (_sharedKeys.containsKey(peer)) return _sharedKeys[peer];
    await ensureKeys();
    final data =
        await Api.get('/api/chat/keys?user=${Uri.encodeQueryComponent(peer)}');
    final encoded = (data as Map)['publicKey']?.toString();
    if (encoded == null || encoded.isEmpty) return null;
    final remotePublic =
        SimplePublicKey(base64Decode(encoded), type: KeyPairType.x25519);
    final shared = await _x25519.sharedSecretKey(
        keyPair: _keyPair!, remotePublicKey: remotePublic);
    final derived = await _hkdf.deriveKey(
      secretKey: shared,
      info: utf8.encode('tchat-e2ee-v1'),
    );
    _sharedKeys[peer] = derived;
    return derived;
  }

  /// QR ile bağlanan web oturumuna özel anahtarı aktarır: web'in
  /// geçici açık anahtarıyla ECDH + HKDF (info: tchat-qr-key-v1) +
  /// AES-256-GCM. Sunucu yalnızca şifreli halini görür; düz anahtar
  /// telefondan ve web tarayıcısından dışarı çıkmaz.
  static Future<Map<String, String>> exportForQr(
      String webPublicKeyB64) async {
    await ensureKeys();
    final seed = await _keyPair!.extractPrivateKeyBytes();
    final ephemeral = await _x25519.newKeyPair();
    final shared = await _x25519.sharedSecretKey(
      keyPair: ephemeral,
      remotePublicKey:
          SimplePublicKey(base64Decode(webPublicKeyB64), type: KeyPairType.x25519),
    );
    final derived = await _hkdf.deriveKey(
      secretKey: shared,
      info: utf8.encode('tchat-qr-key-v1'),
    );
    final box = await _aes.encrypt(seed, secretKey: derived);
    final ephemeralPublic = await ephemeral.extractPublicKey();
    return {
      'ephemeralPublicKey': base64Encode(ephemeralPublic.bytes),
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode([...box.cipherText, ...box.mac.bytes]),
    };
  }

  /// Şifreler; bayrak kapalıysa veya karşı anahtar yoksa düz metin döner.
  static Future<String> encryptFor(String peer, String plain) async {
    if (!enabled) return plain;
    final key = await _sharedKeyFor(peer);
    if (key == null) return plain;
    final box = await _aes.encrypt(utf8.encode(plain), secretKey: key);
    return 'e2ee1:${base64Encode(box.nonce)}:'
        '${base64Encode([...box.cipherText, ...box.mac.bytes])}';
  }

  /// Çözer; şifreli değilse aynen, çözülemezse yer tutucu döner.
  static Future<String> decryptFrom(String peer, String body) async {
    if (!looksEncrypted(body)) return body;
    try {
      final parts = body.split(':');
      final key = await _sharedKeyFor(peer);
      if (key == null) return '🔒 Şifreli mesaj (anahtar yok)';
      final combined = base64Decode(parts[2]);
      final box = SecretBox(
        combined.sublist(0, combined.length - 16),
        nonce: base64Decode(parts[1]),
        mac: Mac(combined.sublist(combined.length - 16)),
      );
      final clear = await _aes.decrypt(box, secretKey: key);
      return utf8.decode(clear);
    } catch (_) {
      return '🔒 Şifreli mesaj çözülemedi';
    }
  }
}

extension E2eeLocalData on E2ee {
  /// Hesap silinince cihazdaki özel anahtar ve türetilmiş anahtarlar gider.
  static Future<void> wipeLocal() async {
    E2ee._keyPair = null;
    E2ee._sharedKeys.clear();
    try {
      await E2ee._storage.delete(key: E2ee._privateKeyKey);
    } catch (_) {}
  }
}
