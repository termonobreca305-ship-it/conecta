import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import '../services/orbilink_api.dart';
import 'call_screen.dart';

class CallsScreen extends StatefulWidget {
  final OrbilinkApi api;
  const CallsScreen({super.key, required this.api});
  @override State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  Timer? _timer;
  WebSocket? _events;
  StreamSubscription? _eventsSub;
  List<dynamic> _incoming = [];
  List<dynamic> _peers = [];
  bool _loading = true;
  String? _error;
  @override void initState() { super.initState(); _refresh(); _connectEvents(); _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh()); }
  Future<void> _connectEvents() async {
    try {
      _events = await widget.api.connectEvents();
      _eventsSub = _events!.listen((_) { if (mounted) _refresh(); },
        onError: (_) {}, onDone: () { _events = null; });
    } catch (_) { /* polling permanece como fallback */ }
  }
  @override void dispose() { _timer?.cancel(); _eventsSub?.cancel(); _events?.close(); super.dispose(); }
  Future<void> _refresh() async {
    try {
      final values = await Future.wait([widget.api.incomingCalls(), widget.api.peers()]);
      if (!mounted) return;
      setState(() { _incoming = values[0] as List<dynamic>; _peers = (values[1] as List).where((p) => p is Map && p['approved'] == true).toList(); _loading = false; _error = null; });
    } catch (e) { if (mounted) setState(() { _loading = false; _error = e.toString(); }); }
  }
  String _id(dynamic p) => (p is Map ? (p['node_id'] ?? p['user_id'] ?? p['id'] ?? '') : '').toString();
  String _name(dynamic p) => (p is Map ? (p['name'] ?? _id(p)) : 'Contacto').toString();
  void _start(dynamic peer) => Navigator.push(context, MaterialPageRoute(builder: (_) => CallScreen(api: widget.api, peerId: _id(peer), peerName: _name(peer))));
  void _accept(dynamic call) => Navigator.push(context, MaterialPageRoute(builder: (_) => CallScreen(api: widget.api, incomingCallId: call['call_id'].toString(), peerId: call['caller_id'].toString(), peerName: call['caller_id'].toString())));
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Videochamadas ORBILINK')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: _refresh, child: ListView(padding: const EdgeInsets.all(16), children: [
      if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
      const Text('Chamadas recebidas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      if (_incoming.isEmpty) const ListTile(leading: Icon(Icons.call_missed), title: Text('Nenhuma chamada pendente')),
      ..._incoming.map((c) => Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.videocam)), title: Text('Chamada de ${c['caller_id']}'), subtitle: const Text('Videochamada 3D experimental'), trailing: FilledButton(onPressed: () => _accept(c), child: const Text('Atender'))))),
      const SizedBox(height: 20),
      const Text('Iniciar videochamada', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      if (_peers.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Adiciona primeiro um contacto ORBILINK para iniciar uma chamada.')),
      ..._peers.map((p) => Card(child: ListTile(leading: CircleAvatar(child: Icon(p['online'] == true ? Icons.person : Icons.person_outline)), title: Text(_name(p)), subtitle: Text('${_id(p)} · ${p['online'] == true ? 'Online' : 'Offline'}'), trailing: IconButton(tooltip: 'Videochamada', onPressed: () => _start(p), icon: const Icon(Icons.video_call, color: Colors.tealAccent))))),
      const SizedBox(height: 12), const Text('A chamada usa WebRTC. A apresentação 3D nesta versão é um palco visual experimental; não é ainda reconstrução holográfica volumétrica.' , style: TextStyle(color: Colors.white60, fontSize: 12)),
    ])),
  );
}
