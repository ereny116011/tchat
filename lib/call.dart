import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import 'api.dart';
import 'call_history.dart';
import 'settings.dart';
import 'sounds.dart';

/// 1-1 sesli arama. Sinyalleşme (offer/answer/ICE) sohbet API'si üzerinden
/// type=signal mesajlarıyla yapılır; medya WebRTC ile cihazlar arasında akar.
Future<void> _ignore(Future<void> f) async {
  try {
    await f;
  } catch (_) {}
}

class CallManager {
  static final CallManager instance = CallManager._();
  CallManager._();

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  String? peer;
  bool muted = false;
  bool video = false;
  bool cameraOn = false;
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();
  bool _renderersReady = false;
  void Function()? onRemoteStream;
  final Set<String> _seenSignals = {};
  Timer? _pollTimer;
  int _callStartedAt = 0;
  void Function()? onConnected;
  void Function()? onEnded;
  String _direction = 'outgoing';
  int _connectedAtMs = 0;
  bool _recorded = true;
  bool _ending = false;
  bool _polling = false;
  int _signalSince = 0;

  bool get inCall => _pc != null;

  static const Map<String, dynamic> _config = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  Future<bool> _micPermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted || status.isLimited;
  }

  Future<bool> _cameraPermission() async {
    final status = await Permission.camera.request();
    return status.isGranted || status.isLimited;
  }

  Future<void> _initRenderers() async {
    if (_renderersReady) return;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersReady = true;
  }

  Future<RTCPeerConnection> _createPc(String peerUser) async {
    final pc = await createPeerConnection(_config);
    await _initRenderers();
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 1280},
              'height': {'ideal': 720},
              'frameRate': {'ideal': 30},
            }
          : false,
    });
    cameraOn = video;
    localRenderer.srcObject = _localStream;
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        remoteRenderer.srcObject = _remoteStream;
        onRemoteStream?.call();
      }
    };
    for (final track in _localStream!.getTracks()) {
      await pc.addTrack(track, _localStream!);
    }
    // Bit hızı tavanları: görüntü 2,5 Mbps, ses 128 kbps.
    try {
      for (final sender in await pc.getSenders()) {
        final kind = sender.track?.kind;
        if (kind == 'video') {
          await sender.setParameters(RTCRtpParameters(encodings: [
            RTCRtpEncoding(
                maxBitrate: 2500000, minBitrate: 300000, maxFramerate: 30),
          ]));
        } else if (kind == 'audio') {
          await sender.setParameters(RTCRtpParameters(encodings: [
            RTCRtpEncoding(maxBitrate: 128000),
          ]));
        }
      }
    } catch (_) {
      // Platform desteklemezse varsayılan hızlarla devam edilir.
    }
    pc.onIceCandidate = (candidate) {
      _ignore(Api.sendSignal(peerUser, {
        'kind': 'ice',
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      }));
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        if (_connectedAtMs == 0) {
          _connectedAtMs = DateTime.now().millisecondsSinceEpoch;
          Sounds.play('discord-katil');
        }
        onConnected?.call();
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        endCall(notifyPeer: false);
      }
    };
    return pc;
  }

  /// Opus ses kalitesini yükseltir (128 kbps, FEC).
  String _improveSdp(String? sdp) {
    if (sdp == null) return '';
    return sdp.replaceAllMapped(
      RegExp(r'a=fmtp:(\d+) ([^\r\n]*useinbandfec=1[^\r\n]*)'),
      (m) => 'a=fmtp:${m[1]} ${m[2]};maxaveragebitrate=128000;stereo=1',
    );
  }

  /// Arayan taraf: offer gönderir, answer/ICE için yoklamaya başlar.
  Future<void> startCall(String peerUser, {bool video = false}) async {
    if (inCall) throw Exception('Zaten bir arama sürüyor.');
    if (!await _micPermission()) {
      throw Exception('Mikrofon izni gerekli.');
    }
    if (video && !await _cameraPermission()) {
      throw Exception('Kamera izni gerekli.');
    }
    peer = peerUser;
    muted = false;
    this.video = video;
    _direction = 'outgoing';
    _connectedAtMs = 0;
    _recorded = false;
    _callStartedAt = DateTime.now().millisecondsSinceEpoch;
    _signalSince = _callStartedAt - 60000;
    _seenSignals.clear();
    try {
      _pc = await _createPc(peerUser);
      final offer = await _pc!.createOffer(
          {'offerToReceiveAudio': true, 'offerToReceiveVideo': video});
      await _pc!.setLocalDescription(offer);
      // video bayrağı yeni; eski sürüm bilinmeyen alanı yok sayar (sesli açar).
      await Api.sendSignal(peerUser,
          {'kind': 'offer', 'sdp': _improveSdp(offer.sdp), 'video': video});
    } catch (_) {
      await _cleanup();
      rethrow;
    }
    _startPolling();
  }

  /// Yarım kalan arama durumunu (mikrofon/kamera dahil) temizler.
  Future<void> _cleanup() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    for (final track in _localStream?.getTracks() ?? []) {
      await track.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    _remoteStream = null;
    if (_renderersReady) {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
    }
    await _pc?.close();
    _pc = null;
    peer = null;
    video = false;
    cameraOn = false;
    muted = false;
  }

  /// Aranan taraf: gelen offer'ı kabul eder.
  Future<void> acceptCall(String peerUser, String offerSdp,
      {bool video = false}) async {
    if (inCall) throw Exception('Zaten bir arama sürüyor.');
    if (!await _micPermission()) {
      throw Exception('Mikrofon izni gerekli.');
    }
    if (video && !await _cameraPermission()) {
      throw Exception('Kamera izni gerekli.');
    }
    peer = peerUser;
    muted = false;
    this.video = video;
    _direction = 'incoming';
    _connectedAtMs = 0;
    _recorded = false;
    _callStartedAt = DateTime.now().millisecondsSinceEpoch;
    _signalSince = _callStartedAt - 60000;
    _seenSignals.clear();
    try {
      _pc = await _createPc(peerUser);
      await _pc!.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
      final answer = await _pc!.createAnswer(
          {'offerToReceiveAudio': true, 'offerToReceiveVideo': video});
      await _pc!.setLocalDescription(answer);
      await Api.sendSignal(
          peerUser, {'kind': 'answer', 'sdp': _improveSdp(answer.sdp)});
    } catch (_) {
      await _cleanup();
      rethrow;
    }
    _startPolling();
  }

  Future<void> rejectCall(String peerUser, {bool video = false}) async {
    await CallHistory.add(
        peer: peerUser,
        video: video,
        direction: 'incoming',
        status: 'rejected',
        durationSec: 0);
    await _ignore(Api.sendSignal(peerUser, {'kind': 'reject'}));
  }

  Future<void> recordMissed(String peerUser, {bool video = false}) async {
    await CallHistory.add(
        peer: peerUser,
        video: video,
        direction: 'incoming',
        status: 'missed',
        durationSec: 0);
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      final p = peer;
      if (p == null || _pc == null || _polling) return;
      _polling = true;
      try {
        // Yalnızca sinyaller çekilir; metin mesajları çözülmez ve
        // her saniye aynı geçmiş yeniden indirilmez.
        final msgs = await Api.signals(p, after: _signalSince);
        _signalSince = DateTime.now().millisecondsSinceEpoch - 10000;
        for (final m in msgs) {
          if (m['from'] == Api.username) continue;
          final id = m['id'].toString();
          if (!_seenSignals.add(id)) continue;
          // Pencere, kabulden önce gönderilmiş ICE adaylarını kaçırmamak
          // için geniş; ama önceki aramanın kapatma/cevap sinyali yeni
          // aramayı etkilememeli. ICE dışındakiler bu aramadan yeni olmalı.
          final createdAt = (m['createdAt'] as num?)?.toInt() ?? 0;
          final body = m['body'].toString();
          if (createdAt < _callStartedAt - 2000 && !body.contains('"ice"')) {
            continue;
          }
          await _handleSignal(body);
        }
      } catch (_) {
        // Ağ hatasında bir sonraki yoklamada tekrar denenir.
      } finally {
        _polling = false;
      }
    });
  }

  Future<void> _handleSignal(String body) async {
    final pc = _pc;
    if (pc == null) return;
    Map<String, dynamic> signal;
    try {
      signal = Map<String, dynamic>.from(jsonDecode(body) as Map);
    } catch (_) {
      return;
    }
    switch (signal['kind']) {
      case 'answer':
        await pc.setRemoteDescription(
            RTCSessionDescription(signal['sdp'].toString(), 'answer'));
        break;
      case 'ice':
        await pc.addCandidate(RTCIceCandidate(
          signal['candidate']?.toString(),
          signal['sdpMid']?.toString(),
          (signal['sdpMLineIndex'] as num?)?.toInt(),
        ));
        break;
      case 'reject':
      case 'hangup':
        await endCall(notifyPeer: false);
        break;
    }
  }

  void toggleCamera() {
    cameraOn = !cameraOn;
    for (final track in _localStream?.getVideoTracks() ?? []) {
      track.enabled = cameraOn;
    }
  }

  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isNotEmpty) {
      await Helper.switchCamera(tracks.first);
    }
  }

  void toggleMute() {
    muted = !muted;
    for (final track in _localStream?.getAudioTracks() ?? []) {
      track.enabled = !muted;
    }
  }

  Future<void> endCall({bool notifyPeer = true}) async {
    if (_ending) return; // Kapatma, kopma ve zaman aşımı çakışabilir.
    _ending = true;
    try {
      if (_connectedAtMs != 0) Sounds.play('discord-ayril');
      if (!_recorded && peer != null) {
        _recorded = true;
        final durationSec = _connectedAtMs == 0
            ? 0
            : (DateTime.now().millisecondsSinceEpoch - _connectedAtMs) ~/ 1000;
        await CallHistory.add(
          peer: peer!,
          video: video,
          direction: _direction,
          status: durationSec > 0
              ? 'completed'
              : (_direction == 'incoming' ? 'missed' : 'no_answer'),
          durationSec: durationSec,
        );
      }
      final p = peer;
      if (notifyPeer && p != null) {
        await _ignore(Api.sendSignal(p, {'kind': 'hangup'}));
      }
      await _cleanup();
      onEnded?.call();
    } finally {
      _ending = false;
    }
  }
}

/// Gelen arama ekranı. 45 saniye cevaplanmazsa cevapsız sayılır.
class IncomingCallScreen extends StatefulWidget {
  final String from;
  final String offerSdp;
  final bool video;
  const IncomingCallScreen(
      {super.key,
      required this.from,
      required this.offerSdp,
      this.video = false});

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen> {
  Timer? _timeout;
  bool _busy = false;

  String get from => widget.from;
  String get offerSdp => widget.offerSdp;
  bool get video => widget.video;

  @override
  void initState() {
    super.initState();
    Sounds.startRing(AppSettings.instance.ringtone);
    _timeout = Timer(const Duration(seconds: 45), () async {
      await CallManager.instance.recordMissed(from, video: video);
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    _timeout?.cancel();
    Sounds.stopRing();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seed = AppSettings.instance.seedColor;
    return Scaffold(
      backgroundColor: const Color(0xFF111B21),
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 52,
              backgroundColor: seed,
              child: Text(from.isNotEmpty ? from[0].toUpperCase() : '?',
                  style: const TextStyle(fontSize: 40, color: Colors.white)),
            ),
            const SizedBox(height: 20),
            Text(from,
                style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
            const SizedBox(height: 8),
            Text(video ? 'Görüntülü arama...' : 'Sesli arama...',
                style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 48),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FloatingActionButton(
                  heroTag: 'reject',
                  backgroundColor: Colors.red,
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          await CallManager.instance
                              .rejectCall(from, video: video);
                          if (context.mounted) {
                            Navigator.of(context).pop();
                          }
                        },
                  child: const Icon(Icons.call_end, color: Colors.white),
                ),
                const SizedBox(width: 48),
                FloatingActionButton(
                  heroTag: 'accept',
                  backgroundColor: AppSettings.instance.seedColor,
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() => _busy = true);
                          try {
                            await CallManager.instance
                                .acceptCall(from, offerSdp, video: video);
                            if (context.mounted) {
                              Navigator.of(context).pushReplacement(
                                MaterialPageRoute(
                                    builder: (_) => CallScreen(peer: from)),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString())));
                              Navigator.of(context).pop();
                            }
                          }
                        },
                  child: Icon(video ? Icons.videocam : Icons.call,
                      color: Colors.white),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Arama ekranı: süre, sessize al, kapat.
class CallScreen extends StatefulWidget {
  final String peer;
  const CallScreen({super.key, required this.peer});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _timer;
  Timer? _timeout;
  int _seconds = 0;
  bool _connected = false;

  @override
  void initState() {
    super.initState();
    CallManager.instance.onConnected = () {
      if (mounted) setState(() => _connected = true);
    };
    CallManager.instance.onEnded = () {
      if (mounted) Navigator.of(context).maybePop();
    };
    CallManager.instance.onRemoteStream = () {
      if (mounted) setState(() {});
    };
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_connected && mounted) setState(() => _seconds++);
    });
    _timeout = Timer(const Duration(seconds: 45), () async {
      if (!_connected && mounted) {
        await CallManager.instance.endCall();
        if (mounted) Navigator.of(context).maybePop();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timeout?.cancel();
    // Eski ekranın geri çağrıları bir sonraki aramayı etkilemesin.
    CallManager.instance.onConnected = null;
    CallManager.instance.onEnded = null;
    CallManager.instance.onRemoteStream = null;
    super.dispose();
  }

  String get _duration {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final manager = CallManager.instance;
    final muted = manager.muted;
    final controls = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FloatingActionButton(
          heroTag: 'mute',
          onPressed: () {
            manager.toggleMute();
            setState(() {});
          },
          child: Icon(muted ? Icons.mic_off : Icons.mic),
        ),
        if (manager.video) ...[
          const SizedBox(width: 24),
          FloatingActionButton(
            heroTag: 'camera',
            onPressed: () {
              manager.toggleCamera();
              setState(() {});
            },
            child: Icon(manager.cameraOn ? Icons.videocam : Icons.videocam_off),
          ),
          const SizedBox(width: 24),
          FloatingActionButton(
            heroTag: 'switchCamera',
            onPressed: () => manager.switchCamera(),
            child: const Icon(Icons.cameraswitch),
          ),
        ],
        const SizedBox(width: 24),
        FloatingActionButton(
          heroTag: 'hangup',
          backgroundColor: Colors.red,
          onPressed: () async {
            await manager.endCall();
            if (context.mounted) Navigator.of(context).maybePop();
          },
          child: const Icon(Icons.call_end, color: Colors.white),
        ),
      ],
    );
    if (manager.video) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: RTCVideoView(manager.remoteRenderer,
                    objectFit:
                        RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
              ),
              Positioned(
                right: 16,
                top: 16,
                width: 110,
                height: 150,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: RTCVideoView(manager.localRenderer,
                      mirror: true,
                      objectFit:
                          RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 32,
                child: Column(
                  children: [
                    Text(
                        _connected
                            ? '${widget.peer} · $_duration'
                            : 'Bağlanıyor...',
                        style: const TextStyle(color: Colors.white)),
                    const SizedBox(height: 16),
                    controls,
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    final seed = AppSettings.instance.seedColor;
    return Scaffold(
      backgroundColor: const Color(0xFF111B21),
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 52,
              backgroundColor: seed,
              child: Text(
                  widget.peer.isNotEmpty ? widget.peer[0].toUpperCase() : '?',
                  style: const TextStyle(fontSize: 42, color: Colors.white)),
            ),
            const SizedBox(height: 22),
            Text(widget.peer,
                style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w600,
                    color: Colors.white)),
            const SizedBox(height: 8),
            Text(_connected ? _duration : 'Bağlanıyor...',
                style: const TextStyle(color: Colors.white70, fontSize: 16)),
            const SizedBox(height: 52),
            controls,
          ],
        ),
      ),
    );
  }
}
