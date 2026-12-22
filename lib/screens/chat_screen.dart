import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import '../api.dart';
import '../avatar.dart';
import '../e2ee.dart';
import '../call.dart';
import '../settings.dart';
import '../sounds.dart';

class ChatScreen extends StatefulWidget {
  final String peer;
  final String? title;
  final String? photo;
  const ChatScreen({super.key, required this.peer, this.title, this.photo});

  /// Şu an açık olan sohbet (bildirim gösterilmemesi için).
  static String? openPeer;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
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
  int _syncAfter = 0;
  Map<String, dynamic>? _presence;
  Map<String, dynamic>? _profile;
  Map<String, dynamic>? _group;
  Map<String, dynamic>? _replyTo;
  Map<String, dynamic>? _editing;
  final AudioRecorder _recorder = AudioRecorder();
  bool _recording = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  DateTime _lastTypingSent = DateTime.fromMillisecondsSinceEpoch(0);
  bool _loading = false;
  bool _foreground = true;
  bool _inputEmpty = true;
  bool _firstLoadDone = false;
  String? _loadError;
  int _tmpCounter = 0;

  bool get _isGroup => Api.isGroupRef(widget.peer);
  String get _title =>
      _group?['name']?.toString() ?? widget.title ?? widget.peer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ChatScreen.openPeer = widget.peer;
    // Her tuşta tüm ekranı (mesaj listesi dahil) yeniden çizme;
    // yalnızca gönder/mikrofon düğmesi değiştiğinde çiz.
    _input.addListener(() {
      final empty = _input.text.trim().isEmpty;
      if (empty != _inputEmpty && mounted) {
        setState(() => _inputEmpty = empty);
      }
    });
    _load();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_foreground) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground && !_foreground) {
      _foreground = true;
      _load();
    } else {
      _foreground = foreground;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (ChatScreen.openPeer == widget.peer) ChatScreen.openPeer = null;
    _timer?.cancel();
    _recordTimer?.cancel();
    _recorder.dispose();
    Api.presence();
    _input.dispose();
    _searchInput.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loading) return; // Önceki yoklama bitmeden yenisini başlatma.
    _loading = true;
    try {
      final result =
          await Api.messagesWithReceipts(widget.peer, after: _syncAfter);
      final fresh = result['messages'] as List<Map<String, dynamic>>;
      final delivered = result['peerDeliveredAt'] as int;
      final read = result['peerReadAt'] as int;
      var changed = false;
      if (delivered != _peerDeliveredAt || read != _peerReadAt) {
        _peerDeliveredAt = delivered;
        _peerReadAt = read;
        changed = true;
      }
      // Varlık/profil/grup her yoklamada aynıysa ekranı yeniden çizme.
      bool sameMap(Map<String, dynamic>? a, Map<String, dynamic>? b) =>
          a.toString() == b.toString();
      final presence = result['presence'] as Map<String, dynamic>?;
      if (presence != null && !sameMap(presence, _presence)) {
        _presence = presence;
        changed = true;
      }
      final profile = result['profile'] as Map<String, dynamic>?;
      if (profile != null && !sameMap(profile, _profile)) {
        _profile = profile;
        changed = true;
      }
      final group = result['group'] as Map<String, dynamic>?;
      if (group != null && !sameMap(group, _group)) {
        _group = group;
        changed = true;
      }
      var added = false;
      var addedIncoming = false;
      for (final m in fresh) {
        if (m['type'] == 'signal') continue;
        for (final key in [
          'createdAt',
          'editedAt',
          'deletedAt',
          'reactionsUpdatedAt'
        ]) {
          final v = (m[key] as num?)?.toInt() ?? 0;
          if (v > _syncAfter) _syncAfter = v;
        }
        final id = m['id'].toString();
        final existing = _messages.indexWhere((t) => t['id'] == id);
        if (existing >= 0) {
          // Düzenleme/silme/tepki güncellemesi yerinde uygulanır.
          _messages[existing] = m;
          changed = true;
          continue;
        }
        if (_ids.add(id)) {
          if (m['from'] == Api.username) {
            // Geçici (iyimser) baloncuğu gerçeğiyle değiştir; aynı metinden
            // birden çok varsa en eskisi eşleşir.
            final tmpIndex = _messages.indexWhere((t) =>
                t['id'].toString().startsWith('tmp-') &&
                t['body'] == m['body'] &&
                t['type'] == m['type']);
            if (tmpIndex >= 0) {
              _ids.remove(_messages[tmpIndex]['id'].toString());
              _messages.removeAt(tmpIndex);
            }
          } else {
            addedIncoming = true;
          }
          _messages.add(m);
          added = true;
        }
      }
      if (addedIncoming && !_firstLoad && _foreground) {
        Sounds.play(AppSettings.instance.notificationSound);
      }
      final wasFirst = _firstLoad;
      _firstLoad = false;
      _firstLoadDone = true;
      _loadError = null;
      if ((added || changed || wasFirst) && mounted) {
        if (added) {
          _messages.sort((a, b) => ((a['createdAt'] as num?) ?? 0)
              .compareTo((b['createdAt'] as num?) ?? 0));
        }
        // Kullanıcı eski mesajları okuyorsa listeyi aşağı fırlatma.
        final nearBottom = !_scroll.hasClients ||
            _scroll.position.maxScrollExtent - _scroll.position.pixels < 240;
        setState(() {});
        if (added && (wasFirst || nearBottom)) _scrollToBottom();
        if (addedIncoming) {
          Api.markRead(widget.peer).then((_) {}, onError: (_) {});
        }
      }
    } catch (e) {
      // İlk yükleme başarısızsa "mesaj yok" yerine hatayı göster;
      // sonraki yoklamalarda sessizce tekrar denenir.
      if (!_firstLoadDone && mounted) {
        setState(() => _loadError = e.toString());
      }
    } finally {
      _loading = false;
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Map<String, dynamic>? _replyPayload() {
    final r = _replyTo;
    if (r == null) return null;
    final text = r['deleted'] == true
        ? 'Silinmiş mesaj'
        : r['type'] == 'text'
            ? (r['body']?.toString() ?? '')
            : r['type'] == 'audio'
                ? 'Sesli mesaj'
                : r['type'] == 'image'
                    ? 'Fotoğraf'
                    : 'Video';
    return {'id': r['id'], 'from': r['from'], 'text': text};
  }

  void _snack(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _sendText() async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    Api.presence();
    if (_editing != null) {
      final editing = _editing!;
      setState(() => _editing = null);
      try {
        await Api.editMessage(widget.peer, editing['id'].toString(), text);
        await _load();
      } catch (e) {
        // Düzenleme gitmediyse metni geri koy, kaybolmasın.
        if (mounted && _input.text.isEmpty) _input.text = text;
        _snack(e.toString());
      }
      return;
    }
    final reply = _replyPayload();
    final tmpId =
        'tmp-${DateTime.now().millisecondsSinceEpoch}-${_tmpCounter++}';
    setState(() {
      _replyTo = null;
      _ids.add(tmpId);
      _messages.add({
        'id': tmpId,
        'from': Api.username,
        'type': 'text',
        'body': text,
        if (reply != null) 'replyTo': reply,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
    _scrollToBottom();
    Sounds.play(AppSettings.instance.sendSound);
    try {
      await Api.sendText(widget.peer, text, replyTo: reply);
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() {
          _ids.remove(tmpId);
          _messages.removeWhere((m) => m['id'] == tmpId);
        });
        // Gönderilemeyen metni kutuya geri koy.
        if (_input.text.isEmpty) _input.text = text;
        _snack('Mesaj gönderilemedi: $e');
      }
    }
  }

  void _onInputChanged(String value) {
    final now = DateTime.now();
    if (value.trim().isEmpty) {
      Api.presence();
      return;
    }
    if (now.difference(_lastTypingSent).inSeconds >= 3) {
      _lastTypingSent = now;
      Api.presence(widget.peer);
    }
  }

  // --- Sesli mesaj ---
  Future<void> _startRecording() async {
    try {
      if (!await _recorder.hasPermission()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Mikrofon izni gerekli.')));
        }
        return;
      }
      final dir = await getTemporaryDirectory();
      final path =
          '${dir.path}/tchat-voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(
            encoder: AudioEncoder.aacLc, bitRate: 64000, sampleRate: 44100),
        path: path,
      );
      setState(() {
        _recording = true;
        _recordSeconds = 0;
      });
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _recordSeconds++);
        if (_recordSeconds >= 300) {
          // 5 dakikada kendiliğinden gönder (dosya şişmesin).
          _stopRecording(send: true);
        }
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _stopRecording({required bool send}) async {
    if (!_recording) return;
    _recordTimer?.cancel();
    final seconds = _recordSeconds;
    setState(() => _recording = false);
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {}
    if (path == null) return;
    try {
      if (!send) return;
      if (seconds < 1) {
        _snack('Kayıt çok kısa. Sesli mesaj için mikrofona basılı tut.');
        return;
      }
      final bytes = await File(path).readAsBytes();
      await _sendMediaBytes(bytes, 'audio', path, durationSec: seconds);
    } finally {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  String _mimeFor(String path, String kind) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.m4a')) return 'audio/mp4';
    if (lower.endsWith('.aac')) return 'audio/aac';
    if (lower.endsWith('.wav')) return 'audio/wav';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.webm')) return 'video/webm';
    return kind == 'image' ? 'image/jpeg' : 'video/mp4';
  }

  Future<void> _sendMediaBytes(List<int> bytes, String kind, String path,
      {int durationSec = 0}) async {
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
      final reply = _replyPayload();
      setState(() => _replyTo = null);
      // Büyük dosyada base64 çevirisi arayüzü kilitlemesin.
      final encoded = await compute(base64Encode, bytes);
      await Api.sendMedia(widget.peer, kind, _mimeFor(path, kind), encoded,
          durationSec: durationSec, replyTo: reply);
      await _load();
    } catch (e) {
      _snack('Gönderilemedi: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickImage() async {
    try {
      // Büyük fotoğraflar gönderilebilecek boyuta küçültülür; yoksa
      // çoğu telefon fotoğrafı 4,5 MB sınırına takılıyordu.
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );
      if (picked == null) return;
      await _sendMediaBytes(await picked.readAsBytes(), 'image', picked.path);
    } catch (e) {
      _snack('Fotoğraf seçilemedi: $e');
    }
  }

  Future<void> _pickVideo() async {
    try {
      final picked = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (picked == null) return;
      final length = await picked.length();
      if (length > 4500000) {
        _snack('Video çok büyük (en fazla yaklaşık 4,5 MB). '
            'Daha kısa bir video seç.');
        return;
      }
      await _sendMediaBytes(await picked.readAsBytes(), 'video', picked.path);
    } catch (e) {
      _snack('Video seçilemedi: $e');
    }
  }

  Future<void> _pickFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: [
          'jpg',
          'jpeg',
          'png',
          'webp',
          'gif',
          'mp4',
          'mov',
          'webm'
        ],
      );
      if (file == null) return;
      final fileLength = file.lengthSync() ?? await file.length() ?? 0;
      if (fileLength > 4500000) {
        _snack('Dosya çok büyük (en fazla yaklaşık 4,5 MB).');
        return;
      }
      final ext = (file.extension ?? '').toLowerCase();
      final kind = ['mp4', 'mov', 'webm'].contains(ext) ? 'video' : 'image';
      await _sendMediaBytes(await file.readAsBytes(), kind, file.name);
    } catch (e) {
      _snack('Dosya seçilemedi: $e');
    }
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
      _currentMatch = (_currentMatch + delta) % _matchIndexes.length;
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
                  UserAvatar(
                    name: _title,
                    photo: _profile?['photo']?.toString() ?? widget.photo,
                    radius: 19,
                    isGroup: _isGroup,
                    online: _presence?['online'] == true,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 17.5, fontWeight: FontWeight.w600)),
                        Builder(builder: (context) {
                          final subtitle = _subtitle();
                          return Text(subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 11.5,
                                  color: subtitle.contains('yazıyor') ||
                                          subtitle == 'çevrimiçi'
                                      ? AppSettings.instance.seedColor
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant));
                        }),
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
                if (_isGroup)
                  IconButton(
                    icon: const Icon(Icons.group_outlined),
                    tooltip: 'Grup bilgisi',
                    onPressed: _showGroupInfo,
                  ),
                if (!_isGroup)
                  IconButton(
                    icon: const Icon(Icons.lock),
                    tooltip: 'Güvenlik kodu',
                    onPressed: _showSafetyCode,
                  ),
                if (!_isGroup) ...[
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
              ],
      ),
      body: Container(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF111B21)
            : const Color(0xFFF0F0F0),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              children: [
                Expanded(
                  child: _messages.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: !_firstLoadDone && _loadError == null
                                ? const CircularProgressIndicator()
                                : _loadError != null
                                    ? Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                              'Mesajlar yüklenemedi.\n$_loadError',
                                              textAlign: TextAlign.center),
                                          const SizedBox(height: 12),
                                          OutlinedButton(
                                            onPressed: _load,
                                            child: const Text('Tekrar dene'),
                                          ),
                                        ],
                                      )
                                    : const Text(
                                        'Henüz mesaj yok. İlk mesajı sen yaz.',
                                        textAlign: TextAlign.center),
                          ),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          cacheExtent: 1200,
                          padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
                          itemCount: _messages.length,
                          itemBuilder: (context, i) => _messageWithDate(i),
                        ),
                ),
                if (_replyTo != null || _editing != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF1F2C34)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border(
                          left: BorderSide(
                              color: AppSettings.instance.seedColor, width: 4)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                  _editing != null
                                      ? 'Mesajı düzenle'
                                      : '${_replyTo!['from']} kişisine cevap',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: AppSettings.instance.seedColor,
                                      fontSize: 13)),
                              Text(
                                  (_editing ?? _replyTo)!['body']?.toString() ??
                                      'Medya',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13)),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          onPressed: () => setState(() {
                            _replyTo = null;
                            if (_editing != null) {
                              _editing = null;
                              _input.clear();
                            }
                          }),
                        ),
                      ],
                    ),
                  ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: _recording
                        ? Row(
                            children: [
                              const Icon(Icons.fiber_manual_record,
                                  color: Colors.red),
                              const SizedBox(width: 8),
                              Text(
                                  'Kaydediliyor ${_recordSeconds ~/ 60}:${(_recordSeconds % 60).toString().padLeft(2, '0')}'),
                              const Spacer(),
                              TextButton(
                                onPressed: () => _stopRecording(send: false),
                                child: const Text('Vazgeç'),
                              ),
                              FilledButton.icon(
                                onPressed: () => _stopRecording(send: true),
                                icon: const Icon(Icons.send),
                                label: const Text('Gönder'),
                              ),
                            ],
                          )
                        : Row(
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
                                  PopupMenuItem(
                                      value: 'image', child: Text('Fotoğraf')),
                                  PopupMenuItem(
                                      value: 'video', child: Text('Video')),
                                  PopupMenuItem(
                                      value: 'file',
                                      child: Text('Dosyadan seç')),
                                ],
                              ),
                              Expanded(
                                child: TextField(
                                  controller: _input,
                                  decoration: InputDecoration(
                                    hintText: 'Mesaj yaz...',
                                    filled: true,
                                    fillColor: Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? const Color(0xFF1F2C34)
                                        : Colors.white,
                                    border: const OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(22)),
                                      borderSide: BorderSide.none,
                                    ),
                                    enabledBorder: const OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(22)),
                                      borderSide: BorderSide.none,
                                    ),
                                    focusedBorder: const OutlineInputBorder(
                                      borderRadius:
                                          BorderRadius.all(Radius.circular(22)),
                                      borderSide: BorderSide.none,
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                        horizontal: 18, vertical: 13),
                                  ),
                                  minLines: 1,
                                  maxLines: 4,
                                  onChanged: _onInputChanged,
                                  onSubmitted: (_) => _sendText(),
                                ),
                              ),
                              if (_sending) ...[
                                const SizedBox(width: 6),
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ],
                              const SizedBox(width: 6),
                              if (_inputEmpty && _editing == null)
                                GestureDetector(
                                  onLongPressStart: (_) => _startRecording(),
                                  onLongPressEnd: (_) =>
                                      _stopRecording(send: true),
                                  onLongPressCancel: () =>
                                      _stopRecording(send: false),
                                  child: FilledButton(
                                    onPressed: () => ScaffoldMessenger.of(
                                            context)
                                        .showSnackBar(const SnackBar(
                                            content: Text(
                                                'Sesli mesaj için mikrofona basılı tut.'))),
                                    style: FilledButton.styleFrom(
                                      backgroundColor:
                                          AppSettings.instance.seedColor,
                                      shape: const CircleBorder(),
                                      padding: const EdgeInsets.all(15),
                                    ),
                                    child: const Icon(Icons.mic,
                                        color: Colors.white),
                                  ),
                                )
                              else
                                FilledButton(
                                  onPressed: _sendText,
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        AppSettings.instance.seedColor,
                                    shape: const CircleBorder(),
                                    padding: const EdgeInsets.all(15),
                                  ),
                                  child: Icon(
                                      _editing != null
                                          ? Icons.check
                                          : Icons.send,
                                      color: Colors.white),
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
      showDate =
          at.year != prev.year || at.month != prev.month || at.day != prev.day;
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
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        ),
        _bubble(m, index),
      ],
    );
  }

  Future<void> _showSafetyCode() async {
    String? code;
    try {
      code = await E2ee.safetyCode(widget.peer);
    } catch (e) {
      _snack(e.toString());
      return;
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Güvenlik kodu'),
        content: Text(code == null
            ? 'Karşı tarafın şifreleme anahtarı henüz yok.'
            : '$code\n\nİki cihazda da aynı kod görünüyorsa '
                'mesajlar uçtan uca şifrelidir.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tamam'),
          ),
        ],
      ),
    );
  }

  String _subtitle() {
    if (_isGroup) {
      final members = _group?['members'];
      if (members is List) return '${members.length} üye';
      return 'grup sohbeti';
    }
    final presence = _presence;
    if (presence != null) {
      if (presence['typingWith'] == Api.username) return 'yazıyor...';
      if (presence['online'] == true) return 'çevrimiçi';
      final lastSeen = (presence['lastSeen'] as num?)?.toInt() ?? 0;
      if (lastSeen > 0) {
        final t = DateTime.fromMillisecondsSinceEpoch(lastSeen);
        final now = DateTime.now();
        final sameDay =
            t.year == now.year && t.month == now.month && t.day == now.day;
        final time =
            '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
        return sameDay
            ? 'son görülme bugün $time'
            : 'son görülme ${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')} $time';
      }
    }
    final status = _profile?['status']?.toString() ?? '';
    return status.isNotEmpty ? status : 'uçtan uca şifreli';
  }

  Future<void> _showGroupInfo() async {
    try {
      final group = await Api.groupInfo(widget.peer);
      if (!mounted) return;
      setState(() => _group = group);
      final members =
          (group['members'] as List).map((e) => e.toString()).toList();
      final owner = group['owner'].toString();
      await showModalBottomSheet<void>(
        context: context,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(group['name'].toString(),
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w600)),
                Text('${members.length} üye · Sahip: $owner',
                    style: const TextStyle(color: Colors.grey)),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final member in members)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: UserAvatar(name: member, radius: 20),
                          title: Text(member == Api.username
                              ? '$member (sen)'
                              : member),
                          subtitle: member == owner
                              ? const Text('Grup sahibi')
                              : null,
                          trailing: owner == Api.username && member != owner
                              ? IconButton(
                                  icon: const Icon(Icons.person_remove,
                                      color: Colors.red),
                                  tooltip: 'Gruptan çıkar',
                                  onPressed: () async {
                                    try {
                                      await Api.groupMember(
                                          widget.peer, 'remove', member);
                                      if (sheetContext.mounted) {
                                        Navigator.pop(sheetContext);
                                      }
                                      _load();
                                    } catch (e) {
                                      _snack(e.toString());
                                    }
                                  },
                                )
                              : null,
                        ),
                    ],
                  ),
                ),
                if (owner == Api.username)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.person_add),
                    title: const Text('Üye ekle'),
                    onTap: () async {
                      Navigator.pop(sheetContext);
                      await _addGroupMember(members);
                    },
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.exit_to_app, color: Colors.red),
                  title: const Text('Gruptan ayrıl',
                      style: TextStyle(color: Colors.red)),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: sheetContext,
                      builder: (_) => AlertDialog(
                        title: const Text('Gruptan ayrıl'),
                        content: const Text(
                            'Bu gruptan ayrılmak istediğine emin misin?'),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('Vazgeç')),
                          FilledButton(
                              onPressed: () => Navigator.pop(context, true),
                              child: const Text('Ayrıl')),
                        ],
                      ),
                    );
                    if (ok != true) return;
                    try {
                      await Api.groupMember(widget.peer, 'leave');
                      if (sheetContext.mounted) {
                        Navigator.pop(sheetContext);
                      }
                      if (mounted) Navigator.of(context).pop();
                    } catch (e) {
                      _snack(e.toString());
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _addGroupMember(List<String> members) async {
    Map<String, dynamic> friends;
    try {
      friends = await Api.friends();
    } catch (e) {
      _snack(e.toString());
      return;
    }
    if (!mounted) return;
    final list = (friends['friends'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((f) => !members.contains(f['username'].toString()))
        .toList();
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Eklenebilecek arkadaşın yok.')));
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Üye ekle',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ),
            for (final f in list)
              ListTile(
                leading: UserAvatar(
                    name: f['username'].toString(),
                    photo: f['photo']?.toString(),
                    radius: 20),
                title: Text(f['username'].toString()),
                onTap: () => Navigator.pop(context, f['username'].toString()),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    try {
      await Api.groupMember(widget.peer, 'add', picked);
      _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> _forwardMessage(Map<String, dynamic> m) async {
    List<Map<String, dynamic>> convs;
    Map<String, dynamic> friends;
    try {
      final results = await Future.wait([Api.conversations(), Api.friends()]);
      convs = results[0] as List<Map<String, dynamic>>;
      friends = results[1] as Map<String, dynamic>;
    } catch (e) {
      _snack(e.toString());
      return;
    }
    if (!mounted) return;
    final targets = <Map<String, String>>[];
    for (final c in convs) {
      targets.add({
        'id': c['with'].toString(),
        'name': (c['name'] ?? c['with']).toString(),
      });
    }
    for (final f in (friends['friends'] as List? ?? [])) {
      final name = (f as Map)['username'].toString();
      if (!targets.any((t) => t['id'] == name)) {
        targets.add({'id': name, 'name': name});
      }
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Mesajı ilet',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            ),
            for (final t in targets)
              ListTile(
                leading: UserAvatar(
                    name: t['name']!,
                    isGroup: Api.isGroupRef(t['id']!),
                    radius: 20),
                title: Text(t['name']!),
                onTap: () => Navigator.pop(context, t['id']),
              ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    try {
      if (m['type'] == 'text') {
        await Api.sendText(picked, m['body']?.toString() ?? '',
            forwarded: true);
      } else {
        final media = await Api.media(m['mediaId'].toString());
        await Api.sendMedia(picked, m['type'].toString(),
            media['mime'].toString(), media['data'].toString(),
            durationSec: (m['durationSec'] as num?)?.toInt() ?? 0,
            forwarded: true);
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Mesaj iletildi.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  void _messageMenu(Map<String, dynamic> m) {
    final mine = m['from'] == Api.username;
    final deleted = m['deleted'] == true;
    final isTmp = m['id'].toString().startsWith('tmp-');
    if (isTmp) return;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!deleted)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final emoji in ['❤️', '😂', '😮', '😢', '👍', '🙏'])
                      InkWell(
                        borderRadius: BorderRadius.circular(24),
                        onTap: () async {
                          Navigator.pop(sheetContext);
                          try {
                            await Api.reactMessage(
                                widget.peer, m['id'].toString(), emoji);
                            _load();
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString())));
                            }
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child:
                              Text(emoji, style: const TextStyle(fontSize: 27)),
                        ),
                      ),
                  ],
                ),
              ),
            if (!deleted)
              ListTile(
                leading: const Icon(Icons.reply),
                title: const Text('Cevapla'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setState(() {
                    _replyTo = m;
                    _editing = null;
                  });
                },
              ),
            if (m['type'] == 'text' && !deleted)
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Kopyala'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Clipboard.setData(
                      ClipboardData(text: m['body']?.toString() ?? ''));
                },
              ),
            if (mine && m['type'] == 'text' && !deleted)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Düzenle'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  setState(() {
                    _editing = m;
                    _replyTo = null;
                    _input.text = m['body']?.toString() ?? '';
                  });
                },
              ),
            if (!deleted)
              ListTile(
                leading: const Icon(Icons.forward),
                title: const Text('İlet'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _forwardMessage(m);
                },
              ),
            if (mine && !deleted)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Sil', style: TextStyle(color: Colors.red)),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  try {
                    await Api.deleteMessage(widget.peer, m['id'].toString());
                    _load();
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  }
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _reactionsRow(Map<String, dynamic> m, bool mine) {
    final reactions = m['reactions'];
    if (reactions is! Map || reactions.isEmpty) {
      return const SizedBox.shrink();
    }
    final counts = <String, int>{};
    for (final e in reactions.values) {
      counts[e.toString()] = (counts[e.toString()] ?? 0) + 1;
    }
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        spacing: 4,
        children: [
          for (final e in counts.entries)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF1F2C34)
                    : Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: Theme.of(context)
                        .colorScheme
                        .outlineVariant
                        .withValues(alpha: 0.6)),
              ),
              child: Text(e.value > 1 ? '${e.key} ${e.value}' : e.key,
                  style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }

  Widget _bubble(Map<String, dynamic> m, int index) {
    final mine = m['from'] == Api.username;
    final deleted = m['deleted'] == true;
    final time = DateTime.fromMillisecondsSinceEpoch(
        (m['createdAt'] as num?)?.toInt() ?? 0);
    final timeText =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    Widget content;
    if (deleted) {
      content = const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.block, size: 15),
          SizedBox(width: 5),
          Text('Bu mesaj silindi',
              style: TextStyle(fontStyle: FontStyle.italic)),
        ],
      );
    } else if (m['type'] == 'image' || m['type'] == 'video') {
      content = _MediaView(
        mediaId: m['mediaId'].toString(),
        kind: m['type'].toString(),
        cache: _mediaCache,
      );
    } else if (m['type'] == 'audio') {
      content = _AudioView(
        mediaId: m['mediaId'].toString(),
        durationSec: (m['durationSec'] as num?)?.toInt() ?? 0,
        cache: _mediaCache,
        color: _bubbleTextColor(context, mine),
      );
    } else {
      content = Text(m['body']?.toString() ?? '');
    }
    final isCurrentMatch = _searching &&
        _currentMatch >= 0 &&
        _currentMatch < _matchIndexes.length &&
        _matchIndexes[_currentMatch] == index;
    final textColor = _bubbleTextColor(context, mine);
    final reply = m['replyTo'] is Map
        ? Map<String, dynamic>.from(m['replyTo'] as Map)
        : null;
    return Align(
      key: _messageKeys.putIfAbsent(m['id'].toString(), () => GlobalKey()),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment:
            mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onLongPress: () => _messageMenu(m),
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(context).size.width * 0.75),
              decoration: BoxDecoration(
                color: mine
                    ? AppSettings.instance.myBubbleColor
                    : (AppSettings.instance.peerBubbleCustom
                        ? AppSettings.instance.peerBubbleColor
                        : Theme.of(context)
                            .colorScheme
                            .surfaceContainerHighest),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(14),
                  topRight: const Radius.circular(14),
                  bottomLeft: Radius.circular(mine ? 14 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 14),
                ),
                border: isCurrentMatch
                    ? Border.all(color: Colors.amber, width: 3)
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isGroup && !mine)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(m['from'].toString(),
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppSettings.instance.seedColor)),
                    ),
                  if (m['forwarded'] == true)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.forward,
                              size: 13,
                              color: textColor.withValues(alpha: 0.7)),
                          const SizedBox(width: 3),
                          Text('İletildi',
                              style: TextStyle(
                                  fontSize: 11.5,
                                  fontStyle: FontStyle.italic,
                                  color: textColor.withValues(alpha: 0.7))),
                        ],
                      ),
                    ),
                  if (reply != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: textColor.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(10),
                        border: Border(
                            left: BorderSide(
                                color: AppSettings.instance.seedColor,
                                width: 3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(reply['from']?.toString() ?? '',
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: textColor)),
                          Text(reply['text']?.toString() ?? '',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12.5,
                                  color: textColor.withValues(alpha: 0.85))),
                        ],
                      ),
                    ),
                  DefaultTextStyle(
                    style: TextStyle(color: textColor),
                    child: content,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (m['editedAt'] != null && !deleted) ...[
                        Text('düzenlendi · ',
                            style: TextStyle(
                                fontSize: 11,
                                color: textColor.withValues(alpha: 0.75))),
                      ],
                      Text(timeText,
                          style: TextStyle(
                              fontSize: 11,
                              color: textColor.withValues(alpha: 0.75))),
                      if (mine && !_isGroup) ...[
                        const SizedBox(width: 4),
                        _tickIcon(context, m),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          _reactionsRow(m, mine),
        ],
      ),
    );
  }
}

class _AudioView extends StatefulWidget {
  final String mediaId;
  final int durationSec;
  final Map<String, Future<Map<String, dynamic>>> cache;
  final Color color;
  const _AudioView(
      {required this.mediaId,
      required this.durationSec,
      required this.cache,
      required this.color});

  @override
  State<_AudioView> createState() => _AudioViewState();
}

class _AudioViewState extends State<_AudioView> {
  final AudioPlayer _player = AudioPlayer();
  bool _playing = false;
  bool _loading = false;
  bool _started = false;
  String? _error;
  StreamSubscription<void>? _completeSub;

  @override
  void initState() {
    super.initState();
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _playing = false;
          _started = false;
        });
      }
    });
  }

  @override
  void dispose() {
    _completeSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    if (_started) {
      // Duraklatılan yerden devam et (baştan başlatma).
      await _player.resume();
      if (mounted) setState(() => _playing = true);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final media = await widget.cache
          .putIfAbsent(widget.mediaId, () => Api.media(widget.mediaId));
      final dir = await getTemporaryDirectory();
      final ext = media['mime'].toString().contains('wav') ? 'wav' : 'm4a';
      final file = File('${dir.path}/tchat-voice-${widget.mediaId}.$ext');
      if (!await file.exists()) {
        final bytes = await compute(base64Decode, media['data'].toString());
        await file.writeAsBytes(bytes);
      }
      await _player.play(DeviceFileSource(file.path));
      if (mounted) {
        setState(() {
          _playing = true;
          _started = true;
        });
      }
    } catch (_) {
      // Bozuk önbellek girdisini at; tekrar denemede yeniden indirilsin.
      widget.cache.remove(widget.mediaId);
      if (mounted) setState(() => _error = 'Ses yüklenemedi');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.durationSec;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: _loading
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: widget.color))
              : Icon(
                  _playing
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_filled,
                  size: 36,
                  color: widget.color),
          onPressed: _loading ? null : _toggle,
        ),
        Icon(Icons.graphic_eq, color: widget.color.withValues(alpha: 0.8)),
        const SizedBox(width: 6),
        Text(_error ?? '${d ~/ 60}:${(d % 60).toString().padLeft(2, '0')}',
            style: TextStyle(color: widget.color)),
      ],
    );
  }
}

class _MediaView extends StatefulWidget {
  final String mediaId;
  final String kind;
  final Map<String, Future<Map<String, dynamic>>> cache;
  const _MediaView(
      {required this.mediaId, required this.kind, required this.cache});

  @override
  State<_MediaView> createState() => _MediaViewState();
}

class _MediaViewState extends State<_MediaView> {
  Uint8List? _bytes;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final media = await widget.cache
          .putIfAbsent(widget.mediaId, () => Api.media(widget.mediaId));
      // base64 çözme her çizimde değil bir kez, arka planda yapılır.
      final bytes = await compute(base64Decode, media['data'].toString());
      if (mounted) setState(() => _bytes = bytes);
    } catch (_) {
      widget.cache.remove(widget.mediaId);
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Medya yüklenemedi.'),
          TextButton(
            onPressed: () {
              setState(() => _failed = false);
              _load();
            },
            child: const Text('Tekrar dene'),
          ),
        ],
      );
    }
    final bytes = _bytes;
    if (bytes == null) {
      return const SizedBox(
          width: 180,
          height: 120,
          child: Center(child: CircularProgressIndicator()));
    }
    if (widget.kind == 'image') {
      return GestureDetector(
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => Dialog(
            insetPadding: const EdgeInsets.all(12),
            child: InteractiveViewer(child: Image.memory(bytes)),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          // Önizleme sınırlı çözünürlükte çözülür (bellek/hız).
          child: Image.memory(bytes,
              width: 240, cacheWidth: 720, fit: BoxFit.cover),
        ),
      );
    }
    return _VideoView(bytes: bytes, mediaId: widget.mediaId);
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
  bool _loading = false;
  bool _failed = false;

  Future<void> _init() async {
    if (_controller != null || _loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/tchat-${widget.mediaId}.mp4');
      if (!await file.exists()) {
        await file.writeAsBytes(widget.bytes);
      }
      final controller = VideoPlayerController.file(file);
      _controller = controller;
      await controller.initialize();
      controller.addListener(() {
        if (mounted) setState(() {});
      });
      if (mounted) setState(() => _ready = true);
      await controller.play();
    } catch (_) {
      await _controller?.dispose();
      _controller = null;
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
          child: _loading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      iconSize: 52,
                      icon: const Icon(Icons.play_circle_fill),
                      onPressed: _init,
                    ),
                    if (_failed) const Text('Video açılamadı.'),
                  ],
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
          GestureDetector(
            onTap: () => c.value.isPlaying ? c.pause() : c.play(),
            child: AspectRatio(
                aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: Icon(c.value.isPlaying ? Icons.pause : Icons.play_arrow),
                onPressed: () => c.value.isPlaying ? c.pause() : c.play(),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
