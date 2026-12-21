import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'e2ee.dart';

/// Turbolu Worker API istemcisi. Hesaplar turboluweb/TFORUM ile ortaktır.
class Api {
  static const String base = 'https://turbolu-api.vercel.app';
  // Sosyal giriş Cloudflare'da yürür (sağlayıcı anahtarları orada);
  // açılan oturum ana API'de geçerli oturumla değiştirilir (köprü).
  static const String oauthBase =
      'https://shrill-salad-a498.ereny116011.workers.dev';
  static const FlutterSecureStorage _storage = FlutterSecureStorage();

  static String? token;
  static String? username;

  static Future<void> loadToken() async {
    token = await _storage.read(key: 'tchatToken');
    username = await _storage.read(key: 'tchatUsername');
  }

  static Future<void> saveToken(String t, String user, bool remember) async {
    token = t;
    username = user;
    if (remember) {
      await _storage.write(key: 'tchatToken', value: t);
      await _storage.write(key: 'tchatUsername', value: user);
    } else {
      // Beni hatırla kapalı: token yalnızca bellekte, uygulama kapanınca gider.
      await _storage.delete(key: 'tchatToken');
      await _storage.delete(key: 'tchatUsername');
    }
  }

  static Future<void> clearToken() async {
    token = null;
    username = null;
    await _storage.delete(key: 'tchatToken');
    await _storage.delete(key: 'tchatUsername');
  }

  static Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  static dynamic _decode(http.Response r) {
    dynamic data;
    try {
      data = jsonDecode(r.body);
    } catch (_) {
      data = null;
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      final msg = (data is Map && data['error'] != null)
          ? data['error'].toString()
          : 'Bir hata oluştu (${r.statusCode}).';
      throw ApiException(msg, r.statusCode);
    }
    return data;
  }

  /// Bağlantı el sıkışmada koparsa birkaç kez yeniden dener
  /// (bazı ağlarda/güvenlik yazılımlarında ilk TLS bağlantısı düşebiliyor).
  static Future<http.Response> _retry(
      Future<http.Response> Function() run) async {
    Object? lastError;
    for (var attempt = 0; attempt < 4; attempt++) {
      try {
        return await run();
      } on HandshakeException catch (e) {
        lastError = e;
      } on SocketException catch (e) {
        lastError = e;
      } on http.ClientException catch (e) {
        lastError = e;
      }
      await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
    }
    throw ApiException(
        'Sunucuya bağlanılamadı. İnternet bağlantını ve güvenlik '
        'yazılımını kontrol edip tekrar dene. ($lastError)',
        0);
  }

  static Future<dynamic> get(String path) async {
    final r = await _retry(() => http
        .get(Uri.parse('$base$path'), headers: _headers)
        .timeout(const Duration(seconds: 20)));
    return _decode(r);
  }

  static Future<dynamic> post(String path, Map<String, dynamic> body) async {
    final r = await _retry(() => http
        .post(Uri.parse('$base$path'),
            headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 60)));
    return _decode(r);
  }

  // --- Hesap ---
  static Future<Map<String, dynamic>> login(
      String user, String password, bool remember) async {
    final data = await post('/api/login',
        {'username': user, 'password': password, 'remember': remember});
    final map = Map<String, dynamic>.from(data as Map);
    await saveToken(map['token'].toString(), user, remember);
    return map;
  }

  static Future<Map<String, dynamic>> register(
      String user, String email, String password) async {
    final data = await post('/api/register', {
      'username': user,
      'email': email,
      'password': password,
      'remember': true
    });
    final map = Map<String, dynamic>.from(data as Map);
    await saveToken(map['token'].toString(), user, true);
    return map;
  }


  // --- Sosyal giriş (Google, Microsoft, Xbox, GitHub) ---
  /// Tarayıcıda sağlayıcı girişi açar; dönüş, uygulamanın 127.0.0.1
  /// üzerindeki geçici dinleyicisine tek kullanımlık kodla gelir.
  static Future<Map<String, dynamic>> oauthLogin(
      String provider, bool remember) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final redirectUri = 'http://127.0.0.1:${server.port}/oauth';
      final startUrl = Uri.parse('$oauthBase/api/auth/oauth/$provider/start')
          .replace(queryParameters: {'redirect_uri': redirectUri});
      if (!await launchUrl(startUrl, mode: LaunchMode.externalApplication)) {
        throw ApiException('Tarayıcı açılamadı.', 0);
      }
      final request = await server.first.timeout(const Duration(minutes: 5));
      final params = request.uri.queryParameters;
      final ok = params['oauth'] == 'success' && params['code'] != null;
      request.response
        ..statusCode = ok ? 200 : 400
        ..headers.contentType = ContentType.html
        ..write(ok
            ? '<meta charset="utf-8"><h2>Giriş tamamlandı</h2><p>TChat uygulamasına dönebilirsin.</p>'
            : '<meta charset="utf-8"><h2>Giriş tamamlanamadı</h2><p>TChat uygulamasına dönüp tekrar dene.</p>');
      await request.response.close();
      if (!ok) {
        throw ApiException(
            params['message'] ?? 'Giriş iptal edildi.', 0);
      }
      final exchangeRes = await http.post(
        Uri.parse('$oauthBase/api/auth/oauth/exchange'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(
            {'code': params['code'], 'remember': remember}),
      );
      final exchangeData = _decode(exchangeRes);
      var map = Map<String, dynamic>.from(exchangeData as Map);
      try {
        final bridged = await post('/api/auth/bridge',
            {'token': map['token'], 'remember': remember});
        map = Map<String, dynamic>.from(bridged as Map);
      } catch (_) {
        // Köprü başarısızsa Cloudflare oturumuyla devam edilir.
      }
      await saveToken(
          map['token'].toString(), map['username'].toString(), remember);
      return map;
    } on TimeoutException {
      throw ApiException('Giriş zaman aşımına uğradı, tekrar dene.', 0);
    } finally {
      await server.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> profile() async {
    final data = await get('/api/profile');
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<void> logout() async {
    try {
      await post('/api/logout', {});
    } catch (_) {
      // Sunucuya ulaşılamasa da yerel oturum temizlenir.
    }
    await clearToken();
  }

  // --- Arkadaşlar ---
  static Future<List<Map<String, dynamic>>> searchUsers(String q) async {
    final data = await get('/api/chat/search?q=${Uri.encodeQueryComponent(q)}');
    return (data as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  static Future<Map<String, dynamic>> friends() async {
    final data = await get('/api/chat/friends');
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<void> friendAction(String user, String action) async {
    await post('/api/chat/friend', {'username': user, 'action': action});
  }

  // --- Mesajlar ---
  static Future<List<Map<String, dynamic>>> conversations() async {
    final data = await get('/api/chat/conversations');
    return (data as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  static bool isGroupRef(String v) => v.startsWith('group:');

  /// Şifreli metinleri cihazda çözer (grup mesajları düz metindir).
  static Future<void> _decryptMessages(
      String withUser, List<Map<String, dynamic>> list) async {
    if (isGroupRef(withUser)) return;
    for (final m in list) {
      if (m['type'] == 'text' && m['body'] is String &&
          m['deleted'] != true) {
        m['body'] = await E2ee.decryptFrom(withUser, m['body'].toString());
      }
      final reply = m['replyTo'];
      if (reply is Map && reply['text'] is String) {
        final r = Map<String, dynamic>.from(reply);
        r['text'] = await E2ee.decryptFrom(withUser, r['text'].toString());
        m['replyTo'] = r;
      }
    }
  }

  static Future<Map<String, dynamic>> messagesWithReceipts(String withUser,
      {int after = 0}) async {
    final data = await get(
        '/api/chat/messages?with=${Uri.encodeQueryComponent(withUser)}&after=$after&receipts=1');
    final map = Map<String, dynamic>.from(data as Map);
    final list = (map['messages'] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    await _decryptMessages(withUser, list);
    return {
      'messages': list,
      'peerDeliveredAt': (map['peerDeliveredAt'] as num?)?.toInt() ?? 0,
      'peerReadAt': (map['peerReadAt'] as num?)?.toInt() ?? 0,
      'presence': map['presence'] is Map
          ? Map<String, dynamic>.from(map['presence'] as Map)
          : null,
      'profile': map['profile'] is Map
          ? Map<String, dynamic>.from(map['profile'] as Map)
          : null,
      'group': map['group'] is Map
          ? Map<String, dynamic>.from(map['group'] as Map)
          : null,
    };
  }

  static Future<List<Map<String, dynamic>>> messages(String withUser,
      {int after = 0}) async {
    final data = await get(
        '/api/chat/messages?with=${Uri.encodeQueryComponent(withUser)}&after=$after');
    final list = (data as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    await _decryptMessages(withUser, list);
    return list;
  }

  static Future<Map<String, dynamic>?> _encryptReply(
      String to, Map<String, dynamic>? replyTo) async {
    if (replyTo == null) return null;
    final text = replyTo['text']?.toString() ?? '';
    return {
      'id': replyTo['id'],
      'from': replyTo['from'],
      'text': isGroupRef(to) ? text : await E2ee.encryptFor(to, text),
    };
  }

  static Future<void> sendText(String to, String body,
      {Map<String, dynamic>? replyTo, bool forwarded = false}) async {
    // Grup mesajları uçtan uca şifreli değildir (çok taraflı anahtar yok).
    final payload = isGroupRef(to) ? body : await E2ee.encryptFor(to, body);
    await post('/api/chat/message', {
      'to': to,
      'type': 'text',
      'body': payload,
      if (replyTo != null) 'replyTo': await _encryptReply(to, replyTo),
      if (forwarded) 'forwarded': true,
    });
  }

  static Future<void> editMessage(
      String withUser, String id, String body) async {
    final payload =
        isGroupRef(withUser) ? body : await E2ee.encryptFor(withUser, body);
    await post('/api/chat/message/edit',
        {'with': withUser, 'id': id, 'body': payload});
  }

  static Future<void> deleteMessage(String withUser, String id) async {
    await post('/api/chat/message/delete', {'with': withUser, 'id': id});
  }

  static Future<void> reactMessage(
      String withUser, String id, String emoji) async {
    await post('/api/chat/message/react',
        {'with': withUser, 'id': id, 'emoji': emoji});
  }

  // --- Gruplar ---
  static Future<Map<String, dynamic>> createGroup(
      String name, List<String> members) async {
    final data =
        await post('/api/chat/group', {'name': name, 'members': members});
    return Map<String, dynamic>.from(
        (data as Map)['group'] as Map);
  }

  static Future<Map<String, dynamic>> groupInfo(String ref) async {
    final id = ref.startsWith('group:') ? ref.substring(6) : ref;
    final data =
        await get('/api/chat/group?id=${Uri.encodeQueryComponent(id)}');
    return Map<String, dynamic>.from((data as Map)['group'] as Map);
  }

  static Future<void> groupMember(
      String ref, String action, [String? username]) async {
    await post('/api/chat/group/member', {
      'group': ref,
      'action': action,
      if (username != null) 'username': username,
    });
  }

  // --- Presence / profil ---
  static Future<void> presence([String? typingWith]) async {
    try {
      await post('/api/chat/presence', {'typingWith': typingWith});
    } catch (_) {}
  }

  static Future<Map<String, dynamic>> chatProfile([String? user]) async {
    final data = await get(user == null
        ? '/api/chat/profile'
        : '/api/chat/profile?user=${Uri.encodeQueryComponent(user)}');
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<void> saveChatProfile(
      {String? status, String? photo}) async {
    await post('/api/chat/profile', {
      if (status != null) 'status': status,
      if (photo != null) 'photo': photo,
    });
  }

  static Future<void> sendSignal(String to, Map<String, dynamic> signal) async {
    await post('/api/chat/message',
        {'to': to, 'type': 'signal', 'body': jsonEncode(signal)});
  }

  static Future<void> sendMedia(
      String to, String kind, String mime, String base64Data,
      {int durationSec = 0,
      Map<String, dynamic>? replyTo,
      bool forwarded = false}) async {
    await post('/api/chat/media', {
      'to': to,
      'kind': kind,
      'mime': mime,
      'data': base64Data,
      if (durationSec > 0) 'durationSec': durationSec,
      if (replyTo != null) 'replyTo': await _encryptReply(to, replyTo),
      if (forwarded) 'forwarded': true,
    });
  }

  static Future<Map<String, dynamic>> media(String id) async {
    final data = await get('/api/chat/media?id=${Uri.encodeQueryComponent(id)}');
    return Map<String, dynamic>.from(data as Map);
  }

  static Future<void> markRead(String withUser) async {
    await post('/api/chat/read', {'with': withUser});
  }
}

class ApiException implements Exception {
  final String message;
  final int status;
  ApiException(this.message, this.status);
  @override
  String toString() => message;
}
