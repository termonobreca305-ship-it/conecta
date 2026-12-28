import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/orbilink_api.dart';
import '../services/ai_call_engine.dart';
import '../services/spatial_reconstruction_engine.dart';
import '../services/spatial_mesh_renderer.dart';

class CallScreen extends StatefulWidget {
  final OrbilinkApi api;
  final String peerId;
  final String peerName;
  final String? incomingCallId;
  const CallScreen({super.key, required this.api, required this.peerId, required this.peerName, this.incomingCallId});
  @override State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with WidgetsBindingObserver {
  final _local = RTCVideoRenderer();
  final _remote = RTCVideoRenderer();
  final _environment = RTCVideoRenderer();
  final _ai = const AiCallEngine();
  final _spatial = SpatialReconstructionEngine();
  String _spatialStatus = 'Reconstrução 3D nativa não instalada';
  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _spatialVideoStream;
  MediaStream? _environmentStream;
  RTCRtpSender? _suspendedVideoSender;
  Timer? _poll;
  WebSocket? _events;
  StreamSubscription? _eventsSub;
  bool _syncingSignals = false;
  String? _callId;
  String _status = 'A preparar câmara e microfone…';
  String _quality = 'A avaliar ligação';
  bool _muted = false, _cameraOff = false, _speaker = true, _spatialConsent = false;
  String _dualVisionMode = 'screen';
  bool _environmentStarting = false;
  int _lastIceId = 0;
  Timer? _statsTimer;
  StreamSubscription<String>? _spatialStatusSub;
  String _appliedProfile = '';
  final List<Map<String, dynamic>> _pendingLocalIce = [];
  RTCDataChannel? _spatialChannel;
  StreamSubscription<SpatialFrame>? _spatialSubscription;
  SpatialFrame? _remoteSpatialFrame;
  SpatialFrame? _localSpatialFrame;
  DateTime _lastSpatialSend = DateTime.fromMillisecondsSinceEpoch(0);
  bool get _incoming => widget.incomingCallId != null;

  @override void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); _callId = widget.incomingCallId; _setup(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _stopEnvironmentView();
      if (_spatial.isCapturing) _spatial.stopCapture();
      if (mounted) setState(() => _dualVisionMode = 'screen');
    } else if (state == AppLifecycleState.resumed && _suspendedVideoSender != null) {
      _restoreLocalCameraAfterDepth();
    }
  }
  Future<void> _setup() async {
    try {
      await _local.initialize(); await _remote.initialize(); await _environment.initialize();
      final spatialReady = await _spatial.initialize();
      _spatialStatus = spatialReady
          ? 'Motor espacial disponível · profundidade depende do dispositivo'
          : 'Vídeo real ativo · módulo espacial indisponível';
      final iceConfig = await widget.api.webrtcConfig();
      final config = {...iceConfig, 'sdpSemantics': 'unified-plan'};
      _pc = await createPeerConnection(config);
      _pc!.onDataChannel = _attachSpatialChannel;
      if (!_incoming) {
        final init = RTCDataChannelInit()..ordered = false..maxRetransmits = 0;
        _spatialChannel = await _pc!.createDataChannel('orbilink-spatial-v1', init);
        _attachSpatialChannel(_spatialChannel!);
      }
      _pc!.onIceCandidate = (candidate) { if (candidate.candidate == null) return; final data = candidate.toMap(); final id = _callId; if (id == null) { _pendingLocalIce.add(data); } else { widget.api.addCallIce(id, data).catchError((_) {}); } };
      _pc!.onTrack = (event) { if (event.streams.isNotEmpty && mounted) setState(() => _remote.srcObject = event.streams.first); };
      _pc!.onConnectionState = (state) { if (!mounted) return; setState(() => _status = 'Ligação: ${state.name}'); };
      _spatialSubscription = _spatial.frames.listen(_onLocalSpatialFrame);
      _spatialStatusSub = _spatial.status.listen((m) { if (mounted) setState(() => _spatialStatus = m); });
      _localStream = await navigator.mediaDevices.getUserMedia(_ai.mediaConstraints);
      _local.srcObject = _localStream;
      for (final track in _localStream!.getTracks()) { await _pc!.addTrack(track, _localStream!); }
      if (_incoming) { await _acceptIncoming(); } else { await _startOutgoing(); }
      _quality = 'a medir a rede…';
      _statsTimer = Timer.periodic(const Duration(seconds: 5), (_) => _adaptQuality());
      _connectCallEvents();
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => _syncSignals());
      if (mounted) setState(() {});
    } catch (e) { if (mounted) setState(() => _status = 'Não foi possível iniciar: $e'); }
  }
  Future<void> _connectCallEvents() async {
    try {
      _events = await widget.api.connectEvents();
      _eventsSub = _events!.listen((raw) {
        try {
          final event = jsonDecode(raw.toString());
          if (event is Map && event['call_id']?.toString() == _callId) {
            if (event['event'] == 'call.ended' && mounted) {
              setState(() => _status = 'A chamada terminou.');
            } else {
              _syncSignals();
            }
          }
        } catch (_) { /* ignora evento inválido */ }
      }, onError: (_) {}, onDone: () { _events = null; });
    } catch (_) { /* polling HTTP é o mecanismo de recuperação */ }
  }

  /// Lê as métricas reais do WebRTC e ajusta o vídeo enviado.
  Future<void> _adaptQuality() async {
    final pc = _pc;
    if (pc == null) return;
    try {
      double? loss, jitter, rtt;
      for (final report in await pc.getStats()) {
        final v = report.values;
        double? n(String key) => v[key] is num ? (v[key] as num).toDouble() : null;
        if (report.type == 'remote-inbound-rtp' && (v['kind'] ?? v['mediaType']) == 'video') {
          final f = n('fractionLost'), j = n('jitter'), r = n('roundTripTime');
          if (f != null) loss = f * 100;
          if (j != null) jitter = j * 1000;
          if (r != null) rtt = r * 1000;
        } else if (report.type == 'candidate-pair' && v['state'] == 'succeeded' && rtt == null) {
          final r = n('currentRoundTripTime');
          if (r != null) rtt = r * 1000;
        }
      }
      if (loss == null && jitter == null && rtt == null) return;
      final profile = _ai.recommend(packetLossPercent: loss, jitterMs: jitter, roundTripMs: rtt);
      if (profile.label != _appliedProfile) {
        for (final sender in await pc.getSenders()) {
          if (sender.track?.kind != 'video') continue;
          final parameters = sender.parameters;
          final encodings = parameters.encodings;
          if (encodings == null || encodings.isEmpty) continue;
          for (final e in encodings) {
            e.maxBitrate = profile.maxBitrate;
            e.scaleResolutionDownBy = 720 / profile.height;
          }
          if (await sender.setParameters(parameters)) _appliedProfile = profile.label;
        }
      }
      if (mounted) setState(() => _quality = '${profile.label} · ${rtt?.round() ?? '?'} ms · perda ${loss?.toStringAsFixed(1) ?? '?'}%');
    } catch (_) { /* a chamada continua sem adaptação */ }
  }

  Future<void> _toggleFaceCapture() async {
    if (_spatial.isCapturing) {
      await _spatial.stopCapture();
      await _restoreLocalCameraAfterDepth();
      if (mounted) setState(() => _spatialStatus = 'Captura 3D desligada');
      return;
    }
    final consent = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ativar rosto 3D?'),
        content: const Text('A câmara frontal mede os pontos do teu rosto e envia-os ao contacto. O teu vídeo fica desligado enquanto o rosto 3D estiver ativo.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Agora não')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Autorizar')),
        ],
      ),
    ) ?? false;
    if (!consent) return;
    await _stopEnvironmentView();
    if (mounted) setState(() => _dualVisionMode = 'screen');
    await _suspendLocalCameraForDepth();
    final started = await _spatial.startCapture(consentGranted: true);
    if (!started) await _restoreLocalCameraAfterDepth();
    if (mounted) setState(() => _spatialStatus = started
        ? 'Rosto 3D ativo'
        : 'Rosto 3D falhou: ${_spatial.lastError ?? 'motor indisponível'}');
  }

  void _attachSpatialChannel(RTCDataChannel channel) {
    _spatialChannel = channel;
    channel.onMessage = (message) {
      if (!message.isBinary) {
        try {
          final decoded = jsonDecode(message.text);
          if (decoded is Map<String, dynamic>) {
            final frame = spatialFrameFromWire(decoded);
            if (frame != null && mounted) setState(() => _remoteSpatialFrame = frame);
          }
        } catch (_) { /* ignora frame incompleto ou inválido */ }
      }
    };
  }

  void _onLocalSpatialFrame(SpatialFrame frame) {
    _localSpatialFrame = frame;
    final now = DateTime.now();
    if (now.difference(_lastSpatialSend).inMilliseconds < 100) return;
    _lastSpatialSend = now;
    final channel = _spatialChannel;
    if (channel == null || channel.state != RTCDataChannelState.RTCDataChannelOpen) return;
    // Limite defensivo para evitar bloquear a chamada com malhas enormes.
    if (frame.vertices.length > 18000 || frame.triangleIndices.length > 36000) return;
    try { channel.send(RTCDataChannelMessage(jsonEncode(spatialFrameToWire(frame)))); } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _startOutgoing() async {
    final offer = await _pc!.createOffer({'offerToReceiveAudio': true, 'offerToReceiveVideo': true});
    await _pc!.setLocalDescription(offer);
    final result = await widget.api.createCall(peerId: widget.peerId, offer: {'type': offer.type, 'sdp': offer.sdp}, mode: 'video3d');
    _callId = result['call_id'].toString();
    for (final candidate in _pendingLocalIce) { await widget.api.addCallIce(_callId!, candidate); }
    _pendingLocalIce.clear();
    if (mounted) setState(() => _status = 'A chamar ${widget.peerName}…');
  }
  Future<void> _acceptIncoming() async {
    final call = await widget.api.getCall(_callId!);
    final offer = call['offer'] as Map;
    await _pc!.setRemoteDescription(RTCSessionDescription(offer['sdp'].toString(), offer['type'].toString()));
    final answer = await _pc!.createAnswer({'offerToReceiveAudio': true, 'offerToReceiveVideo': true});
    await _pc!.setLocalDescription(answer);
    await widget.api.answerCall(_callId!, {'type': answer.type, 'sdp': answer.sdp});
    if (mounted) setState(() => _status = 'A estabelecer chamada com ${widget.peerName}…');
  }
  Future<void> _syncSignals() async {
    final id = _callId; final pc = _pc;
    if (id == null || pc == null || _syncingSignals) return;
    _syncingSignals = true;
    try {
      final call = await widget.api.getCall(id);
      if (!_incoming && call['answer'] is Map && pc.signalingState != RTCSignalingState.RTCSignalingStateStable) {
        final a = call['answer'] as Map;
        if (a['sdp'] != null) await pc.setRemoteDescription(RTCSessionDescription(a['sdp'].toString(), a['type'].toString()));
      }
      final candidates = await widget.api.callIce(id, _lastIceId);
      for (final item in candidates) {
        if (item is Map) {
          _lastIceId = (item['id'] as num?)?.toInt() ?? _lastIceId;
          final c = item['candidate'];
          if (c is Map) await pc.addCandidate(RTCIceCandidate(c['candidate']?.toString(), c['sdpMid']?.toString(), (c['sdpMLineIndex'] as num?)?.toInt()));
        }
      }
      if (call['status'] == 'ended' && mounted) setState(() => _status = 'A chamada terminou.');
    } catch (_) { /* polling resiliente */ }
    finally { _syncingSignals = false; }
  }
  Future<void> _toggleMute() async { _muted = !_muted; for (final t in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) { t.enabled = !_muted; } if (mounted) setState(() {}); }
  Future<void> _toggleCamera() async { _cameraOff = !_cameraOff; for (final t in _localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) { t.enabled = !_cameraOff; } if (mounted) setState(() {}); }
  Future<void> _suspendLocalCameraForDepth() async {
    final pc = _pc;
    if (pc == null) return;
    final senders = await pc.getSenders();
    for (final sender in senders) {
      if (sender.track?.kind == 'video') {
        _suspendedVideoSender = sender;
        await sender.replaceTrack(null);
        break;
      }
    }
    for (final track in _localStream?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      await track.stop();
    }
    if (mounted) setState(() => _local.srcObject = null);
  }

  Future<void> _restoreLocalCameraAfterDepth() async {
    final sender = _suspendedVideoSender;
    if (sender == null || _pc == null) return;
    try {
      final stream = await navigator.mediaDevices.getUserMedia({'audio': false, 'video': {'facingMode': 'user'}});
      final tracks = stream.getVideoTracks();
      final track = tracks.isNotEmpty ? tracks.first : null;
      if (track != null) {
        await sender.replaceTrack(track);
        await _spatialVideoStream?.dispose();
        _spatialVideoStream = stream;
        if (mounted) setState(() => _local.srcObject = stream);
      } else {
        await stream.dispose();
      }
    } catch (_) {
      if (mounted) setState(() => _spatialStatus = 'Captura 3D terminou; reativa a câmara manualmente.');
    }
    _suspendedVideoSender = null;
  }

  /// Abre a câmara traseira como visor do ambiente para a modalidade AR.
  /// Não substitui a câmara frontal enviada pela chamada. Alguns Android não
  /// permitem duas câmaras simultâneas; nesses casos a modalidade AR fica indisponível.
  Future<void> _startEnvironmentView() async {
    if (_environmentStarting || _environmentStream != null) return;
    setState(() => _environmentStarting = true);
    try {
      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'facingMode': 'environment',
          'width': {'ideal': 1280},
          'height': {'ideal': 720},
          'frameRate': {'ideal': 24, 'max': 30},
        },
      });
      final tracks = stream.getVideoTracks();
      if (tracks.isEmpty) {
        await stream.dispose();
        throw StateError('A câmara traseira não disponibilizou vídeo.');
      }
      _environmentStream = stream;
      _environment.srcObject = stream;
      if (mounted) setState(() => _spatialStatus =
          'Visão traseira ativa · imagem do ambiente no ecrã');
    } catch (e) {
      if (mounted) {
        setState(() => _spatialStatus =
            'Câmara traseira indisponível em simultâneo: $e');
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Este Android pode não permitir usar as câmaras frontal e traseira ao mesmo tempo. A chamada continua normal.'),
        ));
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _environmentStarting = false);
    }
  }

  Future<void> _stopEnvironmentView() async {
    final stream = _environmentStream;
    _environmentStream = null;
    _environment.srcObject = null;
    if (stream != null) await stream.dispose();
    if (mounted) setState(() {});
  }

  Future<void> _setDualVisionMode(String mode) async {
    if (mode == _dualVisionMode) return;
    if (mode == 'ar') {
      final consent = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Ativar visão espacial?'),
          content: const Text('O ORBILINK vai abrir a câmara traseira para mostrar o ambiente e sobrepor a representação 3D remota no ecrã. A câmara frontal da chamada continuará ativa se o telefone suportar as duas câmaras simultaneamente. A imagem traseira é apresentada localmente e não é enviada ao contacto.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Autorizar')),
          ],
        ),
      ) ?? false;
      if (!consent) return;
      try {
        await _startEnvironmentView();
      } catch (_) {
        // Mantém o modo selecionável para que o utilizador veja o motivo e possa voltar.
      }
    } else {
      await _stopEnvironmentView();
    }
    if (mounted) setState(() => _dualVisionMode = mode);
  }

  Future<void> _toggleSpatialCapture() async {
    if (_spatial.isCapturing) {
      await _spatial.stopCapture();
      await _restoreLocalCameraAfterDepth();
      if (mounted) setState(() => _spatialStatus = 'Captura volumétrica desligada');
      return;
    }
    final consent = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ativar captura espacial 3D?'),
        content: const Text('A captura volumétrica usa a câmara traseira e a profundidade ARCore. Move lentamente o telemóvel à volta da pessoa. O vídeo frontal local poderá ficar indisponível durante a digitalização. A captura só começa com a tua autorização e pode ser desligada a qualquer momento.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Agora não')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Autorizar')),
        ],
      ),
    ) ?? false;
    if (!consent) return;
    _spatialConsent = true;
    // ARCore assume a câmara traseira; liberta o feed traseiro antes de iniciar a digitalização.
    await _stopEnvironmentView();
    if (mounted) setState(() => _dualVisionMode = 'screen');
    await _suspendLocalCameraForDepth();
    final started = await _spatial.startVolumetricCapture(consentGranted: _spatialConsent);
    if (!started) await _restoreLocalCameraAfterDepth();
    if (mounted) setState(() => _spatialStatus = started
        ? 'Profundidade ARCore ativa · fusão volumétrica experimental'
        : 'Depth API indisponível ou ARCore não instalado neste Android');
  }
  Future<void> _end() async {
    _poll?.cancel(); _statsTimer?.cancel(); await _stopEnvironmentView(); await _spatialSubscription?.cancel(); await _spatialChannel?.close(); await _spatial.dispose(); await _restoreLocalCameraAfterDepth(); await _spatialVideoStream?.dispose(); if (_callId != null) { try { await widget.api.endCall(_callId!); } catch (_) {} }
    await _pc?.close(); await _localStream?.dispose(); if (mounted) Navigator.pop(context);
  }
  @override void dispose() { WidgetsBinding.instance.removeObserver(this); _poll?.cancel(); _statsTimer?.cancel(); _spatialStatusSub?.cancel(); _eventsSub?.cancel(); _events?.close(); _spatialSubscription?.cancel(); _spatialChannel?.close(); _spatial.dispose(); _environmentStream?.dispose(); _spatialVideoStream?.dispose(); _pc?.close(); _localStream?.dispose(); _local.dispose(); _remote.dispose(); _environment.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF050B16),
    appBar: AppBar(title: Text('ORBILINK 3D · ${widget.peerName}'), backgroundColor: Colors.transparent),
    body: SafeArea(child: Column(children: [
      Expanded(child: Stack(fit: StackFit.expand, children: [
        if (_dualVisionMode == 'ar') ...[
          if (_environment.srcObject != null)
            RTCVideoView(_environment, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
          else
            Container(color: const Color(0xFF101B2D), alignment: Alignment.center,
              child: const Padding(padding: EdgeInsets.all(24), child: Text(
                'A câmara traseira não está disponível. Verifica a compatibilidade de câmaras simultâneas neste Android.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)))),
          if (_remoteSpatialFrame != null)
            Positioned.fill(child: IgnorePointer(child: SpatialMeshView(frame: _remoteSpatialFrame))),
          if (_remoteSpatialFrame == null)
            const Positioned(left: 16, right: 16, bottom: 58, child: Text(
              'À espera da geometria 3D do outro participante…', textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white, shadows: [Shadow(blurRadius: 5, color: Colors.black)]))),
        ] else ...[
          if (_remoteSpatialFrame != null) SpatialMeshView(frame: _remoteSpatialFrame)
          else if (_remote.srcObject != null) RTCVideoView(_remote, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
          if (_remote.srcObject == null) _WaitingForRemoteStage(peerName: widget.peerName),
        ],
        Positioned(right: 14, top: 14, width: 112, height: 158, child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Container(color: const Color(0xFF1E293B), child: _cameraOff || _local.srcObject == null ? const Center(child: Icon(Icons.videocam_off)) : RTCVideoView(_local, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)))),
        Positioned(left: 14, bottom: 14, child: Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)), child: Text(_status, style: const TextStyle(fontSize: 12)))),
      ])),
      Container(width: double.infinity, padding: const EdgeInsets.all(14), color: const Color(0xFF101B2D), child: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.graphic_eq, color: Colors.tealAccent, size: 18), const SizedBox(width: 7), Flexible(child: Text('Qualidade adaptativa: $_quality', style: const TextStyle(fontSize: 12)))]),
        const SizedBox(height: 6),
        Text('DUAL VISION: $_spatialStatus', textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Colors.white60)),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment<String>(value: 'screen', label: Text('3D Screen'), icon: Icon(Icons.view_in_ar)),
            ButtonSegment<String>(value: 'ar', label: Text('Visão AR'), icon: Icon(Icons.camera_rear)),
          ],
          selected: {_dualVisionMode},
          onSelectionChanged: (selection) => _setDualVisionMode(selection.first),
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
        ),
        const SizedBox(height: 12),
        Wrap(alignment: WrapAlignment.center, spacing: 14, runSpacing: 8, children: [
          _control(_muted ? Icons.mic_off : Icons.mic, _muted ? 'Ativar som' : 'Silenciar', _toggleMute),
          _control(_cameraOff ? Icons.videocam_off : Icons.videocam, 'Câmara', _toggleCamera),
          _control(Icons.face, 'Rosto 3D', _toggleFaceCapture),
          _control(Icons.view_in_ar, 'Captura 3D', _toggleSpatialCapture),
          _control(_speaker ? Icons.volume_up : Icons.hearing, 'Áudio', () async { _speaker = !_speaker; await Helper.setSpeakerphoneOn(_speaker); if (mounted) setState(() {}); }),
          _control(Icons.call_end, 'Terminar', _end, danger: true),
        ]),
      ])),
    ])),
  );
  Widget _control(IconData icon, String label, VoidCallback action, {bool danger = false}) => Column(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 25, backgroundColor: danger ? Colors.red : const Color(0xFF26364B), child: IconButton(onPressed: action, icon: Icon(icon, color: Colors.white))), const SizedBox(height: 5), Text(label, style: const TextStyle(fontSize: 10))]);
}

class _WaitingForRemoteStage extends StatelessWidget {
  final String peerName;
  const _WaitingForRemoteStage({required this.peerName});

  @override
  Widget build(BuildContext context) => Container(
        color: const Color(0xFF081321),
        alignment: Alignment.center,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.videocam, size: 48, color: Colors.white38),
          const SizedBox(height: 12),
          Text('À espera de $peerName',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          const Text('A imagem real da câmara aparecerá aqui.',
              style: TextStyle(color: Colors.white60, fontSize: 12)),
          const SizedBox(height: 14),
          const Text('Reconstrução humana 3D: módulo nativo em integração',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.tealAccent, fontSize: 11)),
        ]),
      );
}
