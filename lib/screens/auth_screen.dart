import 'package:flutter/material.dart';
import '../services/orbilink_api.dart';

class AuthScreen extends StatefulWidget {
  final OrbilinkApi api;
  final VoidCallback onAuthenticated;
  const AuthScreen({super.key, required this.api, required this.onAuthenticated});
  @override State<AuthScreen> createState() => _AuthScreenState();
}
class _AuthScreenState extends State<AuthScreen> {
  final _server = TextEditingController();
  final _id = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _register = false, _busy = false, _obscure = true;
  String? _provincia;
  static const _provincias = ['Cabinda','Zaire','Uíge','Bengo','Luanda','Icolo e Bengo','Cuanza-Norte','Malanje','Lunda-Norte','Lunda-Sul','Cuanza-Sul','Benguela','Huambo','Bié','Moxico','Moxico Leste','Cuando','Cubango','Namibe','Huíla','Cunene'];
  String? _error;
  @override void initState(){super.initState();_server.text=widget.api.baseUrl;}
  @override void dispose(){_server.dispose();_id.dispose();_name.dispose();_password.dispose();super.dispose();}
  Future<void> _submit() async {
    if (_password.text.length < 8) { setState(()=>_error='A palavra-passe deve ter pelo menos 8 caracteres.'); return; }
    if (!_register && _id.text.trim().isEmpty) { setState(()=>_error='Introduz o teu ORB-ID.'); return; }
    if (_register && _name.text.trim().isEmpty) { setState(()=>_error='Introduz o teu nome.'); return; }
    if (_register && _provincia == null) { setState(()=>_error='Escolhe a tua província.'); return; }
    setState(()=>_busy=true); _error=null;
    try {
      await widget.api.saveUrl(_server.text);
      // Confirma que estamos a falar com a API móvel do Core antes de autenticar.
      final health = await widget.api.checkMobileApi();
      if (health['service'] != 'orbilink-mobile-api' || health['status'] != 'ok') {
        throw const OrbilinkApiException('O endereço respondeu, mas não é a API móvel ORBILINK v1.');
      }
      if(_register){
        final r = await widget.api.register(displayName:_name.text.trim(),password:_password.text,provincia:_provincia!);
        if (mounted) { await showDialog<void>(context: context, barrierDismissible: false, builder: (c) => AlertDialog(
          title: const Text('O teu número ORBILINK'),
          content: SelectableText(
            (r['numero'] == null || r['numero'].toString().isEmpty)
                ? 'A conta foi criada, mas o Core não devolveu o número ORBILINK. A integração do gerador de números no servidor precisa ser concluída.\nORB-ID: ${r['orbid'] ?? 'não informado'}'
                : 'Número ORBILINK: ${r['numero']}\nORB-ID: ${r['orbid'] ?? 'não informado'}',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Já anotei'))])); }
      }
      else { await widget.api.login(orbid:_id.text.trim(),password:_password.text); }
      if(mounted) widget.onAuthenticated();
    } catch(e) {
      final m = e.toString();
      if(mounted)setState(()=>_error = m.contains('TimeoutException') || m.contains('SocketException')
          ? 'Não consegui chegar à API móvel do PC. Confirme o IP do PC, a porta 8100, a firewall e se o telefone consegue alcançar o PC pela mesma rede.'
          : m.replaceFirst('Exception: ',''));
    }
    finally { if(mounted)setState(()=>_busy=false); }
  }
  @override Widget build(BuildContext context)=>Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(24),child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const SizedBox(height:28), const Icon(Icons.hub_rounded,size:66,color:Color(0xFF5EEAD4)), const SizedBox(height:12), const Text('ORBILINK MOBILE 1.0.8',textAlign:TextAlign.center,style:TextStyle(fontSize:29,fontWeight:FontWeight.w900,letterSpacing:3)), const SizedBox(height:6), Text(_register?'Cria a tua identidade digital':'Entra na tua rede de comunicação',textAlign:TextAlign.center,style:const TextStyle(color:Colors.white60)), const SizedBox(height:32),
    TextField(controller:_server,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'Servidor / API ORBILINK',hintText:'http://192.168.1.20:8100',prefixIcon:Icon(Icons.dns_outlined),border:OutlineInputBorder())), const SizedBox(height:14),
    if(_register) TextField(controller:_name,textCapitalization:TextCapitalization.words,decoration:const InputDecoration(labelText:'Nome de apresentação',prefixIcon:Icon(Icons.person_outline),border:OutlineInputBorder())), if(_register) const SizedBox(height:14),
    if(!_register) TextField(controller:_id,decoration:const InputDecoration(labelText:'Número ORBILINK ou ORB-ID',hintText:'983 05 0001',prefixIcon:Icon(Icons.fingerprint),border:OutlineInputBorder())), if(!_register) const SizedBox(height:14),
    if(_register) DropdownButtonFormField<String>(value:_provincia,decoration:const InputDecoration(labelText:'Província',prefixIcon:Icon(Icons.map_outlined),border:OutlineInputBorder()),items:[for(var i=0;i<_provincias.length;i++) DropdownMenuItem(value:(i+1).toString().padLeft(2,'0'),child:Text(_provincias[i]))],onChanged:(v)=>setState(()=>_provincia=v)), if(_register) const SizedBox(height:14),
    TextField(controller:_password,obscureText:_obscure,decoration:InputDecoration(labelText:'Palavra-passe',prefixIcon:const Icon(Icons.lock_outline),border:const OutlineInputBorder(),suffixIcon:IconButton(onPressed:()=>setState(()=>_obscure=!_obscure),icon:Icon(_obscure?Icons.visibility:Icons.visibility_off)))), const SizedBox(height:18),
    if(_error!=null) Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(color:Colors.red.withOpacity(.12),borderRadius:BorderRadius.circular(10)),child:Text(_error!,style:const TextStyle(color:Colors.redAccent))), if(_error!=null) const SizedBox(height:12),
    FilledButton(onPressed:_busy?null:_submit,style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:16)),child:_busy?const SizedBox(height:20,width:20,child:CircularProgressIndicator(strokeWidth:2)):Text(_register?'Criar conta ORBILINK':'Iniciar sessão')),
    const SizedBox(height:12),TextButton(onPressed:_busy?null:()=>setState(() {_register=!_register;_error=null;}),child:Text(_register?'Já tenho uma conta · Iniciar sessão':'Ainda não tenho conta · Criar identidade')),
    const SizedBox(height:24), const Text('A tua identidade ORBILINK não depende de um número de telefone. Protege o teu acesso com uma palavra-passe forte.',textAlign:TextAlign.center,style:TextStyle(fontSize:12,color:Colors.white54)),
  ]))))));
}
