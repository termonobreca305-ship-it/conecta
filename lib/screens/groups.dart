import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../services/orbilink_api.dart';

void _say(BuildContext c, Object m) { if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$m'))); }

class GroupsScreen extends StatefulWidget { final OrbilinkApi api; const GroupsScreen({super.key, required this.api}); @override State<GroupsScreen> createState() => _GroupsState(); }
class _GroupsState extends State<GroupsScreen> {
  List<dynamic> groups = [];
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { final v = await widget.api.groupGet('') as List; if (mounted) setState(() => groups = v); } catch (e) { if (mounted) _say(context, e); } }
  Future<void> _create() async {
    try {
      final contacts = (await widget.api.contacts()).where((c) => c['approved'] == true).toList();
      final name = TextEditingController();
      final chosen = <String>{};
      if (!mounted) return;
      final ok = await showDialog<bool>(context: context, builder: (c) => StatefulBuilder(builder: (c, update) => AlertDialog(
        title: const Text('Novo grupo'),
        content: SizedBox(width: 320, height: 360, child: ListView(children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Nome')),
          for (final p in contacts) CheckboxListTile(title: Text('${p['name']}'), value: chosen.contains('${p['orbid']}'),
            onChanged: (v) => update(() => v == true ? chosen.add('${p['orbid']}') : chosen.remove('${p['orbid']}')))])),
        actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Criar'))])));
      if (ok != true) return;
      await widget.api.groupPost('', {'name': name.text, 'members': chosen.toList()});
      await _load();
    } catch (e) { if (mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Grupos')),
    floatingActionButton: FloatingActionButton(onPressed: _create, child: const Icon(Icons.group_add)),
    body: ListView(children: [for (final g in groups) ListTile(leading: const Icon(Icons.group), title: Text('${g['name']}'),
      onTap: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => GroupChat(api: widget.api, gid: g['gid'], name: g['name']))); _load(); })]));
}

class GroupChat extends StatefulWidget { final OrbilinkApi api; final String gid, name; const GroupChat({super.key, required this.api, required this.gid, required this.name}); @override State<GroupChat> createState() => _GroupChatState(); }
class _GroupChatState extends State<GroupChat> {
  final input = TextEditingController();
  List<dynamic> messages = [];
  Timer? timer;
  @override void initState() { super.initState(); _load(); timer = Timer.periodic(const Duration(seconds: 3), (_) => _load()); }
  @override void dispose() { timer?.cancel(); input.dispose(); super.dispose(); }
  Future<void> _load() async { try { final v = await widget.api.groupGet('/${widget.gid}/messages') as List; if (mounted) setState(() => messages = v); } catch (_) {} }
  Future<void> _send() async {
    final t = input.text.trim();
    if (t.isEmpty) return;
    try { await widget.api.groupPost('/${widget.gid}/messages', {'text': t}); input.clear(); await _load(); } catch (e) { if (mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.name), actions: [
      IconButton(icon: const Icon(Icons.video_call), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GroupCall(api: widget.api, gid: widget.gid)))),
      IconButton(icon: const Icon(Icons.exit_to_app), onPressed: () async {
        try { await widget.api.groupPost('/${widget.gid}/leave', {}); if (context.mounted) Navigator.pop(context); } catch (e) { if (context.mounted) _say(context, e); }
      })]),
    body: Column(children: [
      Expanded(child: ListView(reverse: true, children: [for (final m in messages.reversed) ListTile(title: Text('${m['text']}'), subtitle: Text('${m['name']}'))])),
      SafeArea(child: Row(children: [Expanded(child: TextField(controller: input, onSubmitted: (_) => _send())), IconButton(onPressed: _send, icon: const Icon(Icons.send))])),
    ]));
}

class GroupCall extends StatefulWidget { final OrbilinkApi api; final String gid; const GroupCall({super.key, required this.api, required this.gid}); @override State<GroupCall> createState() => _GroupCallState(); }
class _GroupCallState extends State<GroupCall> {
  final local = RTCVideoRenderer();
  final links = <String, RTCPeerConnection>{};
  final videos = <String, RTCVideoRenderer>{};
  MediaStream? stream;
  Map<String, dynamic> config = {};
  Timer? timer;
  int last = 0;
  bool busy = false, muted = false;
  String status = 'A entrar…';

  @override void initState() { super.initState(); _start(); }
  Future<void> _start() async {
    try {
      await local.initialize();
      config = {...await widget.api.webrtcConfig(), 'sdpSemantics': 'unified-plan'};
      stream = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': {'facingMode': 'user', 'width': 320, 'height': 240}});
      local.srcObject = stream;
      final room = await widget.api.groupPost('/${widget.gid}/join', {}) as Map;
      for (final other in room['others'] as List) { await _offer('$other'); }
      if (!mounted) return;
      setState(() => status = 'Chamada de grupo');
      timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    } catch (e) { if (mounted) setState(() => status = '$e'); }
  }
  Future<RTCPeerConnection> _link(String id) async {
    await _drop(id);
    final pc = await createPeerConnection(config);
    final view = RTCVideoRenderer();
    await view.initialize();
    links[id] = pc;
    videos[id] = view;
    pc.onTrack = (e) { if (e.streams.isNotEmpty && mounted) setState(() => view.srcObject = e.streams.first); };
    for (final track in stream!.getTracks()) { await pc.addTrack(track, stream!); }
    return pc;
  }
  /// Envia a descrição já com os candidatos ICE (espera no máximo 3 s).
  Future<void> _publish(String id, RTCPeerConnection pc, RTCSessionDescription description) async {
    final done = Completer<void>();
    pc.onIceGatheringState = (s) { if (s == RTCIceGatheringState.RTCIceGatheringStateComplete && !done.isCompleted) done.complete(); };
    await pc.setLocalDescription(description);
    await done.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    final full = await pc.getLocalDescription();
    await widget.api.groupPost('/${widget.gid}/signal', {'to': id, 'data': {'type': full!.type, 'sdp': full.sdp}});
  }
  Future<void> _offer(String id) async { final pc = await _link(id); await _publish(id, pc, await pc.createOffer()); }
  Future<void> _poll() async {
    if (busy) return;
    busy = true;
    try {
      final r = await widget.api.groupGet('/${widget.gid}/signal?after=$last') as Map;
      for (final s in r['signals'] as List) {
        last = s['id'] as int;
        final id = '${s['from']}', data = s['data'] as Map;
        final description = RTCSessionDescription('${data['sdp']}', '${data['type']}');
        if (data['type'] == 'offer') {
          final pc = await _link(id);
          await pc.setRemoteDescription(description);
          await _publish(id, pc, await pc.createAnswer());
        } else {
          await links[id]?.setRemoteDescription(description);
        }
      }
      final present = (r['present'] as List).map((e) => '$e').toSet();
      for (final id in links.keys.toList()) { if (!present.contains(id)) await _drop(id); }
      if (mounted) setState(() {});
    } catch (_) {} finally { busy = false; }
  }
  Future<void> _drop(String id) async {
    await links.remove(id)?.close();
    final view = videos.remove(id);
    if (view != null) { view.srcObject = null; if (mounted) setState(() {}); await view.dispose(); }
  }
  @override void dispose() {
    timer?.cancel();
    for (final pc in links.values) { pc.close(); }
    for (final v in videos.values) { v.dispose(); }
    stream?.getTracks().forEach((t) => t.stop());
    stream?.dispose();
    local.dispose();
    super.dispose();
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(status)),
    body: GridView.count(crossAxisCount: 2, children: [RTCVideoView(local, mirror: true), for (final v in videos.values) RTCVideoView(v)]),
    floatingActionButton: FloatingActionButton(onPressed: () => setState(() { muted = !muted; for (final t in stream?.getAudioTracks() ?? <MediaStreamTrack>[]) { t.enabled = !muted; } }), child: Icon(muted ? Icons.mic_off : Icons.mic)));
}

class EnginesScreen extends StatelessWidget {
  final OrbilinkApi api;
  const EnginesScreen({super.key, required this.api});
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Motores do PC')),
    body: ListView(children: [for (final e in const {'voz': 'Voz', 'ia': 'IA', 'lab6g': '6G LAB', 'tunnel': 'Túnel'}.entries) ListTile(
      title: Text(e.value),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final on in [true, false]) TextButton(child: Text(on ? 'Ligar' : 'Parar'), onPressed: () async {
          try { await api.engine(e.key, on); if (context.mounted) _say(context, 'Pedido enviado. Vê o estado no separador Rede.'); } catch (x) { if (context.mounted) _say(context, x); }
        })]))]));
}
