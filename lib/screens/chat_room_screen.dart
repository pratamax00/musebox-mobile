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
  return const Color(0xFF38BDF8);
}

/// Ensures sender name colors are always vivid and legible on OLED dark surfaces.
Color _oledVividColor(Color base, bool isDark) {
  if (!isDark) return base;
  final hsl = HSLColor.fromColor(base);
  return hsl
      .withSaturation(hsl.saturation < 0.55 ? 0.72 : hsl.saturation)
      .withLightness(hsl.lightness < 0.64 ? 0.68 : hsl.lightness)
      .toColor();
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
  final Set<String> _selectedMsgIds = {};
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();

  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _deltaTimer;
  bool _loading = true;
  bool _syncing = false;
  bool _sending = false;
  bool _showScrollDown = false;
  String? _lastCreatedAtRaw;

  bool get _isSelecting => _selectedMsgIds.isNotEmpty;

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

    final draft = widget.client.roomDrafts[widget.room.id];
    if (draft != null && draft.isNotEmpty) {
      _inputCtrl.text = draft;
    }
    _inputCtrl.addListener(() {
      widget.client.setRoomDraft(widget.room.id, _inputCtrl.text);
    });

    _scrollCtrl.addListener(_onScroll);
    _sub = widget.client.events.listen(_onWsEvent);
    _loadInitial();

    _deltaTimer = Timer.periodic(const Duration(milliseconds: 3500), (_) {
      if (!widget.client.autoDeltaSync) return;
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
        widget.client.connectWs(resetBackoff: true);
      }
      if (widget.client.autoDeltaSync) {
        _syncDelta();
      }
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
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollCtrl.jumpTo(target);
      }
    });
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = _messages.isEmpty;
      _syncing = true;
    });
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
      setState(() {
        _loading = false;
        _syncing = false;
      });
      _scrollToBottom(animated: false);
      await _syncDelta();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _syncing = false;
      });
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
    widget.client.hapticLight();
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
    widget.client.hapticMedium();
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
    widget.client.hapticSelect();
    final cur = _inputCtrl.text;
    final prefix = cur.isNotEmpty && !cur.endsWith(' ') ? '$cur ' : cur;
    final next = '$prefix$token ';
    _inputCtrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _toggleSelectMsg(String msgId) {
    widget.client.hapticSelect();
    setState(() {
      if (!_selectedMsgIds.remove(msgId)) {
        _selectedMsgIds.add(msgId);
      }
    });
  }

  void _copySelectedMessages() {
    widget.client.hapticLight();
    final picked = _messages.where((m) => _selectedMsgIds.contains(m.id)).toList();
    final combined = picked.length == 1
        ? picked.first.content
        : picked.map((m) {
            final acc = _accountById(m.senderAccountId);
            final who = m.senderType == 'human'
                ? widget.client.ownerName
                : (acc?.displayName ?? 'Agen');
            return '[$who]\n${m.content}';
          }).join('\n\n');
    Clipboard.setData(ClipboardData(text: combined));
    setState(() => _selectedMsgIds.clear());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${picked.length} pesan disalin ke clipboard')),
    );
  }

  Future<void> _bookmarkSelectedMessages() async {
    widget.client.hapticLight();
    final ids = _selectedMsgIds.toList();
    setState(() => _selectedMsgIds.clear());
    for (final id in ids) {
      await widget.client.toggleBookmark(id);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${ids.length} pesan diperbarui di Favorit')),
      );
    }
  }

  void _mentionSelectedAgent() {
    if (_selectedMsgIds.length != 1) return;
    final m = _messages.firstWhere((e) => e.id == _selectedMsgIds.first);
    final acc = _accountById(m.senderAccountId);
    setState(() => _selectedMsgIds.clear());
    if (acc != null) {
      _insertToken('@${acc.slug}');
    }
  }

  void _showRoomInfoSheet() {
    final room = _currentRoom;
    final members = _members;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF121215)
          : Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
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
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: col.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          a.displayName.isNotEmpty ? a.displayName[0].toUpperCase() : 'A',
                          style: TextStyle(fontWeight: FontWeight.w800, color: col),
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
                                color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: const Text(
                                'Ketua',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFF59E0B),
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
                                    ? const Color(0xFF22C55E)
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
    return '$h.$m';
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
        final topBg = isDark ? const Color(0xFF0A0A0C) : Colors.white;
        final topBorder = isDark ? const Color(0xFF1F1F24) : const Color(0xFFE2E8F0);

        final singleAgentSelected = _selectedMsgIds.length == 1 &&
            _messages.any((m) => m.id == _selectedMsgIds.first && m.senderAccountId != null);

        return PopScope(
          canPop: !_isSelecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && _isSelecting) {
              setState(() => _selectedMsgIds.clear());
            }
          },
          child: Scaffold(
            appBar: _isSelecting
                ? AppBar(
                    backgroundColor: isDark ? const Color(0xFF18181B) : const Color(0xFFF1F5F9),
                    leading: IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(() => _selectedMsgIds.clear()),
                    ),
                    title: Text(
                      '${_selectedMsgIds.length} dipilih',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.copy_rounded),
                        tooltip: 'Salin Pesan',
                        onPressed: _copySelectedMessages,
                      ),
                      IconButton(
                        icon: const Icon(Icons.bookmark_border_rounded),
                        tooltip: 'Favorit',
                        onPressed: _bookmarkSelectedMessages,
                      ),
                      if (singleAgentSelected)
                        IconButton(
                          icon: const Icon(Icons.alternate_email_rounded),
                          tooltip: 'Mention Agen',
                          onPressed: _mentionSelectedAgent,
                        ),
                    ],
                  )
                : AppBar(
                    backgroundColor: topBg,
                    bottom: PreferredSize(
                      preferredSize: const Size.fromHeight(2),
                      child: _syncing
                          ? const LinearProgressIndicator(
                              minHeight: 2,
                              backgroundColor: Colors.transparent,
                              color: Color(0xFF22C55E),
                            )
                          : Container(height: 1, color: topBorder),
                    ),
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
                                        ? const Color(0xFF22C55E)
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
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    actions: [
                      if (acts.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: TextButton(
                            onPressed: _stopRoom,
                            style: TextButton.styleFrom(
                              backgroundColor: const Color(0xFF241111),
                              foregroundColor: const Color(0xFFEF4444),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              minimumSize: const Size(0, 30),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(99),
                                side: const BorderSide(color: Color(0xFF4C1D1D)),
                              ),
                            ),
                            child: const Text('Stop', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      IconButton(
                        icon: const Icon(Icons.group_outlined),
                        tooltip: 'Anggota & Info Ruang',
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
                          ? _buildSkeletonList(isDark)
                          : _messages.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.chat_bubble_outline_rounded,
                                          size: 42,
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
                                    physics: const AlwaysScrollableScrollPhysics(
                                      parent: BouncingScrollPhysics(),
                                    ),
                                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                                    itemCount: _messages.length,
                                    itemBuilder: (context, idx) {
                                      final m = _messages[idx];
                                      final prev = idx > 0 ? _messages[idx - 1] : null;
                                      final showDate = prev == null ||
                                          prev.createdAt.year != m.createdAt.year ||
                                          prev.createdAt.month != m.createdAt.month ||
                                          prev.createdAt.day != m.createdAt.day;
                                      return RepaintBoundary(
                                        child: Column(
                                          children: [
                                            if (showDate)
                                              _buildDateDivider(_formatDateLabel(m.createdAt), isDark),
                                            _buildBubble(m, isDark),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                      if (_showScrollDown)
                        Positioned(
                          right: 14,
                          bottom: 12,
                          child: FloatingActionButton.small(
                            backgroundColor: isDark ? const Color(0xFF27272A) : Colors.white,
                            foregroundColor: isDark ? const Color(0xFFE4E4E7) : Colors.black,
                            onPressed: () => _scrollToBottom(),
                            child: const Icon(Icons.keyboard_arrow_down_rounded),
                          ),
                        ),
                    ],
                  ),
                ),
                if (acts.isNotEmpty) _buildActivityBanner(acts, isDark),
                _buildQuickChipsBar(members, roomTags, isDark),
                _buildComposer(isDark),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSkeletonList(bool isDark) {
    final bg = isDark ? const Color(0xFF141418) : const Color(0xFFE2E8F0);
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: 5,
      itemBuilder: (_, i) {
        final right = i.isEven;
        return Align(
          alignment: right ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: right ? 220 : 270,
            height: right ? 68 : 92,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDateDivider(String label, bool isDark) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141418) : const Color(0xFFE2E8F0),
            borderRadius: BorderRadius.circular(99),
            border: isDark ? Border.all(color: const Color(0xFF232329)) : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: isDark ? const Color(0xFF8E8E93) : const Color(0xFF475569),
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
    final isSelected = _selectedMsgIds.contains(m.id);

    if (isSystem) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF121215) : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              m.content,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B),
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    final rawAccColor = acc != null ? _parseHex(acc.color) : const Color(0xFF38BDF8);
    final accColor = _oledVividColor(rawAccColor, isDark);
    final ownerNameColor = isDark ? const Color(0xFF60A5FA) : const Color(0xFF93C5FD);
    final bubbleBg = isHuman
        ? (isDark ? const Color(0xFF1F222A) : const Color(0xFF18181B))
        : (isDark ? const Color(0xFF121215) : Colors.white);
    final bubbleBorder = isSelected
        ? const Color(0xFF22C55E)
        : (isHuman
            ? (isDark ? const Color(0xFF323744) : const Color(0xFF27272A))
            : (isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0)));
    final bodyColor = isHuman
        ? const Color(0xFFF4F4F5)
        : (isDark ? const Color(0xFFEAEAEF) : const Color(0xFF0F172A));
    final dividerCol = isHuman
        ? Colors.white.withValues(alpha: 0.08)
        : (isDark ? const Color(0xFF222228) : const Color(0xFFF1F5F9));
    final timeColor = isHuman
        ? const Color(0xFF8E8E93)
        : (isDark ? const Color(0xFF71717A) : const Color(0xFF94A3B8));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () {
        widget.client.hapticMedium();
        _toggleSelectMsg(m.id);
      },
      onTap: _isSelecting ? () => _toggleSelectMsg(m.id) : null,
      child: Container(
        width: double.infinity,
        color: isSelected
            ? const Color(0xFF22C55E).withValues(alpha: 0.10)
            : Colors.transparent,
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Align(
          alignment: isHuman ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.88),
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(13, 9, 13, 9),
            decoration: BoxDecoration(
              color: bubbleBg,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isHuman ? 16 : 4),
                bottomRight: Radius.circular(isHuman ? 4 : 16),
              ),
              border: Border.all(
                color: bubbleBorder,
                width: isSelected ? 1.5 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Single-line compact header: Avatar + Vivid Colored Name + Role/Ketua + Tags + Hop
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isHuman)
                        Container(
                          width: 20,
                          height: 20,
                          margin: const EdgeInsets.only(right: 7),
                          decoration: BoxDecoration(
                            color: accColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            acc != null && acc.displayName.isNotEmpty
                                ? acc.displayName[0].toUpperCase()
                                : 'A',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: accColor,
                            ),
                          ),
                        ),
                      Text(
                        isHuman
                            ? widget.client.ownerName
                            : (acc?.displayName ?? 'Agen'),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: isHuman ? ownerNameColor : accColor,
                        ),
                      ),
                      if (isHuman && widget.client.ownerRole.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: ownerNameColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            widget.client.ownerRole,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: ownerNameColor,
                            ),
                          ),
                        ),
                      ],
                      if (isLead) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: const Color(0xFF262010),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: const Color(0xFF523E14)),
                          ),
                          child: const Text(
                            'Ketua',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFF59E0B),
                            ),
                          ),
                        ),
                      ],
                      if (!isHuman && acc != null && acc.tags.isNotEmpty)
                        ...acc.tags.take(2).map((t) => Container(
                              margin: const EdgeInsets.only(left: 5),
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
                            )),
                      if (!isHuman && m.hopIndex > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          'estafet #${m.hopIndex}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Color(0xFF8E8E93),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (isBookmarked) ...[
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.bookmark_rounded,
                          size: 13,
                          color: Color(0xFFF59E0B),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Container(height: 1, color: dividerCol),
                ),
                Text(
                  m.content,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.48,
                    color: bodyColor,
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _formatTime(m.createdAt),
                    style: TextStyle(fontSize: 10, color: timeColor),
                  ),
                ),
              ],
            ),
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0C1610) : const Color(0xFFF0FDF4),
        border: Border(
          top: BorderSide(color: isDark ? const Color(0xFF1F3D2B) : const Color(0xFFBBF7D0)),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFF22C55E),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              labels,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFFA7F3D0) : const Color(0xFF15803D),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickChipsBar(List<AccountItem> members, List<String> tags, bool isDark) {
    final barBg = isDark ? const Color(0xFF0A0A0C) : Colors.white;
    final chipBg = isDark ? const Color(0xFF16161A) : const Color(0xFFF1F5F9);
    final borderCol = isDark ? const Color(0xFF26262C) : const Color(0xFFE2E8F0);

    final chips = <({String label, String token, bool bold})>[
      (label: '@all', token: '@all', bold: true),
      ...members.map((a) => (label: '@${a.slug}', token: '@${a.slug}', bold: false)),
      ...tags.map((t) => (label: '#$t', token: '#$t', bold: false)),
      (label: '/ringkas', token: 'Ringkas hasil diskusi ini jadi poin singkat dan langkah selanjutnya:', bold: false),
      (label: '/kritik', token: 'Cek ulang apakah ada celah, bug, atau risiko yang terlewat:', bold: false),
    ];

    return Container(
      color: barBg,
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        itemCount: chips.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, idx) {
          final item = chips[idx];
          return GestureDetector(
            onTap: () => _insertToken(item.token),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: chipBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderCol),
              ),
              child: Text(
                item.label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: item.bold ? FontWeight.w800 : FontWeight.w600,
                  color: item.bold
                      ? (isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A))
                      : (isDark ? const Color(0xFFA1A1AA) : const Color(0xFF475569)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildComposer(bool isDark) {
    final barBg = isDark ? const Color(0xFF0A0A0C) : Colors.white;
    final topBorder = isDark ? const Color(0xFF1F1F24) : const Color(0xFFE2E8F0);
    final inputBg = isDark ? const Color(0xFF141418) : const Color(0xFFF3F4F6);
    final inputBorder = isDark ? const Color(0xFF27272E) : const Color(0xFFE2E8F0);

    return Container(
      decoration: BoxDecoration(
        color: barBg,
        border: Border(top: BorderSide(color: topBorder)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Container(
            decoration: BoxDecoration(
              color: inputBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: inputBorder),
            ),
            padding: const EdgeInsets.fromLTRB(16, 4, 5, 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: _inputCtrl,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    style: const TextStyle(fontSize: 14),
                    decoration: const InputDecoration(
                      hintText: 'Tulis pesan, @mention, atau #tag...',
                      hintStyle: TextStyle(color: Color(0xFF71717A), fontSize: 14),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 1),
                  child: Material(
                    color: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF18181B),
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _sending ? null : _send,
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: Center(
                          child: _sending
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: isDark ? Colors.black : Colors.white,
                                  ),
                                )
                              : Icon(
                                  Icons.send_rounded,
                                  size: 17,
                                  color: isDark ? const Color(0xFF09090B) : Colors.white,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
