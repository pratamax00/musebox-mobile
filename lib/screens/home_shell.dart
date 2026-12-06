import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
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
  String _vaultCatFilter = 'all';

  final Set<String> _selectedRoomIds = {};
  final Set<String> _checkingQuotaIds = {};
  bool _testingDrive = false;
  bool _checkingUpdate = false;
  bool _clearingCache = false;
  String? _driveLastStatus;
  DateTime? _lastBackPress;

  final TextEditingController _searchCtrl = TextEditingController();

  bool get _isSelectingRooms => _selectedRoomIds.isNotEmpty;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openRoom(RoomItem room) async {
    widget.client.hapticSelect();
    await Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 230),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => ChatRoomScreen(client: widget.client, room: room),
        transitionsBuilder: (_, anim, __, child) {
          final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0.08, 0),
              end: Offset.zero,
            ).animate(curved),
            child: FadeTransition(opacity: curved, child: child),
          );
        },
      ),
    );
  }

  Future<void> _startInAppUpdate(ReleaseUpdateInfo info) async {
    final apkUrl = info.apkDownloadUrl;
    if (apkUrl == null || apkUrl.isEmpty) {
      await _openExternalUrl(info.htmlUrl);
      return;
    }
    widget.client.hapticLight();
    try {
      await widget.client.downloadAndInstallApk(apkUrl);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal mengunduh update: $e')),
        );
      }
    }
  }

  Future<void> _openExternalUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      Clipboard.setData(ClipboardData(text: url));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Link disalin ke clipboard')),
      );
    }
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
            ? const Color(0xFF141418)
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
          ? const Color(0xFF121215)
          : Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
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
                                _openRoom(room);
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
                      backgroundColor: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF18181B),
                      foregroundColor: isDark ? const Color(0xFF09090B) : Colors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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

  void _showCreateVaultSheet() {
    final titleCtrl = TextEditingController();
    final contentCtrl = TextEditingController();
    final tagsCtrl = TextEditingController();
    String category = 'skill';
    bool saving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF121215)
          : Colors.white,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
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
                    'Tambah Shared Vault',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    children: ['skill', 'memory', 'sop', 'context'].map((cat) {
                      return ChoiceChip(
                        label: Text(cat.toUpperCase(), style: const TextStyle(fontSize: 11)),
                        selected: category == cat,
                        onSelected: (_) => setModalState(() => category = cat),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: 'Judul',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: tagsCtrl,
                    decoration: InputDecoration(
                      labelText: 'Target Tag (opsional, pisah koma)',
                      hintText: 'video, copy, coding',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: contentCtrl,
                    minLines: 3,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: 'Isi Skill / SOP / Memori',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            if (titleCtrl.text.trim().isEmpty || contentCtrl.text.trim().isEmpty) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Judul dan isi wajib diisi')),
                              );
                              return;
                            }
                            setModalState(() => saving = true);
                            try {
                              final tags = tagsCtrl.text
                                  .split(',')
                                  .map((e) => e.trim().replaceFirst('#', ''))
                                  .where((e) => e.isNotEmpty)
                                  .toList();
                              await widget.client.createVaultItem(
                                title: titleCtrl.text,
                                category: category,
                                content: contentCtrl.text,
                                targetTags: tags,
                              );
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Item Shared Vault berhasil disimpan')),
                                );
                              }
                            } catch (e) {
                              setModalState(() => saving = false);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Gagal menyimpan: $e')),
                                );
                              }
                            }
                          },
                    style: FilledButton.styleFrom(
                      backgroundColor: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF18181B),
                      foregroundColor: isDark ? const Color(0xFF09090B) : Colors.white,
                      minimumSize: const Size.fromHeight(46),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(
                      saving ? 'Menyimpan...' : 'Simpan ke Shared Vault',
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

  void _showVaultDetailSheet(VaultItem v) {
    final isSecret = v.category == 'secret';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF121215)
          : Colors.white,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      v.title,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  Chip(
                    label: Text(v.category.toUpperCase(), style: const TextStyle(fontSize: 10)),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              if (v.targetTags.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 5,
                  children: v.targetTags
                      .map((t) => Text('#$t', style: const TextStyle(fontSize: 11.5, color: Color(0xFF22C55E))))
                      .toList(),
                ),
              ],
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.45),
                child: SingleChildScrollView(
                  child: SelectableText(
                    isSecret
                        ? 'Item ini terenkripsi AES-256-GCM di server MuseBox. Hanya metadata aman yang ditampilkan di perangkat mobile.'
                        : v.content,
                    style: const TextStyle(fontSize: 13.5, height: 1.48),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (!isSecret)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: v.content));
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Isi disalin ke clipboard')),
                          );
                        },
                        icon: const Icon(Icons.copy_rounded, size: 16),
                        label: const Text('Salin Isi'),
                      ),
                    ),
                  if (!isSecret) const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFEF4444),
                        side: const BorderSide(color: Color(0xFF4C1D1D)),
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        try {
                          await widget.client.deleteVaultItem(v.id);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Item Vault dihapus')),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                          }
                        }
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('Hapus'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showEditProfileDialog() {
    final nameCtrl = TextEditingController(text: widget.client.ownerName);
    final roleCtrl = TextEditingController(text: widget.client.ownerRole);
    bool saving = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: Theme.of(ctx).brightness == Brightness.dark
              ? const Color(0xFF141418)
              : Colors.white,
          title: const Text('Edit Profil Owner', style: TextStyle(fontWeight: FontWeight.w800)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  labelText: 'Nama Tampilan',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: roleCtrl,
                decoration: InputDecoration(
                  labelText: 'Label Peran (misal: Bos)',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: saving ? null : () => Navigator.pop(ctx), child: const Text('Batal')),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDlgState(() => saving = true);
                      try {
                        await widget.client.updateProfile(nameCtrl.text, roleCtrl.text);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Profil Owner diperbarui')),
                          );
                        }
                      } catch (e) {
                        setDlgState(() => saving = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                        }
                      }
                    },
              child: Text(saving ? 'Menyimpan...' : 'Simpan'),
            ),
          ],
        ),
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
              ? const Color(0xFF141418)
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
            ? const Color(0xFF141418)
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

  String _formatRoomTime(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final local = dt.toLocal();
    if (local.year == now.year && local.month == now.month && local.day == now.day) {
      return '${local.hour.toString().padLeft(2, '0')}.${local.minute.toString().padLeft(2, '0')}';
    }
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.client,
      builder: (context, _) {
        final c = widget.client;
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final totalUnread = c.unreadCounts.values.fold<int>(0, (a, b) => a + b);
        final upd = c.availableUpdate;
        final showUpdateBanner = upd != null && upd.hasUpdate && !c.updateBannerDismissed;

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
                  if (c.isRefreshing)
                    const LinearProgressIndicator(
                      minHeight: 2,
                      backgroundColor: Colors.transparent,
                      color: Color(0xFF22C55E),
                    ),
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
                  if (showUpdateBanner)
                    Container(
                      margin: const EdgeInsets.fromLTRB(16, 10, 16, 2),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF102016) : const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark ? const Color(0xFF1F4D2E) : const Color(0xFF86EFAC),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.system_update_rounded, size: 20, color: Color(0xFF22C55E)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.isDownloadingUpdate
                                          ? 'Mengunduh ${upd.latestTag} (${(c.updateDownloadProgress * 100).round()}%)...'
                                          : 'Update MuseBox ${upd.latestTag} tersedia',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF065F46),
                                      ),
                                    ),
                                    Text(
                                      c.isDownloadingUpdate
                                          ? 'Installer Android akan terbuka otomatis'
                                          : 'Unduh & pasang langsung dari dalam aplikasi',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark ? const Color(0xFF86EFAC) : const Color(0xFF047857),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (!c.isDownloadingUpdate) ...[
                                _PxActionBtn(
                                  label: 'Pasang',
                                  bg: const Color(0xFF22C55E),
                                  fg: const Color(0xFF052E16),
                                  width: 72,
                                  onTap: () => _startInAppUpdate(upd),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: c.dismissUpdateBanner,
                                ),
                              ],
                            ],
                          ),
                          if (c.isDownloadingUpdate) ...[
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(99),
                              child: LinearProgressIndicator(
                                value: c.updateDownloadProgress > 0 ? c.updateDownloadProgress : null,
                                minHeight: 5,
                                backgroundColor: const Color(0xFF1F3D2B),
                                color: const Color(0xFF22C55E),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 190),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) {
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0.025, 0),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey<int>(_tab),
                        child: _tab == 0
                            ? _buildRoomsTab(context, isDark)
                            : (_tab == 1
                                ? _buildAccountsTab(context, isDark)
                                : (_tab == 2
                                    ? _buildVaultTab(context, isDark)
                                    : _buildSettingsTab(context, isDark))),
                      ),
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
    final bg = isDark ? const Color(0xFF0A0A0C) : Colors.white;
    final topBorder = isDark ? const Color(0xFF1F1F24) : const Color(0xFFE2E8F0);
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
              final activeCol = isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A);
              final idleCol = isDark ? const Color(0xFF71717A) : const Color(0xFF64748B);
              final pillBg = isDark ? const Color(0xFF222228) : const Color(0xFFF1F5F9);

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
    final cardBg = isDark ? const Color(0xFF121215) : Colors.white;
    final borderCol = isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0);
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
              color: isDark ? const Color(0xFF18181B) : const Color(0xFFF1F5F9),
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
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'MuseBox',
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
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
                            '${c.accounts.length} agen · ${c.activeAgentCount} aktif',
                            style: TextStyle(fontSize: 12, color: muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _PxActionBtn(
                  label: c.isRefreshing ? 'Sinkron...' : 'Sinkron',
                  bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                  fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                  width: 78,
                  onTap: c.isRefreshing
                      ? null
                      : () {
                          c.hapticLight();
                          c.refreshAll();
                        },
                ),
                const SizedBox(width: 8),
                _PxActionBtn(
                  label: '+ Ruang',
                  bg: isDark ? const Color(0xFFD4D4D8) : const Color(0xFF18181B),
                  fg: isDark ? const Color(0xFF09090B) : Colors.white,
                  width: 82,
                  onTap: _showCreateRoomSheet,
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _roomQuery = v),
            decoration: InputDecoration(
              prefixIcon: Icon(Icons.search_rounded, size: 19, color: muted),
              hintText: 'Cari ruang, agen, atau folder...',
              hintStyle: TextStyle(
                color: isDark ? const Color(0xFF4A4A54) : const Color(0xFF94A3B8),
                fontSize: 13.5,
              ),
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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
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
                        ? (isDark ? const Color(0xFF27272A) : const Color(0xFF18181B))
                        : cardBg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: sel
                          ? (isDark ? const Color(0xFF52525B) : const Color(0xFF18181B))
                          : borderCol,
                    ),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                      color: sel ? const Color(0xFFF4F4F5) : muted,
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
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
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
                      final timeText = _formatRoomTime(c.roomLastActivity[r.id] ?? r.updatedAt);
                      final subText = active
                          ? '@${acts.first.slug} · ${acts.first.detail.isNotEmpty ? acts.first.detail : "sedang memproses..."}'
                          : (r.kind == 'dm'
                              ? 'DM Pribadi'
                              : '${r.memberIds.length} anggota · maks ${r.maxHops} hop');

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
                              _openRoom(r);
                            },
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 140),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                              decoration: BoxDecoration(
                                color: selected
                                    ? (isDark ? const Color(0xFF222228) : const Color(0xFFE2E8F0))
                                    : cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selected
                                      ? const Color(0xFF22C55E)
                                      : (active
                                          ? (isDark ? const Color(0xFF1F4D2E) : const Color(0xFF86EFAC))
                                          : borderCol),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Container(
                                        width: 46,
                                        height: 46,
                                        decoration: BoxDecoration(
                                          color: selected
                                              ? const Color(0xFF22C55E)
                                              : (dmAcc != null
                                                  ? parseHexColor(dmAcc.color).withValues(alpha: 0.20)
                                                  : (isDark
                                                      ? const Color(0xFF1D1D22)
                                                      : const Color(0xFFF1F5F9))),
                                          borderRadius: BorderRadius.circular(13),
                                          border: Border.all(
                                            color: dmAcc != null
                                                ? parseHexColor(dmAcc.color).withValues(alpha: 0.40)
                                                : borderCol,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: selected
                                            ? const Icon(Icons.check_rounded, size: 22, color: Colors.black)
                                            : Text(
                                                dmAcc != null
                                                    ? dmAcc.displayName
                                                        .substring(0, dmAcc.displayName.length >= 2 ? 2 : 1)
                                                        .toUpperCase()
                                                    : '#',
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w800,
                                                  fontSize: 15,
                                                  color: dmAcc != null
                                                      ? parseHexColor(dmAcc.color)
                                                      : (isDark
                                                          ? const Color(0xFFD4D4D8)
                                                          : const Color(0xFF334155)),
                                                ),
                                              ),
                                      ),
                                      if (active && !selected)
                                        Positioned(
                                          right: -2,
                                          top: -2,
                                          child: Container(
                                            width: 11,
                                            height: 11,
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
                                            Expanded(
                                              child: Text(
                                                r.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                            if (timeText.isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              Text(
                                                timeText,
                                                style: TextStyle(fontSize: 11, color: muted),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 4),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                subText,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: active ? const Color(0xFF22C55E) : muted,
                                                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                                                ),
                                              ),
                                            ),
                                            if (r.folder.trim().isNotEmpty) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: isDark ? const Color(0xFF1D1D22) : const Color(0xFFF1F5F9),
                                                  borderRadius: BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  r.folder.trim(),
                                                  style: TextStyle(fontSize: 10, color: muted),
                                                ),
                                              ),
                                            ],
                                            if (unread > 0 && !selected) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF22C55E),
                                                  borderRadius: BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  '$unread',
                                                  style: const TextStyle(
                                                    color: Color(0xFF052E16),
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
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
    final cardBg = isDark ? const Color(0xFF121215) : Colors.white;
    final borderCol = isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0);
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
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Akun & Kuota',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${c.accounts.length} agen terdaftar · ${c.wsConnected ? "Live Sync" : "Offline"}',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              _PxActionBtn(
                label: c.isRefreshing ? 'Memuat...' : 'Muat Ulang',
                bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                width: 92,
                onTap: c.isRefreshing
                    ? null
                    : () {
                        c.hapticLight();
                        c.refreshAll();
                      },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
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
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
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
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final a = filtered[i];
                final pct = a.quotaPct;
                final low = pct != null && pct < 30;
                final checking = _checkingQuotaIds.contains(a.id);
                final barColor = pct == null
                    ? const Color(0xFF52525B)
                    : (pct < 15
                        ? const Color(0xFFEF4444)
                        : (low
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF22C55E)));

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
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: parseHexColor(a.color).withValues(alpha: 0.20),
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: parseHexColor(a.color).withValues(alpha: 0.40),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                a.displayName
                                    .substring(0, a.displayName.length >= 2 ? 2 : 1)
                                    .toUpperCase(),
                                style: TextStyle(
                                  color: parseHexColor(a.color),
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
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                                  ),
                                  Text(
                                    '@${a.slug} · ${a.status}',
                                    style: TextStyle(fontSize: 12, color: low ? const Color(0xFFF59E0B) : muted),
                                  ),
                                ],
                              ),
                            ),
                            FilledButton(
                              onPressed: () async {
                                final dm = await c.openOrCreateDm(a);
                                if (mounted) {
                                  _openRoom(dm);
                                }
                              },
                              style: FilledButton.styleFrom(
                                backgroundColor: isDark ? const Color(0xFF27272A) : const Color(0xFF18181B),
                                foregroundColor: const Color(0xFFF4F4F5),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                minimumSize: const Size(0, 32),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              ),
                              child: const Text(
                                'Chat DM',
                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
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
                                            ? const Color(0xFF1C1C22)
                                            : const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        '#$t',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? const Color(0xFFA1A1AA)
                                              : const Color(0xFF334155),
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ],
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: checking
                              ? const LinearProgressIndicator(
                                  minHeight: 6,
                                  backgroundColor: Color(0xFF232329),
                                  color: Color(0xFF22C55E),
                                )
                              : LinearProgressIndicator(
                                  value: (pct ?? 0) / 100.0,
                                  minHeight: 6,
                                  backgroundColor: isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0),
                                  color: barColor,
                                ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    checking
                                        ? 'Sedang mengecek kuota...'
                                        : (pct != null ? 'Kuota mingguan: $pct%' : 'Belum dicek'),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: checking
                                          ? const Color(0xFF22C55E)
                                          : (low ? const Color(0xFFF59E0B) : muted),
                                      fontWeight: (low || checking) ? FontWeight.w600 : FontWeight.normal,
                                    ),
                                  ),
                                  if (a.extraQuotaText.isNotEmpty)
                                    Text(
                                      'Token Tambahan: ${a.extraQuotaText}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF22C55E),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            _PxActionBtn(
                              label: checking ? 'Mengecek...' : 'Cek Kuota',
                              bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                              fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                              width: 88,
                              onTap: checking
                                  ? null
                                  : () async {
                                      c.hapticLight();
                                      setState(() => _checkingQuotaIds.add(a.id));
                                      try {
                                        await c.refreshAccountQuota(a.id);
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(content: Text('Gagal cek kuota: $e')),
                                          );
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() => _checkingQuotaIds.remove(a.id));
                                        }
                                      }
                                    },
                            ),
                          ],
                        ),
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
    final cardBg = isDark ? const Color(0xFF121215) : Colors.white;
    final borderCol = isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B);

    final filteredVault = c.vaultItems.where((v) {
      if (_vaultCatFilter == 'all') return true;
      return v.category == _vaultCatFilter;
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Shared Vault',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Shared Brain · Media Drive · Favorit',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              FilledButton(
                onPressed: _showCreateVaultSheet,
                style: FilledButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFF27272A) : const Color(0xFF18181B),
                  foregroundColor: const Color(0xFFF4F4F5),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 34),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: isDark ? const Color(0xFF3F3F46) : Colors.transparent),
                  ),
                ),
                child: const Text('+ Tambah', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: borderCol),
            ),
            child: Row(
              children: [
                _VaultSeg('Otak (${c.vaultItems.length})', _vaultSubTab == 0, isDark, () => setState(() => _vaultSubTab = 0)),
                _VaultSeg('Drive (${c.mediaAssets.length})', _vaultSubTab == 1, isDark, () => setState(() => _vaultSubTab = 1)),
                _VaultSeg('Favorit (${c.bookmarks.length})', _vaultSubTab == 2, isDark, () => setState(() => _vaultSubTab = 2)),
              ],
            ),
          ),
        ),
        if (_vaultSubTab == 0)
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                ('all', 'Semua'),
                ('skill', 'Skill'),
                ('memory', 'Memori'),
                ('sop', 'SOP'),
                ('secret', 'Secret'),
              ].map((pair) {
                final (key, label) = pair;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _TagFilterPill(
                    label: label,
                    active: _vaultCatFilter == key,
                    isDark: isDark,
                    bg: cardBg,
                    border: borderCol,
                    muted: muted,
                    onTap: () => setState(() => _vaultCatFilter = key),
                  ),
                );
              }).toList(),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: _vaultSubTab == 0
                ? (filteredVault.isEmpty
                    ? Center(child: Text('Belum ada catatan di kategori ini.', style: TextStyle(color: muted)))
                    : ListView.separated(
                        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        itemCount: filteredVault.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, i) {
                          final v = filteredVault[i];
                          final isSecret = v.category == 'secret';
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _showVaultDetailSheet(v),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSecret
                                      ? (isDark ? const Color(0xFF1F4D2E) : const Color(0xFF86EFAC))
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
                                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: isSecret
                                              ? const Color(0xFF0C1610)
                                              : (isDark ? const Color(0xFF1F1F25) : const Color(0xFFF1F5F9)),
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
                                        ? 'Terenkripsi AES-256-GCM · Ketuk untuk detail'
                                        : v.content,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 12.5, color: muted, height: 1.4),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ))
                : (_vaultSubTab == 1
                    ? (c.mediaAssets.isEmpty
                        ? Center(child: Text('Belum ada media di Galeri Drive.', style: TextStyle(color: muted)))
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                            itemCount: c.mediaAssets.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final m = c.mediaAssets[i];
                              return Container(
                                padding: const EdgeInsets.all(13),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderCol),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 42,
                                      height: 42,
                                      decoration: BoxDecoration(
                                        color: isDark ? const Color(0xFF1F1F25) : const Color(0xFFF1F5F9),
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
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                                          ),
                                          Text(
                                            '${m.status}${m.accountSlug != null ? " · @${m.accountSlug}" : ""}',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: m.driveWebUrl != null ? const Color(0xFF22C55E) : muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (m.driveWebUrl != null) ...[
                                      IconButton(
                                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                                        tooltip: 'Buka di Google Drive',
                                        onPressed: () => _openExternalUrl(m.driveWebUrl!),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.copy_rounded, size: 17),
                                        tooltip: 'Salin Link Drive',
                                        onPressed: () {
                                          c.hapticLight();
                                          Clipboard.setData(ClipboardData(text: m.driveWebUrl!));
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            const SnackBar(content: Text('Link Google Drive disalin')),
                                          );
                                        },
                                      ),
                                    ],
                                  ],
                                ),
                              );
                            },
                          ))
                    : (c.bookmarks.isEmpty
                        ? Center(child: Text('Belum ada pesan favorit.', style: TextStyle(color: muted)))
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${b.senderName} · ${b.roomTitle}',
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
                                        IconButton(
                                          icon: const Icon(Icons.bookmark_remove_outlined, size: 18, color: Color(0xFFEF4444)),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () => c.toggleBookmark(b.messageId),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(b.content, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(height: 1.42)),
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
    final cardBg = isDark ? const Color(0xFF121215) : Colors.white;
    final borderCol = isDark ? const Color(0xFF232329) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B);
    final secretCount = c.vaultItems.where((v) => v.category == 'secret').length;

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        const Text(
          'Setelan & Konektor',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text(
          'Profil Owner, Konektor Server, Tampilan & Pembaruan',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 18),
        _SectionCap('PROFIL OWNER', muted),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF242429) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Text(
                c.ownerName.isNotEmpty ? c.ownerName[0].toUpperCase() : 'O',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
            ),
            title: Text('${c.ownerName} · ${c.ownerRole}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            subtitle: Text('Token: MuseBox Android APK (Aktif)', style: TextStyle(fontSize: 11.5, color: muted)),
            trailing: _PxActionBtn(
              label: 'Edit',
              bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
              fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
              onTap: _showEditProfileDialog,
            ),
          ),
        ),
        const SizedBox(height: 18),
        _SectionCap('KONEKTOR & SERVER MUSEBOX', muted),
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
                title: const Text('Server MuseBox (REST / WS)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text(
                  '${c.baseUrl} · ${c.wsConnected ? "Online" : "Offline"}${c.lastLatencyMs != null ? " (${c.lastLatencyMs} ms)" : ""}',
                  style: TextStyle(fontSize: 11.5, color: muted),
                ),
                trailing: _PxActionBtn(
                  label: 'Ganti',
                  bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                  fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                  onTap: _showSwitchServerDialog,
                ),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Google Drive (rclone Media Vault)', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text(
                  _driveLastStatus ?? '${c.mediaAssets.length} media tersinkron di server',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: _driveLastStatus != null ? const Color(0xFF22C55E) : muted,
                  ),
                ),
                trailing: _PxActionBtn(
                  label: _testingDrive ? 'Mengetes...' : 'Tes',
                  bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                  fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                  onTap: _testingDrive
                      ? null
                      : () async {
                          c.hapticLight();
                          setState(() => _testingDrive = true);
                          try {
                            final msg = await c.testGdriveConnector();
                            if (mounted) {
                              setState(() => _driveLastStatus = msg);
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
                            }
                          } finally {
                            if (mounted) setState(() => _testingDrive = false);
                          }
                        },
                ),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Secret Vault Terenkripsi', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('$secretCount item AES-256-GCM · Ketuk untuk buka Vault', style: TextStyle(fontSize: 11.5, color: muted)),
                trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                onTap: () => setState(() {
                  _tab = 2;
                  _vaultSubTab = 0;
                  _vaultCatFilter = 'secret';
                }),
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
                title: const Text('Tema AMOLED Gelap', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Kontras lembut nyaman di mata', style: TextStyle(fontSize: 11.5, color: muted)),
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
                onChanged: (_) => c.toggleHaptic(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _SectionCap('PEMBARUAN & PEMELIHARAAN', muted),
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
                title: const Text('Periksa Pembaruan APK', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Versi terpasang: v${MuseBoxClient.appVersion}', style: TextStyle(fontSize: 11.5, color: muted)),
                trailing: _PxActionBtn(
                  label: c.isDownloadingUpdate
                      ? '${(c.updateDownloadProgress * 100).round()}%'
                      : (_checkingUpdate ? 'Mengecek...' : 'Periksa'),
                  bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                  fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                  onTap: (_checkingUpdate || c.isDownloadingUpdate)
                      ? null
                      : () async {
                          c.hapticLight();
                          setState(() => _checkingUpdate = true);
                          try {
                            final info = await c.checkLatestRelease();
                            if (!context.mounted) return;
                            if (info.hasUpdate) {
                              showDialog(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  backgroundColor: isDark ? const Color(0xFF141418) : Colors.white,
                                  title: Text('Update ${info.latestTag} Tersedia', style: const TextStyle(fontWeight: FontWeight.w800)),
                                  content: const Text('APK akan diunduh langsung di dalam aplikasi dan membuka installer Android otomatis.'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Nanti')),
                                    FilledButton(
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        _startInAppUpdate(info);
                                      },
                                      child: const Text('Unduh & Pasang'),
                                    ),
                                  ],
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
                          } finally {
                            if (mounted) setState(() => _checkingUpdate = false);
                          }
                        },
                ),
              ),
              Divider(height: 1, color: borderCol, indent: 16, endIndent: 16),
              ListTile(
                title: const Text('Bersihkan Cache Lokal', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
                subtitle: Text('Hapus cache lokal & muat ulang dari server', style: TextStyle(fontSize: 11.5, color: muted)),
                trailing: _PxActionBtn(
                  label: _clearingCache ? 'Memproses...' : 'Bersihkan',
                  bg: isDark ? const Color(0xFF1F1F24) : const Color(0xFFF1F5F9),
                  fg: isDark ? const Color(0xFFE4E4E7) : const Color(0xFF0F172A),
                  onTap: _clearingCache
                      ? null
                      : () async {
                          c.hapticLight();
                          setState(() => _clearingCache = true);
                          try {
                            await c.clearLocalCache();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('Cache dibersihkan & data disinkronkan')),
                              );
                            }
                          } finally {
                            if (mounted) setState(() => _clearingCache = false);
                          }
                        },
                ),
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
          'MuseBox v${MuseBoxClient.appVersion} · 120Hz Native · pratamax00/musebox-mobile',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: muted),
        ),
      ],
    );
  }
}

class _PxActionBtn extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;
  final double width;
  final VoidCallback? onTap;

  const _PxActionBtn({
    required this.label,
    required this.bg,
    required this.fg,
    this.width = 86,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onTap == null ? 0.55 : 1.0,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
            width: width,
            height: 30,
            child: Center(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ),
        ),
      ),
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
          color: active ? (isDark ? const Color(0xFF27272A) : const Color(0xFF18181B)) : bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? (isDark ? const Color(0xFF52525B) : const Color(0xFF18181B)) : border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            color: active ? const Color(0xFFF4F4F5) : muted,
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
            color: active ? (isDark ? const Color(0xFF27272A) : const Color(0xFF18181B)) : Colors.transparent,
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
                  ? const Color(0xFFF4F4F5)
                  : (isDark ? const Color(0xFF8E8E93) : const Color(0xFF64748B)),
            ),
          ),
        ),
      ),
    );
  }
}
