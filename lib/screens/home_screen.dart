import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api.dart';
import '../call.dart';
import '../call_history.dart';
import '../settings.dart';
import '../sounds.dart';
import 'chat_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final VoidCallback onLoggedOut;
  final VoidCallback onToggleTheme;
  const HomeScreen(
      {super.key, required this.onLoggedOut, required this.onToggleTheme});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  List<Map<String, dynamic>> _conversations = [];
  Map<String, dynamic> _friendsData = {};
  List<Map<String, dynamic>> _callHistory = [];
  int _lastUnreadTotal = -1;
  String _chatQuery = '';
  Timer? _timer;
  final Set<String> _seenOffers = {};
  int _signalSince = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final convs = await Api.conversations();
      final friends = await Api.friends();
      final history = await CallHistory.load();
      if (!mounted) return;
      final unreadTotal = convs.fold<int>(
          0, (sum, c) => sum + ((c['unread'] as num?)?.toInt() ?? 0));
      if (_lastUnreadTotal >= 0 && unreadTotal > _lastUnreadTotal) {
        Sounds.play(AppSettings.instance.notificationSound);
      }
      _lastUnreadTotal = unreadTotal;
      setState(() {
        _conversations = convs;
        _friendsData = friends;
        _callHistory = history;
      });
      await _checkIncomingCalls(friends);
    } catch (e) {
      if (e is ApiException && e.status == 401) {
        await Api.clearToken();
        widget.onLoggedOut();
      }
    }
  }

  /// Arkadaşlardan gelen arama tekliflerini yoklar.
  Future<void> _checkIncomingCalls(Map<String, dynamic> friendsData) async {
    if (CallManager.instance.inCall) return;
    final friends = _listOf(friendsData['friends']);
    for (final f in friends) {
      final name = f['username'].toString();
      try {
        final msgs = await Api.messages(name, after: _signalSince);
        for (final m in msgs) {
          if (m['type'] != 'signal' || m['from'] == Api.username) continue;
          final id = m['id'].toString();
          if (_seenOffers.contains(id)) continue;
          _seenOffers.add(id);
          Map<String, dynamic> signal;
          try {
            signal = Map<String, dynamic>.from(
                jsonDecode(m['body'].toString()) as Map);
          } catch (_) {
            continue;
          }
          if (signal['kind'] == 'offer' && mounted) {
            await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => IncomingCallScreen(
                    from: name,
                    offerSdp: signal['sdp'].toString(),
                    video: signal['video'] == true),
              ),
            );
            return;
          }
        }
      } catch (_) {
        // Bir arkadaşın yoklaması başarısızsa diğerlerine geçilir.
      }
    }
    _signalSince = DateTime.now().millisecondsSinceEpoch - 5000;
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
                await CallHistory.clear();
                _refresh();
              },
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: 'Ayarlar',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.brightness_6),
            tooltip: 'Tema',
            onPressed: widget.onToggleTheme,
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
                  value: 'me',
                  enabled: false,
                  child: Text(Api.username ?? '')),
              const PopupMenuItem(value: 'logout', child: Text('Çıkış Yap')),
            ],
          ),
        ],
      ),
      body: _tab == 0
          ? _conversationsTab()
          : (_tab == 1 ? _callsTab() : _friendsTab()),
      floatingActionButton: _tab == 2
          ? null
          : FloatingActionButton(
              backgroundColor: AppSettings.instance.seedColor,
              tooltip: _tab == 0 ? 'Yeni sohbet' : 'Yeni arama',
              onPressed: () => _pickFriend(callMode: _tab == 1),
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

  Widget _avatar(String name, String? icon) {
    final seed = AppSettings.instance.seedColor;
    return CircleAvatar(
      radius: 26,
      backgroundColor: seed.withValues(alpha: 0.16),
      foregroundImage:
          (icon != null && icon.startsWith('http')) ? NetworkImage(icon) : null,
      child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
          style: TextStyle(
              color: seed, fontSize: 19, fontWeight: FontWeight.w800)),
    );
  }

  Widget _conversationsTab() {
    final query = _chatQuery.trim().toLowerCase();
    final visible = query.isEmpty
        ? _conversations
        : _conversations
            .where((c) =>
                c['with'].toString().toLowerCase().contains(query) ||
                (c['lastText']?.toString().toLowerCase().contains(query) ??
                    false))
            .toList();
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
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const Divider(indent: 88, endIndent: 16),
      itemBuilder: (context, i) {
        final c = visible[i];
        final unread = (c['unread'] as num?)?.toInt() ?? 0;
        final lastAt = (c['lastAt'] as num?)?.toInt() ?? 0;
        final time = DateTime.fromMillisecondsSinceEpoch(lastAt);
        return ListTile(
          leading: _avatar(c['with'].toString(), c['icon']?.toString()),
          title: Text(c['with'].toString(),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(
              (c['lastFrom'] == Api.username ? 'Sen: ' : '') +
                  (c['lastText']?.toString() ?? ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                  '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          unread > 0 ? FontWeight.w800 : FontWeight.w500,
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
                          fontWeight: FontWeight.w800)),
                )
              else
                const SizedBox(height: 18),
            ],
          ),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute(
                  builder: (_) => ChatScreen(peer: c['with'].toString())),
            );
            _refresh();
          },
        );
      },
    );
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Önce arkadaş eklemelisin.')));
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
    final at = DateTime.fromMillisecondsSinceEpoch(
        (e['at'] as num?)?.toInt() ?? 0);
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
        final missed =
            e['status'] == 'missed' || e['status'] == 'rejected';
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
                icon: Icon(Icons.videocam, color: AppSettings.instance.seedColor),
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
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          for (final f in incoming)
            ListTile(
              leading: _avatar(f['username'].toString(), f['icon']?.toString()),
              title: Text(f['username'].toString()),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: Icon(Icons.check, color: AppSettings.instance.seedColor),
                    tooltip: 'Kabul et',
                    onPressed: () async {
                      await Api.friendAction(
                          f['username'].toString(), 'accept');
                      _refresh();
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.red),
                    tooltip: 'Reddet',
                    onPressed: () async {
                      await Api.friendAction(
                          f['username'].toString(), 'reject');
                      _refresh();
                    },
                  ),
                ],
              ),
            ),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text('Arkadaşlarım',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        if (friends.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('Henüz arkadaşın yok.'),
          ),
        for (final f in friends)
          ListTile(
            leading: _avatar(f['username'].toString(), f['icon']?.toString()),
            title: Text(f['username'].toString()),
            trailing: PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'remove') {
                  await Api.friendAction(f['username'].toString(), 'remove');
                  _refresh();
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
                    builder: (_) =>
                        ChatScreen(peer: f['username'].toString())),
              );
              _refresh();
            },
          ),
        if (outgoing.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 20, 4, 8),
            child: Text('Gönderilen İstekler',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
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
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      if (q.trim().length < 2) {
        setState(() => _results = []);
        return;
      }
      setState(() => _busy = true);
      try {
        final r = await Api.searchUsers(q.trim());
        if (mounted) setState(() => _results = r);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      } finally {
        if (mounted) setState(() => _busy = false);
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
            child: ListView.builder(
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
                      await Api.friendAction(
                          u['username'].toString(), 'accept');
                      _onChanged(_query.text);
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
                  leading: CircleAvatar(
                    backgroundColor: AppSettings.instance.seedColor.withValues(alpha: 0.16),
                    child: Text(
                        u['username'].toString().isNotEmpty
                            ? u['username'].toString()[0].toUpperCase()
                            : '?',
                        style: TextStyle(color: AppSettings.instance.seedColor, fontWeight: FontWeight.w800)),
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
          final icon = f['icon']?.toString();
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: AppSettings.instance.seedColor.withValues(alpha: 0.16),
              foregroundImage: (icon != null && icon.startsWith('http'))
                  ? NetworkImage(icon)
                  : null,
              child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: TextStyle(color: AppSettings.instance.seedColor, fontWeight: FontWeight.w800)),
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
