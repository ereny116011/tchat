import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import 'api.dart';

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
  String? peer;
  bool muted = false;
  final Set<String> _seenSignals = {};
  Timer? _pollTimer;
  int _callStartedAt = 0;
  void Function()? onConnected;
  void Function()? onEnded;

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

  Future<RTCPeerConnection> _createPc(String peerUser) async {
    final pc = await createPeerConnection(_config);
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': false,
    });
    for (final track in _localStream!.getTracks()) {
      await pc.addTrack(track, _localStream!);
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

  /// Arayan taraf: offer gönderir, answer/ICE için yoklamaya başlar.
  Future<void> startCall(String peerUser) async {
    if (!await _micPermission()) {
      throw Exception('Mikrofon izni gerekli.');
    }
    peer = peerUser;
    muted = false;
    _callStartedAt = DateTime.now().millisecondsSinceEpoch;
    _pc = await _createPc(peerUser);
    final offer = await _pc!.createOffer({'offerToReceiveAudio': true});
    await _pc!.setLocalDescription(offer);
    await Api.sendSignal(peerUser, {'kind': 'offer', 'sdp': offer.sdp});
    _startPolling();
  }

  /// Aranan taraf: gelen offer'ı kabul eder.
  Future<void> acceptCall(String peerUser, String offerSdp) async {
    if (!await _micPermission()) {
      throw Exception('Mikrofon izni gerekli.');
    }
    peer = peerUser;
    muted = false;
    _callStartedAt = DateTime.now().millisecondsSinceEpoch;
    _pc = await _createPc(peerUser);
    await _pc!.setRemoteDescription(RTCSessionDescription(offerSdp, 'offer'));
    final answer = await _pc!.createAnswer({'offerToReceiveAudio': true});
    await _pc!.setLocalDescription(answer);
    await Api.sendSignal(peerUser, {'kind': 'answer', 'sdp': answer.sdp});
    _startPolling();
  }

  Future<void> rejectCall(String peerUser) async {
    await _ignore(Api.sendSignal(peerUser, {'kind': 'reject'}));
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final p = peer;
      if (p == null || _pc == null) return;
      try {
        final msgs = await Api.messages(p,
            after: _callStartedAt - 60000);
        for (final m in msgs) {
          if (m['type'] != 'signal' || m['from'] == Api.username) continue;
          final id = m['id'].toString();
          if (_seenSignals.contains(id)) continue;
          _seenSignals.add(id);
          await _handleSignal(m['body'].toString());
        }
      } catch (_) {
        // Ağ hatasında bir sonraki yoklamada tekrar denenir.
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

  void toggleMute() {
    muted = !muted;
    for (final track in _localStream?.getAudioTracks() ?? []) {
      track.enabled = !muted;
    }
  }

  Future<void> endCall({bool notifyPeer = true}) async {
    _pollTimer?.cancel();
    _pollTimer = null;
    final p = peer;
    if (notifyPeer && p != null) {
      await _ignore(Api.sendSignal(p, {'kind': 'hangup'}));
    }
    for (final track in _localStream?.getTracks() ?? []) {
      await track.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    await _pc?.close();
    _pc = null;
    peer = null;
    onEnded?.call();
  }
}

/// Gelen arama ekranı.
class IncomingCallScreen extends StatelessWidget {
  final String from;
  final String offerSdp;
  const IncomingCallScreen(
      {super.key, required this.from, required this.offerSdp});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 48,
              backgroundColor: const Color(0xFF16A34A),
              child: Text(from.isNotEmpty ? from[0].toUpperCase() : '?',
                  style: const TextStyle(fontSize: 40, color: Colors.white)),
            ),
            const SizedBox(height: 20),
            Text(from,
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('Sesli arama...'),
            const SizedBox(height: 48),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FloatingActionButton(
                  heroTag: 'reject',
                  backgroundColor: Colors.red,
                  onPressed: () async {
                    await CallManager.instance.rejectCall(from);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  child: const Icon(Icons.call_end, color: Colors.white),
                ),
                const SizedBox(width: 48),
                FloatingActionButton(
                  heroTag: 'accept',
                  backgroundColor: const Color(0xFF16A34A),
                  onPressed: () async {
                    try {
                      await CallManager.instance.acceptCall(from, offerSdp);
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
                  child: const Icon(Icons.call, color: Colors.white),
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
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_connected && mounted) setState(() => _seconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String get _duration {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final muted = CallManager.instance.muted;
    return Scaffold(
      body: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircleAvatar(
              radius: 48,
              backgroundColor: const Color(0xFF16A34A),
              child: Text(
                  widget.peer.isNotEmpty
                      ? widget.peer[0].toUpperCase()
                      : '?',
                  style: const TextStyle(fontSize: 40, color: Colors.white)),
            ),
            const SizedBox(height: 20),
            Text(widget.peer,
                style:
                    const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(_connected ? _duration : 'Bağlanıyor...'),
            const SizedBox(height: 48),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FloatingActionButton(
                  heroTag: 'mute',
                  onPressed: () {
                    CallManager.instance.toggleMute();
                    setState(() {});
                  },
                  child: Icon(muted ? Icons.mic_off : Icons.mic),
                ),
                const SizedBox(width: 48),
                FloatingActionButton(
                  heroTag: 'hangup',
                  backgroundColor: Colors.red,
                  onPressed: () async {
                    await CallManager.instance.endCall();
                    if (context.mounted) Navigator.of(context).maybePop();
                  },
                  child: const Icon(Icons.call_end, color: Colors.white),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
