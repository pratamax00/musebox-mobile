class AccountItem {
  final String id;
  final String slug;
  final String displayName;
  final String providerType;
  final String rolePrompt;
  final String color;
  final List<String> tags;
  final bool isEnabled;
  final String status;
  final int? quotaRemaining;
  final int? quotaLimit;
  final String quotaUnit;
  final String? lastError;

  AccountItem({
    required this.id,
    required this.slug,
    required this.displayName,
    required this.providerType,
    required this.rolePrompt,
    required this.color,
    required this.tags,
    required this.isEnabled,
    required this.status,
    required this.quotaRemaining,
    required this.quotaLimit,
    required this.quotaUnit,
    required this.lastError,
  });

  int? get quotaPct {
    if (quotaRemaining == null || quotaLimit == null || quotaLimit! <= 0) {
      return null;
    }
    return ((quotaRemaining! * 100) / quotaLimit!).round().clamp(0, 100);
  }

  String get extraQuotaText {
    final idx = quotaUnit.indexOf('Extra:');
    if (idx < 0) return '';
    return quotaUnit.substring(idx + 6).trim();
  }

  factory AccountItem.fromJson(Map<String, dynamic> j) => AccountItem(
        id: j['id']?.toString() ?? '',
        slug: j['slug']?.toString() ?? '',
        displayName: j['display_name']?.toString() ?? '',
        providerType: j['provider_type']?.toString() ?? 'muse',
        rolePrompt: j['role_prompt']?.toString() ?? '',
        color: j['color']?.toString() ?? '#2563eb',
        tags: (j['tags'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        isEnabled: j['is_enabled'] == true,
        status: j['status']?.toString() ?? 'idle',
        quotaRemaining: (j['quota_remaining'] as num?)?.toInt(),
        quotaLimit: (j['quota_limit'] as num?)?.toInt(),
        quotaUnit: j['quota_unit']?.toString() ?? '',
        lastError: j['last_error']?.toString(),
      );
}

class RoomItem {
  final String id;
  final String kind;
  final String title;
  final int maxHops;
  final String folder;
  final bool isPinned;
  final String description;
  final List<String> memberIds;
  final String? leadAccountId;
  final DateTime? updatedAt;

  RoomItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.maxHops,
    required this.folder,
    required this.isPinned,
    required this.description,
    required this.memberIds,
    required this.leadAccountId,
    required this.updatedAt,
  });

  factory RoomItem.fromJson(Map<String, dynamic> j) => RoomItem(
        id: j['id']?.toString() ?? '',
        kind: j['kind']?.toString() ?? 'room',
        title: j['title']?.toString() ?? '',
        maxHops: (j['max_hops'] as num?)?.toInt() ?? 6,
        folder: j['folder']?.toString() ?? '',
        isPinned: j['is_pinned'] == true,
        description: j['description']?.toString() ?? '',
        memberIds: (j['member_ids'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        leadAccountId: j['lead_account_id']?.toString(),
        updatedAt: DateTime.tryParse(j['updated_at']?.toString() ?? ''),
      );
}

class MessageItem {
  final String id;
  final String roomId;
  final String senderType;
  final String? senderAccountId;
  final String content;
  final int hopIndex;
  final DateTime createdAt;
  final String createdAtRaw;

  MessageItem({
    required this.id,
    required this.roomId,
    required this.senderType,
    required this.senderAccountId,
    required this.content,
    required this.hopIndex,
    required this.createdAt,
    required this.createdAtRaw,
  });

  factory MessageItem.fromJson(Map<String, dynamic> j) {
    final raw = j['created_at']?.toString() ?? '';
    return MessageItem(
      id: j['id']?.toString() ?? '',
      roomId: j['room_id']?.toString() ?? '',
      senderType: j['sender_type']?.toString() ?? 'human',
      senderAccountId: j['sender_account_id']?.toString(),
      content: j['content']?.toString() ?? '',
      hopIndex: (j['hop_index'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(raw)?.toLocal() ?? DateTime.now(),
      createdAtRaw: raw,
    );
  }
}

class AgentActivity {
  final String roomId;
  final String accountId;
  final String slug;
  final String displayName;
  final String color;
  final String state;
  final String detail;

  AgentActivity({
    required this.roomId,
    required this.accountId,
    required this.slug,
    required this.displayName,
    required this.color,
    required this.state,
    required this.detail,
  });

  factory AgentActivity.fromJson(Map<String, dynamic> j) => AgentActivity(
        roomId: j['room_id']?.toString() ?? '',
        accountId: j['account_id']?.toString() ?? '',
        slug: j['slug']?.toString() ?? '',
        displayName: j['display_name']?.toString() ?? '',
        color: j['color']?.toString() ?? '#2563eb',
        state: j['state']?.toString() ?? 'typing',
        detail: j['detail']?.toString() ?? '',
      );
}

class VaultItem {
  final String id;
  final String title;
  final String category;
  final String? scopeRoomId;
  final List<String> targetTags;
  final String content;
  final bool isPinned;

  VaultItem({
    required this.id,
    required this.title,
    required this.category,
    required this.scopeRoomId,
    required this.targetTags,
    required this.content,
    required this.isPinned,
  });

  factory VaultItem.fromJson(Map<String, dynamic> j) => VaultItem(
        id: j['id']?.toString() ?? '',
        title: j['title']?.toString() ?? '',
        category: j['category']?.toString() ?? 'context',
        scopeRoomId: j['scope_room_id']?.toString(),
        targetTags: (j['target_tags'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        content: j['content']?.toString() ?? '',
        isPinned: j['is_pinned'] == true,
      );
}

class MediaAssetItem {
  final String id;
  final String title;
  final String prompt;
  final String mediaType;
  final String status;
  final String? accountSlug;
  final String? driveWebUrl;
  final bool hasThumb;

  MediaAssetItem({
    required this.id,
    required this.title,
    required this.prompt,
    required this.mediaType,
    required this.status,
    required this.accountSlug,
    required this.driveWebUrl,
    required this.hasThumb,
  });

  factory MediaAssetItem.fromJson(Map<String, dynamic> j) => MediaAssetItem(
        id: j['id']?.toString() ?? '',
        title: j['title']?.toString() ?? '',
        prompt: j['prompt']?.toString() ?? '',
        mediaType: j['media_type']?.toString() ?? 'video',
        status: j['status']?.toString() ?? 'uploading',
        accountSlug: j['account_slug']?.toString(),
        driveWebUrl: j['drive_web_url']?.toString(),
        hasThumb: j['has_thumb'] == true,
      );
}

class BookmarkItem {
  final String messageId;
  final String roomId;
  final String roomTitle;
  final String senderName;
  final String? senderSlug;
  final String content;

  BookmarkItem({
    required this.messageId,
    required this.roomId,
    required this.roomTitle,
    required this.senderName,
    required this.senderSlug,
    required this.content,
  });

  factory BookmarkItem.fromJson(Map<String, dynamic> j) => BookmarkItem(
        messageId: j['message_id']?.toString() ?? '',
        roomId: j['room_id']?.toString() ?? '',
        roomTitle: j['room_title']?.toString() ?? '',
        senderName: j['sender_name']?.toString() ?? 'Agent',
        senderSlug: j['sender_slug']?.toString(),
        content: j['content']?.toString() ?? '',
      );
}
