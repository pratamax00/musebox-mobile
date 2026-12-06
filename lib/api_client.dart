import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'models.dart';

class MuseBoxClient extends ChangeNotifier {
  String baseUrl = '';
  String apiToken = '';
  bool isDark = true; // True AMOLED OLED Monochrome default
  bool wsConnected = false;

  String ownerName = 'Owner';
  String ownerRole = 'Admin';

  List<AccountItem> accounts = [];
  List<RoomItem> rooms = [];
  List<VaultItem> vaultItems = [];
  List<MediaAssetItem> mediaAssets = [];
  List<BookmarkItem> bookmarks = [];

  final Map<String, Map<String, AgentActivity>> roomActivities = {};
  final Map<String, int> unreadCounts = {};
  final Map<String, DateTime> roomLastActivity = {};
  final Map<String, String> roomDrafts = {};

  final StreamController<Map<String, dynamic>> _eventStream =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get events => _eventStream.stream;

  IOWebSocketChannel? _ws;
  Timer? _reconnectTimer;
  String? activeRoomId;

  bool get isConfigured => baseUrl.isNotEmpty && apiToken.isNotEmpty;

  int get activeAgentCount {
    int count = 0;
    for (final m in roomActivities.values) {
      count += m.length;
    }
    return count;
  }

  Future<void> loadSavedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = prefs.getString('mbx_url') ?? '';
    apiToken = prefs.getString('mbx_token') ?? '';
    isDark = prefs.getBool('mbx_dark') ?? true;
    notifyListeners();
  }

  Future<void> toggleTheme() async {
    isDark = !isDark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('mbx_dark', isDark);
    notifyListeners();
  }

  Future<void> updateServerUrl(String newUrl) async {
    final clean = _cleanBase(newUrl);
    if (clean.isEmpty) throw Exception('URL server tidak boleh kosong');
    final res = await http
        .get(
          Uri.parse('$clean/api/v1/auth/profile'),
          headers: {'Authorization': 'Bearer $apiToken'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Server tidak merespons atau token ditolak (HTTP ${res.statusCode})');
    }
    baseUrl = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mbx_url', baseUrl);
    await refreshAll();
    connectWs();
  }

  String _cleanBase(String raw) => raw.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (apiToken.isNotEmpty) 'Authorization': 'Bearer $apiToken',
      };

  /// Connects using an existing `mbx_...` API Token.
  Future<void> connectWithToken(String url, String token) async {
    final clean = _cleanBase(url);
    final t = token.trim();
    if (clean.isEmpty) throw Exception('URL server wajib diisi');
    if (t.isEmpty) throw Exception('API Token wajib diisi');
    final res = await http
        .get(
          Uri.parse('$clean/api/v1/auth/profile'),
          headers: {'Authorization': 'Bearer $t'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('Token ditolak (HTTP ${res.statusCode})');
    }
    baseUrl = clean;
    apiToken = t;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mbx_url', baseUrl);
    await prefs.setString('mbx_token', apiToken);
    await refreshAll();
    connectWs();
  }

  /// Connects using username & password, then automatically mints a dedicated mobile Bearer token.
  Future<void> connectWithCredentials(String url, String username, String password) async {
    final clean = _cleanBase(url);
    if (clean.isEmpty) throw Exception('URL server wajib diisi');
    final loginRes = await http
        .post(
          Uri.parse('$clean/api/v1/auth/login'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'username': username.trim(), 'password': password}),
        )
        .timeout(const Duration(seconds: 10));
    if (loginRes.statusCode != 200) {
      throw Exception('Login gagal (HTTP ${loginRes.statusCode})');
    }
    final rawCookie = loginRes.headers['set-cookie'] ?? '';
    final cookiePair = rawCookie.split(';').first.trim();
    if (cookiePair.isEmpty) {
      throw Exception('Session cookie tidak diterima dari server');
    }
    final tokRes = await http
        .post(
          Uri.parse('$clean/api/v1/auth/tokens'),
          headers: {
            'Content-Type': 'application/json',
            'Cookie': cookiePair,
          },
          body: jsonEncode({'label': 'MuseBox Android APK'}),
        )
        .timeout(const Duration(seconds: 10));
    if (tokRes.statusCode != 200 && tokRes.statusCode != 201) {
      throw Exception('Gagal membuat token perangkat (HTTP ${tokRes.statusCode})');
    }
    final body = jsonDecode(tokRes.body) as Map<String, dynamic>;
    final token = body['token']?.toString() ?? '';
    if (token.isEmpty) {
      throw Exception('Token kosong dari server');
    }
    await connectWithToken(clean, token);
  }

  Future<void> logout() async {
    disconnectWs();
    apiToken = '';
    accounts = [];
    rooms = [];
    vaultItems = [];
    mediaAssets = [];
    bookmarks = [];
    roomActivities.clear();
    unreadCounts.clear();
    roomDrafts.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('mbx_token');
    notifyListeners();
  }

  Future<dynamic> request(String method, String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('$baseUrl/api/v1$path');
    late http.Response res;
    if (method == 'GET') {
      res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 15));
    } else if (method == 'POST') {
      res = await http
          .post(uri, headers: _headers, body: body != null ? jsonEncode(body) : null)
          .timeout(const Duration(seconds: 20));
    } else if (method == 'PATCH') {
      res = await http
          .patch(uri, headers: _headers, body: body != null ? jsonEncode(body) : null)
          .timeout(const Duration(seconds: 15));
    } else if (method == 'DELETE') {
      res = await http.delete(uri, headers: _headers).timeout(const Duration(seconds: 15));
    } else {
      throw Exception('Unsupported method $method');
    }
    if (res.statusCode == 204 || res.body.isEmpty) return null;
    final decoded = jsonDecode(res.body);
    if (res.statusCode >= 400) {
      final err = (decoded is Map && decoded['error'] != null)
          ? decoded['error'].toString()
          : 'HTTP ${res.statusCode}';
      throw Exception(err);
    }
    return decoded;
  }

  Future<void> refreshAll() async {
    if (!isConfigured) return;
    final results = await Future.wait([
      request('GET', '/accounts').catchError((_) => []),
      request('GET', '/rooms').catchError((_) => []),
      request('GET', '/vault').catchError((_) => []),
      request('GET', '/media').catchError((_) => []),
      request('GET', '/bookmarks').catchError((_) => []),
      request('GET', '/auth/profile').catchError((_) => null),
      request('GET', '/dashboard').catchError((_) => null),
    ]);

    accounts = (results[0] as List).map((e) => AccountItem.fromJson(e)).toList();
    rooms = (results[1] as List).map((e) => RoomItem.fromJson(e)).toList();
    vaultItems = (results[2] as List).map((e) => VaultItem.fromJson(e)).toList();
    mediaAssets = (results[3] as List).map((e) => MediaAssetItem.fromJson(e)).toList();
    bookmarks = (results[4] as List).map((e) => BookmarkItem.fromJson(e)).toList();

    final prof = results[5];
    if (prof is Map<String, dynamic>) {
      ownerName = prof['display_name']?.toString() ?? ownerName;
      ownerRole = prof['role_label']?.toString() ?? ownerRole;
    }
    final dash = results[6];
    if (dash is Map<String, dynamic> && dash['recent_rooms'] is List) {
      for (final r in dash['recent_rooms'] as List) {
        final rid = r['id']?.toString();
        final ts = DateTime.tryParse(r['last_activity_at']?.toString() ?? '');
        if (rid != null && ts != null) {
          roomLastActivity[rid] = ts;
        }
      }
    }
    notifyListeners();
  }

  Future<List<MessageItem>> fetchMessages(String roomId) async {
    final data = await request('GET', '/rooms/$roomId/messages');
    return (data as List).map((e) => MessageItem.fromJson(e)).toList();
  }

  Future<({List<MessageItem> messages, List<AgentActivity> activities})> syncRoomDelta(
    String roomId, {
    String? afterRaw,
  }) async {
    final qs = (afterRaw != null && afterRaw.isNotEmpty)
        ? '?after=${Uri.encodeQueryComponent(afterRaw)}'
        : '';
    final data = await request('GET', '/rooms/$roomId/sync$qs') as Map<String, dynamic>;
    final msgs = ((data['messages'] as List?) ?? const [])
        .map((e) => MessageItem.fromJson(e))
        .toList();
    final acts = ((data['activities'] as List?) ?? const [])
        .map((e) => AgentActivity.fromJson(e))
        .toList();

    final fresh = <String, AgentActivity>{};
    for (final a in acts) {
      if (a.state != 'done') fresh[a.accountId] = a;
    }
    roomActivities[roomId] = fresh;
    notifyListeners();
    return (messages: msgs, activities: acts);
  }

  Future<MessageItem> sendMessage(String roomId, String content) async {
    final data = await request('POST', '/rooms/$roomId/messages', body: {
      'content': content,
      'source_channel': 'android',
    });
    final msg = MessageItem.fromJson(data as Map<String, dynamic>);
    roomLastActivity[roomId] = msg.createdAt;
    roomDrafts.remove(roomId);
    notifyListeners();
    return msg;
  }

  Future<void> stopRoom(String roomId) async {
    await request('POST', '/rooms/$roomId/stop');
    roomActivities.remove(roomId);
    notifyListeners();
  }

  Future<void> setRoomLead(String roomId, String accountId) async {
    await request('PATCH', '/rooms/$roomId/lead', body: {'lead_account_id': accountId});
    await refreshAll();
  }

  Future<void> togglePinRoom(RoomItem r) async {
    await request('PATCH', '/rooms/${r.id}', body: {'is_pinned': !r.isPinned});
    await refreshAll();
  }

  Future<void> refreshAccountQuota(String accountId) async {
    await request('POST', '/accounts/$accountId/refresh-quota');
    await refreshAll();
  }

  Future<RoomItem> createRoom({
    required String title,
    String folder = '',
    required List<String> memberIds,
    String? leadAccountId,
    int maxHops = 6,
  }) async {
    final created = await request('POST', '/rooms', body: {
      'title': title.trim(),
      'kind': 'room',
      'mode': 'summon',
      'folder': folder.trim(),
      'max_hops': maxHops,
      'member_ids': memberIds,
      if (leadAccountId != null && leadAccountId.isNotEmpty) 'lead_account_id': leadAccountId,
    });
    await refreshAll();
    final id = (created as Map)['id']?.toString();
    return rooms.firstWhere((r) => r.id == id);
  }

  Future<RoomItem> openOrCreateDm(AccountItem acc) async {
    for (final r in rooms) {
      if (r.kind == 'dm' && r.memberIds.length == 1 && r.memberIds.first == acc.id) {
        return r;
      }
    }
    final created = await request('POST', '/rooms', body: {
      'title': acc.displayName,
      'kind': 'dm',
      'mode': 'summon',
      'max_hops': 1,
      'member_ids': [acc.id],
      'lead_account_id': acc.id,
    });
    await refreshAll();
    final id = (created as Map)['id']?.toString();
    return rooms.firstWhere((r) => r.id == id);
  }

  Future<void> toggleBookmark(String messageId) async {
    final exists = bookmarks.any((b) => b.messageId == messageId);
    if (exists) {
      await request('DELETE', '/bookmarks/$messageId');
      bookmarks.removeWhere((b) => b.messageId == messageId);
    } else {
      await request('POST', '/bookmarks', body: {'message_id': messageId, 'note': ''});
      final bmk = await request('GET', '/bookmarks');
      bookmarks = (bmk as List).map((e) => BookmarkItem.fromJson(e)).toList();
    }
    notifyListeners();
  }

  Future<String> testGdriveConnector() async {
    final res = await request('POST', '/connectors/gdrive/test') as Map<String, dynamic>;
    return '${res['message']} (${res['latency_ms']} ms)';
  }

  void markRoomRead(String roomId) {
    if (unreadCounts.remove(roomId) != null) {
      notifyListeners();
    }
  }

  void connectWs() {
    if (!isConfigured) return;
    disconnectWs();
    final wsBase = baseUrl.startsWith('https://')
        ? baseUrl.replaceFirst('https://', 'wss://')
        : baseUrl.replaceFirst('http://', 'ws://');
    try {
      _ws = IOWebSocketChannel.connect(
        Uri.parse('$wsBase/api/v1/ws'),
        headers: {'Authorization': 'Bearer $apiToken'},
        pingInterval: const Duration(seconds: 20),
      );
      wsConnected = true;
      notifyListeners();

      _ws!.stream.listen(
        (raw) {
          try {
            final map = jsonDecode(raw.toString()) as Map<String, dynamic>;
            _handleEvent(map);
          } catch (_) {}
        },
        onError: (_) => _scheduleReconnect(),
        onDone: () => _scheduleReconnect(),
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _handleEvent(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    if (type == 'message_created' && data['message'] is Map<String, dynamic>) {
      final m = MessageItem.fromJson(data['message']);
      roomLastActivity[m.roomId] = m.createdAt;
      if (m.senderAccountId != null) {
        roomActivities[m.roomId]?.remove(m.senderAccountId);
      }
      if (m.senderType != 'human' && activeRoomId != m.roomId) {
        unreadCounts[m.roomId] = (unreadCounts[m.roomId] ?? 0) + 1;
      }
      _eventStream.add(data);
      notifyListeners();
    } else if (type == 'agent_activity') {
      final act = AgentActivity.fromJson(data);
      final map = roomActivities.putIfAbsent(act.roomId, () => {});
      if (act.state == 'done') {
        map.remove(act.accountId);
      } else {
        map[act.accountId] = act;
      }
      _eventStream.add(data);
      notifyListeners();
    } else if (type == 'room_halted') {
      final rid = data['room_id']?.toString();
      if (rid != null) roomActivities.remove(rid);
      _eventStream.add(data);
      notifyListeners();
    } else if (type == 'quota_updated') {
      refreshAll();
    } else if (type == 'resync_needed') {
      _eventStream.add(data);
    }
  }

  void _scheduleReconnect() {
    wsConnected = false;
    notifyListeners();
    _reconnectTimer?.cancel();
    if (!isConfigured) return;
    _reconnectTimer = Timer(const Duration(seconds: 2), connectWs);
  }

  void disconnectWs() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    try {
      _ws?.sink.close();
    } catch (_) {}
    _ws = null;
    wsConnected = false;
  }

  @override
  void dispose() {
    disconnectWs();
    _eventStream.close();
    super.dispose();
  }
}
