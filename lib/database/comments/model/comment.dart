import 'package:anymex/database/comments/model/discord_badge.dart';

class Comment {
  String id;
  int contentId;
  String userId;
  String username;
  String? avatarUrl;
  String commentText;
  int likes;
  int userVote;
  int dislikes;
  String tag;
  String createdAt;
  String updatedAt;
  bool deleted;
  
  // Commentum v2 additional fields
  bool? pinned;
  bool? locked;
  bool? edited;
  int? editCount;
  String? editHistory;
  bool? reported;
  int? reportCount;
  String? reportStatus;
  bool? userBanned;
  String? userMutedUntil;
  bool? userShadowBanned;
  int? userWarnings;
  String? moderatedBy;
  String? moderationReason;
  String? moderationAction;
  bool? moderated;
  String? userRole;
  String? userTier;
  int? userPoints;
  int? parentId;
  String? avatarDecoration;
  String? bannerUrl;
  String? bannerTheme;
  String? nameplateTheme;
  String? profileEffectUrl;
  String? originalLanguage;
  String? languageName;
  String? translatedContent;
  Map<String, String>? mediaIds;
  List<String>? labels;
  Map<String, dynamic>? linkedAccounts;
  List<DiscordBadge>? badges;
  List<Comment>? replies;

  String? get linkedAnilistUsername =>
      linkedAccounts?['anilist']?['username']?.toString();
  String? get linkedAnilistId =>
      linkedAccounts?['anilist']?['tracker_user_id']?.toString() ??
      linkedAccounts?['anilist']?['user_id']?.toString();
  String? get linkedMalUsername =>
      linkedAccounts?['mal']?['username']?.toString();
  String? get linkedMalId =>
      linkedAccounts?['mal']?['tracker_user_id']?.toString() ??
      linkedAccounts?['mal']?['user_id']?.toString();
  String? get linkedSimklUsername =>
      linkedAccounts?['simkl']?['username']?.toString();
  String? get linkedSimklId =>
      linkedAccounts?['simkl']?['tracker_user_id']?.toString() ??
      linkedAccounts?['simkl']?['user_id']?.toString();
  bool get hasLinkedAccounts => linkedAnilistUsername != null || linkedMalUsername != null || linkedSimklUsername != null;
  bool hasSecondaryLinkedAccounts([String exclude = 'anilist']) {
    final norm = exclude.toLowerCase();
    final hasAl = (norm != 'anilist') && linkedAnilistUsername != null && linkedAnilistUsername!.isNotEmpty;
    final hasMal = (norm != 'mal' && norm != 'myanimelist') && linkedMalUsername != null && linkedMalUsername!.isNotEmpty;
    final hasSimkl = (norm != 'simkl') && linkedSimklUsername != null && linkedSimklUsername!.isNotEmpty;
    return hasAl || hasMal || hasSimkl;
  }

  Comment({
    required this.id,
    required this.userVote,
    required this.contentId,
    required this.userId,
    required this.username,
    required this.tag,
    required this.avatarUrl,
    required this.commentText,
    required this.likes,
    required this.dislikes,
    required this.createdAt,
    required this.updatedAt,
    required this.deleted,
    this.pinned,
    this.locked,
    this.edited,
    this.editCount,
    this.editHistory,
    this.reported,
    this.reportCount,
    this.reportStatus,
    this.userBanned,
    this.userMutedUntil,
    this.userShadowBanned,
    this.userWarnings,
    this.moderatedBy,
    this.moderationReason,
    this.moderationAction,
    this.moderated,
    this.userRole,
    this.userTier,
    this.userPoints,
    this.parentId,
    this.avatarDecoration,
    this.bannerUrl,
    this.bannerTheme,
    this.nameplateTheme,
    this.profileEffectUrl,
    this.originalLanguage,
    this.languageName,
    this.translatedContent,
    this.mediaIds,
    this.labels,
    this.linkedAccounts,
    this.badges,
    this.replies,
  });

  static bool? _parseBoolFlag(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().toLowerCase().trim();
    if (s == '1' || s == 'true') return true;
    if (s == '0' || s == 'false') return false;
    return null;
  }

  factory Comment.fromMap(Map m) {
    final author = m['author'] is Map ? Map<String, dynamic>.from(m['author']) : null;
    final customs = author?['customizations'] is Map
        ? Map<String, dynamic>.from(author!['customizations'])
        : null;
    final linked = m['linked_accounts'] is Map
        ? Map<String, dynamic>.from(m['linked_accounts'])
        : (author?['linked_accounts'] is Map
            ? Map<String, dynamic>.from(author!['linked_accounts'])
            : null);

    String? resolveRole() {
      if (m['user_role'] != null) return m['user_role'].toString();
      if (author != null) {
        if (author['is_owner'] == 1 || author['is_owner'] == true) return 'owner';
        if (author['is_app_owner'] == 1 || author['is_app_owner'] == true) return 'app_owner';
        if (author['is_super_admin'] == 1 || author['is_super_admin'] == true) return 'super_admin';
        if (author['is_admin'] == 1 || author['is_admin'] == true) return 'admin';
        if (author['is_mod'] == 1 || author['is_mod'] == true) return 'moderator';
        return 'user';
      }
      return null;
    }

    final resolvedRole = resolveRole();
    final rawBadges = m['badges'] ?? author?['badges'];
    final labelsList = m['labels'] is List
        ? (m['labels'] as List).map((e) => e.toString()).toList()
        : null;
    final mediaIdsMap = m['media_ids'] is Map
        ? Map<String, dynamic>.from(m['media_ids'])
            .map((k, v) => MapEntry(k.toString(), v.toString()))
        : null;

    return Comment(
      id: m['id'].toString(),
      contentId: int.tryParse(m['media_id']?.toString() ?? '') ??
          int.tryParse(mediaIdsMap?['anilist'] ?? '') ??
          int.tryParse(mediaIdsMap?['mal'] ?? '') ??
          0,
      tag: m['tag']?.toString() ??
          (labelsList != null && labelsList.isNotEmpty ? labelsList.first : '0'),
      userId: (m['user_id'] ?? author?['id'] ?? '').toString(),
      username: (m['username'] ?? author?['username'] ?? '').toString(),
      avatarUrl: (m['avatar_url'] ?? m['user_avatar'] ?? author?['avatar_url'])?.toString(),
      commentText: (m['comment'] ?? m['content'] ?? '').toString(),
      likes: (m['likes_count'] ?? m['upvotes'] ?? 0) is int
          ? (m['likes_count'] ?? m['upvotes'] ?? 0) as int
          : int.tryParse((m['likes_count'] ?? m['upvotes'] ?? 0).toString()) ?? 0,
      dislikes: (m['dislikes_count'] ?? m['downvotes'] ?? 0) is int
          ? (m['dislikes_count'] ?? m['downvotes'] ?? 0) as int
          : int.tryParse((m['dislikes_count'] ?? m['downvotes'] ?? 0).toString()) ?? 0,
      createdAt: (m['created_at'] ?? '').toString(),
      updatedAt: (m['updated_at'] ?? m['created_at'] ?? '').toString(),
      deleted: _parseBoolFlag(m['deleted']) ?? false,
      userVote: m['my_vote'] is int
          ? m['my_vote'] as int
          : int.tryParse(m['my_vote']?.toString() ?? '0') ?? 0,
      pinned: _parseBoolFlag(m['pinned']),
      locked: _parseBoolFlag(m['locked']),
      edited: _parseBoolFlag(m['edited']),
      editCount: m['edit_count'] is int
          ? m['edit_count'] as int
          : int.tryParse(m['edit_count']?.toString() ?? ''),
      editHistory: m['edit_history']?.toString(),
      reported: _parseBoolFlag(m['reported']),
      reportCount: m['report_count'] is int ? m['report_count'] as int : null,
      reportStatus: m['report_status']?.toString(),
      userBanned: _parseBoolFlag(m['user_banned']),
      userMutedUntil: m['user_muted_until']?.toString(),
      userShadowBanned: _parseBoolFlag(m['user_shadow_banned']),
      userWarnings: m['user_warnings'] is int ? m['user_warnings'] as int : null,
      moderatedBy: m['moderated_by']?.toString(),
      moderationReason: m['moderation_reason']?.toString(),
      moderationAction: m['moderation_action']?.toString(),
      moderated: _parseBoolFlag(m['moderated']) ??
          (m['moderation_action'] != null &&
              m['moderation_action'].toString().isNotEmpty),
      userRole: resolvedRole,
      userTier: m['user_tier']?.toString(),
      userPoints: m['user_points'] is int ? m['user_points'] as int : null,
      parentId: m['parent_id'] is int
          ? m['parent_id'] as int
          : int.tryParse(m['parent_id']?.toString() ?? ''),
      avatarDecoration:
          (m['avatar_decoration'] ?? customs?['avatar_decoration'])?.toString(),
      bannerUrl: (m['banner_url'] ?? author?['banner_url'])?.toString(),
      bannerTheme: (m['banner_theme'] ?? customs?['banner_theme'])?.toString(),
      nameplateTheme:
          (m['nameplate_theme'] ?? customs?['nameplate_theme'])?.toString(),
      profileEffectUrl:
          (m['profile_effect_url'] ?? customs?['profile_effect_url'])?.toString(),
      originalLanguage: m['original_language']?.toString(),
      languageName: m['language_name']?.toString(),
      translatedContent: m['translated_content']?.toString(),
      mediaIds: mediaIdsMap,
      labels: labelsList,
      linkedAccounts: linked,
      badges: (rawBadges is List && rawBadges.whereType<Map>().isNotEmpty)
          ? rawBadges
              .whereType<Map>()
              .map((b) => DiscordBadge.fromMap(b))
              .toList()
          : (resolvedRole != null &&
                  resolvedRole != 'user' &&
                  DiscordBadge.getRoleBadge(resolvedRole) != null
              ? [DiscordBadge.getRoleBadge(resolvedRole)!]
              : null),
      replies: m['replies'] is List
          ? (m['replies'] as List)
              .whereType<Map>()
              .map((reply) => Comment.fromMap(reply))
              .toList()
          : null,
    );
  }

  Comment copyWith({
    String? id,
    int? contentId,
    String? userId,
    String? username,
    String? avatarUrl,
    String? commentText,
    int? likes,
    int? userVote,
    int? dislikes,
    String? tag,
    String? createdAt,
    String? updatedAt,
    bool? deleted,
    bool? pinned,
    bool? locked,
    bool? edited,
    int? editCount,
    String? editHistory,
    bool? reported,
    int? reportCount,
    String? reportStatus,
    bool? userBanned,
    String? userMutedUntil,
    bool? userShadowBanned,
    int? userWarnings,
    String? moderatedBy,
    String? moderationReason,
    String? moderationAction,
    bool? moderated,
    String? userRole,
    String? userTier,
    int? userPoints,
    int? parentId,
    String? avatarDecoration,
    String? bannerUrl,
    String? bannerTheme,
    String? nameplateTheme,
    String? profileEffectUrl,
    String? originalLanguage,
    String? languageName,
    String? translatedContent,
    Map<String, String>? mediaIds,
    List<String>? labels,
    Map<String, dynamic>? linkedAccounts,
    List<DiscordBadge>? badges,
    List<Comment>? replies,
  }) {
    return Comment(
      id: id ?? this.id,
      contentId: contentId ?? this.contentId,
      userId: userId ?? this.userId,
      username: username ?? this.username,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      commentText: commentText ?? this.commentText,
      likes: likes ?? this.likes,
      userVote: userVote ?? this.userVote,
      dislikes: dislikes ?? this.dislikes,
      tag: tag ?? this.tag,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deleted: deleted ?? this.deleted,
      pinned: pinned ?? this.pinned,
      locked: locked ?? this.locked,
      edited: edited ?? this.edited,
      editCount: editCount ?? this.editCount,
      editHistory: editHistory ?? this.editHistory,
      reported: reported ?? this.reported,
      reportCount: reportCount ?? this.reportCount,
      reportStatus: reportStatus ?? this.reportStatus,
      userBanned: userBanned ?? this.userBanned,
      userMutedUntil: userMutedUntil ?? this.userMutedUntil,
      userShadowBanned: userShadowBanned ?? this.userShadowBanned,
      userWarnings: userWarnings ?? this.userWarnings,
      moderatedBy: moderatedBy ?? this.moderatedBy,
      moderationReason: moderationReason ?? this.moderationReason,
      moderationAction: moderationAction ?? this.moderationAction,
      moderated: moderated ?? this.moderated,
      userRole: userRole ?? this.userRole,
      userTier: userTier ?? this.userTier,
      userPoints: userPoints ?? this.userPoints,
      parentId: parentId ?? this.parentId,
      avatarDecoration: avatarDecoration ?? this.avatarDecoration,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      bannerTheme: bannerTheme ?? this.bannerTheme,
      nameplateTheme: nameplateTheme ?? this.nameplateTheme,
      profileEffectUrl: profileEffectUrl ?? this.profileEffectUrl,
      originalLanguage: originalLanguage ?? this.originalLanguage,
      languageName: languageName ?? this.languageName,
      translatedContent: translatedContent ?? this.translatedContent,
      mediaIds: mediaIds ?? this.mediaIds,
      labels: labels ?? this.labels,
      linkedAccounts: linkedAccounts ?? this.linkedAccounts,
      badges: badges ?? this.badges,
      replies: replies ?? this.replies,
    );
  }
}
