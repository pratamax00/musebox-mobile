import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../models.dart';

Color _parseHex(String hex) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return const Color(0xFF2563EB);
}

class ChatRoomScreen extends StatefulWidget {
  final MuseBoxClient client;
  final RoomItem room;

  const ChatRoomScreen({
    super.key,
    required this.client,
    required this.room,
  });

  @override
  State<ChatRoomScreen> createState() => _ChatRoomScreenState();
}

class _ChatRoomScreenState extends State<ChatRoomScreen> with WidgetsBindingObserver {
  final List<MessageItem> _messages = [];
  final Set<String> _renderedIds = {};
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _deltaTimer;
  bool _loading = true;
  bool _sending = false;
  bool _showScrollDown = false;
  String? _lastCreatedAtRaw;

  RoomItem get _currentRoom {
    for (final r in widget.client.rooms) {
      if (r.id == widget.room.id) return r;
    }
    return widget.room;
  }

  List<AccountItem> get _members {
    final ids = _currentRoom.memberIds.toSet();
    return widget.client.accounts.where((a) => ids.contains(a.id)).toList();
  }

  AccountItem? get _leadAccount {
    final lid = _currentRoom.leadAccountId;
    if (lid == null || lid.isEmpty) return null;
    for (final a in widget.client.accounts) {
      if (a.id == lid) return a;
    }
    return null;
  }

  AccountItem? _accountById(String? id) {
    if (id == null) return null;
    for (final a in widget.client.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.client.activeRoomId = widget.room.id;
    widget.client.markRoomRead(widget.room.id);

    _scrollCtrl.addListener(_onScroll);
    _sub = widget.client.events.listen(_onWsEvent);
    _loadInitial();

    // Safety delta-sync every 3.5s when WS is offline or agents are working
    _deltaTimer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
      final hasActivity = widget.client.roomActivities[widget.room.id]?.isNotEmpty ?? false;
      if (!widget.client.wsConnected || hasActivity) {
        _syncDelta();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.client.activeRoomId == widget.room.id) {
      widget.client.activeRoomId = null;
    }
    _sub?.cancel();
    _deltaTimer?.cancel();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!widget.client.wsConnected) {
        widget.client.connectWs();
      }
      _syncDelta();
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final distFromBottom = _scrollCtrl.position.maxScrollExtent - _scrollCtrl.position.pixels;
    final shouldShow = distFromBottom > 180;
    if (shouldShow != _showScrollDown) {
      setState(() => _showScrollDown = shouldShow);
    }
  }

  bool get _isNearBottom {
    if (!_scrollCtrl.hasClients) return true;
    return (_scrollCtrl.position.maxScrollExtent - _scrollCtrl.position.pixels) < 160;
  }

  void _scrollToBottom({bool animated = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      final target = _scrollCtrl.position.maxScrollExtent;
      if (animated) {
        _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scrollCtrl.jumpTo(target);
      }
    });
  }

  Future<void> _loadInitial() async {
    setState(() => _loading = true);
    try {
      final msgs = await widget.client.fetchMessages(widget.room.id);
      if (!mounted) return;
      _messages.clear();
      _renderedIds.clear();
      for (final m in msgs) {
        if (_renderedIds.add(m.id)) {
          _messages.add(m);
          if (m.createdAtRaw.isNotEmpty) _lastCreatedAtRaw = m.createdAtRaw;
        }
      }
      setState(() => _loading = false);
      _scrollToBottom(animated: false);
      // Sync current RAM activities immediately
      await _syncDelta();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memuat pesan: $e')),
      );
    }
  }

  Future<void> _syncDelta() async {
    try {
      final wasNear = _isNearBottom;
      final delta = await widget.client.syncRoomDelta(
        widget.room.id,
        afterRaw: _lastCreatedAtRaw,
      );
      if (!mounted) return;
      bool added = false;
      for (final m in delta.messages) {
        if (_renderedIds.add(m.id)) {
          _messages.add(m);
          if (m.createdAtRaw.isNotEmpty) _lastCreatedAtRaw = m.createdAtRaw;
          added = true;
        }
      }
      if (added) {
        setState(() {});
        if (wasNear) _scrollToBottom();
      }
    } catch (_) {}
  }

  void _onWsEvent(Map<String, dynamic> data) {
    final type = data['type']?.toString();
    if (type == 'message_created' && data['message'] is Map<String, dynamic>) {
      final m = MessageItem.fromJson(data['message']);
      if (m.roomId != widget.room.id) return;
      final wasNear = _isNearBottom;
      if (_renderedIds.add(m.id)) {
        setState(() {
          _messages.add(m);
          if (m.createdAtRaw.isNotEmpty) _lastCreatedAtRaw = m.createdAtRaw;
        });
        if (wasNear) _scrollToBottom();
      }
    } else if (type == 'resync_needed') {
      _syncDelta();
    }
  }

  Future<void> _send() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    _inputCtrl.clear();
    try {
      final msg = await widget.client.sendMessage(widget.room.id, text);
      if (!mounted) return;
      if (_renderedIds.add(msg.id)) {
        setState(() {
          _messages.add(msg);
          if (msg.createdAtRaw.isNotEmpty) _lastCreatedAtRaw = msg.createdAtRaw;
        });
      }
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      _inputCtrl.text = text;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengirim pesan: $e')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _stopRoom() async {
    try {
      await widget.client.stopRoom(widget.room.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Aktivitas agen di ruang ini dihentikan'),
          duration: Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal stop: $e')),
      );
    }
  }

  void _insertToken(String token) {
    final cur = _inputCtrl.text;
    final prefix = cur.isNotEmpty && !cur.endsWith(' ') ? '$cur ' : cur;
    final next = '$prefix$token ';
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _showMessageActions(MessageItem m, AccountItem? acc) {
    final isBookmarked = widget.client.bookmarks.any((b) => b.messageId == m.id);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: const Text('Salin Pesan'),
              onTap: () {
                Clipboard.setData(ClipboardData(text: m.content));
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Pesan disalin ke clipboard'),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
            ),
            ListTile(
              leading: Icon(isBookmarked ? Icons.bookmark_remove_rounded : Icons.bookmark_add_outlined),
              title: Text(isBookmarked ? 'Hapus dari Favorit' : 'Simpan ke Favorit'),
              onTap: () async {
                Navigator.pop(ctx);
                await widget.client.toggleBookmark(m.id);
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(isBookmarked ? 'Dihapus dari Favorit' : 'Disimpan ke Favorit'),
                    duration: const Duration(seconds: 1),
                  ),
                );
              },
            ),
            if (acc != null)
              ListTile(
                leading: const Icon(Icons.alternate_email_rounded),
                title: Text('Mention @${acc.slug}'),
                onTap: () {
                  Navigator.pop(ctx);
                  _insertToken('@${acc.slug}');
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showRoomInfoSheet() {
    final room = _currentRoom;
    final members = _members;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      room.title,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    icon: Icon(room.isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined),
                    tooltip: room.isPinned ? 'Lepas Pin' : 'Sematkan Ruang',
                    onPressed: () async {
                      await widget.client.togglePinRoom(room);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
              if (room.description.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  room.description,
                  style: TextStyle(fontSize: 13, color: Theme.of(context).hintColor),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                'Anggota (${members.length}) — Ketuk untuk jadikan Ketua',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.45,
                ),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: members.length,
                  itemBuilder: (_, idx) {
                    final a = members[idx];
                    final isLead = a.id == room.leadAccountId;
                    final col = _parseHex(a.color);
                    final pct = a.quotaPct;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: col.withValues(alpha: 0.16),
                        foregroundColor: col,
                        child: Text(
                          a.displayName.isNotEmpty ? a.displayName[0].toUpperCase() : 'A',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      title: Row(
                        children: [
                          Flexible(
                            child: Text(
                              a.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                            ),
                          ),
                          if (isLead) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Text(
                                'Ketua',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFD97706),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '@${a.slug}${a.tags.isNotEmpty ? ' • ${a.tags.map((t) => '#$t').join(' ')}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      trailing: pct != null
                          ? Text(
                              '$pct%',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12.5,
                                color: pct > 35
                                    ? const Color(0xFF10B981)
                                    : (pct > 15 ? const Color(0xFFF59E0B) : const Color(0xFFEF4444)),
                              ),
                            )
                          : null,
                      onTap: isLead
                          ? null
                          : () async {
                              await widget.client.setRoomLead(room.id, a.id);
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatDateLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Hari ini';
    if (diff == 1) return 'Kemarin';
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$d/$mo/${dt.year}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.client,
      builder: (context, _) {
        final room = _currentRoom;
        final lead = _leadAccount;
        final acts = widget.client.roomActivities[room.id]?.values.toList() ?? <AgentActivity>[];
        final members = _members;
        final roomTags = members.expand((a) => a.tags).toSet().toList()..sort();
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;

        return Scaffold(
          appBar: AppBar(
            titleSpacing: 0,
            title: InkWell(
              onTap: _showRoomInfoSheet,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: widget.client.wsConnected
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      lead != null
                          ? 'Ketua: ${lead.displayName}${lead.quotaPct != null ? ' • Kuota ${lead.quotaPct}%' : ''}'
                          : '${members.length} anggota',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: theme.hintColor),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              if (acts.isNotEmpty)
                IconButton(
                  icon: const Icon(Icons.stop_circle_outlined, color: Color(0xFFEF4444)),
                  tooltip: 'Stop Semua Agen',
                  onPressed: _stopRoom,
                ),
              IconButton(
                icon: const Icon(Icons.info_outline_rounded),
                tooltip: 'Info Ruang & Anggota',
                onPressed: _showRoomInfoSheet,
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    _loading
                        ? const Center(child: CircularProgressIndicator())
                        : _messages.isEmpty
                            ? Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.forum_outlined,
                                        size: 48,
                                        color: theme.hintColor.withValues(alpha: 0.45),
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        'Belum ada pesan di ruang ini',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: theme.hintColor,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Ketik pesan atau panggil @all / #tag di bawah.',
                                        style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : RefreshIndicator(
                                onRefresh: _loadInitial,
                                child: ListView.builder(
                                  controller: _scrollCtrl,
                                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                                  itemCount: _messages.length,
                                  itemBuilder: (context, idx) {
                                    final m = _messages[idx];
                                    final prev = idx > 0 ? _messages[idx - 1] : null;
                                    final showDate = prev == null ||
                                        prev.createdAt.year != m.createdAt.year ||
                                        prev.createdAt.month != m.createdAt.month ||
                                        prev.createdAt.day != m.createdAt.day;
                                    return Column(
                                      children: [
                                        if (showDate) _buildDateDivider(_formatDateLabel(m.createdAt)),
                                        _buildBubble(m, isDark),
                                      ],
                                    );
                                  },
                                ),
                              ),
                    if (_showScrollDown)
                      Positioned(
                        right: 14,
                        bottom: 12,
                        child: FloatingActionButton.small(
                          onPressed: () => _scrollToBottom(),
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                      ),
                  ],
                ),
              ),
              if (acts.isNotEmpty) _buildActivityBanner(acts, isDark),
              _buildQuickChipsBar(members, roomTags),
              _buildComposer(isDark),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDateDivider(String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).hintColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(MessageItem m, bool isDark) {
    final isHuman = m.senderType == 'human';
    final isSystem = m.senderType == 'system';
    final acc = _accountById(m.senderAccountId);
    final isLead = acc != null && acc.id == _currentRoom.leadAccountId;
    final isBookmarked = widget.client.bookmarks.any((b) => b.messageId == m.id);

    if (isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              m.content,
              style: TextStyle(fontSize: 12, color: Theme.of(context).hintColor),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final accColor = acc != null ? _parseHex(acc.color) : const Color(0xFF2563EB);
    final bubbleBg = isHuman
        ? const Color(0xFF2563EB)
        : (isDark ? const Color(0xFF1C2029) : const Color(0xFFF3F5F9));
    final textColor = isHuman
        ? Colors.white
        : (isDark ? const Color(0xFFE6E9F0) : const Color(0xFF111827));

    return Align(
      alignment: isHuman ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showMessageActions(m, acc),
        onTap: () => _showMessageActions(m, acc),
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
          decoration: BoxDecoration(
            color: bubbleBg,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(16),
              topRight: const Radius.circular(16),
              bottomLeft: Radius.circular(isHuman ? 16 : 4),
              bottomRight: Radius.circular(isHuman ? 4 : 16),
            ),
            border: isHuman
                ? null
                : Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!isHuman && acc != null) ...[
                    Container(
                      width: 8,
                      height: 8,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(color: accColor, shape: BoxShape.circle),
                    ),
                  ],
                  Flexible(
                    child: Text(
                      isHuman
                          ? widget.client.ownerName
                          : (acc?.displayName ?? 'Agen'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: isHuman ? Colors.white.withValues(alpha: 0.92) : accColor,
                      ),
                    ),
                  ),
                  if (isHuman && widget.client.ownerRole.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        widget.client.ownerRole,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  if (isLead) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'Ketua',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFD97706),
                        ),
                      ),
                    ),
                  ],
                  if (!isHuman && m.hopIndex > 0) ...[
                    const SizedBox(width: 5),
                    Text(
                      'estafet #${m.hopIndex}',
                      style: TextStyle(
                        fontSize: 10,
                        color: Theme.of(context).hintColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (isBookmarked) ...[
                    const SizedBox(width: 5),
                    Icon(
                      Icons.bookmark_rounded,
                      size: 13,
                      color: isHuman ? Colors.white : const Color(0xFFF59E0B),
                    ),
                  ],
                ],
              ),
              if (!isHuman && acc != null && acc.tags.isNotEmpty) ...[
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 3,
                  children: acc.tags.take(3).map((t) {
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: accColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        '#$t',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: accColor,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 5),
              SelectableText(
                m.content,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.42,
                  color: textColor,
                ),
                onTap: () => _showMessageActions(m, acc),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  _formatTime(m.createdAt),
                  style: TextStyle(
                    fontSize: 10,
                    color: isHuman
                        ? Colors.white.withValues(alpha: 0.72)
                        : Theme.of(context).hintColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildActivityBanner(List<AgentActivity> acts, bool isDark) {
    final labels = acts.map((a) {
      final d = a.detail.trim();
      if (d.isNotEmpty) return '${a.displayName}: $d';
      return '${a.displayName} sedang memproses...';
    }).join(' • ');

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF172033) : const Color(0xFFEFF6FF),
        border: Border(
          top: BorderSide(color: const Color(0xFF2563EB).withValues(alpha: 0.18)),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 13,
            height: 13,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              labels,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2563EB),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickChipsBar(List<AccountItem> members, List<String> tags) {
    final chips = <({String label, String token, bool isTag})>[
      (label: '@all', token: '@all', isTag: false),
      ...members.map((a) => (label: '@${a.slug}', token: '@${a.slug}', isTag: false)),
      ...tags.map((t) => (label: '#$t', token: '#$t', isTag: true)),
      (label: '/ringkas', token: 'Ringkas hasil diskusi ini jadi poin singkat dan langkah selanjutnya:', isTag: false),
      (label: '/kritik', token: 'Cek ulang apakah ada celah, bug, atau risiko yang terlewat:', isTag: false),
    ];

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, idx) {
          final item = chips[idx];
          return ActionChip(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            label: Text(
              item.label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: item.isTag ? const Color(0xFF2563EB) : null,
              ),
            ),
            onPressed: () => _insertToken(item.token),
          );
        },
      ),
    );
  }

  Widget _buildComposer(bool isDark) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _inputCtrl,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Tulis pesan, @mention, atau #tag...',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  filled: true,
                  fillColor: isDark ? const Color(0xFF1A1D24) : const Color(0xFFF3F4F6),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _sending ? null : _send,
              icon: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.send_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
