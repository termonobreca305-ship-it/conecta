import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Cliente exclusivo da API móvel ORBILINK v1.
/// Não utiliza os endpoints internos /api/* do painel web.
class OrbilinkApi {
  static const _urlKey = 'orbilink_server_url';
  static const _tokenKey = 'orbilink_access_token';
  static const _pendingSyncKey = 'orbilink_sync_pending_v1';
  static const _snapshotKey = 'orbilink_sync_snapshot_v1';
  static const _syncCursorKey = 'orbilink_sync_cursor_v1';
  static const _secure = FlutterSecureStorage();

  String? accessToken;
  String baseUrl;

  OrbilinkApi(this.baseUrl);

  static Future<OrbilinkApi> load() async {
    final prefs = await SharedPreferences.getInstance();
    final api = OrbilinkApi(
      prefs.getString(_urlKey) ??
          const String.fromEnvironment('ORBILINK_API_URL',
              defaultValue: 'http://192.168.1.10:8100'),
    );
    api.accessToken = await _secure.read(key: _tokenKey);
    return api;
  }

  bool get hasSession => accessToken != null && accessToken!.isNotEmpty;

  Future<void> saveUrl(String value) async {
    final parsed = Uri.tryParse(value.trim());
    if (parsed == null || !parsed.hasAuthority ||
        !{'http', 'https'}.contains(parsed.scheme)) {
      throw const OrbilinkApiException(
        'Endereço inválido. Introduz um URL http:// ou https:// válido.',
      );
    }
    baseUrl = value.trim().replaceAll(RegExp(r'/+$'), '');
    // Sem porta escrita, usa a da API móvel em vez da porta 80.
    if (parsed.scheme == 'http' && !RegExp(r':\d+$').hasMatch(parsed.authority)) {
      baseUrl = parsed.replace(port: 8100).toString().replaceAll(RegExp(r'/+$'), '');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_urlKey, baseUrl);
  }

  Uri _wsUri(String path) {
    final uri = _uri(path);
    return uri.replace(scheme: uri.scheme == 'https' ? 'wss' : 'ws');
  }

  /// Canal autenticado de eventos. HTTP continua disponível como fallback.
  Future<WebSocket> connectEvents() async {
    if (!hasSession) {
      throw const OrbilinkApiException('Inicia sessão para receber eventos em tempo real.');
    }
    return WebSocket.connect(
      _wsUri('/mobile/v1/ws').toString(),
      headers: {'Authorization': 'Bearer $accessToken'},
    ).timeout(const Duration(seconds: 8));
  }

  Uri _uri(String path) {
    if (baseUrl.trim().isEmpty) {
      throw const OrbilinkApiException('Configura primeiro o servidor ORBILINK.');
    }
    return Uri.parse('$baseUrl$path');
  }

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'X-ORBILINK': '1',
        if (hasSession) 'Authorization': 'Bearer $accessToken',
      };

  Future<void> _saveToken(String token) async {
    accessToken = token;
    await _secure.write(key: _tokenKey, value: token);
  }

  Future<void> clearSession() async {
    accessToken = null;
    await _secure.delete(key: _tokenKey);
  }

  Future<Map<String, dynamic>> register({
    required String displayName,
    required String password,
    required String provincia,
  }) async {
    final data = _asMap(await _post(
      '/mobile/v1/auth/register',
      {'display_name': displayName, 'password': password, 'provincia': provincia},
      authenticated: false,
    ));
    await _acceptAuthResponse(data);
    return _normaliseIdentityResponse(data);
  }

  Future<Map<String, dynamic>> login({
    required String orbid,
    required String password,
  }) async {
    final data = _asMap(await _post(
      '/mobile/v1/auth/login',
      {'orbid': orbid, 'password': password},
      authenticated: false,
    ));
    await _acceptAuthResponse(data);
    return _normaliseIdentityResponse(data);
  }

  Map<String, dynamic> _normaliseIdentityResponse(Map<String, dynamic> data) {
    final user = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : <String, dynamic>{};
    final result = <String, dynamic>{...user, ...data};
    result['orbid'] ??= user['orbid'] ?? user['orb_id'];
    result['numero'] ??= user['numero'] ?? user['number'] ??
        user['phone_number'] ?? data['number'] ?? data['numero_orbilink'];
    return result;
  }

  Future<void> _acceptAuthResponse(Map<String, dynamic> data) async {
    final token = data['access_token']?.toString();
    if (token == null || token.isEmpty) {
      throw const OrbilinkApiException(
        'A API não devolveu access_token. Verifica o contrato do servidor.',
      );
    }
    await _saveToken(token);
  }

  /// Atribui número a uma conta que ainda não o tem (código de província '01' a '21').
  Future<Map<String, dynamic>> pedirNumero(String provincia) async =>
      _asMap(await _post('/mobile/v1/identity/number', {'provincia': provincia}));

  Future<Map<String, dynamic>> me() async =>
      _asMap(await _get('/mobile/v1/auth/me'));

  Future<void> logout() async {
    try {
      await _post('/mobile/v1/auth/logout', {});
    } finally {
      await clearSession();
    }
  }

  /// Endpoint público e mínimo para confirmar que o backend móvel está ativo.
  Future<Map<String, dynamic>> checkMobileApi() async =>
      _asMap(await _get('/mobile/v1/health', authenticated: false));

  Future<Map<String, dynamic>> webrtcConfig() async =>
      _asMap(await _get('/mobile/v1/webrtc/config'));

  Future<Map<String, dynamic>> status() async =>
      _asMap(await _get('/mobile/v1/status'));

  Future<Map<String, dynamic>> networkRoutes() async =>
      _asMap(await _get('/mobile/v1/network/routes'));

  Future<Map<String, dynamic>> syncSnapshot(String deviceId) async =>
      _asMap(await _get('/mobile/v1/sync/snapshot?device_id=${Uri.encodeQueryComponent(deviceId)}'));

  Future<Map<String, dynamic>> pushSync(String deviceId, List<Map<String, dynamic>> operations) async =>
      _asMap(await _post('/mobile/v1/sync/push', {'device_id': deviceId, 'operations': operations}));

  Future<List<Map<String, dynamic>>> pendingSyncOperations() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingSyncKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      return (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      await prefs.remove(_pendingSyncKey);
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> queueMessage(String peerId, String text) async {
    final prefs = await SharedPreferences.getInstance();
    final queue = await pendingSyncOperations();
    final random = Random.secure();
    final suffix = List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join();
    queue.add({'op_id': '${DateTime.now().microsecondsSinceEpoch}-$suffix', 'type': 'message.send',
      'peer_id': peerId, 'text': text, 'queued_at': DateTime.now().toUtc().toIso8601String()});
    await prefs.setString(_pendingSyncKey, jsonEncode(queue));
  }

  Future<void> queueContactApproval(String peerId) async {
    final prefs = await SharedPreferences.getInstance();
    final queue = await pendingSyncOperations();
    final random = Random.secure();
    final suffix = List.generate(8, (_) => random.nextInt(16).toRadixString(16)).join();
    queue.add({'op_id': '${DateTime.now().microsecondsSinceEpoch}-$suffix', 'type': 'contact.approve',
      'peer_id': peerId, 'queued_at': DateTime.now().toUtc().toIso8601String()});
    await prefs.setString(_pendingSyncKey, jsonEncode(queue));
  }

  Future<Map<String, dynamic>?> cachedSyncSnapshot() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_snapshotKey);
    if (raw == null || raw.isEmpty) return null;
    try { return Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return null; }
  }

  Future<List<dynamic>> cachedMessagesForPeer(String peerId) async {
    final snapshot = await cachedSyncSnapshot();
    final messages = (snapshot?['messages'] as List? ?? const []).where((m) => m is Map &&
      ((m['sender_id'] == peerId) || (m['recipient_id'] == peerId))).toList();
    final pending = await pendingSyncOperations();
    for (final op in pending.where((e) => e['type'] == 'message.send' && e['peer_id'] == peerId)) {
      messages.add({'message_id': 'local-${op['op_id']}', 'sender_id': 'me', 'recipient_id': peerId,
        'text': op['text'], 'status': 'queued'});
    }
    return messages;
  }

  Future<Map<String, dynamic>> syncNow(String deviceId) async {
    if (!hasSession) throw const OrbilinkApiException('Inicia sessão para sincronizar.');
    final prefs = await SharedPreferences.getInstance();
    final queue = await pendingSyncOperations();
    var applied = 0;
    var rejected = 0;
    if (queue.isNotEmpty) {
      final batch = queue.take(100).toList();
      final response = await pushSync(deviceId, batch);
      final results = (response['results'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final completed = results.map((e) => e['op_id'].toString()).toSet();
      applied = results.where((e) => e['status'] == 'applied').length;
      rejected = results.where((e) => e['status'] == 'rejected').length;
      final remaining = queue.where((e) => !completed.contains(e['op_id'].toString())).toList();
      await prefs.setString(_pendingSyncKey, jsonEncode(remaining));
    }
    final snapshot = await syncSnapshot(deviceId);
    await prefs.setString(_snapshotKey, jsonEncode(snapshot));
    await prefs.setInt(_syncCursorKey, (snapshot['cursor'] as num?)?.toInt() ?? 0);
    await prefs.setString('orbilink_sync_last_success', DateTime.now().toUtc().toIso8601String());
    return {'snapshot': snapshot, 'applied': applied, 'rejected': rejected,
      'pending': (await pendingSyncOperations()).length, 'cursor': snapshot['cursor']};
  }

  Future<String?> lastSyncTime() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('orbilink_sync_last_success');
  }

  Future<Map<String, dynamic>> identity() async =>
      _asMap(await _get('/mobile/v1/identity'));

  Future<void> registerDevice({required String deviceId, required String deviceName}) async {
    await _post('/mobile/v1/devices/register', {'device_id': deviceId, 'device_name': deviceName, 'platform': 'android'});
  }
  Future<void> heartbeat(String deviceId) async {
    await _post('/mobile/v1/devices/heartbeat', {'device_id': deviceId});
  }
  Future<List<dynamic>> peers() async =>
      _asList(await _get('/mobile/v1/peers'));
  Future<List<dynamic>> events() async =>
      _asList(await _get('/mobile/v1/events'));
  Future<Map<String, dynamic>> mesh() async =>
      _asMap(await _get('/mobile/v1/mesh'));

  /// Procura uma identidade pelo número ORBILINK. O Core deve devolver
  /// apenas dados públicos mínimos e nunca dados privados da conta.
  Future<Map<String, dynamic>> lookupContact(String number) async =>
      _asMap(await _post('/mobile/v1/contacts/lookup', {'numero': number}));

  /// Guarda uma identidade encontrada na lista de contactos da conta autenticada.
  Future<Map<String, dynamic>> addContact(String number) async =>
      _asMap(await _post('/mobile/v1/contacts', {'numero': number}));

  Future<void> deleteContact(String id) async {
    _decodeResponse(await http.delete(_uri('/mobile/v1/contacts/${Uri.encodeComponent(id)}'), headers: _headers)
        .timeout(const Duration(seconds: 10)));
  }
  Future<List<dynamic>> notifications() async => _asList(await _get('/mobile/v1/notifications'));
  Future<void> changePassword(String current, String next) async { await _post('/mobile/v1/auth/password', {'current': current, 'new': next}); }
  Future<void> logoutOthers() async { await _post('/mobile/v1/auth/logout-others', {}); }

  Future<void> sendFile(String peer, String kind, List<int> bytes, [String name = '']) async {
    await _post('/mobile/v1/peers/${Uri.encodeComponent(peer)}/files', {'kind': kind, 'data': base64Encode(bytes), 'name': name}, timeout: const Duration(seconds: 60));
  }
  Future<List<int>> file(String id) async {
    final r = await http.get(_uri('/mobile/v1/files/$id'), headers: _headers).timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) _decodeResponse(r);
    return r.bodyBytes;
  }
  Future<Map<String, dynamic>> privacy([Map<String, dynamic>? change]) async =>
      _asMap(change == null ? await _get('/mobile/v1/privacy') : await _post('/mobile/v1/privacy', change));

  Future<void> changeMessage(String id, String? text) async { await _post('/mobile/v1/messages/$id', {'text': text}); }
  Future<void> block(String id, bool blocked) async { await _post('/mobile/v1/contacts/${Uri.encodeComponent(id)}/block', {'blocked': blocked}); }
  Future<List<dynamic>> callHistory() async => _asList(await _get('/mobile/v1/calls-history'));
  Future<void> rename(String name) async { await _post('/mobile/v1/account/name', {'name': name}); }
  Future<void> deleteAccount(String password) async { await _post('/mobile/v1/account/delete', {'password': password}); await clearSession(); }

  Future<void> typing(String peer) async { await _post('/mobile/v1/peers/${Uri.encodeComponent(peer)}/typing', {}); }
  Future<bool> peerTyping(String peer) async => _asMap(await _get('/mobile/v1/peers/${Uri.encodeComponent(peer)}/typing'))['typing'] == true;
  Future<void> setPhoto(List<int> bytes) async { await _post('/mobile/v1/account/photo', {'data': base64Encode(bytes)}); }
  Future<List<int>?> photo(String id) async {
    final r = await http.get(_uri('/mobile/v1/photo/${Uri.encodeComponent(id)}'), headers: _headers).timeout(const Duration(seconds: 10));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }

  Future<dynamic> groupGet(String path) => _get('/mobile/v1/groups$path');
  Future<dynamic> groupPost(String path, Map<String, dynamic> body) => _post('/mobile/v1/groups$path', body);
  Future<void> engine(String name, bool on) async { await _post('/mobile/v1/engines/$name', {'on': on}); }

  Future<List<dynamic>> contacts() async =>
      _asList(await _get('/mobile/v1/contacts'));

  Future<List<dynamic>> messages(String nodeId) async => _asList(
        await _get('/mobile/v1/peers/${Uri.encodeComponent(nodeId)}/messages'),
      );

  Future<dynamic> sendMessage(String nodeId, String text) => _post(
        '/mobile/v1/peers/${Uri.encodeComponent(nodeId)}/messages',
        {'text': text},
      );

  Future<dynamic> askAssistant(String text) =>
      _post('/mobile/v1/assistant/messages', {'text': text}, timeout: const Duration(seconds: 120));

  Future<Map<String, dynamic>> createCall({required String peerId, required Map<String, dynamic> offer, String mode = 'video3d'}) async =>
      _asMap(await _post('/mobile/v1/calls', {'peer_id': peerId, 'offer': offer, 'mode': mode}));
  Future<List<dynamic>> incomingCalls() async => _asList(await _get('/mobile/v1/calls/incoming'));
  Future<Map<String, dynamic>> getCall(String callId) async => _asMap(await _get('/mobile/v1/calls/${Uri.encodeComponent(callId)}'));
  Future<void> answerCall(String callId, Map<String, dynamic> answer) async { await _post('/mobile/v1/calls/${Uri.encodeComponent(callId)}/answer', {'answer': answer}); }
  Future<void> addCallIce(String callId, Map<String, dynamic> candidate) async { await _post('/mobile/v1/calls/${Uri.encodeComponent(callId)}/ice', {'candidate': candidate}); }
  Future<List<dynamic>> callIce(String callId, int after) async => _asList(await _get('/mobile/v1/calls/${Uri.encodeComponent(callId)}/ice?after=$after'));
  Future<void> endCall(String callId) async { await _post('/mobile/v1/calls/${Uri.encodeComponent(callId)}/end', {}); }

  Future<Map<String, dynamic>> coreState() async =>
      _asMap(await _get('/mobile/v1/core'));

  Future<dynamic> connect(String host, int port) =>
      _post('/mobile/v1/peers/connect', {'host': host, 'port': port});

  Future<dynamic> approve(String nodeId) => _post(
        '/mobile/v1/peers/${Uri.encodeComponent(nodeId)}/approve',
        {},
      );

  Future<dynamic> _get(String path, {bool authenticated = true}) async {
    final headers = Map<String, String>.from(_headers);
    if (!authenticated) headers.remove('Authorization');
    final response = await http
        .get(_uri(path), headers: headers)
        .timeout(const Duration(seconds: 10));
    return _decodeResponse(response);
  }

  Future<dynamic> _post(
    String path,
    Map<String, dynamic> body, {
    bool authenticated = true,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final headers = Map<String, String>.from(_headers);
    if (!authenticated) headers.remove('Authorization');
    final response = await http
        .post(_uri(path), headers: headers, body: jsonEncode(body))
        .timeout(timeout);
    return _decodeResponse(response);
  }

  dynamic _decodeResponse(http.Response response) {
    dynamic decoded;
    if (response.body.isNotEmpty) {
      try {
        decoded = jsonDecode(response.body);
      } catch (_) {
        decoded = response.body;
      }
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (response.statusCode == 401) {
        throw const OrbilinkApiException(
          'Sessão inválida ou expirada. Inicia sessão novamente.',
          statusCode: 401,
        );
      }
      final detail = decoded is Map ? decoded['detail'] : null;
      throw OrbilinkApiException(
        detail?.toString() ?? 'Falha HTTP ${response.statusCode}.',
        statusCode: response.statusCode,
      );
    }
    return decoded ?? <String, dynamic>{};
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const OrbilinkApiException('Resposta inesperada: era esperado um objeto JSON.');
  }

  List<dynamic> _asList(dynamic value) {
    if (value is List) return value;
    throw const OrbilinkApiException('Resposta inesperada: era esperada uma lista JSON.');
  }
}

class OrbilinkApiException implements Exception {
  final String message;
  final int? statusCode;
  const OrbilinkApiException(this.message, {this.statusCode});
  @override
  String toString() => message;
}
