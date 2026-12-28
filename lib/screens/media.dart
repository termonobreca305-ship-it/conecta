import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/orbilink_api.dart';

void _say(BuildContext c, Object m) { if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$m'))); }
final _player = AudioPlayer();
final _cache = <String, Uint8List>{};

class MessageBody extends StatelessWidget {
  final OrbilinkApi api;
  final String text, id;
  final bool mine;
  const MessageBody({super.key, required this.api, required this.text, this.id = '', this.mine = false});
  Future<Uint8List> _load(String id) async => _cache[id] ??= Uint8List.fromList(await api.file(id));
  @override Widget build(BuildContext context) => GestureDetector(
    onLongPress: !mine || id.isEmpty || id.startsWith('local-') ? null : () => _menu(context),
    child: _content(context));
  Future<void> _menu(BuildContext context) async {
    final input = TextEditingController(text: text);
    final action = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      content: text.startsWith('[') ? const Text('Apagar esta mensagem?') : TextField(controller: input),
      actions: [TextButton(onPressed: () => Navigator.pop(c, 'delete'), child: const Text('Apagar')),
        if (!text.startsWith('[')) FilledButton(onPressed: () => Navigator.pop(c, 'edit'), child: const Text('Editar'))]));
    if (action == null) return;
    try { await api.changeMessage(id, action == 'edit' ? input.text : null); } catch (e) { if (context.mounted) _say(context, e); }
  }
  Widget _content(BuildContext context) {
    final m = RegExp(r'^\[(img|audio|video|doc):([0-9a-f]{32})\](.*)$').firstMatch(text);
    if (m == null) return Text(text);
    final id = m[2]!;
    if (m[1] == 'video' || m[1] == 'doc') {
      final name = m[3]!.isEmpty ? (m[1] == 'video' ? 'video.mp4' : 'documento') : m[3]!;
      return TextButton.icon(icon: Icon(m[1] == 'video' ? Icons.movie : Icons.description), label: Flexible(child: Text(name)),
        onPressed: () async {
          try {
            final file = File('${(await getTemporaryDirectory()).path}/$name');
            await file.writeAsBytes(await _load(id));
            await Share.shareXFiles([XFile(file.path)]);
          } catch (e) { if (context.mounted) _say(context, e); }
        });
    }
    if (m[1] == 'audio') {
      return TextButton.icon(icon: const Icon(Icons.play_arrow), label: const Text('Mensagem de áudio'),
        onPressed: () async { try { await _player.play(BytesSource(await _load(id))); } catch (e) { if (context.mounted) _say(context, e); } });
    }
    return FutureBuilder<Uint8List>(future: _load(id), builder: (_, s) => s.hasData
        ? Image.memory(s.data!, width: 220, gaplessPlayback: true)
        : Text(s.hasError ? 'Imagem indisponível' : 'A carregar imagem…'));
  }
}

class AttachButtons extends StatefulWidget {
  final OrbilinkApi api;
  final String peerId;
  const AttachButtons({super.key, required this.api, required this.peerId});
  @override State<AttachButtons> createState() => _AttachState();
}
class _AttachState extends State<AttachButtons> {
  final _recorder = AudioRecorder();
  bool recording = false;
  @override void dispose() { _recorder.dispose(); super.dispose(); }
  Future<void> _send(String kind, List<int> bytes, String name) async {
    if (bytes.length > 4 * 1024 * 1024) { if (mounted) _say(context, 'Máximo 4 MB.'); return; }
    final queued = await Outbox.send(widget.api, widget.peerId, kind, bytes, name);
    if (queued && mounted) _say(context, 'Sem ligação. Fica em fila e é enviado depois.');
  }
  Future<void> _video() async {
    try {
      final x = await ImagePicker().pickVideo(source: ImageSource.gallery);
      if (x != null) await _send('video', await x.readAsBytes(), x.name);
    } catch (e) { if (mounted) _say(context, e); }
  }
  Future<void> _document() async {
    try {
      final x = await openFile();
      if (x != null) await _send('doc', await x.readAsBytes(), x.name);
    } catch (e) { if (mounted) _say(context, e); }
  }
  Future<void> _image() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1280, imageQuality: 70);
      if (x != null) await _send('img', await x.readAsBytes(), x.name);
    } catch (e) { if (mounted) _say(context, e); }
  }
  Future<void> _audio() async {
    try {
      if (recording) {
        final path = await _recorder.stop();
        if (mounted) setState(() => recording = false);
        if (path != null) await _send('audio', await File(path).readAsBytes(), 'voz.m4a');
      } else if (await _recorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        await _recorder.start(const RecordConfig(bitRate: 32000), path: '${dir.path}/voz.m4a');
        if (mounted) setState(() => recording = true);
      }
    } catch (e) { if (mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    PopupMenuButton<String>(icon: const Icon(Icons.attach_file),
      onSelected: (v) => v == 'img' ? _image() : v == 'video' ? _video() : _document(),
      itemBuilder: (_) => const [PopupMenuItem(value: 'img', child: Text('Imagem')), PopupMenuItem(value: 'video', child: Text('Vídeo')), PopupMenuItem(value: 'doc', child: Text('Documento'))]),
    IconButton(onPressed: _audio, icon: Icon(recording ? Icons.stop_circle : Icons.mic, color: recording ? Colors.red : null)),
  ]);
}

/// Alertas no Android enquanto a APP está aberta ou em segundo plano.
class Notifier {
  static const _channel = MethodChannel('orbilink/notify');
  static bool _busy = false;
  static Future<void> check(OrbilinkApi api) async {
    if (_busy || !api.hasSession) return;
    _busy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final seen = prefs.getStringList('notif_seen');
      final list = await api.notifications();
      String key(dynamic n) => '${n['type']}|${n['orbid']}|${n['at']}';
      if (seen != null && (prefs.getBool('notif_on') ?? true) && await Permission.notification.isGranted) {
        const titles = {'contact_request': 'Pedido de contacto', 'missed_call': 'Chamada perdida', 'message': 'Nova mensagem'};
        for (final n in list) {
          if (!seen.contains(key(n))) await _channel.invokeMethod('show', {'id': key(n).hashCode, 'title': titles[n['type']], 'text': n['name']});
        }
      }
      await prefs.setStringList('notif_seen', [for (final n in list) key(n)]);
    } catch (_) {} finally { _busy = false; }
  }
}

class PrivacyTiles extends StatefulWidget { final OrbilinkApi api; const PrivacyTiles({super.key, required this.api}); @override State<PrivacyTiles> createState() => _PrivacyState(); }
class _PrivacyState extends State<PrivacyTiles> {
  Map<String, dynamic>? p;
  bool alerts = true;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load([Map<String, dynamic>? change]) async {
    try {
      final v = await widget.api.privacy(change);
      final prefs = await SharedPreferences.getInstance();
      if (mounted) setState(() { p = v; alerts = prefs.getBool('notif_on') ?? true; });
    } catch (e) { if (mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) => Column(children: [
    SwitchListTile(title: const Text('Notificações'), value: alerts, onChanged: (v) async {
      await (await SharedPreferences.getInstance()).setBool('notif_on', v);
      if (v) await Permission.notification.request();
      if (mounted) setState(() => alerts = v);
    }),
    if (p != null) SwitchListTile(title: const Text('Podem encontrar-me pelo número'), value: p!['searchable'] == true, onChanged: (v) => _load({'searchable': v})),
    if (p != null) SwitchListTile(title: const Text('Mostrar que estou online'), value: p!['show_online'] == true, onChanged: (v) => _load({'show_online': v})),
  ]);
}

/// Anexos sem ligação ficam guardados no telemóvel até poderem ser enviados.
class Outbox {
  static bool _busy = false;
  static Future<bool> send(OrbilinkApi api, String peer, String kind, List<int> bytes, String name) async {
    try {
      await api.sendFile(peer, kind, bytes, name);
      return false;
    } on OrbilinkApiException { rethrow; } catch (_) {
      final file = File('${(await getApplicationDocumentsDirectory()).path}/fila_${DateTime.now().microsecondsSinceEpoch}');
      await file.writeAsBytes(bytes);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('outbox', [...prefs.getStringList('outbox') ?? [], jsonEncode([peer, kind, file.path, name])]);
      return true;
    }
  }
  static Future<void> flush(OrbilinkApi api) async {
    if (_busy || !api.hasSession) return;
    _busy = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final item in [...prefs.getStringList('outbox') ?? <String>[]]) {
        final v = jsonDecode(item) as List;
        final file = File(v[2]);
        try {
          await api.sendFile(v[0], v[1], await file.readAsBytes(), v[3]);
        } on OrbilinkApiException catch (e) {
          if (e.statusCode == 401 || e.statusCode == 429) break;
        }
        await prefs.setStringList('outbox', [...prefs.getStringList('outbox') ?? []]..remove(item));
        if (await file.exists()) await file.delete();
      }
    } catch (_) {} finally { _busy = false; }
  }
}

class TypingTitle extends StatefulWidget {
  final OrbilinkApi api;
  final String peerId, title;
  const TypingTitle({super.key, required this.api, required this.peerId, required this.title});
  static DateTime _last = DateTime(2000);
  static void ping(OrbilinkApi api, String peer) {
    if (DateTime.now().difference(_last).inSeconds < 3) return;
    _last = DateTime.now();
    api.typing(peer).catchError((_) {});
  }
  @override State<TypingTitle> createState() => _TypingState();
}
class _TypingState extends State<TypingTitle> {
  Timer? timer;
  bool typing = false;
  @override void initState() { super.initState(); timer = Timer.periodic(const Duration(seconds: 3), (_) async {
    try { final v = await widget.api.peerTyping(widget.peerId); if (mounted) setState(() => typing = v); } catch (_) {} }); }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  @override Widget build(BuildContext context) => Text(typing ? '${widget.title} · a escrever…' : widget.title);
}

class Avatar extends StatefulWidget {
  final OrbilinkApi api;
  final String id;
  final double radius;
  final bool editable;
  const Avatar({super.key, required this.api, required this.id, this.radius = 20, this.editable = false});
  @override State<Avatar> createState() => _AvatarState();
}
class _AvatarState extends State<Avatar> {
  Uint8List? bytes;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final v = await widget.api.photo(widget.id); if (mounted && v != null) setState(() => bytes = Uint8List.fromList(v)); } catch (_) {}
  }
  Future<void> _change() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 320, maxHeight: 320, imageQuality: 70);
      if (x == null) return;
      await widget.api.setPhoto(await x.readAsBytes());
      await _load();
    } catch (e) { if (mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) => GestureDetector(onTap: widget.editable ? _change : null,
    child: CircleAvatar(radius: widget.radius, backgroundImage: bytes == null ? null : MemoryImage(bytes!), child: bytes == null ? const Icon(Icons.person) : null));
}

class ScanScreen extends StatefulWidget { const ScanScreen({super.key}); @override State<ScanScreen> createState() => _ScanState(); }
class _ScanState extends State<ScanScreen> {
  bool done = false;
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Ler QR ORBILINK')),
    body: MobileScanner(onDetect: (capture) {
      final v = capture.barcodes.isEmpty ? null : capture.barcodes.first.rawValue;
      if (done || v == null) return;
      done = true;
      Navigator.pop(context, v);
    }));
}
