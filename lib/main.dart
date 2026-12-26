import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/auth_screen.dart';
import 'services/orbilink_api.dart';

void main() => runApp(const OrbilinkApp());

class OrbilinkApp extends StatefulWidget { const OrbilinkApp({super.key}); @override State<OrbilinkApp> createState()=>_OrbilinkAppState(); }
class _OrbilinkAppState extends State<OrbilinkApp> { OrbilinkApi? api; bool loading=true;
 @override void initState(){super.initState();_init();}
 Future<void> _init() async { final a=await OrbilinkApi.load(); if(a.hasSession){try{await a.me();}on OrbilinkApiException catch(e){if(e.statusCode==401)await a.clearSession();}catch(_){}} if(mounted)setState(() { api=a; loading=false; }); }
 void _authenticated(){setState(() {});}
 Future<void> _logout() async {try{await api?.logout();}catch(_){await api?.clearSession();}if(mounted)setState(() {});}
 @override Widget build(BuildContext context)=>MaterialApp(title:'Orbilink Mobile',debugShowCheckedModeBanner:false,theme:ThemeData(colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xFF087E8B),brightness:Brightness.dark),useMaterial3:true,scaffoldBackgroundColor:const Color(0xFF0B1220)),home:loading||api==null?const Scaffold(body:Center(child:CircularProgressIndicator())):api!.hasSession?HomeScreen(onLogout:_logout):AuthScreen(api:api!,onAuthenticated:_authenticated));
}
