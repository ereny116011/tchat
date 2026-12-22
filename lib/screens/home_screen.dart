import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api.dart';
import '../avatar.dart';
import '../call.dart';
import '../chat_prefs.dart';
import '../notifications.dart';
import '../call_history.dart';
import '../settings.dart';
import '../sounds.dart';
import 'chat_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onLoggedOut;
  const HomeScreen({super.key, required this.onLoggedOut});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _tab = 0;
  List<Map<String, dynamic>> _conversations = [];
  Map<String, dynamic> _friendsData = {};
  List<Map<String, dynamic>> _callHistory = [];
  int _lastUnreadTotal = -1;
  Map<String, int> _lastUnreadByChat = {};
  String _chatQuery = '';
  Timer? _timer;
  final Set<String> _seenOffers = {};
  int _signalSince = DateTime.now().millisecondsSinceEpoch;
  bool _refreshing = false;
  bool _foreground = true;
  bool _loading = true;
  String? _error;
  String _lastSignature = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ChatPrefs.load().then((_) {
      if (mounted) setState(() {});
    });
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      // Uygulama arka plandayken yoklama yapılmaz (pil + ağ tasarrufu).
      if (_foreground) _refresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground && !_foreground) {
      _foreground = true;
      _refresh();
    } else {
      _foreground = foreground;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  void _snack(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _friendAction(String user, String action) async {
    try {
      await Api.friendAction(user, action);
      _refresh();
    } catch (e) {
      _snack(e.toString());
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return; // Önceki yoklama bitmeden yenisini başlatma.
    _refreshing = true;
    try {
      Api.presence();
      // Üç istek sırayla değil aynı anda gider.
      final results = await Future.wait([
        Api.conversations(),
        Api.friends(),
        CallHistory.load(),
      ]);
      final convs = results[0] as List<Map<String, dynamic>>;
      final friends = results[1] as Map<String, dynamic>;
      final history = results[2] as List<Map<String, dynamic>>;
      if (!mounted) return;
      final unreadTotal = convs.fold<int>(
          0, (sum, c) => sum + ((c['unread'] as num?)?.toInt() ?? 0));
      if (_lastUnreadTotal >= 0 && unreadTotal > _lastUnreadTotal) {
        var sesCal = false;
        for (final c in convs) {
          final id = c['with'].toString();
          final unread = (c['unread'] as num?)?.toInt() ?? 0;
          final onceki = _lastUnreadByChat[id] ?? 0;
          if (unread > onceki &&
              !ChatPrefs.muted.contains(id) &&
              ChatScreen.openPeer != id) {
            sesCal = true;
            Notifications.show(
              (c['name'] ?? c['with']).toString(),
              _previewText(c).isEmpty
                  ? 'Yeni mesaj'
                  : c['isGroup'] == true
                      ? '${c['lastFrom']}: ${_previewText(c)}'
                      : _previewText(c),
            );
          }
        }
        if (sesCal) Sounds.play(AppSettings.instance.notificationSound);
      }
      _lastUnreadTotal = unreadTotal;
      _lastUnreadByChat = {
        for (final c in convs)
          c['with'].toString(): (c['unread'] as num?)?.toInt() ?? 0
      };
      // Veri değişmediyse ekranı yeniden çizme.
      final signature = _signature(convs, friends, history);
      if (signature != _lastSignature || _loading || _error != null) {
        _lastSignature = signature;
        setState(() {
          _conversations = convs;
          _friendsData = friends;
          _callHistory = history;
          _loading = false;
          _error = null;
        });
      }
      await _checkIncomingCalls(friends);
    } catch (e) {
      if (e is ApiException && e.status == 401) {
        await Api.clearToken();
        if (mounted) widget.onLoggedOut();
      } else if (mounted) {
        setState(() {
          _loading = false;
          _error = e.toString();
        });
      }
    } finally {
      _refreshing = false;
    }
  }

  String _signature(List<Map<String, dynamic>> convs,
      Map<String, dynamic> friends, List<Map<String, dynamic>> history) {
    final b = StringBuffer();
    for (final c in convs) {
      final presence = c['presence'];
      b.write('${c['with']}|${c['name']}|${c['lastAt']}|${c['unread']}|'
          '${c['lastText']}|${c['photo']?.toString().length}|'
          '${presence is Map ? '${presence['online']}/${presence['typingWith']}' : ''};');
    }
    b.write('#${_listOf(friends['friends']).length}'
        '/${_listOf(friends['incoming']).length}'
        '/${_listOf(friends['outgoing']).length}');
    for (final f in _listOf(friends['friends'])) {
      final presence = f['presence'];
      b.write('${f['username']}:${presence is Map ? presence['online'] : ''}'
          ':${f['status']}:${f['photo']?.toString().length};');
    }
    for (final f in _listOf(friends['incoming'])) {
      b.write('gelen:${f['username']};');
    }
    for (final f in _listOf(friends['outgoing'])) {
      b.write('giden:${f['username']};');
    }
    b.write('#${history.length}:${history.isEmpty ? 0 : history.first['at']}');
    return b.toString();
  }

  /// Şifreli önizleme metni ham hâliyle gösterilmez.
  String _previewText(Map<String, dynamic> c) {
    final text = c['lastText']?.toString() ?? '';
    if (text.startsWith('e2ee1:')) return 'Şifreli mesaj';
    return text;
  }

  /// Arkadaşlardan gelen arama tekliflerini yoklar.
  /// Arkadaşlar sırayla değil aynı anda sorgulanır ve yalnızca sinyal
  /// mesajları çekilir (metinler çözülmez).
  Future<void> _checkIncomingCalls(Map<String, dynamic> friendsData) async {
    if (CallManager.instance.inCall) return;
    final friends = _listOf(friendsData['friends']);
    if (friends.isEmpty) return;
    final since = _signalSince;
    _signalSince = DateTime.now().millisecondsSinceEpoch - 10000;
    if (_seenOffers.length > 200) _seenOffers.clear();
    final offers = await Future.wait(friends.map((f) async {
      final name = f['username'].toString();
      try {
        final msgs = await Api.signals(name, after: since);
        for (final m in msgs) {
          if (m['from'] == Api.username) continue;
          final id = m['id'].toString();
          if (!_seenOffers.add(id)) continue;
          try {
            final signal = Map<String, dynamic>.from(
                jsonDecode(m['body'].toString()) as Map);
            if (signal['kind'] == 'offer') {
              return (name: name, signal: signal);
            }
          } catch (_) {
            continue;
          }
        }
      } catch (_) {
        // Bir arkadaşın yoklaması başarısızsa diğerleri etkilenmez.
      }
      return null;
    }));
    for (final offer in offers) {
      if (offer == null || !mounted) continue;
      if (CallManager.instance.inCall) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => IncomingCallScreen(
              from: offer.name,
              offerSdp: offer.signal['sdp'].toString(),
              video: offer.signal['video'] == true),
        ),
      );
      return;
    }
  }

  List<Map<String, dynamic>> _listOf(dynamic v) {
    if (v is! List) return [];
    return v.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  int get _incomingCount => _listOf(_friendsData['incoming']).length;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('TChat'),
        titleSpacing: 20,
        actions: [
          if (_tab == 1 && _callHistory.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Arama geçmişini temizle',
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('Arama geçmişini temizle'),
                    content: const Text(
                        'Tüm arama geçmişi silinsin mi? Bu geri alınamaz.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('Vazgeç')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('Temizle')),
                    ],
                  ),
                );
                if (ok == true) {
                  await CallHistory.clear();
                  _lastSignature = '';
                  _refresh();
                }
              },
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Ayarlar',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) =>
                      SettingsScreen(onLoggedOut: widget.onLoggedOut)),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'logout') {
                await Api.logout();
                widget.onLoggedOut();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: 'me', enabled: false, child: Text(Api.username ?? '')),
              const PopupMenuItem(value: 'logout', child: Text('Çıkış Yap')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                if (_error != null)
                  MaterialBanner(
                    content: Text(_error!),
                    actions: [
                      TextButton(
                          onPressed: _refresh,
                          child: const Text('Tekrar dene')),
                    ],
                  ),
                Expanded(
                  child: _tab == 0
                      ? _conversationsTab()
                      : (_tab == 1 ? _callsTab() : _friendsTab()),
                ),
              ],
            ),
      floatingActionButton: _tab == 2
          ? null
          : FloatingActionButton(
              backgroundColor: AppSettings.instance.seedColor,
              tooltip: _tab == 0 ? 'Yeni sohbet' : 'Yeni arama',
              onPressed: () =>
                  _tab == 0 ? _newChatMenu() : _pickFriend(callMode: true),
              child: Icon(_tab == 0 ? Icons.chat : Icons.add_call,
                  color: Colors.white),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline), label: 'Sohbetler'),
          const NavigationDestination(
              icon: Icon(Icons.call_outlined), label: 'Aramalar'),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _incomingCount > 0,
              label: Text('$_incomingCount'),
              child: const Icon(Icons.people_outline),
            ),
            label: 'Arkadaşlar',
          ),
        ],
      ),
    );
  }

  Widget _avatar(String name, String? icon,
      {bool online = false, bool isGroup = false}) {
    return UserAvatar(
        name: name, photo: icon, online: online, isGroup: isGroup);
  }

  Future<void> _newChatMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.chat_bubble_outline),
              title: const Text('Yeni sohbet'),
              onTap: () => Navigator.pop(context, 'chat'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: const Text('Yeni grup'),
              onTap: () => Navigator.pop(context, 'group'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == 'chat') {
      await _pickFriend(callMode: false);
    } else if (choice == 'group' && mounted) {
      final friends = _listOf(_friendsData['friends']);
      if (friends.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Grup için önce arkadaş eklemelisin.')));
        return;
      }
      final ref = await Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => _CreateGroupScreen(friends: friends)),
      );
      if (ref != null && mounted) await _openChat(ref);
    }
  }

  void _conversationMenu(Map<String, dynamic> c) {
    final id = c['with'].toString();
    final title = (c['name'] ?? c['with']).toString();
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600)),
              ),
            ),
            ListTile(
              leading: Icon(ChatPrefs.pinned.contains(id)
                  ? Icons.push_pin
                  : Icons.push_pin_outlined),
              title: Text(ChatPrefs.pinned.contains(id)
                  ? 'Sabitlemeyi kaldır'
                  : 'Sabitle'),
              onTap: () async {
                await ChatPrefs.toggle(ChatPrefs.pinned, id);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              leading: Icon(ChatPrefs.muted.contains(id)
                  ? Icons.notifications_off
                  : Icons.notifications_off_outlined),
              title: Text(ChatPrefs.muted.contains(id)
                  ? 'Sessize almayı kaldır'
                  : 'Sessize al'),
              onTap: () async {
                await ChatPrefs.toggle(ChatPrefs.muted, id);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                if (mounted) setState(() {});
              },
            ),
            ListTile(
              leading: Icon(ChatPrefs.archived.contains(id)
                  ? Icons.unarchive_outlined
                  : Icons.archive_outlined),
              title: Text(ChatPrefs.archived.contains(id)
                  ? 'Arşivden çıkar'
                  : 'Arşivle'),
              onTap: () async {
                await ChatPrefs.toggle(ChatPrefs.archived, id);
                if (sheetContext.mounted) Navigator.pop(sheetContext);
                if (mounted) setState(() {});
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _conversationsTab() {
    final query = _chatQuery.trim().toLowerCase();
    bool matches(Map<String, dynamic> c) =>
        query.isEmpty ||
        (c['name'] ?? c['with']).toString().toLowerCase().contains(query) ||
        (c['lastText']?.toString().toLowerCase().contains(query) ?? false);
    final visible = _conversations
        .where((c) =>
            matches(c) && !ChatPrefs.archived.contains(c['with'].toString()))
        .toList()
      ..sort((a, b) {
        final pa = ChatPrefs.pinned.contains(a['with'].toString()) ? 0 : 1;
        final pb = ChatPrefs.pinned.contains(b['with'].toString()) ? 0 : 1;
        if (pa != pb) return pa - pb;
        return ((b['lastAt'] as num?) ?? 0)
            .compareTo((a['lastAt'] as num?) ?? 0);
      });
    final archivedCount = _conversations
        .where((c) => ChatPrefs.archived.contains(c['with'].toString()))
        .length;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                onChanged: (v) => setState(() => _chatQuery = v),
                decoration: const InputDecoration(
                  hintText: 'Sohbetlerde ara',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
              ),
            ),
            if (archivedCount > 0)
              ListTile(
                leading: const Icon(Icons.archive_outlined),
                title: const Text('Arşivlenmiş'),
                trailing: Text('$archivedCount'),
                onTap: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => _ArchivedScreen(
                            conversations: _conversations
                                .where((c) => ChatPrefs.archived
                                    .contains(c['with'].toString()))
                                .toList())),
                  );
                  _refresh();
                },
              ),
            Expanded(child: _conversationList(visible)),
          ],
        ),
      ),
    );
  }

  Widget _conversationList(List<Map<String, dynamic>> visible) {
    if (visible.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
              _chatQuery.isEmpty
                  ? 'Henüz sohbet yok.\nArkadaşlar sekmesinden arkadaş ekleyip mesajlaşmaya başla.'
                  : 'Aramanla eşleşen sohbet yok.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: visible.length,
        separatorBuilder: (_, __) => const Divider(indent: 88, endIndent: 16),
        itemBuilder: (context, i) {
          final c = visible[i];
          final unread = (c['unread'] as num?)?.toInt() ?? 0;
          final lastAt = (c['lastAt'] as num?)?.toInt() ?? 0;
          final time = DateTime.fromMillisecondsSinceEpoch(lastAt);
          final isGroup = c['isGroup'] == true;
          final title = (c['name'] ?? c['with']).toString();
          final presence = c['presence'] is Map
              ? Map<String, dynamic>.from(c['presence'] as Map)
              : null;
          final typing = presence?['typingWith'] == Api.username;
          return ListTile(
            leading: _avatar(
                title,
                (c['photo']?.toString().isNotEmpty ?? false)
                    ? c['photo'].toString()
                    : c['icon']?.toString(),
                online: presence?['online'] == true,
                isGroup: isGroup),
            title: Row(
              children: [
                Flexible(
                  child: Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                if (ChatPrefs.pinned.contains(c['with'].toString())) ...[
                  const SizedBox(width: 5),
                  const Icon(Icons.push_pin, size: 14, color: Colors.grey),
                ],
                if (ChatPrefs.muted.contains(c['with'].toString())) ...[
                  const SizedBox(width: 5),
                  const Icon(Icons.notifications_off,
                      size: 14, color: Colors.grey),
                ],
              ],
            ),
            subtitle: Text(typing ? 'yazıyor...' : _subtitleText(c, isGroup),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typing
                    ? TextStyle(
                        color: AppSettings.instance.seedColor,
                        fontWeight: FontWeight.w600)
                    : null),
            onLongPress: () => _conversationMenu(c),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_listTime(time),
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            unread > 0 ? FontWeight.w600 : FontWeight.w500,
                        color: unread > 0
                            ? AppSettings.instance.seedColor
                            : Colors.grey)),
                const SizedBox(height: 5),
                if (unread > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppSettings.instance.seedColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text('$unread',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600)),
                  )
                else
                  const SizedBox(height: 18),
              ],
            ),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) => ChatScreen(
                        peer: c['with'].toString(),
                        title: title,
                        photo: c['photo']?.toString())),
              );
              _refresh();
            },
          );
        },
      ),
    );
  }

  String _subtitleText(Map<String, dynamic> c, bool isGroup) {
    final preview = _previewText(c);
    if (preview.isEmpty) return '';
    if (c['lastFrom'] == Api.username) return 'Sen: $preview';
    if (isGroup) return '${c['lastFrom']}: $preview';
    return preview;
  }

  /// Bugünse saat, dünse "Dün", daha eskiyse tarih.
  String _listTime(DateTime time) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(time.year, time.month, time.day);
    if (day == today) {
      return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    }
    if (day == today.subtract(const Duration(days: 1))) return 'Dün';
    return '${time.day.toString().padLeft(2, '0')}.${time.month.toString().padLeft(2, '0')}.${time.year}';
  }

  Future<void> _openChat(String peer) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ChatScreen(peer: peer)),
    );
    _refresh();
  }

  Future<void> _startCall(String peer, {bool video = false}) async {
    try {
      await CallManager.instance.startCall(peer, video: video);
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => CallScreen(peer: peer)),
        );
      }
      _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  /// Yeni sohbet / yeni arama: arkadaş listesinden kişi seçtirir.
  Future<void> _pickFriend({required bool callMode}) async {
    final friends = _listOf(_friendsData['friends']);
    if (friends.isEmpty) {
      setState(() => _tab = 2);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Önce arkadaş eklemelisin.')));
      return;
    }
    final picked = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (_) => _PickFriendScreen(
            title: callMode ? 'Yeni arama' : 'Yeni sohbet',
            friends: friends,
            callMode: callMode),
      ),
    );
    if (picked == null || !mounted) return;
    final peer = picked['peer'].toString();
    if (callMode) {
      await _startCall(peer, video: picked['video'] == true);
    } else {
      await _openChat(peer);
    }
  }

  String _callStatusText(Map<String, dynamic> e) {
    final at =
        DateTime.fromMillisecondsSinceEpoch((e['at'] as num?)?.toInt() ?? 0);
    final now = DateTime.now();
    final sameDay =
        at.year == now.year && at.month == now.month && at.day == now.day;
    final date = sameDay
        ? 'Bugün'
        : '${at.day.toString().padLeft(2, '0')}.${at.month.toString().padLeft(2, '0')}.${at.year}';
    final time =
        '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final direction = e['direction'] == 'incoming' ? 'Gelen' : 'Giden';
    final kind = e['video'] == true ? 'görüntülü' : 'sesli';
    final status = switch (e['status']) {
      'missed' => 'cevapsız',
      'rejected' => 'reddedildi',
      'no_answer' => 'cevap yok',
      _ => '',
    };
    final dur = (e['durationSec'] as num?)?.toInt() ?? 0;
    final durText = dur > 0
        ? ' · ${(dur ~/ 60).toString().padLeft(2, '0')}:${(dur % 60).toString().padLeft(2, '0')}'
        : '';
    return '$direction $kind arama${status.isEmpty ? '' : ' · $status'}$durText\n$date $time';
  }

  Widget _callsTab() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: _callsList(),
      ),
    );
  }

  Widget _callsList() {
    if (_callHistory.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              'Henüz arama yok.\nSağ alttaki düğmeden sesli veya görüntülü arama başlatabilirsin.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return ListView.builder(
      itemCount: _callHistory.length,
      itemBuilder: (context, i) {
        final e = _callHistory[i];
        final peer = e['peer'].toString();
        final missed = e['status'] == 'missed' || e['status'] == 'rejected';
        return ListTile(
          leading: _avatar(peer, null),
          title: Text(peer,
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: missed ? Colors.red : null)),
          subtitle: Text(_callStatusText(e)),
          isThreeLine: true,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: Icon(Icons.call, color: AppSettings.instance.seedColor),
                tooltip: 'Sesli ara',
                onPressed: () => _startCall(peer),
              ),
              IconButton(
                icon:
                    Icon(Icons.videocam, color: AppSettings.instance.seedColor),
                tooltip: 'Görüntülü ara',
                onPressed: () => _startCall(peer, video: true),
              ),
            ],
          ),
          onTap: () => _openChat(peer),
        );
      },
    );
  }

  Widget _friendsTab() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: _friendsList(),
      ),
    );
  }

  Widget _friendsList() {
    final friends = _listOf(_friendsData['friends']);
    final incoming = _listOf(_friendsData['incoming']);
    final outgoing = _listOf(_friendsData['outgoing']);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        FilledButton.icon(
          onPressed: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const _SearchScreen()),
            );
            _refresh();
          },
          style: FilledButton.styleFrom(
              backgroundColor: AppSettings.instance.seedColor),
          icon: const Icon(Icons.person_add),
          label: const Text('Arkadaş Ara ve Ekle'),
        ),
        if (incoming.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
            child: Text('Gelen İstekler',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          for (final f in incoming)
            ListTile(
              leading: _avatar(f['username'].toString(), f['icon']?.toString()),
              title: Text(f['username'].toString()),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.check,
                        color: AppSettings.instance.seedColor),
                    tooltip: 'Kabul et',
                    onPressed: () =>
                        _friendAction(f['username'].toString(), 'accept'),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.red),
                    tooltip: 'Reddet',
                    onPressed: () =>
                        _friendAction(f['username'].toString(), 'reject'),
                  ),
                ],
              ),
            ),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text('Arkadaşlarım',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        if (friends.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Henüz arkadaşın yok.'),
          ),
        for (final f in friends)
          ListTile(
            leading: _avatar(
                f['username'].toString(),
                (f['photo']?.toString().isNotEmpty ?? false)
                    ? f['photo'].toString()
                    : f['icon']?.toString(),
                online: (f['presence'] is Map &&
                    (f['presence'] as Map)['online'] == true)),
            title: Text(f['username'].toString()),
            subtitle: (f['status']?.toString().isNotEmpty ?? false)
                ? Text(f['status'].toString(),
                    maxLines: 1, overflow: TextOverflow.ellipsis)
                : null,
            trailing: PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'remove') {
                  _friendAction(f['username'].toString(), 'remove');
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: 'remove', child: Text('Arkadaşlıktan Çıkar')),
              ],
            ),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) => ChatScreen(peer: f['username'].toString())),
              );
              _refresh();
            },
          ),
        if (outgoing.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
            child: Text('Gönderilen İstekler',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
          for (final f in outgoing)
            ListTile(
              leading: _avatar(f['username'].toString(), f['icon']?.toString()),
              title: Text(f['username'].toString()),
              subtitle: const Text('Onay bekliyor'),
            ),
        ],
      ],
    );
  }
}

class _SearchScreen extends StatefulWidget {
  const _SearchScreen();

  @override
  State<_SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<_SearchScreen> {
  final _query = TextEditingController();
  List<Map<String, dynamic>> _results = [];
  bool _busy = false;
  bool _searched = false;
  int _searchSeq = 0;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    final seq = ++_searchSeq;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (q.trim().length < 2) {
        if (mounted) {
          setState(() {
            _results = [];
            _searched = false;
            _busy = false;
          });
        }
        return;
      }
      setState(() => _busy = true);
      try {
        final r = await Api.searchUsers(q.trim());
        // Eski aramanın cevabı yeni aramanın üstüne yazmasın.
        if (mounted && seq == _searchSeq) {
          setState(() {
            _results = r;
            _searched = true;
          });
        }
      } catch (e) {
        if (mounted && seq == _searchSeq) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      } finally {
        if (mounted && seq == _searchSeq) setState(() => _busy = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Arkadaş Ara')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _query,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Kullanıcı adı ara...',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: _onChanged,
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: !_busy && _results.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        _searched
                            ? 'Bu adla kullanıcı bulunamadı.'
                            : 'Aramak için en az 2 harf yaz.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final u = _results[i];
                      final status = u['friendStatus']?.toString() ?? 'none';
                      final isSelf = u['username'].toString().toLowerCase() ==
                          (Api.username ?? '').toLowerCase();
                      Widget trailing;
                      if (isSelf) {
                        trailing = const Text('Sen');
                      } else if (status == 'accepted') {
                        trailing = const Text('Arkadaş');
                      } else if (status == 'pending_out') {
                        trailing = const Text('İstek gönderildi');
                      } else if (status == 'pending_in') {
                        trailing = FilledButton(
                          onPressed: () async {
                            try {
                              await Api.friendAction(
                                  u['username'].toString(), 'accept');
                              _onChanged(_query.text);
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(e.toString())));
                              }
                            }
                          },
                          child: const Text('Kabul Et'),
                        );
                      } else {
                        trailing = FilledButton(
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final navigator = Navigator.of(context);
                            try {
                              await Api.friendAction(
                                  u['username'].toString(), 'request');
                              messenger.showSnackBar(SnackBar(
                                  content: Text(
                                      '${u['username']} kişisine arkadaşlık isteği gönderildi.')));
                              navigator.pop();
                            } catch (e) {
                              messenger.showSnackBar(
                                  SnackBar(content: Text(e.toString())));
                            }
                          },
                          style: FilledButton.styleFrom(
                              backgroundColor: AppSettings.instance.seedColor),
                          child: const Text('Ekle'),
                        );
                      }
                      return ListTile(
                        leading: UserAvatar(
                          name: u['username'].toString(),
                          photo: u['photo']?.toString(),
                          radius: 22,
                        ),
                        title: Text(u['username'].toString()),
                        subtitle: u['isAdmin'] == true
                            ? const Text('Yönetici')
                            : null,
                        trailing: trailing,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Yeni sohbet / yeni arama için arkadaş seçme ekranı.
class _PickFriendScreen extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> friends;
  final bool callMode;
  const _PickFriendScreen(
      {required this.title, required this.friends, required this.callMode});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView.builder(
        itemCount: friends.length,
        itemBuilder: (context, i) {
          final f = friends[i];
          final name = f['username'].toString();
          return ListTile(
            leading: UserAvatar(
              name: name,
              photo: (f['photo']?.toString().isNotEmpty ?? false)
                  ? f['photo'].toString()
                  : f['icon']?.toString(),
              radius: 22,
            ),
            title: Text(name),
            trailing: callMode
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(Icons.call,
                            color: AppSettings.instance.seedColor),
                        tooltip: 'Sesli ara',
                        onPressed: () => Navigator.of(context)
                            .pop({'peer': name, 'video': false}),
                      ),
                      IconButton(
                        icon: Icon(Icons.videocam,
                            color: AppSettings.instance.seedColor),
                        tooltip: 'Görüntülü ara',
                        onPressed: () => Navigator.of(context)
                            .pop({'peer': name, 'video': true}),
                      ),
                    ],
                  )
                : null,
            onTap: () =>
                Navigator.of(context).pop({'peer': name, 'video': false}),
          );
        },
      ),
    );
  }
}

/// Grup kurma: ad + arkadaşlardan üye seçimi.
class _CreateGroupScreen extends StatefulWidget {
  final List<Map<String, dynamic>> friends;
  const _CreateGroupScreen({required this.friends});

  @override
  State<_CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<_CreateGroupScreen> {
  final _name = TextEditingController();
  final Set<String> _selected = {};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty || _selected.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      final group =
          await Api.createGroup(_name.text.trim(), _selected.toList());
      if (mounted) Navigator.pop(context, 'group:${group['id']}');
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
    return Scaffold(
      appBar: AppBar(title: const Text('Yeni grup')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _name,
              autofocus: true,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'Grup adı',
                prefixIcon: Icon(Icons.group_outlined),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Üyeleri seç',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: widget.friends.length,
              itemBuilder: (context, i) {
                final f = widget.friends[i];
                final name = f['username'].toString();
                return CheckboxListTile(
                  secondary: UserAvatar(
                      name: name, photo: f['photo']?.toString(), radius: 20),
                  title: Text(name),
                  value: _selected.contains(name),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _selected.add(name);
                    } else {
                      _selected.remove(name);
                    }
                  }),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed:
                      _busy || _name.text.trim().isEmpty || _selected.isEmpty
                          ? null
                          : _create,
                  icon: const Icon(Icons.group_add),
                  label: Text(_busy
                      ? 'Kuruluyor...'
                      : 'Grubu kur (${_selected.length} üye)'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Arşivlenmiş sohbetler.
class _ArchivedScreen extends StatefulWidget {
  final List<Map<String, dynamic>> conversations;
  const _ArchivedScreen({required this.conversations});

  @override
  State<_ArchivedScreen> createState() => _ArchivedScreenState();
}

class _ArchivedScreenState extends State<_ArchivedScreen> {
  late final List<Map<String, dynamic>> _items = List.of(widget.conversations);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Arşivlenmiş')),
      body: _items.isEmpty
          ? const Center(child: Text('Arşivlenmiş sohbet yok.'))
          : ListView.builder(
              itemCount: _items.length,
              itemBuilder: (context, i) {
                final c = _items[i];
                final title = (c['name'] ?? c['with']).toString();
                return ListTile(
                  leading: UserAvatar(
                      name: title,
                      photo: c['photo']?.toString(),
                      isGroup: c['isGroup'] == true),
                  title: Text(title),
                  subtitle: Text(c['lastText']?.toString() ?? '',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    icon: const Icon(Icons.unarchive_outlined),
                    tooltip: 'Arşivden çıkar',
                    onPressed: () async {
                      await ChatPrefs.toggle(
                          ChatPrefs.archived, c['with'].toString());
                      if (mounted) setState(() => _items.removeAt(i));
                    },
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                        builder: (_) => ChatScreen(
                            peer: c['with'].toString(), title: title)),
                  ),
                );
              },
            ),
    );
  }
}
