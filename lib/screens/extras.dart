import 'package:flutter/material.dart';
import '../services/orbilink_api.dart';
import 'call_screen.dart';
import 'media.dart';

void _say(BuildContext c, Object m) { if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text('$m'))); }

/// Guarda o contacto pelo número e, se for mútuo, inicia a chamada.
Future<void> _callNumber(BuildContext c, OrbilinkApi api, String number) async {
  try {
    final r = await api.addContact(number);
    final user = r['user'] as Map;
    if (!c.mounted) return;
    if (r['mutual'] != true) { _say(c, 'Pedido enviado. A outra pessoa tem de te adicionar antes da chamada.'); return; }
    await Navigator.push(c, MaterialPageRoute(builder: (_) => CallScreen(api: api, peerId: user['orbid'].toString(), peerName: user['display_name'].toString())));
  } catch (e) { if (c.mounted) _say(c, e); }
}

class ContactsScreen extends StatefulWidget { final OrbilinkApi api; const ContactsScreen({super.key, required this.api}); @override State<ContactsScreen> createState() => _ContactsState(); }
class _ContactsState extends State<ContactsScreen> {
  List<dynamic> all = [];
  String filter = '';
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async { try { final v = await widget.api.contacts(); if (mounted) setState(() => all = v); } catch (e) { if (mounted) _say(context, e); } }
  Future<void> _add() async {
    final input = TextEditingController();
    final number = await showDialog<String>(context: context, builder: (c) => AlertDialog(
      title: const Text('Adicionar contacto'),
      content: TextField(controller: input, decoration: const InputDecoration(labelText: 'Número ORBILINK ou ORB-ID')),
      actions: [FilledButton(onPressed: () => Navigator.pop(c, input.text), child: const Text('Guardar'))]));
    if (number == null || number.trim().isEmpty) return;
    try { await widget.api.addContact(number); await _load(); } catch (e) { if (mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) {
    final shown = all.where((p) => '${p['name']} ${p['numero']} ${p['orbid']}'.toLowerCase().contains(filter)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Contactos'), actions: [IconButton(icon: const Icon(Icons.qr_code_scanner), onPressed: () async {
        final code = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const ScanScreen()));
        if (code == null) return;
        try { await widget.api.addContact(code); await _load(); } catch (e) { if (mounted) _say(context, e); }
      })]),
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.person_add)),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Pesquisar'), onChanged: (v) => setState(() => filter = v.toLowerCase()))),
        Expanded(child: ListView(children: [for (final p in shown) ListTile(
          leading: Avatar(api: widget.api, id: '${p['orbid']}'),
          title: Text('${p['name']}'),
          subtitle: Text('${p['numero'] ?? p['orbid']}${p['blocked'] == true ? ' · bloqueado' : p['approved'] == true ? '' : ' · pendente'}'),
          onTap: () => _callNumber(context, widget.api, '${p['orbid']}'),
          onLongPress: () async {
            try { await widget.api.block('${p['orbid']}', p['blocked'] != true); await _load(); if (mounted) _say(context, p['blocked'] == true ? 'Desbloqueado' : 'Bloqueado'); } catch (e) { if (mounted) _say(context, e); }
          },
          trailing: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () async {
            final yes = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
              title: Text('Eliminar ${p['name']}?'),
              actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Não')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Eliminar'))]));
            if (yes != true) return;
            try { await widget.api.deleteContact('${p['orbid']}'); await _load(); } catch (e) { if (mounted) _say(context, e); }
          }))])),
      ]));
  }
}

class DialScreen extends StatefulWidget { final OrbilinkApi api; const DialScreen({super.key, required this.api}); @override State<DialScreen> createState() => _DialState(); }
class _DialState extends State<DialScreen> {
  String number = '';
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Teclado')),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(20), child: Text(number.isEmpty ? '983 05 0001' : number, style: TextStyle(fontSize: 30, color: number.isEmpty ? Colors.white24 : Colors.white))),
      Expanded(child: GridView.count(crossAxisCount: 3, childAspectRatio: 1.7, children: [
        for (final k in ['1','2','3','4','5','6','7','8','9','','0','⌫'])
          k.isEmpty ? const SizedBox() : TextButton(
            onPressed: () => setState(() {
              if (k != '⌫') { if (number.length < 16) number += k; }
              else if (number.isNotEmpty) { number = number.substring(0, number.length - 1); }
            }),
            child: Text(k, style: const TextStyle(fontSize: 26))),
      ])),
      Padding(padding: const EdgeInsets.all(20), child: FloatingActionButton(backgroundColor: Colors.green, onPressed: () { if (number.isNotEmpty) _callNumber(context, widget.api, number); }, child: const Icon(Icons.call))),
    ]));
}

class NotificationsScreen extends StatelessWidget {
  final OrbilinkApi api;
  const NotificationsScreen({super.key, required this.api});
  static const _labels = {'contact_request': 'Pedido de contacto', 'missed_call': 'Chamada perdida', 'message': 'Mensagem recebida'};
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notificações')),
    body: FutureBuilder<List<dynamic>>(future: api.notifications(), builder: (context, s) {
      if (s.hasError) return Center(child: Text('${s.error}'));
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      return ListView(children: [for (final n in s.data!) ListTile(
        title: Text('${_labels[n['type']]} · ${n['name']}'),
        subtitle: Text('${n['at'] ?? 'Toca para aceitar'}'),
        onTap: n['type'] != 'contact_request' ? null : () async {
          try { await api.approve('${n['orbid']}'); if (context.mounted) _say(context, 'Contacto aceite.'); } catch (e) { if (context.mounted) _say(context, e); }
        })]);
    }));
}

class SecurityScreen extends StatelessWidget {
  final OrbilinkApi api;
  const SecurityScreen({super.key, required this.api});
  Future<void> _password(BuildContext context) async {
    final a = TextEditingController(), b = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Mudar palavra-passe'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: a, obscureText: true, decoration: const InputDecoration(labelText: 'Atual')),
        TextField(controller: b, obscureText: true, decoration: const InputDecoration(labelText: 'Nova (mín. 8)'))]),
      actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Guardar'))]));
    if (ok != true) return;
    try { await api.changePassword(a.text, b.text); if (context.mounted) _say(context, 'Palavra-passe alterada.'); } catch (e) { if (context.mounted) _say(context, e); }
  }
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Definições')),
    body: FutureBuilder<Map<String, dynamic>>(future: api.me(), builder: (context, s) => ListView(children: [
      PrivacyTiles(api: api),
      ListTile(leading: const Icon(Icons.edit), title: const Text('Mudar nome'), onTap: () async {
        final v = await _ask(context, 'Novo nome');
        if (v == null) return;
        try { await api.rename(v); if (context.mounted) _say(context, 'Nome alterado.'); } catch (e) { if (context.mounted) _say(context, e); }
      }),
      ListTile(leading: const Icon(Icons.delete_forever, color: Colors.red), title: const Text('Apagar conta'), onTap: () async {
        final v = await _ask(context, 'Palavra-passe (apaga tudo, sem volta)', secret: true);
        if (v == null) return;
        try { await api.deleteAccount(v); if (context.mounted) _say(context, 'Conta apagada. Toca em sair.'); } catch (e) { if (context.mounted) _say(context, e); }
      }),
      ListTile(leading: const Icon(Icons.lock), title: const Text('Mudar palavra-passe'), onTap: () => _password(context)),
      ListTile(leading: const Icon(Icons.logout), title: const Text('Terminar as outras sessões'), onTap: () async {
        try { await api.logoutOthers(); if (context.mounted) _say(context, 'Outras sessões terminadas.'); } catch (e) { if (context.mounted) _say(context, e); }
      }),
      const ListTile(title: Text('Dispositivos registados')),
      for (final d in (s.data?['devices'] as List? ?? const [])) ListTile(leading: const Icon(Icons.phone_android), title: Text('${d['device_name']}'), subtitle: Text('${d['device_id']}')),
    ])));
}

Future<String?> _ask(BuildContext context, String label, {bool secret = false}) {
  final input = TextEditingController();
  return showDialog<String>(context: context, builder: (c) => AlertDialog(
    content: TextField(controller: input, obscureText: secret, decoration: InputDecoration(labelText: label)),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(c, input.text), child: const Text('Confirmar'))]));
}

class HistoryScreen extends StatelessWidget {
  final OrbilinkApi api;
  const HistoryScreen({super.key, required this.api});
  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Histórico de chamadas')),
    body: FutureBuilder<List<dynamic>>(future: api.callHistory(), builder: (context, s) {
      if (s.hasError) return Center(child: Text('${s.error}'));
      if (!s.hasData) return const Center(child: CircularProgressIndicator());
      return ListView(children: [for (final h in s.data!) ListTile(
        leading: Icon(h['outgoing'] == true ? Icons.call_made : Icons.call_received, color: h['answered'] == true ? Colors.green : Colors.red),
        title: Text('${h['name']}'), subtitle: Text('${h['at']}'),
        onTap: () => _callNumber(context, api, '${h['orbid']}'))]);
    }));
}
