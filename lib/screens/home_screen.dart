import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/orbilink_api.dart';
import 'calls_screen.dart';
import 'call_screen.dart';
import 'extras.dart';
import 'media.dart';
import 'groups.dart';
import 'package:permission_handler/permission_handler.dart';

class HomeScreen extends StatefulWidget { final Future<void> Function() onLogout; const HomeScreen({super.key, required this.onLogout}); @override State<HomeScreen> createState()=>_HomeScreenState(); }
class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  OrbilinkApi? api; Timer? _presenceTimer; Timer? _syncTimer; StreamSubscription<dynamic>? _eventsSubscription; String? _deviceId; String syncState='A sincronizar'; bool _syncRunning=false; int tab=0; bool loading=true; String? error; Map<String,dynamic>? status; Map<String,dynamic>? identity; List<dynamic> peers=[]; List<dynamic> events=[]; Map<String,dynamic>? mesh;
  Map<String,dynamic> core={}; Map<String,dynamic> networkRoute={}; Timer? _callTimer; Timer? _notifyTimer; final Set<String> _seenCalls={};
  Future<void> _checkCalls() async { if(api==null || !api!.hasSession)return; try { for(final c in await api!.incomingCalls()){ final id=c['call_id'].toString(); if(!_seenCalls.add(id) || !mounted)continue; final from=c['caller_id'].toString(); final yes=await showDialog<bool>(context:context,barrierDismissible:false,builder:(x)=>AlertDialog(title:const Text('Chamada recebida'),content:Text(from),actions:[TextButton(onPressed:()=>Navigator.pop(x,false),child:const Text('Recusar')),FilledButton(onPressed:()=>Navigator.pop(x,true),child:const Text('Atender'))])); if(!mounted)return; if(yes==true){await Navigator.push(context,MaterialPageRoute(builder:(_)=>CallScreen(api:api!,peerId:from,peerName:from,incomingCallId:id)));}else{await api!.endCall(id);} } } catch(_) {} }
  Future<void> _loadCore() async {
    try {
      final values = await Future.wait([api!.coreState(), api!.networkRoutes()]);
      if (mounted) setState(() { core = values[0] as Map<String,dynamic>; networkRoute = values[1] as Map<String,dynamic>; });
    } catch (_) {}
  }
  Future<void> _addContact() async {
    final controller = TextEditingController();
    Map<String, dynamic>? found;
    bool searching = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Adicionar contacto ORBILINK'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'Número ORBILINK',
                    hintText: 'ORB-…',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                if (found != null) ...[
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(child: Icon(Icons.person)),
                    title: Text((found!['display_name'] ?? found!['name'] ?? 'Utilizador ORBILINK').toString()),
                    subtitle: Text((found!['numero'] ?? found!['orbid'] ?? controller.text).toString()),
                  ),
                ],
                if (searching) const Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            if (found == null)
              FilledButton(
                onPressed: searching ? null : () async {
                  final number = controller.text.trim().toUpperCase();
                  if (number.isEmpty) return;
                  setDialogState(() => searching = true);
                  try {
                    final result = await api!.lookupContact(number);
                    if (dialogContext.mounted) {
                      setDialogState(() {
                        found = result['user'] is Map
                            ? Map<String, dynamic>.from(result['user'] as Map)
                            : result;
                        searching = false;
                      });
                    }
                  } catch (e) {
                    if (dialogContext.mounted) setDialogState(() => searching = false);
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Não foi possível encontrar este número: $e')),
                    );
                  }
                },
                child: const Text('Pesquisar'),
              )
            else
              FilledButton.icon(
                onPressed: () async {
                  try {
                    await api!.addContact(controller.text.trim().toUpperCase());
                    if (dialogContext.mounted) Navigator.pop(dialogContext);
                    await _refresh();
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Contacto guardado na tua conta.')),
                    );
                  } catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Não foi possível guardar o contacto: $e')),
                    );
                  }
                },
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Guardar contacto'),
              ),
          ],
        ),
      ),
    );
    controller.dispose();
  }
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this); _init();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed){_runSync();_connectEvents();}}
  Future<void> _init() async { api=await OrbilinkApi.load(); await _registerThisDevice(); await _runSync(); await _connectEvents(); await _refresh(); await _loadCore(); await Permission.notification.request(); _notifyTimer=Timer.periodic(const Duration(seconds:10), (_) => { Notifier.check(api!); Outbox.flush(api!); }); _callTimer=Timer.periodic(const Duration(seconds:4), (_) => _checkCalls()); _presenceTimer=Timer.periodic(const Duration(seconds:20), (_) async { if(api?.hasSession==true && _deviceId!=null){try{await api!.heartbeat(_deviceId!);}catch(_){}} }); _syncTimer=Timer.periodic(const Duration(seconds:30), (_) => _runSync()); }
  Future<void> _runSync() async { if(_syncRunning || api==null || !api!.hasSession || _deviceId==null)return; _syncRunning=true; try { await api!.registerDevice(deviceId:_deviceId!,deviceName:'Android ORBILINK'); final result=await api!.syncNow(_deviceId!); if(!mounted)return; final snapshot=result['snapshot'] as Map<String,dynamic>; setState((){identity=snapshot['user'] as Map<String,dynamic>? ?? identity;peers=(snapshot['contacts'] as List<dynamic>?) ?? (snapshot['peers'] as List<dynamic>? ?? peers);syncState='Sincronizado · ${result['pending']} pendentes${(result['rejected'] as int)>0?' · ${result['rejected']} recusadas':''}';}); } catch (_) { if(mounted)setState(()=>syncState='Offline · cache local / aguardando ligação'); } finally { _syncRunning=false; } }
  Future<void> _connectEvents() async { if(api==null || !api!.hasSession)return; await _eventsSubscription?.cancel(); try { final socket=await api!.connectEvents(); _eventsSubscription=socket.listen((raw){ try { final event=jsonDecode(raw.toString()); if(event is Map && event['event']=='call.incoming') _checkCalls(); if(event is Map && (event['event']=='sync.changed' || event['event']=='message.new')) _runSync(); } catch (_) {} },onError:(_){},onDone:(){ }); } catch (_) {} }
  Future<void> _registerThisDevice() async { if(api==null || !api!.hasSession)return; final prefs=await SharedPreferences.getInstance(); var id=prefs.getString('orbilink_mobile_device_id'); if(id==null){final r=Random.secure(); id=List.generate(16,(_)=>r.nextInt(256).toRadixString(16).padLeft(2,'0')).join(); await prefs.setString('orbilink_mobile_device_id',id);} _deviceId=id; try{await api!.registerDevice(deviceId:id,deviceName:'Android ORBILINK');await api!.heartbeat(id);}catch(_){} }
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);_presenceTimer?.cancel();_syncTimer?.cancel();_callTimer?.cancel();_notifyTimer?.cancel();_eventsSubscription?.cancel();super.dispose();}
  Future<void> _refresh() async { if(api==null)return; setState(()=>loading=true); try { final values=await Future.wait([api!.status(),api!.identity(),api!.contacts().catchError((_) => api!.peers()),api!.events(),api!.mesh(),api!.networkRoutes(),api!.coreState()]); if(!mounted)return; setState((){status=values[0] as Map<String,dynamic>; identity=values[1] as Map<String,dynamic>; peers=values[2] as List<dynamic>; events=values[3] as List<dynamic>; mesh=values[4] as Map<String,dynamic>; networkRoute=values[5] as Map<String,dynamic>; core=values[6] as Map<String,dynamic>; error=null; loading=false;}); } catch(e){final snapshot=await api!.cachedSyncSnapshot();if(!mounted)return;if(snapshot!=null){setState((){status={'status':'offline-cache'};identity=snapshot['user'] as Map<String,dynamic>?;peers=(snapshot['contacts'] as List<dynamic>?) ?? (snapshot['peers'] as List<dynamic>? ?? []);events=[];mesh={'routes':[]};error=null;loading=false;syncState='Offline · a mostrar cache local';});}else{setState(() { error=e.toString(); loading=false; });}} }
  void _settings() { final c=TextEditingController(text:api?.baseUrl??''); showDialog(context:context,builder:(_)=>AlertDialog(title:const Text('Servidor ORBILINK'),content:TextField(controller:c,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'URL base da API móvel',hintText:'http://192.168.1.20:8100')),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Cancelar')),TextButton(onPressed:()async{try{await api?.saveUrl(c.text);final result=await api?.checkMobileApi();if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('API móvel disponível: ${result?['api_version']??'v1'}')));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Não foi possível validar a API: $e')));}},child:const Text('Testar ligação')),FilledButton(onPressed:()async{try{await api?.saveUrl(c.text);if(mounted)Navigator.pop(context);await _refresh();}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}},child:const Text('Guardar'))])); }
  @override Widget build(BuildContext context){ final pages=[_dashboard(),_conversations(),_network(),_profile()]; return Scaffold(appBar:AppBar(title:const Text('ORBILINK 1.0.8',style:TextStyle(fontWeight:FontWeight.w800,letterSpacing:1.1)),actions:[IconButton(onPressed:_runSync,icon:const Icon(Icons.sync)),IconButton(onPressed:_refresh,icon:const Icon(Icons.refresh)),IconButton(onPressed:_settings,icon:const Icon(Icons.settings_outlined)),IconButton(onPressed:()async{await widget.onLogout();},icon:const Icon(Icons.logout),tooltip:'Terminar sessão')]),body:loading?const Center(child:CircularProgressIndicator()):error!=null?_errorView():pages[tab],bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const[NavigationDestination(icon:Icon(Icons.home_outlined),selectedIcon:Icon(Icons.home),label:'Início'),NavigationDestination(icon:Icon(Icons.chat_bubble_outline),label:'Conversas'),NavigationDestination(icon:Icon(Icons.hub_outlined),label:'Rede'),NavigationDestination(icon:Icon(Icons.person_outline),label:'Perfil')])); }
  Widget _errorView()=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off_outlined,size:56),const SizedBox(height:12),const Text('Não foi possível ligar à plataforma',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),const SizedBox(height:8),Text(error!,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white60)),const SizedBox(height:16),FilledButton(onPressed:_settings,child:const Text('Configurar servidor')),TextButton(onPressed:_refresh,child:const Text('Tentar novamente'))])));
  Widget _dashboard()=>RefreshIndicator(onRefresh:_refresh,child:ListView(padding:const EdgeInsets.all(16),children:[_welcomeCard(),const SizedBox(height:16),const Text('Acesso rápido',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),const SizedBox(height:10),GridView.count(crossAxisCount:2,shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),mainAxisSpacing:10,crossAxisSpacing:10,childAspectRatio:1.6,children:[_quick(Icons.groups,'Grupos','Conversa e vídeo',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>GroupsScreen(api:api!)))),_quick(Icons.memory,'Motores','Comandar o PC',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>EnginesScreen(api:api!)))),_quick(Icons.history,'Histórico','Chamadas',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>HistoryScreen(api:api!)))),_quick(Icons.contacts,'Contactos','Gerir',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ContactsScreen(api:api!)))),_quick(Icons.dialpad,'Teclado','Marcar número',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>DialScreen(api:api!)))),_quick(Icons.notifications,'Notificações','Avisos',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>NotificationsScreen(api:api!)))),_quick(Icons.security,'Definições','Privacidade e sessão',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>SecurityScreen(api:api!)))),_quick(Icons.chat,'Mensagens','Conversar',()=>setState(()=>tab=1)),_quick(Icons.call_outlined,'Chamadas','Áudio e vídeo',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CallsScreen(api:api!)))),_quick(Icons.videocam_outlined,'Vídeo 3D','Abrir chamadas',()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>CallsScreen(api:api!)))),_quick(Icons.smart_toy_outlined,'Assistente IA','Abrir assistente',_assistant)]),const SizedBox(height:20),Text('Dispositivos ligados (${peers.length})',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),...peers.take(4).map(_peerTile)]));
  Widget _welcomeCard()=>Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF075985),Color(0xFF0F766E)]),borderRadius:BorderRadius.circular(20)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('A tua comunicação, sem fronteiras.',style:TextStyle(fontSize:19,fontWeight:FontWeight.bold)),const SizedBox(height:8),Text('Nó: ${identity?['user_id']??identity?['node_id']??identity?['id']??'ORBILINK'}',maxLines:1,overflow:TextOverflow.ellipsis),const SizedBox(height:12),Row(children:[const Icon(Icons.circle,size:10,color:Colors.lightGreenAccent),const SizedBox(width:7),Text('${(status?['status'] == 'ok' || status?['status'] == 'online') ? 'Core ligado' : 'Estado do Core por confirmar'} · ${peers.length} contactos')]) ]));
  Widget _quick(IconData icon,String title,String sub,VoidCallback? action)=>InkWell(onTap:action,borderRadius:BorderRadius.circular(16),child:Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:const Color(0xFF172235),borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,children:[Icon(icon,color:const Color(0xFF5EEAD4),size:26),const SizedBox(height:8),Text(title,style:const TextStyle(fontWeight:FontWeight.bold)),Text(sub,style:const TextStyle(color:Colors.white54,fontSize:12))])));
  Widget _conversations()=>ListView(padding:const EdgeInsets.all(16),children:[const Text('Conversas',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),TextButton.icon(onPressed:_addContact,icon:const Icon(Icons.person_add),label:const Text('Adicionar por número ORBILINK')),const SizedBox(height:8),if(peers.isEmpty)const Padding(padding:EdgeInsets.all(20),child:Text('Ainda não tens contactos. Toca em “Adicionar por número ORBILINK”, pesquisa o número partilhado pelo teu contacto e guarda-o aqui.')), ...peers.map((p)=>ListTile(leading:CircleAvatar(child:Icon((p is Map && p['online']==true)?Icons.person:Icons.person_outline)),title:Text(_peerName(p)),subtitle:Text('${_peerId(p)} · ${(p is Map && p['online']==true)?'Online':'Offline'}'),trailing:(p is Map && p['approved']!=true)?TextButton(onPressed:()async{try{await api!.approve(_peerId(p));await _refresh();}catch(e){await api!.queueContactApproval(_peerId(p));await _runSync();if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Pedido guardado para sincronização.')));}},child:const Text('Adicionar')):const Icon(Icons.chevron_right),onTap:(p is Map && p['approved']==true)?()=>_openChat(p):null))]);
  String _peerId(dynamic p)=>(p is Map?(p['node_id']??p['id']??'').toString():''); String _peerName(dynamic p)=>(p is Map?(p['name']??p['label']??_peerId(p)).toString():'Dispositivo');
  Widget _peerTile(dynamic p)=>ListTile(contentPadding:EdgeInsets.zero,leading:const CircleAvatar(child:Icon(Icons.devices)),title:Text(_peerName(p)),subtitle:Text(_peerId(p),maxLines:1,overflow:TextOverflow.ellipsis));
  Widget _network()=>ListView(padding:const EdgeInsets.all(16),children:[const Text('Estado da rede',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:12),Card(child:ListTile(leading:const Icon(Icons.sync),title:const Text('Sincronização Mob ↔ Core'),subtitle:Text(syncState),trailing:IconButton(onPressed:_runSync,icon:const Icon(Icons.refresh)))),Card(child:ListTile(leading:const Icon(Icons.hub),title:const Text('Nós conhecidos'),trailing:Text('${peers.length}'))),Card(child:ListTile(leading:const Icon(Icons.alt_route),title:const Text('Rotas Mesh'),trailing:Text('${(mesh?['routes'] is List)?(mesh!['routes'] as List).length:0}'))),Card(child:ListTile(leading:const Icon(Icons.router),title:const Text('Caminho de comunicação seleccionado'),subtitle:Text((networkRoute['selected_path'] ?? networkRoute['reason'] ?? 'A aguardar estado da Central').toString()),trailing:Text((networkRoute['status'] ?? 'sem dados').toString()))),const SizedBox(height:16),const Text('Motores no PC (inclui 6G LAB)',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),...core.entries.map((e)=>ListTile(dense:true,title:Text(e.key),trailing:Text(e.value.toString()))),const Text('Eventos recentes',style:TextStyle(fontWeight:FontWeight.bold,fontSize:18)),...events.reversed.take(15).map((e)=>ListTile(leading:const Icon(Icons.bolt),title:Text(e.toString(),maxLines:2,overflow:TextOverflow.ellipsis)))]);
  static const _provincias = ['Cabinda','Zaire','Uíge','Bengo','Luanda','Icolo e Bengo','Cuanza-Norte','Malanje','Lunda-Norte','Lunda-Sul','Cuanza-Sul','Benguela','Huambo','Bié','Moxico','Moxico Leste','Cuando','Cubango','Namibe','Huíla','Cunene'];

  Future<void> _pedirNumero(String codigo) async {
    try {
      final v = await api!.pedirNumero(codigo);
      if (mounted) setState(() => identity = v);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget _numero() {
    final numero = identity?['numero']?.toString();
    if (numero != null && numero.isNotEmpty) {
      return Center(child: SelectableText('ORBILINK $numero', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)));
    }
    return DropdownButtonFormField<String>(
      decoration: const InputDecoration(labelText: 'Província (para obter o número)', border: OutlineInputBorder()),
      items: [for (var i = 0; i < _provincias.length; i++) DropdownMenuItem(value: (i + 1).toString().padLeft(2, '0'), child: Text(_provincias[i]))],
      onChanged: (v) { if (v != null) _pedirNumero(v); },
    );
  }

  Widget _profile()=>ListView(padding:const EdgeInsets.all(16),children:[const Text('Meu perfil',style:TextStyle(fontSize:22,fontWeight:FontWeight.bold)),const SizedBox(height:16),Center(child:identity?['orbid']==null?const CircleAvatar(radius:38,child:Icon(Icons.person,size:42)):Avatar(api:api!,id:identity!['orbid'].toString(),radius:38,editable:true)),const SizedBox(height:12),Center(child:Text((identity?['display_name']??identity?['name']??'Utilizador ORBILINK').toString(),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:18))),const SizedBox(height:12),_numero(),const SizedBox(height:12),const Text('Identidade do nó',textAlign:TextAlign.center),SelectableText((identity?['user_id']??identity?['node_id']??identity?['id']??'A aguardar dados').toString(),textAlign:TextAlign.center),const SizedBox(height:18),ListTile(leading:const Icon(Icons.settings),title:const Text('Configurar servidor'),onTap:_settings),ListTile(leading:const Icon(Icons.qr_code),title:const Text('QR de identidade'),subtitle:const Text('Mostrar para partilhar'),onTap:_showQr)]);
  void _showQr() {
    final value = (identity?['numero'] ?? identity?['orbid'] ?? '').toString();
    if (value.isEmpty) return;
    showDialog<void>(context: context, builder: (c) => AlertDialog(
      title: const Text('A minha identidade ORBILINK'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 220, height: 220, child: QrImageView(data: value, backgroundColor: Colors.white)),
        const SizedBox(height: 12), SelectableText(value)]),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Fechar'))]));
  }
  Future<void> _assistant()async{final c=TextEditingController();showDialog(context:context,builder:(_)=>AlertDialog(title:const Text('Assistente ORBILINK'),content:TextField(controller:c,decoration:const InputDecoration(hintText:'Escreve o que precisas...'),maxLines:3),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Fechar')),FilledButton(onPressed:()async{Navigator.pop(context);try{final r=await api!.askAssistant(c.text);final reply=r is Map?(r['reply']??r['detail']??r.toString()).toString():r.toString();final mode=r is Map?(r['mode']??'').toString():'';if(mounted)showDialog(context:context,builder:(_)=>AlertDialog(title:Text(mode=='rules'?'Assistente ORBILINK · modo regras':'Resposta ORBILINK'),content:SingleChildScrollView(child:Text(reply)),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('OK'))]));}catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}},child:const Text('Enviar'))]));}
  void _openChat(dynamic peer){final id=_peerId(peer);Navigator.push(context,MaterialPageRoute(builder:(_)=>ChatScreen(api:api!,peerId:id,title:_peerName(peer))));}
}

class ChatScreen extends StatefulWidget {final OrbilinkApi api;final String peerId,title;const ChatScreen({super.key,required this.api,required this.peerId,required this.title});@override State<ChatScreen> createState()=>_ChatScreenState();}
class _ChatScreenState extends State<ChatScreen>{final c=TextEditingController();List<dynamic> messages=[];bool busy=true;String? error;Timer? poll;@override void initState(){super.initState();_load();poll=Timer.periodic(const Duration(seconds:3),(_)=>_load());}@override void dispose(){poll?.cancel();c.dispose();super.dispose();}Future<void> _load()async{try{final m=await widget.api.messages(widget.peerId);if(mounted)setState(() { messages=m; busy=false; error=null; });}catch(e){final cached=await widget.api.cachedMessagesForPeer(widget.peerId);if(mounted)setState(() { messages=cached; busy=false; error=cached.isEmpty?e.toString():null; });}}Future<void> _send()async{final t=c.text.trim();if(t.isEmpty)return;c.clear();try{await widget.api.sendMessage(widget.peerId,t);await _load();}catch(e){await widget.api.queueMessage(widget.peerId,t);if(mounted){setState((){messages=[...messages,{'message_id':'local-${DateTime.now().microsecondsSinceEpoch}','sender_id':'me','recipient_id':widget.peerId,'text':t,'status':'queued'}];});ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Sem ligação. Mensagem guardada e será enviada na próxima sincronização.')));}}}@override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:TypingTitle(api:widget.api,peerId:widget.peerId,title:widget.title)),body:Column(children:[Expanded(child:busy?const Center(child:CircularProgressIndicator()):error!=null?Center(child:Text(error!)):ListView(padding:const EdgeInsets.all(12),children:messages.map((m){final mine=m is Map && m['sender_id']!=widget.peerId;final body=m is Map?(m['text']??'').toString():m.toString();final state=m is Map?(m['status']??'').toString():'';return Align(alignment:mine?Alignment.centerRight:Alignment.centerLeft,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:320),child:Card(color:mine?const Color(0xFF075985):const Color(0xFF26364B),child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.end,children:[Align(alignment:Alignment.centerLeft,child:MessageBody(api:widget.api,text:body,id:m is Map?(m['message_id']??'').toString():'',mine:mine)),if(mine)Text(state=='read'?'Lida':state=='delivered'?'Entregue':state=='queued'?'Em fila':'Enviada',style:const TextStyle(fontSize:10,color:Colors.white70))])))));}).toList())),SafeArea(child:Padding(padding:const EdgeInsets.all(8),child:Row(children:[AttachButtons(api:widget.api,peerId:widget.peerId),Expanded(child:TextField(controller:c,decoration:const InputDecoration(hintText:'Escreve uma mensagem',border:OutlineInputBorder()),onChanged:(_)=>TypingTitle.ping(widget.api,widget.peerId),onSubmitted:(_)=>_send())),const SizedBox(width:8),IconButton.filled(onPressed:_send,icon:const Icon(Icons.send))])))]));}
