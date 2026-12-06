import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/io.dart';
import 'models.dart';

enum ConnectionPhase { connected, reconnecting, offline }

class ReleaseUpdateInfo {
  final String latestTag;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final bool hasUpdate;

  const ReleaseUpdateInfo({
    required this.latestTag,
    required this.htmlUrl,
    required this.apkDownloadUrl,
    required this.hasUpdate,
  });
}

class MuseBoxClient extends ChangeNotifier {
  static const String appVersion = '1.6.0';
  static const MethodChannel _updaterChannel = MethodChannel('com.pratamax.musebox/updater');

  bool isDownloadingUpdate = false;
  double updateDownloadProgress = 0.0;

  String baseUrl = '';
  String apiToken = '';
  bool isDark = true;
  bool autoDeltaSync = true;
  bool hapticEnabled = true;
  List<String> savedServerUrls = [];

  ConnectionPhase connectionPhase = ConnectionPhase.offline;
  int? lastLatencyMs;
  bool isRefreshing = false;
  ReleaseUpdateInfo? availableUpdate;
  bool updateBannerDismissed = false;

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
  StreamSubscription? _wsSub;
  Timer? _reconnectTimer;
  Timer? _draftSaveTimer;
  int _reconnectAttempt = 0;
  String? activeRoomId;

  bool get isConfigured => baseUrl.isNotEmpty && apiToken.isNotEmpty;
  bool get wsConnected => connectionPhase == ConnectionPhase.connected;

  int get activeAgentCount {
    int count = 0;
    for (final m in roomActivities.values) {
      count += m.length;
    }
    return count;
  }

  void hapticSelect() {
    if (hapticEnabled) HapticFeedback.selectionClick();
  }

  void hapticLight() {
    if (hapticEnabled) HapticFeedback.lightImpact();
  }

  void hapticMedium() {
    if (hapticEnabled) HapticFeedback.mediumImpact();
  }

  void dismissUpdateBanner() {
    updateBannerDismissed = true;
    notifyListeners();
  }

  Future<void> loadSavedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = prefs.getString('mbx_url') ?? '';
    apiToken = prefs.getString('mbx_token') ?? '';
    isDark = prefs.getBool('mbx_dark') ?? true;
    autoDeltaSync = prefs.getBool('mbx_delta_sync') ?? true;
    hapticEnabled = prefs.getBool('mbx_haptic') ?? true;
    savedServerUrls = prefs.getStringList('mbx_saved_urls') ?? [];
    if (baseUrl.isNotEmpty && !savedServerUrls.contains(baseUrl)) {
      savedServerUrls = [baseUrl, ...savedServerUrls];
    }

    final cachedRooms = prefs.getString('mbx_cache_rooms');
    if (cachedRooms != null && cachedRooms.isNotEmpty) {
      try {
        final list = jsonDecode(cachedRooms) as List;
        rooms = list.map((e) => RoomItem.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }
    final cachedAccs = prefs.getString('mbx_cache_accounts');
    if (cachedAccs != null && cachedAccs.isNotEmpty) {
      try {
        final list = jsonDecode(cachedAccs) as List;
        accounts = list.map((e) => AccountItem.fromJson(e as Map<String, dynamic>)).toList();
      } catch (_) {}
    }
    final cachedDrafts = prefs.getString('mbx_drafts');
    if (cachedDrafts != null && cachedDrafts.isNotEmpty) {
      try {
        final map = jsonDecode(cachedDrafts) as Map<String, dynamic>;
        for (final entry in map.entries) {
          if (entry.value is String && (entry.value as String).isNotEmpty) {
            roomDrafts[entry.key] = entry.value as String;
          }
        }
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<void> _rememberServerUrl(String url) async {
    final clean = _cleanBase(url);
    if (clean.isEmpty) return;
    savedServerUrls = [clean, ...savedServerUrls.where((u) => u != clean)].take(5).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('mbx_saved_urls', savedServerUrls);
  }

  void setRoomDraft(String roomId, String text) {
    if (text.isEmpty) {
      roomDrafts.remove(roomId);
    } else {
      roomDrafts[roomId] = text;
    }
    _draftSaveTimer?.cancel();
    _draftSaveTimer = Timer(const Duration(milliseconds: 500), () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('mbx_drafts', jsonEncode(roomDrafts));
      } catch (_) {}
    });
  }

  Future<void> toggleTheme() async {
    isDark = !isDark;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('mbx_dark', isDark);
    notifyListeners();
  }

  Future<void> toggleAutoDeltaSync() async {
    autoDeltaSync = !autoDeltaSync;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('mbx_delta_sync', autoDeltaSync);
    notifyListeners();
  }

  Future<void> toggleHaptic() async {
    hapticEnabled = !hapticEnabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('mbx_haptic', hapticEnabled);
    notifyListeners();
  }

  Future<void> clearLocalCache() async {
    roomDrafts.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('mbx_cache_rooms');
    await prefs.remove('mbx_cache_accounts');
    await prefs.remove('mbx_drafts');
    await refreshAll();
  }

  bool _isNewerVersion(String latest, String current) {
    final l = latest.replaceFirst(RegExp(r'^v'), '').split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final c = current.replaceFirst(RegExp(r'^v'), '').split('.').map((e) => int.tryParse(e) ?? 0).toList();
    while (l.length < 3) {
      l.add(0);
    }
    while (c.length < 3) {
      c.add(0);
    }
    for (int i = 0; i < 3; i++) {
      if (l[i] > c[i]) return true;
      if (l[i] < c[i]) return false;
    }
    return false;
  }

  Future<ReleaseUpdateInfo> checkLatestRelease({bool silent = false}) async {
    final res = await http
        .get(
          Uri.parse('https://api.github.com/repos/pratamax00/musebox-mobile/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) {
      const info = ReleaseUpdateInfo(
        latestTag: 'v$appVersion',
        htmlUrl: 'https://github.com/pratamax00/musebox-mobile/releases',
        apkDownloadUrl: null,
        hasUpdate: false,
      );
      availableUpdate = info;
      if (!silent) notifyListeners();
      return info;
    }
    if (res.statusCode != 200) {
      throw Exception('Gagal memeriksa pembaruan (HTTP ${res.statusCode})');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tag = data['tag_name']?.toString() ?? 'v$appVersion';
    final url = data['html_url']?.toString() ??
        'https://github.com/pratamax00/musebox-mobile/releases';
    String? apkUrl;
    if (data['assets'] is List) {
      for (final a in data['assets'] as List) {
        if (a is Map && a['name']?.toString().endsWith('.apk') == true) {
          apkUrl = a['browser_download_url']?.toString();
          break;
        }
      }
    }
    final info = ReleaseUpdateInfo(
      latestTag: tag,
      htmlUrl: url,
      apkDownloadUrl: apkUrl,
      hasUpdate: _isNewerVersion(tag, appVersion),
    );
    availableUpdate = info;
    if (info.hasUpdate) updateBannerDismissed = false;
    notifyListeners();
    return info;
  }

  Future<void> downloadAndInstallApk(String apkUrl) async {
    if (isDownloadingUpdate) return;
    isDownloadingUpdate = true;
    updateDownloadProgress = 0.0;
    notifyListeners();

    _updaterChannel.setMethodCallHandler((call) async {
      if (call.method == 'onProgress' && call.arguments is num) {
        updateDownloadProgress = (call.arguments as num).toDouble().clamp(0.0, 1.0);
        notifyListeners();
      }
    });

    try {
      await _updaterChannel.invokeMethod('downloadAndInstall', {'url': apkUrl});
    } finally {
      isDownloadingUpdate = false;
      notifyListeners();
    }
  }

  Future<void> updateProfile(String displayName, String roleLabel) async {
    await request('PATCH', '/auth/profile', body: {
      'display_name': displayName.trim(),
      'role_label': roleLabel.trim(),
    });
    ownerName = displayName.trim();
    ownerRole = roleLabel.trim();
    notifyListeners();
  }

  Future<void> createVaultItem({
    required String title,
    required String category,
    required String content,
    List<String> targetTags = const [],
  }) async {
    await request('POST', '/vault', body: {
      'title': title.trim(),
      'category': category,
      'content': content.trim(),
      'target_tags': targetTags,
    });
    await refreshAll();
  }

  Future<void> deleteVaultItem(String id) async {
    await request('DELETE', '/vault/$id');
    vaultItems.removeWhere((v) => v.id == id);
    notifyListeners();
  }

  Future<void> updateServerUrl(String newUrl) async {
    final clean = _cleanBase(newUrl);
    if (clean.isEmpty) throw Exception('URL server tidak boleh kosong');
    final sw = Stopwatch()..start();
    final res = await http
        .get(
          Uri.parse('$clean/api/v1/auth/profile'),
          headers: {'Authorization': 'Bearer $apiToken'},
        )
        .timeout(const Duration(seconds: 10));
    sw.stop();
    if (res.statusCode != 200) {
      throw Exception('Server tidak merespons atau token ditolak (HTTP ${res.statusCode})');
    }
    lastLatencyMs = sw.elapsedMilliseconds;
    baseUrl = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mbx_url', baseUrl);
    await _rememberServerUrl(baseUrl);
    await refreshAll();
    connectWs(resetBackoff: true);
  }

  String _cleanBase(String raw) => raw.trim().replaceAll(RegExp(r'/+$'), '');

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (apiToken.isNotEmpty) 'Authorization': 'Bearer $apiToken',
      };

  Future<void> connectWithToken(String url, String token) async {
    final clean = _cleanBase(url);
    final t = token.trim();
    if (clean.isEmpty) throw Exception('URL server wajib diisi');
    if (t.isEmpty) throw Exception('API Token wajib diisi');
    final sw = Stopwatch()..start();
    final res = await http
        .get(
          Uri.parse('$clean/api/v1/auth/profile'),
          headers: {'Authorization': 'Bearer $t'},
        )
        .timeout(const Duration(seconds: 10));
    sw.stop();
    if (res.statusCode != 200) {
      throw Exception('Token ditolak (HTTP ${res.statusCode})');
    }
    lastLatencyMs = sw.elapsedMilliseconds;
    baseUrl = clean;
    apiToken = t;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('mbx_url', baseUrl);
    await prefs.setString('mbx_token', apiToken);
    await _rememberServerUrl(baseUrl);
    await refreshAll();
    connectWs(resetBackoff: true);
  }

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
    await prefs.remove('mbx_cache_rooms');
    await prefs.remove('mbx_cache_accounts');
    await prefs.remove('mbx_drafts');
    notifyListeners();
  }

  Future<dynamic> request(String method, String path, {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('$baseUrl/api/v1$path');
    final sw = Stopwatch()..start();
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
    sw.stop();
    if (res.statusCode < 400) {
      lastLatencyMs = sw.elapsedMilliseconds;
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
    if (!isConfigured || isRefreshing) return;
    isRefreshing = true;
    notifyListeners();
    try {
      final results = await Future.wait([
        request('GET', '/accounts').catchError((_) => null),
        request('GET', '/rooms').catchError((_) => null),
        request('GET', '/vault').catchError((_) => null),
        request('GET', '/media').catchError((_) => null),
        request('GET', '/bookmarks').catchError((_) => null),
        request('GET', '/auth/profile').catchError((_) => null),
        request('GET', '/dashboard').catchError((_) => null),
      ]);

      final prefs = await SharedPreferences.getInstance();

      if (results[0] is List) {
        final rawAccs = results[0] as List;
        accounts = rawAccs.map((e) => AccountItem.fromJson(e as Map<String, dynamic>)).toList();
        await prefs.setString('mbx_cache_accounts', jsonEncode(rawAccs));
      }
      if (results[1] is List) {
        final rawRooms = results[1] as List;
        rooms = rawRooms.map((e) => RoomItem.fromJson(e as Map<String, dynamic>)).toList();
        await prefs.setString('mbx_cache_rooms', jsonEncode(rawRooms));
      }
      if (results[2] is List) {
        vaultItems = (results[2] as List)
            .map((e) => VaultItem.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (results[3] is List) {
        mediaAssets = (results[3] as List)
            .map((e) => MediaAssetItem.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (results[4] is List) {
        bookmarks = (results[4] as List)
            .map((e) => BookmarkItem.fromJson(e as Map<String, dynamic>))
            .toList();
      }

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
    } finally {
      isRefreshing = false;
      notifyListeners();
    }
  }

  Future<List<MessageItem>> fetchMessages(String roomId) async {
    final data = await request('GET', '/rooms/$roomId/messages');
    return (data as List).map((e) => MessageItem.fromJson(e as Map<String, dynamic>)).toList();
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
        .map((e) => MessageItem.fromJson(e as Map<String, dynamic>))
        .toList();
    final acts = ((data['activities'] as List?) ?? const [])
        .map((e) => AgentActivity.fromJson(e as Map<String, dynamic>))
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
    setRoomDraft(roomId, '');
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

  Future<void> deleteRoom(String roomId) async {
    await request('DELETE', '/rooms/$roomId');
    rooms.removeWhere((r) => r.id == roomId);
    unreadCounts.remove(roomId);
    roomActivities.remove(roomId);
    notifyListeners();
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
      bookmarks = (bmk as List)
          .map((e) => BookmarkItem.fromJson(e as Map<String, dynamic>))
          .toList();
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

  void connectWs({bool resetBackoff = false}) {
    if (!isConfigured) return;
    if (resetBackoff) _reconnectAttempt = 0;
    disconnectWs(silent: true);
    final wsBase = baseUrl.startsWith('https://')
        ? baseUrl.replaceFirst('https://', 'wss://')
        : baseUrl.replaceFirst('http://', 'ws://');
    try {
      _ws = IOWebSocketChannel.connect(
        Uri.parse('$wsBase/api/v1/ws'),
        headers: {'Authorization': 'Bearer $apiToken'},
        pingInterval: const Duration(seconds: 20),
      );
      connectionPhase = ConnectionPhase.connected;
      _reconnectAttempt = 0;
      notifyListeners();

      _wsSub = _ws!.stream.listen(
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
      final m = MessageItem.fromJson(data['message'] as Map<String, dynamic>);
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
    connectionPhase = isConfigured ? ConnectionPhase.reconnecting : ConnectionPhase.offline;
    notifyListeners();
    _reconnectTimer?.cancel();
    if (!isConfigured) return;
    const delays = [1, 2, 4, 8, 15];
    final sec = delays[_reconnectAttempt.clamp(0, delays.length - 1)];
    _reconnectAttempt++;
    _reconnectTimer = Timer(Duration(seconds: sec), connectWs);
  }

  void disconnectWs({bool silent = false}) {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    try {
      _ws?.sink.close();
    } catch (_) {}
    _ws = null;
    connectionPhase = ConnectionPhase.offline;
    if (!silent) notifyListeners();
  }

  @override
  void dispose() {
    _draftSaveTimer?.cancel();
    disconnectWs(silent: true);
    _eventStream.close();
    super.dispose();
  }
}
