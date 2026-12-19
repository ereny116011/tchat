import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api.dart';
import '../call.dart';
import 'chat_screen.dart';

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
  Timer? _timer;
  final Set<String> _seenOffers = {};
  int _signalSince = DateTime.now().millisecondsSinceEpoch;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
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
      if (!mounted) return;
      setState(() {
        _conversations = convs;
        _friendsData = friends;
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
        actions: [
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
      body: _tab == 0 ? _conversationsTab() : _friendsTab(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: [
          const NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline), label: 'Sohbetler'),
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
    return CircleAvatar(
      backgroundColor: const Color(0xFF16A34A),
      foregroundImage:
          (icon != null && icon.startsWith('http')) ? NetworkImage(icon) : null,
      child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?',
          style: const TextStyle(color: Colors.white)),
    );
  }

  Widget _conversationsTab() {
    if (_conversations.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
              'Henüz sohbet yok.\nArkadaşlar sekmesinden arkadaş ekleyip mesajlaşmaya başla.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return ListView.builder(
      itemCount: _conversations.length,
      itemBuilder: (context, i) {
        final c = _conversations[i];
        final unread = (c['unread'] as num?)?.toInt() ?? 0;
        final lastAt = (c['lastAt'] as num?)?.toInt() ?? 0;
        final time = DateTime.fromMillisecondsSinceEpoch(lastAt);
        return ListTile(
          leading: _avatar(c['with'].toString(), c['icon']?.toString()),
          title: Text(c['with'].toString(),
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(c['lastText']?.toString() ?? '',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                  '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey)),
              if (unread > 0)
                Badge(label: Text('$unread')),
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

  Widget _friendsTab() {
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
              backgroundColor: const Color(0xFF16A34A)),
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
                    icon: const Icon(Icons.check, color: Color(0xFF16A34A)),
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
                Widget trailing;
                if (status == 'accepted') {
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
                        backgroundColor: const Color(0xFF16A34A)),
                    child: const Text('Ekle'),
                  );
                }
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFF16A34A),
                    child: Text(
                        u['username'].toString().isNotEmpty
                            ? u['username'].toString()[0].toUpperCase()
                            : '?',
                        style: const TextStyle(color: Colors.white)),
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
