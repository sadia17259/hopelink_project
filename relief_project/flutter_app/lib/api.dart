import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiException implements Exception {
  final String message;
  final int? status;
  ApiException(this.message, [this.status]);
  @override
  String toString() => message;
}

class OfflineException implements Exception {
  @override
  String toString() => 'You are offline - this action needs internet';
}

String errText(Object e) => e.toString();

/// Single place for networking, caching (offline read) and the offline action queue (sync manager).
class Api {
  static final Api I = Api._();
  Api._();

  late SharedPreferences prefs;
String baseUrl = 'http://127.0.0.1:8000'; // অথবা 'http://localhost:8000' দিতে পারো
String? token;
Map<String, dynamic>? user;

  final ValueNotifier<bool> loggedIn = ValueNotifier<bool>(false);
  final ValueNotifier<bool> offline = ValueNotifier<bool>(false);
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);
  final ValueNotifier<int> dataTick = ValueNotifier<int>(0);

  /// Bumps every time an automatic sync finished; [lastSyncMessage] says what happened.
  final ValueNotifier<int> syncEvent = ValueNotifier<int>(0);
  String lastSyncMessage = '';

  bool _syncing = false;
  Timer? _timer;
  StreamSubscription<dynamic>? _connSub;
  DateTime _lastWarm = DateTime.fromMillisecondsSinceEpoch(0);
  List<Map<String, dynamic>> queue = [];

  String get role => '${user?['role'] ?? ''}';
  String get userName => '${user?['name'] ?? ''}';
  int get userId => (user?['id'] ?? 0) as int;

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    baseUrl = prefs.getString('baseUrl') ?? baseUrl;
    token = prefs.getString('token');
    final u = prefs.getString('user');
    if (u != null && token != null) {
      user = Map<String, dynamic>.from(jsonDecode(u) as Map);
      _loadQueue();
      loggedIn.value = true;
      unawaited(warmCache());
    }
    // Automatic offline -> online sync: no manual switch needed.
    // 1) react the moment the phone's connection changes, 2) keep checking every few seconds as a safety net.
    try {
      _connSub = Connectivity().onConnectivityChanged.listen(_onConnectivity);
    } catch (_) {}
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _auto());
  }

  void _onConnectivity(dynamic result) {
    if (token == null) return;
    final list = result is List ? result : [result];
    final none = list.isEmpty || list.every((r) => r == ConnectivityResult.none);
    if (none) {
      offline.value = true; // show the offline banner at once
    } else {
      // give the network a moment to come up, then sync whatever is waiting
      Future.delayed(const Duration(seconds: 1), _auto);
    }
  }

  /// Downloads the main lists in the background so they can be read later without internet.
  Future<void> warmCache() async {
    if (token == null) return;
    final now = DateTime.now();
    if (now.difference(_lastWarm).inSeconds < 20) return;
    _lastWarm = now;
    final paths = <String>[
      '/api/events',
      '/api/events?mine=1',
      '/api/my-joined-events',
      '/api/notifications',
      if (role == 'Volunteer') '/api/release-requests?scope=mine',
      if (role == 'Volunteer' || role == 'Victim' || role == 'Admin') '/api/release-requests?scope=review',
      if (role == 'Victim' || role == 'Volunteer' || role == 'Manager') '/api/resources',
      if (role == 'Victim' || role == 'Volunteer') '/api/requests',
      if (role == 'Manager' || role == 'Admin') '/api/requests?status=All',
      if (role == 'Manager') '/api/inventory',
      if (role == 'Admin') '/api/dashboard',
    ];
    for (final path in paths) {
      try {
        await get(path);
      } on OfflineException {
        return; // still offline, try again later
      } catch (_) {}
    }
  }

  Future<void> setBaseUrl(String url) async {
    var v = url.trim();
    if (v.isEmpty) return;
    if (!v.startsWith('http')) v = 'http://$v';
    while (v.endsWith('/')) {
      v = v.substring(0, v.length - 1);
    }
    baseUrl = v;
    await prefs.setString('baseUrl', v);
  }

  // ------------------------------------------------------------ networking
  Future<Map<String, dynamic>> _send(String method, String path, [Map<String, dynamic>? body]) async {
    final uri = Uri.parse(baseUrl + path);
    final headers = <String, String>{'Content-Type': 'application/json'};
    if (token != null) headers['Authorization'] = 'Bearer $token';
    final enc = jsonEncode(body ?? <String, dynamic>{});
    http.Response res;
    try {
      const t = Duration(seconds: 8);
      if (method == 'GET') {
        res = await http.get(uri, headers: headers).timeout(t);
      } else if (method == 'POST') {
        res = await http.post(uri, headers: headers, body: enc).timeout(t);
      } else if (method == 'PUT') {
        res = await http.put(uri, headers: headers, body: enc).timeout(t);
      } else {
        res = await http.delete(uri, headers: headers).timeout(t);
      }
    } catch (_) {
      offline.value = true;
      throw OfflineException();
    }
    if (offline.value) {
      offline.value = false;
      dataTick.value++;
    }
    dynamic decoded;
    try {
      decoded = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body);
    } catch (_) {
      throw ApiException('Unexpected response from server (${res.statusCode})', res.statusCode);
    }
    if (res.statusCode >= 400) {
      final msg = decoded is Map && decoded['error'] != null ? '${decoded['error']}' : 'Request failed';
      if (res.statusCode == 401 && token != null && path != '/api/login') {
        await _clearSession();
      }
      throw ApiException(msg, res.statusCode);
    }
    return Map<String, dynamic>.from(decoded as Map);
  }

  String _ckey(String path) => 'c:$userId:$path';

  Future<Map<String, dynamic>> get(String path) async {
    try {
      final data = await _send('GET', path);
      await prefs.setString(_ckey(path), jsonEncode(data));
      return data;
    } on OfflineException {
      final c = prefs.getString(_ckey(path));
      if (c != null) {
        final m = Map<String, dynamic>.from(jsonDecode(c) as Map);
        m['_cached'] = true;
        return m;
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> list(String path, String key) async {
    final d = await get(path);
    return (d[key] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> post(String path, [Map<String, dynamic>? body]) async {
    final r = await _send('POST', path, body);
    dataTick.value++;
    return r;
  }

  Future<Map<String, dynamic>> put(String path, Map<String, dynamic> body) async {
    final r = await _send('PUT', path, body);
    dataTick.value++;
    return r;
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final r = await _send('DELETE', path);
    dataTick.value++;
    return r;
  }

  // ------------------------------------------------------------------ auth
  Future<void> login(String email, String password) async {
    final d = await _send('POST', '/api/login', {'email': email, 'password': password});
    token = d['token'] as String;
    user = Map<String, dynamic>.from(d['user'] as Map);
    await prefs.setString('token', token!);
    await prefs.setString('user', jsonEncode(user));
    _loadQueue();
    loggedIn.value = true;
    _lastWarm = DateTime.fromMillisecondsSinceEpoch(0);
    unawaited(warmCache());
  }

  Future<void> register(Map<String, dynamic> data) async {
    await _send('POST', '/api/register', data);
  }

  Future<void> updateUser(Map<String, dynamic> u) async {
    user = u;
    await prefs.setString('user', jsonEncode(u));
  }

  Future<void> logout() async {
    try {
      await _send('POST', '/api/logout');
    } catch (_) {}
    await _clearSession();
  }

  Future<void> _clearSession() async {
    token = null;
    user = null;
    offline.value = false;
    queue = [];
    pendingCount.value = 0;
    await prefs.remove('token');
    await prefs.remove('user');
    loggedIn.value = false;
  }

  // ------------------------------------------------- offline queue / sync
  String _qkey() => 'queue:$userId';

  void _loadQueue() {
    queue = [];
    final s = prefs.getString(_qkey());
    if (s != null) {
      queue = (jsonDecode(s) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    _updatePending();
  }

  Future<void> _saveQueue() async {
    await prefs.setString(_qkey(), jsonEncode(queue));
    _updatePending();
  }

  void _updatePending() {
    pendingCount.value = queue.where((a) => a['status'] == 'Pending Sync').length;
  }

  List<Map<String, dynamic>> pendingOf(List<String> types) {
    return queue.where((a) => a['status'] == 'Pending Sync' && types.contains(a['type'])).toList();
  }

  Future<void> enqueue(String type, Map<String, dynamic> payload, {String? baseVersion, required String label}) async {
    final id = '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
    queue.insert(0, <String, dynamic>{
      'client_id': id,
      'type': type,
      'payload': payload,
      'base_version': baseVersion,
      'label': label,
      'status': 'Pending Sync',
      'message': 'Saved on this phone, waiting for connection',
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveQueue();
  }

  Future<void> clearSynced() async {
    queue.removeWhere((a) => a['status'] != 'Pending Sync');
    await _saveQueue();
    dataTick.value++;
  }

  bool hasPending(String type, int id) {
    return queue.any((a) =>
        a['status'] == 'Pending Sync' && a['type'] == type && a['payload'] is Map && (a['payload'] as Map)['id'] == id);
  }

  Future<String> syncNow() async {
    if (_syncing) return 'Sync is already running';
    final pending = queue.where((a) => a['status'] == 'Pending Sync').toList();
    if (pending.isEmpty) return 'Nothing to sync';
    _syncing = true;
    try {
      final actions = pending
          .map((a) => <String, dynamic>{
                'client_id': a['client_id'],
                'type': a['type'],
                'payload': a['payload'],
                'base_version': a['base_version'],
              })
          .toList();
      final data = await _send('POST', '/api/sync', {'actions': actions});
      var ok = 0, conflict = 0, failed = 0;
      for (final r in (data['results'] as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final idx = queue.indexWhere((a) => a['client_id'] == m['client_id']);
        if (idx >= 0) {
          queue[idx]['status'] = m['status'];
          queue[idx]['message'] = m['message'];
          if (m['server'] != null) queue[idx]['server'] = m['server'];
        }
        if (m['status'] == 'Synced') {
          ok++;
        } else if (m['status'] == 'Conflict') {
          conflict++;
        } else {
          failed++;
        }
      }
      await _saveQueue();
      dataTick.value++;
      return 'Sync finished: $ok synced, $conflict conflict, $failed failed';
    } on OfflineException {
      return 'Still offline - will retry automatically';
    } on ApiException catch (e) {
      return e.message;
    } finally {
      _syncing = false;
    }
  }

  /// Runs on its own (timer + connectivity change). If the internet is back it syncs everything
  /// that was saved on the phone while offline and tells the UI.
  Future<void> _auto() async {
    if (token == null || _syncing) return;
    if (offline.value) {
      try {
        await _send('GET', '/api/health'); // success flips offline -> false and refreshes lists
      } catch (_) {
        return; // still offline
      }
      unawaited(warmCache());
    }
    if (pendingCount.value > 0) {
      final msg = await syncNow();
      if (msg.startsWith('Sync finished')) {
        lastSyncMessage = 'Internet is back. $msg';
        syncEvent.value++;
      }
    }
  }

  // ----------------------------------- actions that can be saved offline
  Future<String> submitEvent(Map<String, dynamic> data) async {
    try {
      await post('/api/events', data);
      return 'Event submitted - waiting for admin approval';
    } on OfflineException {
      await enqueue('create_event', data, label: 'New event: ${data['title']}');
      return 'You are offline. Event saved on phone (Pending Sync).';
    }
  }

  Future<String> updateEvent(int id, Map<String, dynamic> data, String? version) async {
    try {
      await put('/api/events/$id', data);
      return 'Event updated and resubmitted for approval';
    } on OfflineException {
      final p = Map<String, dynamic>.from(data);
      p['id'] = id;
      await enqueue('update_event', p, baseVersion: version, label: 'Edit event: ${data['title']}');
      return 'You are offline. Edit saved on phone (Pending Sync).';
    }
  }

  Future<String> submitRequest(Map<String, dynamic> data, String resourceName) async {
    try {
      await post('/api/requests', data);
      return 'Relief request submitted';
    } on OfflineException {
      await enqueue('create_request', data, label: 'Request: ${data['quantity']} x $resourceName');
      return 'You are offline. Request saved on phone (Pending Sync).';
    }
  }

  Future<String> joinEvent(int id, String title) async {
    try {
      await post('/api/events/$id/join');
      return 'You joined the event';
    } on OfflineException {
      await enqueue('join_event', {'id': id}, label: 'Join event: $title');
      return 'You are offline. Join saved on phone (Pending Sync).';
    }
  }

  Future<String> requestRelease(int id, String title, String reason) async {
    try {
      await post('/api/events/$id/release-request', {'reason': reason});
      return 'Release request sent';
    } on OfflineException {
      await enqueue('release_request', {'id': id, 'reason': reason}, label: 'Release request: $title');
      return 'You are offline. Release request saved on phone (Pending Sync).';
    }
  }

  Future<String> cancelRequest(int id) async {
    try {
      await post('/api/requests/$id/cancel');
      return 'Request cancelled';
    } on OfflineException {
      await enqueue('cancel_request', {'id': id}, label: 'Cancel request #$id');
      return 'You are offline. Cancellation saved on phone (Pending Sync).';
    }
  }
}
