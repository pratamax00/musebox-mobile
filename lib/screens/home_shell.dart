import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../api_client.dart';
import '../models.dart';
import 'chat_room_screen.dart';

Color parseHexColor(String hex) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  }
  return const Color(0xFF22C55E);
}

class HomeShell extends StatefulWidget {
  final MuseBoxClient client;
  const HomeShell({super.key, required this.client});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  String _roomFilter = 'all';
  String _roomQuery = '';
  String _accTagFilter = 'all';
  int _vaultSubTab = 0; // 0: Skill/SOP, 1: Drive, 2: Favorit

  // Android native long-press multi-select state for rooms
  final Set<String> _selectedRoomIds = {};
  DateTime? _lastBackPress;

  final TextEditingController _searchCtrl = TextEditingController();

  bool get _isSelectingRooms => _selectedRoomIds.isNotEmpty;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggleRoomSelect(String roomId) {
    widget.client.hapticSelect();
    setState(() {
      if (!_selectedRoomIds.remove(roomId)) {
        _selectedRoomIds.add(roomId);
      }
    });
  }

  void _clearRoomSelection() {
    if (_selectedRoomIds.isEmpty) return;
    setState(() => _selectedRoomIds.clear());
  }

  Future<void> _batchTogglePin() async {
    final c = widget.client;
    c.hapticLight();
    final selected = c.rooms.where((r) => _selectedRoomIds.contains(r.id)).toList();
    for (final r in selected) {
      await c.togglePinRoom(r);
    }
    _clearRoomSelection();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${selected.length} ruang diperbarui status pin-nya')),
      );
    }
  }

  void _batchMarkRead() {
    final c = widget.client;
    c.hapticLight();
    final count = _selectedRoomIds.length;
    for (final id in _selectedRoomIds) {
      c.markRoomRead(id);
    }
    _clearRoomSelection();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$count ruang ditandai sudah dibaca')),
    );
  }

  Future<void> _batchDeleteRooms() async {
    final count = _selectedRoomIds.length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).brightness == Brightness.dark
            ? const Color(0xFF141414)
            : Colors.white,
        title: const Text('Hapus Ruang?', style: TextStyle(fontWeight: FontWeight.w800)),
        content: Text('$count ruang yang dipilih beserta riwayatnya akan dihapus permanen.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final ids = _selectedRoomIds.toList();
    _clearRoomSelection();
    for (final id in ids) {
      try {
        await widget.client.deleteRoom(id);
      } catch (_) {}
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$count ruang dihapus')),
      );
    }
  }

  void _showCreateRoomSheet() {
    final titleCtrl = TextEditingController();
    final folderCtrl = TextEditingController();
    final selectedIds = <String>{};
    String? leadId;
    bool creating = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF141414)
          : Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final borderCol = isDark ? const Color(0xFF262626) : const Color(0xFFE2E8F0);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              4,
              18,
              MediaQuery.of(ctx).viewInsets.bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Buat Ruang Baru',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Nama Ruang',
                      hintText: 'Misal: Tim Produksi Video',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: folderCtrl,
                    decoration: InputDecoration(
                      labelText: 'Folder (opsional)',
                      hintText: 'Misal: Produksi',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Pilih Anggota Agen',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: widget.client.accounts.map((a) {
                      final picked = selectedIds.contains(a.id);
                      return FilterChip(
                        label: Text(a.displayName, style: const TextStyle(fontSize: 12)),
                        selected: picked,
                        onSelected: (v) {
                          setModalState(() {
                            if (v) {
                              selectedIds.add(a.id);
                              leadId ??= a.id;
                            } else {
                              selectedIds.remove(a.id);
                              if (leadId == a.id) {
                                leadId = selectedIds.isNotEmpty ? selectedIds.first : null;
                              }
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: creating
                        ? null
                        : () async {
                            if (titleCtrl.text.trim().isEmpty || selectedIds.isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Isi nama ruang & pilih minimal 1 agen')),
                              );
                              return;
                            }
                            setModalState(() => creating = true);
                            try {
                              final room = await widget.client.createRoom(
                                title: titleCtrl.text,
                                folder: folderCtrl.text,
                                memberIds: selectedIds.toList(),
                                leadAccountId: leadId,
                              );
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ChatRoomScreen(client: widget.client, room: room),
                                  ),
                                );
                              }
                            } catch (e) {
                              setModalState(() => creating = false);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Gagal membuat ruang: $e')),
                                );
                              }
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                      foregroundColor: isDark ? Colors.black : Colors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: borderCol),
                      ),
                    ),
                    child: Text(
                      creating ? 'Membuat...' : 'Buat & Buka Ruang',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showSwitchServerDialog() {
    final urlCtrl = TextEditingController(text: widget.client.baseUrl);
    bool saving = false;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: Theme.of(ctx).brightness == Brightness.dark
              ? const Color(0xFF141414)
              : Colors.white,
          title: const Text('Ganti URL Server', style: TextStyle(fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pindah jaringan (LAN / Tailscale / HTTPS) tanpa perlu logout.',
                style: TextStyle(fontSize: 12.5),
              ),
              if (widget.client.savedServerUrls.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.client.savedServerUrls.map((u) {
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        u.replaceFirst(RegExp(r'^https?://'), ''),
                        style: const TextStyle(fontSize: 11),
                      ),
                      onPressed: () {
                        widget.client.hapticSelect();
                        urlCtrl.text = u;
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  hintText: 'http://100.x.x.x:8105',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDlgState(() => saving = true);
                      try {
                        await widget.client.updateServerUrl(urlCtrl.text);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Server berhasil diganti & tersambung')),
                          );
                        }
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$e')),
                          );
                        }
                      }
                    },
              child: Text(saving ? 'Menyambungkan...' : 'Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmLogout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).brightness == Brightness.dark
            ? const Color(0xFF141414)
            : Colors.white,
        title: const Text('Putuskan Koneksi?', style: TextStyle(fontWeight: FontWeight.w800)),
        content: const Text('Token perangkat & cache lokal di HP ini akan dihapus.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFEF4444), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await widget.client.logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.client,
      builder: (context, _) {
        final c = widget.client;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final totalUnread = c.unreadCounts.values.fold<int>(0, (a, b) => a + b);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_isSelectingRooms) {
              _clearRoomSelection();
              return;
            }
            if (_tab != 0) {
              setState(() => _tab = 0);
              return;
            }
            final now = DateTime.now();
            if (_lastBackPress == null || now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
              _lastBackPress = now;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Tekan kembali sekali lagi untuk keluar'),
                  duration: Duration(seconds: 2),
                ),
              );
              return;
            }
            SystemNavigator.pop();
          },
          child: Scaffold(
            body: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  if (!c.wsConnected)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      color: isDark ? const Color(0xFF262010) : const Color(0xFFFEF3C7),
                      child: Row(
                        children: [
                          const Icon(Icons.wifi_off_rounded, size: 15, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.connectionPhase == ConnectionPhase.reconnecting
                                  ? 'Menyambung ulang ke server...'
                                  : 'Koneksi terputus',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFF59E0B),
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () {
                              c.hapticLight();
                              c.connectWs(resetBackoff: true);
                              c.refreshAll();
                            },
                            child: const Text(
                              'Sambung',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFF59E0B),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: IndexedStack(
                      index: _tab,
                      children: [
                        _buildRoomsTab(context, isDark),
                        _buildAccountsTab(context, isDark),
                        _buildVaultTab(context, isDark),
                        _buildSettingsTab(context, isDark),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: _buildBottomNav(isDark, totalUnread),
          ),
        );
      },
    );
  }

  Widget _buildBottomNav(bool isDark, int totalUnread) {
    final bg = isDark ? const Color(0xFF0A0A0A) : Colors.white;
    final topBorder = isDark ? const Color(0xFF1F1F1F) : const Color(0xFFE2E8F0);
    final items = [
      (icon: Icons.chat_bubble_outline_rounded, activeIcon: Icons.chat_bubble_rounded, label: 'Chat', badge: totalUnread),
      (icon: Icons.people_outline_rounded, activeIcon: Icons.people_rounded, label: 'Akun', badge: 0),
      (icon: Icons.shield_outlined, activeIcon: Icons.shield_rounded, label: 'Vault', badge: 0),
      (icon: Icons.tune_rounded, activeIcon: Icons.tune_rounded, label: 'Setelan', badge: 0),
    ];

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: topBorder, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Row(
            children: List.generate(items.length, (i) {
              final item = items[i];
              final selected = _tab == i;
              final activeCol = isDark ? Colors.white : const Color(0xFF0F172A);
              final idleCol = isDark ? const Color(0xFF737373) : const Color(0xFF64748B);
              final pillBg = isDark ? const Color(0xFF1F1F1F) : const Color(0xFFF1F5F9);

              return Expanded(
                child: InkWell(
                  onTap: () {
                    widget.client.hapticSelect();
                    if (_isSelectingRooms) _clearRoomSelection();
                    setState(() => _tab = i);
                  },
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 54,
                        height: 30,
                        decoration: BoxDecoration(
                          color: selected ? pillBg : Colors.transparent,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Icon(
                              selected ? item.activeIcon : item.icon,
                              size: 20,
                              color: selected ? activeCol : idleCol,
                            ),
                            if (item.badge > 0)
                              Positioned(
                                right: 11,
                                top: 5,
                                child: Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF22C55E),
                                    shape: BoxShape.circle,
                                    border: Border.all(color: selected ? pillBg : bg, width: 1.5),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? activeCol : idleCol,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildRoomsTab(BuildContext context, bool isDark) {
    final c = widget.client;
    final cardBg = isDark ? const Color(0xFF141414) : Colors.white;
    final borderCol = isDark ? const Color(0xFF222222) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B);

    final folders = c.rooms
        .map((r) => r.folder.trim())
        .where((f) => f.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final chips = <(String, String)>[
      ('all', 'Semua'),
      if (c.rooms.any((r) => r.isPinned)) ('pinned', 'Pin'),
      ('room', 'Grup'),
      ('dm', 'DM'),
      ...folders.map((f) => ('folder:$f', f)),
    ];

    final q = _roomQuery.trim().toLowerCase();
    final filtered = c.rooms.where((r) {
      if (q.isNotEmpty && !r.title.toLowerCase().contains(q) && !r.folder.toLowerCase().contains(q)) {
        return false;
      }
      if (_roomFilter == 'pinned') return r.isPinned;
      if (_roomFilter == 'room') return r.kind == 'room';
      if (_roomFilter == 'dm') return r.kind == 'dm';
      if (_roomFilter.startsWith('folder:')) {
        return r.folder.trim() == _roomFilter.substring(7);
      }
      return true;
    }).toList()
      ..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        final ta = c.roomLastActivity[a.id] ?? a.updatedAt ?? DateTime(2000);
        final tb = c.roomLastActivity[b.id] ?? b.updatedAt ?? DateTime(2000);
        return tb.compareTo(ta);
      });

    return Column(
      children: [
        if (_isSelectingRooms)
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF141414) : const Color(0xFFF1F5F9),
              border: Border(bottom: BorderSide(color: borderCol)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _clearRoomSelection,
                  tooltip: 'Batal',
                ),
                Text(
                  '${_selectedRoomIds.length} dipilih',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.select_all_rounded),
                  tooltip: 'Pilih Semua',
                  onPressed: () {
                    setState(() {
                      if (_selectedRoomIds.length == filtered.length) {
                        _selectedRoomIds.clear();
                      } else {
                        _selectedRoomIds.addAll(filtered.map((r) => r.id));
                      }
                    });
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.push_pin_outlined),
                  tooltip: 'Pin / Lepas Pin',
                  onPressed: _batchTogglePin,
                ),
                IconButton(
                  icon: const Icon(Icons.mark_chat_read_outlined),
                  tooltip: 'Tandai Dibaca',
                  onPressed: _batchMarkRead,
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFEF4444)),
                  tooltip: 'Hapus Ruang',
                  onPressed: _batchDeleteRooms,
                ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MUSEBOX',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: c.wsConnected
                                  ? const Color(0xFF22C55E)
                                  : const Color(0xFFF59E0B),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${c.accounts.length} agen  •  ${c.activeAgentCount} berjalan',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: _showCreateRoomSheet,
                  style: FilledButton.styleFrom(
                    backgroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
                    minimumSize: const Size(0, 34),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
                  ),
                  child: const Text('+ Ruang', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _roomQuery = v),
            decoration: InputDecoration(
              hintText: 'Cari ruang, agen, atau folder...',
              hintStyle: TextStyle(color: muted, fontSize: 13),
              isDense: true,
              filled: true,
              fillColor: cardBg,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: borderCol),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: borderCol),
              ),
              suffixIcon: _roomQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() => _roomQuery = '');
                      },
                    )
                  : null,
            ),
          ),
        ),
        SizedBox(
          height: 46,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
            itemCount: chips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final (key, label) = chips[idx];
              final sel = _roomFilter == key;
              return GestureDetector(
                onTap: () {
                  c.hapticSelect();
                  setState(() => _roomFilter = key);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: sel
                        ? (isDark ? Colors.white : const Color(0xFF0F172A))
                        : cardBg,
                    borderRadius: BorderRadius.circular(8),
                    border: sel ? null : Border.all(color: borderCol),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                      color: sel ? (isDark ? Colors.black : Colors.white) : muted,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      'Belum ada ruang di kategori ini.',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final r = filtered[i];
                      final selected = _selectedRoomIds.contains(r.id);
                      final dmAcc = r.kind == 'dm'
                          ? c.accounts
                              .cast<AccountItem?>()
                              .firstWhere((a) => r.memberIds.contains(a!.id), orElse: () => null)
                          : null;
                      final acts = c.roomActivities[r.id]?.values.toList() ?? <AgentActivity>[];
                      final unread = c.unreadCounts[r.id] ?? 0;
                      final active = acts.isNotEmpty;
                      final subText = active
                          ? '@${acts.first.slug} • ${acts.first.detail.isNotEmpty ? acts.first.detail : "sedang memproses..."}'
                          : (r.kind == 'dm'
                              ? 'DM Pribadi'
                              : '${r.memberIds.length} anggota • maks ${r.maxHops} hop');

                      return RepaintBoundary(
                        child: Dismissible(
                          key: ValueKey('swipe_${r.id}'),
                          direction: _isSelectingRooms
                              ? DismissDirection.none
                              : DismissDirection.horizontal,
                          background: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.only(left: 20),
                            decoration: BoxDecoration(
                              color: const Color(0xFF262010),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.push_pin_rounded, color: Color(0xFFF59E0B)),
                          ),
                          secondaryBackground: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 20),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0C1610),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.mark_chat_read_rounded, color: Color(0xFF22C55E)),
                          ),
                          confirmDismiss: (dir) async {
                            c.hapticLight();
                            if (dir == DismissDirection.startToEnd) {
                              await c.togglePinRoom(r);
                            } else {
                              c.markRoomRead(r.id);
                            }
                            return false;
                          },
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onLongPress: () {
                              c.hapticMedium();
                              _toggleRoomSelect(r.id);
                            },
                            onTap: () {
                              if (_isSelectingRooms) {
                                _toggleRoomSelect(r.id);
                                return;
                              }
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ChatRoomScreen(client: c, room: r),
                                ),
                              );
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                              decoration: BoxDecoration(
                                color: selected
                                    ? (isDark ? const Color(0xFF1F1F1F) : const Color(0xFFE2E8F0))
                                    : cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                      : (active
                                          ? (isDark ? const Color(0xFF1F3D2B) : const Color(0xFF86EFAC))
                                          : borderCol),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        width: 42,
                                        height: 42,
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                              : (active
                                                  ? (isDark ? Colors.white : const Color(0xFF0F172A))
                                                  : (dmAcc != null
                                                      ? parseHexColor(dmAcc.color)
                                                      : (isDark
                                                          ? const Color(0xFF1E1E1E)
                                                          : const Color(0xFFF1F5F9)))),
                                          borderRadius: BorderRadius.circular(12),
                                        ),
                                        alignment: Alignment.center,
                                        child: selected
                                            ? Icon(
                                                Icons.check_rounded,
                                                size: 22,
                                                color: isDark ? Colors.black : Colors.white,
                                              )
                                            : Text(
                                                dmAcc != null
                                                    ? dmAcc.displayName
                                                        .substring(0, dmAcc.displayName.length >= 2 ? 2 : 1)
                                                        .toUpperCase()
                                                    : '#',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 14,
                                                  color: active
                                                      ? (isDark ? Colors.black : Colors.white)
                                                      : (dmAcc != null
                                                          ? Colors.white
                                                          : (isDark
                                                              ? const Color(0xFFE5E5E5)
                                                              : const Color(0xFF334155))),
                                                ),
                                              ),
                                      ),
                                      if (active && !selected)
                                        Positioned(
                                          right: -2,
                                          top: -2,
                                          child: Container(
                                            width: 10,
                                            height: 10,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF22C55E),
                                              shape: BoxShape.circle,
                                              border: Border.all(color: cardBg, width: 2),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            if (r.isPinned)
                                              const Padding(
                                                padding: EdgeInsets.only(right: 4),
                                                child: Icon(
                                                  Icons.push_pin_rounded,
                                                  size: 13,
                                                  color: Color(0xFFF59E0B),
                                                ),
                                              ),
                                            Flexible(
                                              child: Text(
                                                r.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 14.5,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (r.folder.trim().isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 7,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isDark
                                                      ? const Color(0xFF1E1E1E)
                                                      : const Color(0xFFF1F5F9),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  r.folder.trim(),
                                                  style: TextStyle(fontSize: 10, color: muted),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          subText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: active ? const Color(0xFF22C55E) : muted,
                                            fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (unread > 0 && !selected) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        '$unread',
                                        style: TextStyle(
                                          color: isDark ? Colors.black : Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountsTab(BuildContext context, bool isDark) {
    final c = widget.client;
    final cardBg = isDark ? const Color(0xFF141414) : Colors.white;
    final borderCol = isDark ? const Color(0xFF242424) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B);

    final allTags = c.accounts.expand((a) => a.tags).toSet().toList()..sort();
    final filtered = c.accounts.where((a) {
      if (_accTagFilter == 'all') return true;
      return a.tags.contains(_accTagFilter);
    }).toList();

    final quotas = c.accounts.map((a) => a.quotaPct).whereType<int>().toList();
    final avgQuota = quotas.isEmpty
        ? null
        : (quotas.reduce((a, b) => a + b) / quotas.length).round();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'AKUN & KUOTA',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${c.accounts.length} agen terdaftar • ${c.wsConnected ? "Live Sync" : "Offline"}',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: c.refreshAll,
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Expanded(
                child: _KpiTile(
                  label: 'TOTAL AGEN',
                  value: '${c.accounts.length}',
                  bg: cardBg,
                  border: borderCol,
                  muted: muted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiTile(
                  label: 'RATA KUOTA',
                  value: avgQuota != null ? '$avgQuota%' : '-',
                  bg: cardBg,
                  border: borderCol,
                  muted: muted,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _KpiTile(
                  label: 'KONEKSI',
                  value: c.wsConnected ? 'Live' : 'Putus',
                  valueColor: c.wsConnected ? const Color(0xFF22C55E) : const Color(0xFFF59E0B),
                  bg: isDark ? const Color(0xFF0C1610) : const Color(0xFFF0FDF4),
                  border: isDark ? const Color(0xFF1F3D2B) : const Color(0xFFBBF7D0),
                  muted: isDark ? const Color(0xFF86EFAC) : const Color(0xFF15803D),
                ),
              ),
            ],
          ),
        ),
        if (allTags.isNotEmpty)
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
              children: [
                _TagFilterPill(
                  label: 'Semua (${c.accounts.length})',
                  active: _accTagFilter == 'all',
                  isDark: isDark,
                  bg: cardBg,
                  border: borderCol,
                  muted: muted,
                  onTap: () => setState(() => _accTagFilter = 'all'),
                ),
                ...allTags.map((t) => Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: _TagFilterPill(
                        label: '#$t',
                        active: _accTagFilter == t,
                        isDark: isDark,
                        bg: cardBg,
                        border: borderCol,
                        muted: muted,
                        onTap: () => setState(() => _accTagFilter = t),
                      ),
                    )),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final a = filtered[i];
                final pct = a.quotaPct;
                final low = pct != null && pct < 30;
                final barColor = pct == null
                    ? const Color(0xFF525252)
                    : (pct < 15
                        ? const Color(0xFFEF4444)
                        : (low
                            ? const Color(0xFFF59E0B)
                            : (isDark ? Colors.white : const Color(0xFF0F172A))));

                return RepaintBoundary(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: low ? const Color(0xFF523E14) : borderCol,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: parseHexColor(a.color),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                a.displayName
                                    .substring(0, a.displayName.length >= 2 ? 2 : 1)
                                    .toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    a.displayName,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                  ),
                                  Text(
                                    '@${a.slug} • ${a.status}',
                                    style: TextStyle(fontSize: 11.5, color: low ? const Color(0xFFF59E0B) : muted),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: () async {
                                final dm = await c.openOrCreateDm(a);
                                if (context.mounted) {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => ChatRoomScreen(client: c, room: dm),
                                    ),
                                  );
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                                foregroundColor: isDark ? Colors.black : Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                minimumSize: const Size(0, 30),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              child: const Text(
                                'Chat DM',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        if (a.tags.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 5,
                            runSpacing: 5,
                            children: a.tags
                                .map((t) => Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1E1E1E)
                                            : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '#$t',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? const Color(0xFFD4D4D4)
                                              : const Color(0xFF334155),
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: (pct ?? 0) / 100.0,
                            minHeight: 6,
                            backgroundColor: isDark ? const Color(0xFF262626) : const Color(0xFFE2E8F0),
                            color: barColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              pct != null ? 'Kuota mingguan: $pct%' : 'Belum dicek',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: low ? const Color(0xFFF59E0B) : muted,
                                fontWeight: low ? FontWeight.w600 : FontWeight.normal,
                              ),
                            ),
                            GestureDetector(
                              onTap: () async {
                                c.hapticLight();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Mengecek kuota @${a.slug}...')),
                                );
                                await c.refreshAccountQuota(a.id);
                              },
                              child: const Text(
                                'Cek Kuota',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                        if (a.extraQuotaText.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Token Tambahan: ${a.extraQuotaText}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF22C55E),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVaultTab(BuildContext context, bool isDark) {
    final c = widget.client;
    final cardBg = isDark ? const Color(0xFF141414) : Colors.white;
    final borderCol = isDark ? const Color(0xFF242424) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'SHARED VAULT',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Shared Brain • Media Google Drive & Favorit',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: c.refreshAll,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Row(
              children: [
                _VaultSeg('Skill/SOP (${c.vaultItems.length})', _vaultSubTab == 0, isDark, () => setState(() => _vaultSubTab = 0)),
                _VaultSeg('Drive (${c.mediaAssets.length})', _vaultSubTab == 1, isDark, () => setState(() => _vaultSubTab = 1)),
                _VaultSeg('Favorit (${c.bookmarks.length})', _vaultSubTab == 2, isDark, () => setState(() => _vaultSubTab = 2)),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: _vaultSubTab == 0
                ? ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
                    itemCount: c.vaultItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final v = c.vaultItems[i];
                      final isSecret = v.category == 'secret';
                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSecret
                                ? (isDark ? const Color(0xFF1F3D2B) : const Color(0xFF86EFAC))
                                : borderCol,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    v.title,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: isSecret
                                        ? const Color(0xFF0C1610)
                                        : (isDark ? const Color(0xFF1F1F1F) : const Color(0xFFF1F5F9)),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    v.category.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      color: isSecret ? const Color(0xFF22C55E) : muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              isSecret
                                  ? 'Terenkripsi AES-256-GCM • Metadata aman'
                                  : v.content,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: muted, height: 1.38),
                            ),
                          ],
                        ),
                      );
                    },
                  )
                : (_vaultSubTab == 1
                    ? (c.mediaAssets.isEmpty
                        ? Center(child: Text('Belum ada media di Drive.', style: TextStyle(color: muted)))
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
                            itemCount: c.mediaAssets.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final m = c.mediaAssets[i];
                              return Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0xFF1F1F1F) : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        m.mediaType == 'image'
                                            ? Icons.image_outlined
                                            : Icons.play_arrow_rounded,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            m.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                                          ),
                                          Text(
                                            '${m.status}${m.driveWebUrl != null ? " • Tersinkron Drive" : ""}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: m.driveWebUrl != null ? const Color(0xFF22C55E) : muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (m.driveWebUrl != null)
                                      FilledButton(
                                        onPressed: () {
                                          c.hapticLight();
                                          Clipboard.setData(ClipboardData(text: m.driveWebUrl!));
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Link Google Drive disalin')),
                                          );
                                        },
                                        style: FilledButton.styleFrom(
                                          backgroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                                          foregroundColor: isDark ? Colors.black : Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          minimumSize: const Size(0, 28),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                        ),
                                        child: const Text('Salin', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ))
                    : (c.bookmarks.isEmpty
                        ? Center(child: Text('Belum ada pesan favorit.', style: TextStyle(color: muted)))
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
                            itemCount: c.bookmarks.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final b = c.bookmarks[i];
                              return Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${b.senderName} • ${b.roomTitle}',
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.copy_rounded, size: 17),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: b.content));
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(content: Text('Pesan favorit disalin')),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                    Text(b.content, maxLines: 4, overflow: TextOverflow.ellipsis),
                                  ],
                                ),
                              );
                            },
                          ))),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsTab(BuildContext context, bool isDark) {
    final c = widget.client;
    final cardBg = isDark ? const Color(0xFF141414) : Colors.white;
    final borderCol = isDark ? const Color(0xFF222222) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B);

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 32),
      children: [
        const Text(
          'Pengaturan Sistem',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          'Koneksi Server, Tampilan AMOLED, Cache & Pembaruan',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 18),
        _SectionCap('KONEKSI SERVER', muted),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            children: [
              ListTile(
                title: const Text('URL Server Aktif', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text(
                  '${c.baseUrl} • ${c.wsConnected ? "Online" : "Offline"}${c.lastLatencyMs != null ? " (${c.lastLatencyMs} ms)" : ""}',
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
                trailing: FilledButton(
                  onPressed: _showSwitchServerDialog,
                  style: FilledButton.styleFrom(
                    backgroundColor: isDark ? Colors.white : const Color(0xFF0F172A),
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 28),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('Ganti', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                ),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Konektor Google Drive', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Tes sinkronisasi rclone server', style: TextStyle(fontSize: 11.5, color: muted)),
                trailing: OutlinedButton(
                  onPressed: () async {
                    c.hapticLight();
                    try {
                      final msg = await c.testGdriveConnector();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                      }
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 28),
                    side: BorderSide(color: borderCol),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('Tes', style: TextStyle(fontSize: 11.5)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionCap('TAMPILAN & PERFORMA', muted),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Tema AMOLED Hitam Pekat', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('True OLED #000000 hemat baterai', style: TextStyle(fontSize: 11.5, color: muted)),
                value: c.isDark,
                onChanged: (_) {
                  c.hapticSelect();
                  c.toggleTheme();
                },
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              SwitchListTile(
                title: const Text('Delta-Sync Otomatis', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Sinkron pesan tertinggal saat buka layar', style: TextStyle(fontSize: 11.5, color: muted)),
                value: c.autoDeltaSync,
                onChanged: (_) {
                  c.hapticSelect();
                  c.toggleAutoDeltaSync();
                },
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              SwitchListTile(
                title: const Text('Haptic Feedback Android', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Getaran mikro saat kirim, hold & swipe', style: TextStyle(fontSize: 11.5, color: muted)),
                value: c.hapticEnabled,
                onChanged: (_) {
                  c.toggleHaptic();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionCap('SHARED VAULT & PEMELIHARAAN', muted),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            children: [
              ListTile(
                title: const Text('Skill, SOP & Memori Agen', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                trailing: Text('${c.vaultItems.length} item ›', style: TextStyle(fontSize: 12, color: muted)),
                onTap: () => setState(() {
                  _tab = 2;
                  _vaultSubTab = 0;
                }),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Galeri Media Google Drive', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                trailing: Text('${c.mediaAssets.length} file ›', style: TextStyle(fontSize: 12, color: muted)),
                onTap: () => setState(() {
                  _tab = 2;
                  _vaultSubTab = 1;
                }),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Bersihkan Cache Lokal', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Muat ulang ruang, akun & draft dari server', style: TextStyle(fontSize: 11.5, color: muted)),
                trailing: OutlinedButton(
                  onPressed: () async {
                    c.hapticLight();
                    await c.clearLocalCache();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Cache lokal dibersihkan & data diperbarui')),
                      );
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 28),
                    side: BorderSide(color: borderCol),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('Bersihkan', style: TextStyle(fontSize: 11.5)),
                ),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Periksa Pembaruan APK', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Versi saat ini: v${MuseBoxClient.appVersion}', style: TextStyle(fontSize: 11.5, color: muted)),
                trailing: OutlinedButton(
                  onPressed: () async {
                    c.hapticLight();
                    try {
                      final info = await c.checkLatestRelease();
                      if (!context.mounted) return;
                      if (info.hasUpdate) {
                        Clipboard.setData(ClipboardData(text: info.htmlUrl));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Tersedia ${info.latestTag}! Link GitHub Release disalin ke clipboard.'),
                          ),
                        );
                      } else {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Sudah versi terbaru (${info.latestTag})')),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                      }
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: const Size(0, 28),
                    side: BorderSide(color: borderCol),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('Periksa', style: TextStyle(fontSize: 11.5)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionCap('SESI & KEAMANAN', muted),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            children: [
              ListTile(
                title: Text('${c.ownerName} • ${c.ownerRole}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                subtitle: Text('Token: MuseBox Android APK (Aktif)', style: TextStyle(fontSize: 11.5, color: muted)),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text(
                  'Putuskan Koneksi & Keluar',
                  style: TextStyle(
                    color: Color(0xFFEF4444),
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                onTap: _confirmLogout,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          'MuseBox v${MuseBoxClient.appVersion} • 120Hz Native • pratamax00/musebox-mobile',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: muted),
        ),
      ],
    );
  }
}

class _SectionCap extends StatelessWidget {
  final String text;
  final Color color;
  const _SectionCap(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: color),
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final Color bg;
  final Color border;
  final Color muted;
  final Color? valueColor;

  const _KpiTile({
    required this.label,
    required this.value,
    required this.bg,
    required this.border,
    required this.muted,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: muted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: valueColor),
          ),
        ],
      ),
    );
  }
}

class _TagFilterPill extends StatelessWidget {
  final String label;
  final bool active;
  final bool isDark;
  final Color bg;
  final Color border;
  final Color muted;
  final VoidCallback onTap;

  const _TagFilterPill({
    required this.label,
    required this.active,
    required this.isDark,
    required this.bg,
    required this.border,
    required this.muted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? (isDark ? Colors.white : const Color(0xFF0F172A)) : bg,
          borderRadius: BorderRadius.circular(8),
          border: active ? null : Border.all(color: border),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? (isDark ? Colors.black : Colors.white) : muted,
          ),
        ),
      ),
    );
  }
}

class _VaultSeg extends StatelessWidget {
  final String label;
  final bool active;
  final bool isDark;
  final VoidCallback onTap;
  const _VaultSeg(this.label, this.active, this.isDark, this.onTap);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? (isDark ? Colors.white : const Color(0xFF0F172A)) : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active
                  ? (isDark ? Colors.black : Colors.white)
                  : (isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B)),
            ),
          ),
        ),
      ),
    );
  }
}
