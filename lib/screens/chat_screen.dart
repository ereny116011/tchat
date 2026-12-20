import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import '../api.dart';
import '../e2ee.dart';
import '../call.dart';
import '../settings.dart';
import '../sounds.dart';

class ChatScreen extends StatefulWidget {
  final String peer;
  const ChatScreen({super.key, required this.peer});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final List<Map<String, dynamic>> _messages = [];
  final Set<String> _ids = {};
  final Map<String, Future<Map<String, dynamic>>> _mediaCache = {};
  final _input = TextEditingController();
  final _scroll = ScrollController();
  Timer? _timer;
  bool _sending = false;
  bool _searching = false;
  final _searchInput = TextEditingController();
  int _peerDeliveredAt = 0;
  int _peerReadAt = 0;
  bool _firstLoad = true;
  List<int> _matchIndexes = [];
  int _currentMatch = -1;
  final Map<String, GlobalKey> _messageKeys = {};

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    _searchInput.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final after = _messages.isEmpty
          ? 0
          : (_messages.last['createdAt'] as num?)?.toInt() ?? 0;
      final result =
          await Api.messagesWithReceipts(widget.peer, after: after);
      final fresh = result['messages'] as List<Map<String, dynamic>>;
      final delivered = result['peerDeliveredAt'] as int;
      final read = result['peerReadAt'] as int;
      if (delivered != _peerDeliveredAt || read != _peerReadAt) {
        _peerDeliveredAt = delivered;
        _peerReadAt = read;
        if (mounted) setState(() {});
      }
      var added = false;
      for (final m in fresh) {
        if (m['type'] == 'signal') continue;
        if (_ids.add(m['id'].toString())) {
          // İyimser (geçici) kopyası varsa kaldır, sunucudaki aslı kalır.
          if (m['from'] == Api.username) {
            final tmpIndex = _messages.indexWhere((t) =>
                t['id'].toString().startsWith('tmp-') &&
                t['body'] == m['body']);
            if (tmpIndex >= 0) {
              _ids.remove(_messages[tmpIndex]['id'].toString());
              _messages.removeAt(tmpIndex);
            }
          }
          _messages.add(m);
          added = true;
        }
      }
      if (added &&
          !_firstLoad &&
          fresh.any((m) =>
              m['from'] != Api.username && m['type'] != 'signal')) {
        Sounds.play(AppSettings.instance.notificationSound);
      }
      _firstLoad = false;
      if (added && mounted) {
        _messages.sort((a, b) => ((a['createdAt'] as num?) ?? 0)
            .compareTo((b['createdAt'] as num?) ?? 0));
        setState(() {});
        _scrollToBottom();
        Api.markRead(widget.peer).then((_) {}, onError: (_) {});
      }
    } catch (_) {
      // Ağ hatasında sessizce bir sonraki yoklama beklenir.
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    _input.clear();
    // İyimser gösterim: mesaj sunucu cevabını beklemeden ekranda belirir.
    final tmpId = 'tmp-${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      _sending = true;
      _ids.add(tmpId);
      _messages.add({
        'id': tmpId,
        'from': Api.username,
        'type': 'text',
        'body': text,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
    _scrollToBottom();
    Sounds.play(AppSettings.instance.sendSound);
    try {
      await Api.sendText(widget.peer, text);
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _ids.remove(tmpId);
          _messages.removeWhere((m) => m['id'] == tmpId);
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _mimeFor(String path, String kind) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.webm')) return 'video/webm';
    return kind == 'image' ? 'image/jpeg' : 'video/mp4';
  }

  Future<void> _sendMediaBytes(
      List<int> bytes, String kind, String path) async {
    // Sunucu sınırı ~6MB base64; ham dosya ~4.5MB üstü reddedilir.
    if (bytes.length > 4500000) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Dosya çok büyük (en fazla yaklaşık 4,5 MB).')));
      }
      return;
    }
    setState(() => _sending = true);
    try {
      await Api.sendMedia(
          widget.peer, kind, _mimeFor(path, kind), base64Encode(bytes));
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickImage() async {
    final picked =
        await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    await _sendMediaBytes(await picked.readAsBytes(), 'image', picked.path);
  }

  Future<void> _pickVideo() async {
    final picked =
        await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (picked == null) return;
    await _sendMediaBytes(await picked.readAsBytes(), 'video', picked.path);
  }

  Future<void> _pickFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'mp4', 'mov', 'webm'],
    );
    if (file == null) return;
    final ext = (file.extension ?? '').toLowerCase();
    final kind = ['mp4', 'mov', 'webm'].contains(ext) ? 'video' : 'image';
    await _sendMediaBytes(await file.readAsBytes(), kind, file.name);
  }

  Future<void> _startCall({bool video = false}) async {
    try {
      await CallManager.instance.startCall(widget.peer, video: video);
      if (mounted) {
        await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => CallScreen(peer: widget.peer)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  void _runSearch(String query) {
    final q = query.trim().toLowerCase();
    final matches = <int>[];
    if (q.isNotEmpty) {
      for (var i = 0; i < _messages.length; i++) {
        final m = _messages[i];
        if (m['type'] == 'text' &&
            (m['body']?.toString().toLowerCase().contains(q) ?? false)) {
          matches.add(i);
        }
      }
    }
    setState(() {
      _matchIndexes = matches;
      _currentMatch = matches.isEmpty ? -1 : matches.length - 1;
    });
    _jumpToCurrentMatch();
  }

  void _jumpToCurrentMatch() {
    if (_currentMatch < 0 || _currentMatch >= _matchIndexes.length) return;
    final index = _matchIndexes[_currentMatch];
    final key = _messageKeys[_messages[index]['id'].toString()];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx,
          alignment: 0.4, duration: const Duration(milliseconds: 300));
    }
  }

  void _stepMatch(int delta) {
    if (_matchIndexes.isEmpty) return;
    setState(() {
      _currentMatch =
          (_currentMatch + delta) % _matchIndexes.length;
      if (_currentMatch < 0) _currentMatch += _matchIndexes.length;
    });
    _jumpToCurrentMatch();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: _searching
            ? TextField(
                controller: _searchInput,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Sohbette ara...',
                  border: InputBorder.none,
                ),
                onChanged: _runSearch,
              )
            : Row(
                children: [
                  CircleAvatar(
                    radius: 19,
                    backgroundColor: AppSettings.instance.seedColor
                        .withValues(alpha: 0.16),
                    child: Text(
                        widget.peer.isNotEmpty
                            ? widget.peer[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                            color: AppSettings.instance.seedColor,
                            fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.peer,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 17.5,
                                fontWeight: FontWeight.w700)),
                        const Row(
                          children: [
                            Icon(Icons.lock, size: 11, color: Colors.grey),
                            SizedBox(width: 3),
                            Text('uçtan uca şifreli',
                                style: TextStyle(
                                    fontSize: 11.5, color: Colors.grey)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
        actions: _searching
            ? [
                Center(
                  child: Text(_matchIndexes.isEmpty
                      ? '0/0'
                      : '${_currentMatch + 1}/${_matchIndexes.length}'),
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_up),
                  tooltip: 'Önceki sonuç',
                  onPressed: () => _stepMatch(-1),
                ),
                IconButton(
                  icon: const Icon(Icons.keyboard_arrow_down),
                  tooltip: 'Sonraki sonuç',
                  onPressed: () => _stepMatch(1),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Aramayı kapat',
                  onPressed: () => setState(() {
                    _searching = false;
                    _searchInput.clear();
                    _matchIndexes = [];
                    _currentMatch = -1;
                  }),
                ),
              ]
            : [
          IconButton(
            icon: const Icon(Icons.search),
            tooltip: 'Sohbette ara',
            onPressed: () => setState(() => _searching = true),
          ),
          IconButton(
            icon: const Icon(Icons.lock),
            tooltip: 'Güvenlik kodu',
            onPressed: () async {
              final code = await E2ee.safetyCode(widget.peer);
              if (!mounted) return;
              showDialog<void>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Güvenlik kodu'),
                  content: Text(code == null
                      ? 'Karşı tarafın şifreleme anahtarı henüz yok.'
                      : '$code\n\nİki cihazda da aynı kod görünüyorsa '
                          'mesajlar uçtan uca şifrelidir.'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Tamam'),
                    ),
                  ],
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.call),
            tooltip: 'Sesli ara',
            onPressed: () => _startCall(),
          ),
          IconButton(
            icon: const Icon(Icons.videocam),
            tooltip: 'Görüntülü ara',
            onPressed: () => _startCall(video: true),
          ),
        ],
      ),
      body: Container(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF0B141A)
            : const Color(0xFFECE5DD),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                Expanded(
                  child: _messages.isEmpty
                      ? const Center(
                          child: Text('Henüz mesaj yok. İlk mesajı sen yaz.'))
                      : ListView.builder(
                          controller: _scroll,
                          cacheExtent: 5000,
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                          itemCount: _messages.length,
                          itemBuilder: (context, i) =>
                              _messageWithDate(i),
                        ),
                ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(
                children: [
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.attach_file),
                    tooltip: 'Fotoğraf / video gönder',
                    onSelected: (v) {
                      if (v == 'image') _pickImage();
                      if (v == 'video') _pickVideo();
                      if (v == 'file') _pickFile();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'image', child: Text('Fotoğraf')),
                      PopupMenuItem(value: 'video', child: Text('Video')),
                      PopupMenuItem(value: 'file', child: Text('Dosyadan seç')),
                    ],
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      decoration: InputDecoration(
                        hintText: 'Mesaj yaz...',
                        filled: true,
                        fillColor:
                            Theme.of(context).brightness == Brightness.dark
                                ? const Color(0xFF1F2C34)
                                : Colors.white,
                        border: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(26)),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(26)),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: const OutlineInputBorder(
                          borderRadius: BorderRadius.all(Radius.circular(26)),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 13),
                      ),
                      minLines: 1,
                      maxLines: 4,
                      onSubmitted: (_) => _sendText(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: _sending ? null : _sendText,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppSettings.instance.seedColor,
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(15),
                    ),
                    child: const Icon(Icons.send, color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _bubbleTextColor(BuildContext context, bool mine) {
    final bg = mine
        ? AppSettings.instance.myBubbleColor
        : (AppSettings.instance.peerBubbleCustom
            ? AppSettings.instance.peerBubbleColor
            : Theme.of(context).colorScheme.surfaceContainerHighest);
    return bg.computeLuminance() > 0.55 ? Colors.black87 : Colors.white;
  }

  /// WhatsApp tarzı tikler: tek = gitti, çift = teslim, mavi çift = okundu.
  Widget _tickIcon(BuildContext context, Map<String, dynamic> m) {
    final dim = _bubbleTextColor(context, true).withValues(alpha: 0.7);
    if (m['id'].toString().startsWith('tmp-')) {
      return Icon(Icons.access_time, size: 14, color: dim);
    }
    final createdAt = (m['createdAt'] as num?)?.toInt() ?? 0;
    if (_peerReadAt >= createdAt && createdAt > 0) {
      return const Icon(Icons.done_all, size: 16, color: Color(0xFF53BDEB));
    }
    if (_peerDeliveredAt >= createdAt && createdAt > 0) {
      return Icon(Icons.done_all, size: 16, color: dim);
    }
    return Icon(Icons.done, size: 16, color: dim);
  }

  Widget _messageWithDate(int index) {
    final m = _messages[index];
    final at = DateTime.fromMillisecondsSinceEpoch(
        (m['createdAt'] as num?)?.toInt() ?? 0);
    var showDate = index == 0;
    if (!showDate) {
      final prev = DateTime.fromMillisecondsSinceEpoch(
          (_messages[index - 1]['createdAt'] as num?)?.toInt() ?? 0);
      showDate = at.year != prev.year ||
          at.month != prev.month ||
          at.day != prev.day;
    }
    if (!showDate) return _bubble(m, index);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final label = day == today
        ? 'Bugün'
        : day == today.subtract(const Duration(days: 1))
            ? 'Dün'
            : '${at.day.toString().padLeft(2, '0')}.${at.month.toString().padLeft(2, '0')}.${at.year}';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.symmetric(vertical: 10),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F2C34) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ),
        _bubble(m, index),
      ],
    );
  }

  Widget _bubble(Map<String, dynamic> m, int index) {
    final mine = m['from'] == Api.username;
    final time = DateTime.fromMillisecondsSinceEpoch(
        (m['createdAt'] as num?)?.toInt() ?? 0);
    final timeText =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    Widget content;
    if (m['type'] == 'image' || m['type'] == 'video') {
      content = _MediaView(
        mediaId: m['mediaId'].toString(),
        kind: m['type'].toString(),
        cache: _mediaCache,
      );
    } else {
      content = Text(m['body']?.toString() ?? '');
    }
    final isCurrentMatch = _searching &&
        _currentMatch >= 0 &&
        _currentMatch < _matchIndexes.length &&
        _matchIndexes[_currentMatch] == index;
    return Align(
      key: _messageKeys.putIfAbsent(
          m['id'].toString(), () => GlobalKey()),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(
            maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.07),
              blurRadius: 3,
              offset: const Offset(0, 1),
            ),
          ],
          color: mine
              ? AppSettings.instance.myBubbleColor
              : (AppSettings.instance.peerBubbleCustom
                  ? AppSettings.instance.peerBubbleColor
                  : Theme.of(context).colorScheme.surfaceContainerHighest),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(mine ? 18 : 4),
            bottomRight: Radius.circular(mine ? 4 : 18),
          ),
          border: isCurrentMatch
              ? Border.all(color: Colors.amber, width: 3)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            DefaultTextStyle(
              style: TextStyle(
                  color: _bubbleTextColor(context, mine)),
              child: content,
            ),
            const SizedBox(height: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(timeText,
                    style: TextStyle(
                        fontSize: 11,
                        color: _bubbleTextColor(context, mine)
                            .withValues(alpha: 0.75))),
                if (mine) ...[
                  const SizedBox(width: 4),
                  _tickIcon(context, m),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaView extends StatelessWidget {
  final String mediaId;
  final String kind;
  final Map<String, Future<Map<String, dynamic>>> cache;
  const _MediaView(
      {required this.mediaId, required this.kind, required this.cache});

  @override
  Widget build(BuildContext context) {
    final future = cache.putIfAbsent(mediaId, () => Api.media(mediaId));
    return FutureBuilder<Map<String, dynamic>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const SizedBox(
              width: 180,
              height: 120,
              child: Center(child: CircularProgressIndicator()));
        }
        if (snap.hasError || snap.data == null) {
          return const Text('Medya yüklenemedi.');
        }
        final bytes = base64Decode(snap.data!['data'].toString());
        if (kind == 'image') {
          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Image.memory(bytes, width: 240, fit: BoxFit.cover),
          );
        }
        return _VideoView(bytes: bytes, mediaId: mediaId);
      },
    );
  }
}

class _VideoView extends StatefulWidget {
  final List<int> bytes;
  final String mediaId;
  const _VideoView({required this.bytes, required this.mediaId});

  @override
  State<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<_VideoView> {
  VideoPlayerController? _controller;
  bool _ready = false;

  Future<void> _init() async {
    if (_controller != null) return;
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/tchat-${widget.mediaId}.mp4');
    if (!await file.exists()) {
      await file.writeAsBytes(widget.bytes);
    }
    _controller = VideoPlayerController.file(file);
    await _controller!.initialize();
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return SizedBox(
        width: 240,
        height: 140,
        child: Center(
          child: IconButton(
            iconSize: 56,
            icon: const Icon(Icons.play_circle_fill),
            onPressed: _init,
          ),
        ),
      );
    }
    final c = _controller!;
    return SizedBox(
      width: 240,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(c.value.isPlaying ? Icons.pause : Icons.play_arrow),
                onPressed: () {
                  setState(() {
                    c.value.isPlaying ? c.pause() : c.play();
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
