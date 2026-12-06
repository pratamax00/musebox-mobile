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
  return const Color(0xFF2563EB);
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
  String _accTagFilter = 'all';
  int _vaultSubTab = 0; // 0: Skill/SOP, 1: Media Drive, 2: Bookmarks

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.client,
      builder: (context, _) {
        final totalUnread = widget.client.unreadCounts.values.fold<int>(0, (a, b) => a + b);
        return Scaffold(
          appBar: AppBar(
            title: Row(
              children: [
                Text(
                  _tab == 0
                      ? 'Ruang Chat'
                      : (_tab == 1
                          ? 'Akun & Kuota'
                          : (_tab == 2 ? 'Shared Vault' : 'Setelan')),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.client.wsConnected
                        ? const Color(0xFF10B981)
                        : const Color(0xFFF59E0B),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: Icon(widget.client.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                tooltip: 'Ganti Tema',
                onPressed: widget.client.toggleTheme,
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh Data',
                onPressed: () async {
                  await widget.client.refreshAll();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Data diperbarui'), duration: Duration(seconds: 1)),
                    );
                  }
                },
              ),
            ],
          ),
          body: IndexedStack(
            index: _tab,
            children: [
              _buildRoomsTab(context),
              _buildAccountsTab(context),
              _buildVaultTab(context),
              _buildSettingsTab(context),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (i) => setState(() => _tab = i),
            destinations: [
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: totalUnread > 0,
                  label: Text('$totalUnread'),
                  child: const Icon(Icons.chat_bubble_outline_rounded),
                ),
                selectedIcon: Badge(
                  isLabelVisible: totalUnread > 0,
                  label: Text('$totalUnread'),
                  child: const Icon(Icons.chat_bubble_rounded),
                ),
                label: 'Chat',
              ),
              const NavigationDestination(
                icon: Icon(Icons.people_outline_rounded),
                selectedIcon: Icon(Icons.people_rounded),
                label: 'Akun',
              ),
              const NavigationDestination(
                icon: Icon(Icons.shield_outlined),
                selectedIcon: Icon(Icons.shield_rounded),
                label: 'Vault',
              ),
              const NavigationDestination(
                icon: Icon(Icons.tune_rounded),
                selectedIcon: Icon(Icons.tune_rounded),
                label: 'Setelan',
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRoomsTab(BuildContext context) {
    final c = widget.client;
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

    final filtered = c.rooms.where((r) {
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
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: chips.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final (key, label) = chips[idx];
              return ChoiceChip(
                label: Text(label, style: const TextStyle(fontSize: 12.5)),
                selected: _roomFilter == key,
                onSelected: (_) => setState(() => _roomFilter = key),
              );
            },
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: filtered.isEmpty
                ? const Center(child: Text('Belum ada percakapan di kategori ini.'))
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final r = filtered[i];
                      final dmAcc = r.kind == 'dm'
                          ? c.accounts
                              .cast<AccountItem?>()
                              .firstWhere((a) => r.memberIds.contains(a!.id), orElse: () => null)
                          : null;
                      final acts = c.roomActivities[r.id]?.values.toList() ?? [];
                      final unread = c.unreadCounts[r.id] ?? 0;
                      final avColor = dmAcc != null
                          ? parseHexColor(dmAcc.color)
                          : const Color(0xFF2563EB);
                      final subText = acts.isNotEmpty
                          ? '@${acts.first.slug} · ${acts.first.detail.isNotEmpty ? acts.first.detail : "sedang mengetik..."}'
                          : (r.kind == 'dm'
                              ? 'DM Pribadi · Main DM'
                              : '${r.memberIds.length} anggota · maks ${r.maxHops} hop');

                      return Card(
                        elevation: 0,
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                        ),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          leading: CircleAvatar(
                            backgroundColor: avColor,
                            foregroundColor: Colors.white,
                            child: Text(
                              dmAcc != null
                                  ? dmAcc.displayName.substring(0, dmAcc.displayName.length >= 2 ? 2 : 1).toUpperCase()
                                  : '#',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                          title: Row(
                            children: [
                              if (r.isPinned)
                                const Padding(
                                  padding: EdgeInsets.only(right: 4),
                                  child: Icon(Icons.push_pin_rounded, size: 14, color: Color(0xFFD97706)),
                                ),
                              Expanded(
                                child: Text(
                                  r.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (r.folder.trim().isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(r.folder.trim(), style: const TextStyle(fontSize: 10.5)),
                                ),
                            ],
                          ),
                          subtitle: Text(
                            subText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.2,
                              color: acts.isNotEmpty ? const Color(0xFF2563EB) : null,
                              fontWeight: acts.isNotEmpty ? FontWeight.w600 : FontWeight.normal,
                            ),
                          ),
                          trailing: unread > 0
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF2563EB),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                  child: Text(
                                    '$unread',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                )
                              : const Icon(Icons.chevron_right_rounded, size: 20),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ChatRoomScreen(client: c, room: r),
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

  Widget _buildAccountsTab(BuildContext context) {
    final c = widget.client;
    final allTags = c.accounts.expand((a) => a.tags).toSet().toList()..sort();
    final filtered = c.accounts.where((a) {
      if (_accTagFilter == 'all') return true;
      return a.tags.contains(_accTagFilter);
    }).toList();

    return Column(
      children: [
        if (allTags.isNotEmpty)
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                ChoiceChip(
                  label: Text('Semua (${c.accounts.length})'),
                  selected: _accTagFilter == 'all',
                  onSelected: (_) => setState(() => _accTagFilter = 'all'),
                ),
                const SizedBox(width: 6),
                ...allTags.map((t) => Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(t),
                        selected: _accTagFilter == t,
                        onSelected: (_) => setState(() => _accTagFilter = t),
                      ),
                    )),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
              itemCount: filtered.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final a = filtered[i];
                final pct = a.quotaPct;
                final barColor = pct == null
                    ? Colors.grey
                    : (pct < 15
                        ? const Color(0xFFDC2626)
                        : (pct < 35 ? const Color(0xFFD97706) : const Color(0xFF2563EB)));
                return Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(13),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: parseHexColor(a.color),
                              foregroundColor: Colors.white,
                              child: Text(
                                a.displayName.substring(0, a.displayName.length >= 2 ? 2 : 1).toUpperCase(),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(a.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text('@${a.slug} · ${a.status}', style: Theme.of(context).textTheme.bodySmall),
                                ],
                              ),
                            ),
                            FilledButton.tonal(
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
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                minimumSize: const Size(0, 34),
                              ),
                              child: const Text('Chat DM', style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                        if (a.tags.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 5,
                            runSpacing: 4,
                            children: a.tags
                                .map((t) => Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF7C3AED).withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        t,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF7C3AED),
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
                            color: barColor,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                pct != null ? 'Kuota mingguan: $pct%' : 'Belum dicek',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Mengecek kuota @${a.slug}...')),
                                );
                                await c.refreshAccountQuota(a.id);
                              },
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              child: const Text('Cek Kuota'),
                            ),
                          ],
                        ),
                        if (a.extraQuotaText.isNotEmpty)
                          Text(
                            'Token Tambahan: ${a.extraQuotaText}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF059669),
                            ),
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

  Widget _buildVaultTab(BuildContext context) {
    final c = widget.client;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: SegmentedButton<int>(
            segments: [
              ButtonSegment(value: 0, label: Text('Skill/SOP (${c.vaultItems.length})')),
              ButtonSegment(value: 1, label: Text('Drive (${c.mediaAssets.length})')),
              ButtonSegment(value: 2, label: Text('Favorit (${c.bookmarks.length})')),
            ],
            selected: {_vaultSubTab},
            onSelectionChanged: (s) => setState(() => _vaultSubTab = s.first),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: c.refreshAll,
            child: _vaultSubTab == 0
                ? ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: c.vaultItems.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final v = c.vaultItems[i];
                      return Card(
                        elevation: 0,
                        margin: EdgeInsets.zero,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                        ),
                        child: ListTile(
                          title: Text(v.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            v.category == 'secret' ? 'Terenkripsi AES-256-GCM' : v.content,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Chip(
                            label: Text(v.category.toUpperCase(), style: const TextStyle(fontSize: 10)),
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      );
                    },
                  )
                : (_vaultSubTab == 1
                    ? (c.mediaAssets.isEmpty
                        ? const Center(child: Text('Belum ada media di Galeri Drive.'))
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: c.mediaAssets.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final m = c.mediaAssets[i];
                              return Card(
                                elevation: 0,
                                margin: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                  side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                                ),
                                child: ListTile(
                                  leading: Icon(
                                    m.mediaType == 'image'
                                        ? Icons.image_outlined
                                        : Icons.videocam_outlined,
                                  ),
                                  title: Text(m.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  subtitle: Text('${m.status}${m.driveWebUrl != null ? " · Tersinkron Drive" : ""}'),
                                  trailing: m.driveWebUrl != null
                                      ? IconButton(
                                          icon: const Icon(Icons.copy_rounded, size: 18),
                                          tooltip: 'Salin Link Drive',
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(text: m.driveWebUrl!));
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              const SnackBar(content: Text('Link Google Drive disalin')),
                                            );
                                          },
                                        )
                                      : null,
                                ),
                              );
                            },
                          ))
                    : (c.bookmarks.isEmpty
                        ? const Center(child: Text('Belum ada pesan favorit.'))
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: c.bookmarks.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final b = c.bookmarks[i];
                              return Card(
                                elevation: 0,
                                margin: EdgeInsets.zero,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                  side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            '${b.senderName} · ${b.roomTitle}',
                                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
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
                                ),
                              );
                            },
                          ))),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsTab(BuildContext context) {
    final c = widget.client;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline_rounded),
                title: Text('${c.ownerName} · ${c.ownerRole}', style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(c.baseUrl),
              ),
              const Divider(height: 1),
              SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Mode Gelap'),
                value: c.isDark,
                onChanged: (_) => c.toggleTheme(),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.cloud_done_outlined),
                title: const Text('Tes Konektor Google Drive'),
                trailing: const Icon(Icons.play_arrow_rounded),
                onTap: () async {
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
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: c.logout,
          icon: const Icon(Icons.logout_rounded, color: Color(0xFFDC2626)),
          label: const Text('Putuskan & Keluar', style: TextStyle(color: Color(0xFFDC2626))),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(46),
            side: const BorderSide(color: Color(0xFFDC2626)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }
}
