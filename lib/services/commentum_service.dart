import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymex/controllers/discord/discord_rpc.dart';
import 'package:anymex/controllers/service_handler/service_handler.dart';
import 'package:anymex/database/comments/model/comment.dart';
import 'package:anymex/database/comments/model/discord_badge.dart';
import 'package:anymex/database/comments/model/leaderboard_entry.dart';
import 'package:anymex/database/comments/model/user_customization.dart';
import 'package:anymex/database/comments/model/user_points.dart';
import 'package:anymex/database/data_keys/keys.dart';
import 'package:anymex/models/Anilist/anilist_profile.dart';
import 'package:anymex/models/Media/media.dart';
import 'package:anymex_extension_runtime_bridge/Models/Source.dart' show ItemType;
import 'package:anymex/models/notification/announcement.dart';
import 'package:anymex/utils/logger.dart';
import 'package:anymex/utils/notification.dart';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class CommentsPageResult {
  final List<Comment> comments;
  final int total;
  final int totalPages;
  final int page;
  final int limit;

  const CommentsPageResult({
    required this.comments,
    required this.total,
    required this.totalPages,
    required this.page,
    required this.limit,
  });

  bool get hasMore => page < totalPages;

  factory CommentsPageResult.empty({int page = 1, int limit = 50}) =>
      CommentsPageResult(
        comments: const [],
        total: 0,
        totalPages: 0,
        page: page,
        limit: limit,
      );
}

class CommentumService extends GetxController {
  // ---------------------------------------------------------------------------
  // Base URL, Headers & Session State
  // ---------------------------------------------------------------------------

  // Temporary hardcoded v3 endpoint & client token while testing (will switch back to .env later).
  static const String _hardcodedBaseUrl = 'https://commentum.duckdns.org';
  static const String _hardcodedApiToken =
      'cmt_75f2640ae8d2870a0e77074ccb6cb318b5e736a7552a1fb4';

  String get _baseUrl => _hardcodedBaseUrl;

  String get baseUrl => _baseUrl;

  String get _apiToken => _hardcodedApiToken;

  Uri _v1Uri(String path, [Map<String, String>? query]) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$_baseUrl/v1$cleanPath');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  final RxString currentUserRole = 'user'.obs;
  final RxInt unreadNotificationCount = 0.obs;

  // Local render preferences (user-controlled, persisted via Isar KvHelper)
  final RxBool renderAvatarDecorations = true.obs;
  final RxBool renderNameplates = true.obs;
  final RxBool renderProfileEffects = true.obs;
  final RxBool renderBanners = true.obs;

  final RxString currentUserDecoration = ''.obs;
  final RxString currentUserBanner = ''.obs;
  final RxString currentUserBannerTheme = ''.obs;
  final RxString currentUserNameplateTheme = ''.obs;
  final RxString currentUserProfileEffect = ''.obs;
  final RxList<String> unlockedCustomizations = <String>[].obs;
  final RxList<String> watchlistCustomizations = <String>[].obs;
  final Rxn<UserPoints> currentUserPoints = Rxn<UserPoints>();
  final Rx<Map<String, dynamic>> currentUserLinkedAccounts =
      Rx<Map<String, dynamic>>({});
  final Rxn<Map<String, dynamic>> currentUserDiscord =
      Rxn<Map<String, dynamic>>();
  final RxString currentUserPrimaryTracker = ''.obs;

  final RxString preferredTranslateLanguage = 'en'.obs;

  final Set<String> _registeredClientTypes = {};
  final Map<String, Map<String, dynamic>> _publicProfileCache = {};

  // Cached catalog lists (previously separated into CustomizationRepository)
  List<AvatarDecorationItem>? _cachedDecorations;
  List<CustomizationItem>? _cachedNameplates;
  List<CustomizationItem>? _cachedEffects;
  List<AnimeBannerItem>? _cachedBanners;
  Map<String, List<AnimeBannerItem>>? _categorizedBanners;

  String? _accessToken;
  String? _refreshToken;
  String? _unifiedUserId;
  Future<bool>? _inFlightAuth;

  Profile? get currentUser => serviceHandler.profileData.value;
  String? get currentTrackerUserId => currentUser?.id?.toString();
  String? get currentUserId =>
      (_unifiedUserId != null && _unifiedUserId!.isNotEmpty)
          ? _unifiedUserId
          : currentTrackerUserId;
  String? get currentUsername => currentUser?.name;
  String? get currentUserAvatar => currentUser?.avatar;

  String get _trackerName {
    final raw = serviceHandler.serviceType.value.name.toLowerCase().trim();
    if (raw == 'myanimelist') return 'mal';
    if (raw == 'mal' || raw == 'simkl' || raw == 'anilist') return raw;
    return 'anilist';
  }

  String get _clientType => _trackerName;
  String get activeTracker => _trackerName;
  String get clientType => _clientType;

  bool isCurrentUser(String? userId, {Map<String, dynamic>? linkedAccounts}) {
    final id = (userId ?? '').trim();
    if (id.isEmpty) return false;
    if (_unifiedUserId != null && _unifiedUserId!.isNotEmpty && id == _unifiedUserId) {
      return true;
    }
    if (currentTrackerUserId != null && id == currentTrackerUserId) {
      return true;
    }
    if (linkedAccounts != null) {
      final alId = linkedAccounts['anilist']?['tracker_user_id']?.toString();
      final malId = linkedAccounts['mal']?['tracker_user_id']?.toString();
      final simklId = linkedAccounts['simkl']?['tracker_user_id']?.toString();
      final activeTrackerId = currentTrackerUserId;
      if (activeTrackerId != null &&
          (alId == activeTrackerId ||
              malId == activeTrackerId ||
              simklId == activeTrackerId)) {
        return true;
      }
    }
    return false;
  }

  String _resolveMediaId(String rawMediaId) {
    if (rawMediaId.contains('*')) {
      final parts = rawMediaId.split('*');
      if (parts.length >= 2 && parts[0].trim().isNotEmpty) {
        return parts[0].trim();
      }
    }
    return rawMediaId.trim();
  }

  String? _resolveScope(Media? media, String rawMediaId) {
    if (media != null) {
      if (media.serviceType.isSimkl) {
        if (rawMediaId.contains('*')) {
          final tail = rawMediaId.split('*').last.toLowerCase();
          if (tail.contains('movie')) return 'movie';
          if (tail.contains('anime')) return 'anime';
          return 'tv';
        }
        return (media.mediaType == ItemType.manga) ? 'movie' : 'anime';
      }
      return (media.mediaType == ItemType.manga) ? 'manga' : 'anime';
    }
    return null;
  }

  Future<String?> get _authToken async {
    final service = serviceHandler.serviceType.value;
    if (service.isSimkl) {
      return AuthKeys.simklAuthToken.get<String?>();
    } else if (service.isMal) {
      return AuthKeys.malAuthToken.get<String?>();
    } else {
      return AuthKeys.authToken.get<String?>();
    }
  }

  String? getTokenForService(String serviceType) {
    final lower = serviceType.toLowerCase();
    if (lower == 'anilist') {
      return AuthKeys.authToken.get<String?>();
    } else if (lower == 'mal' || lower == 'myanimelist') {
      return AuthKeys.malAuthToken.get<String?>();
    } else if (lower == 'simkl') {
      return AuthKeys.simklAuthToken.get<String?>();
    }
    return null;
  }

  @override
  void onInit() {
    super.onInit();
    _loadLocalPrefs();
    ever(serviceHandler.serviceType, (_) async {
      await _bootstrapUserSession();
    });
    ever(serviceHandler.profileData, (_) async {
      await _bootstrapUserSession();
    });
    Future.delayed(const Duration(seconds: 1), () async {
      await _bootstrapUserSession();
    });
  }

  Future<void> _bootstrapUserSession() async {
    final ok = await ensureSession();
    if (ok) {
      await Future.wait([
        _tryRegisterFcm(),
        refreshUnreadCount(),
        fetchCurrentUserPoints(),
        syncDiscordFromAnymeX(),
      ]);
    } else {
      unreadNotificationCount.value = 0;
    }
  }

  void _loadLocalPrefs() {
    renderAvatarDecorations.value =
        CommentKeys.renderAvatarDecorations.get<bool>(true);
    renderNameplates.value = CommentKeys.renderNameplates.get<bool>(true);
    renderProfileEffects.value =
        CommentKeys.renderProfileEffects.get<bool>(true);
    renderBanners.value = CommentKeys.renderBanners.get<bool>(true);
    _accessToken = CommentKeys.commentumAccessToken.get<String?>();
    _refreshToken = CommentKeys.commentumRefreshToken.get<String?>();
    _unifiedUserId = CommentKeys.commentumUserId.get<String?>();
    preferredTranslateLanguage.value =
        CommentKeys.commentumPreferredLang.get<String>('en');
  }

  void saveRenderPref(CommentKeys key, bool value) {
    key.set(value);
    switch (key) {
      case CommentKeys.renderAvatarDecorations:
        renderAvatarDecorations.value = value;
        break;
      case CommentKeys.renderNameplates:
        renderNameplates.value = value;
        break;
      case CommentKeys.renderProfileEffects:
        renderProfileEffects.value = value;
        break;
      case CommentKeys.renderBanners:
        renderBanners.value = value;
        break;
      default:
        break;
    }
  }

  void setPreferredTranslateLanguage(String lang) {
    final norm = lang.trim().toLowerCase();
    if (norm.isEmpty) return;
    preferredTranslateLanguage.value = norm;
    CommentKeys.commentumPreferredLang.set(norm);
  }

  void _clearLocalSession() {
    _accessToken = null;
    _refreshToken = null;
    _unifiedUserId = null;
    currentUserRole.value = 'user';
    currentUserDecoration.value = '';
    currentUserBanner.value = '';
    currentUserBannerTheme.value = '';
    currentUserNameplateTheme.value = '';
    currentUserProfileEffect.value = '';
    unlockedCustomizations.clear();
    watchlistCustomizations.clear();
    currentUserPoints.value = null;
    currentUserLinkedAccounts.value = {};
    currentUserDiscord.value = null;
    currentUserPrimaryTracker.value = '';
    CommentKeys.commentumAccessToken.delete();
    CommentKeys.commentumRefreshToken.delete();
    CommentKeys.commentumUserId.delete();
  }

  void _applyUserProfilePayload(Map<String, dynamic> user) {
    final uid = user['id']?.toString();
    if (uid != null && uid.isNotEmpty) {
      _unifiedUserId = uid;
      CommentKeys.commentumUserId.set(uid);
    }

    String role = 'user';
    if (user['is_owner'] == 1 || user['is_owner'] == true) {
      role = 'owner';
    } else if (user['is_app_owner'] == 1 || user['is_app_owner'] == true) {
      role = 'app_owner';
    } else if (user['is_super_admin'] == 1 || user['is_super_admin'] == true) {
      role = 'super_admin';
    } else if (user['is_admin'] == 1 || user['is_admin'] == true) {
      role = 'admin';
    } else if (user['is_mod'] == 1 || user['is_mod'] == true) {
      role = 'moderator';
    }
    currentUserRole.value = role;

    final customs = user['customizations'] is Map
        ? Map<String, dynamic>.from(user['customizations'])
        : user;
    currentUserDecoration.value =
        customs['avatar_decoration']?.toString() ?? '';
    currentUserBannerTheme.value = customs['banner_theme']?.toString() ?? '';
    currentUserBanner.value =
        (customs['banner_theme'] ?? user['banner_url'] ?? '').toString();
    currentUserNameplateTheme.value =
        customs['nameplate_theme']?.toString() ?? '';
    currentUserProfileEffect.value =
        customs['profile_effect_url']?.toString() ?? '';

    if (user['unlocked_customizations'] is List) {
      unlockedCustomizations.assignAll(
        (user['unlocked_customizations'] as List).map((e) => e.toString()),
      );
    }
    if (user['watchlist_customizations'] is List) {
      watchlistCustomizations.assignAll(
        (user['watchlist_customizations'] as List).map((e) => e.toString()),
      );
    }
    if (user['linked_accounts'] is Map) {
      currentUserLinkedAccounts.value =
          Map<String, dynamic>.from(user['linked_accounts']);
    }
    if (user['discord'] is Map) {
      currentUserDiscord.value = Map<String, dynamic>.from(user['discord']);
    } else if (user.containsKey('discord') && user['discord'] == null) {
      currentUserDiscord.value = null;
    }
    if (user['primary_tracker'] != null) {
      currentUserPrimaryTracker.value = user['primary_tracker'].toString();
    }
  }

  Map<String, String> _buildHeaders({bool includeAuth = true}) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
    };
    final apiTok = _apiToken;
    if (apiTok.isNotEmpty) {
      headers['X-Api-Token'] = apiTok;
    }
    if (includeAuth && _accessToken != null && _accessToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_accessToken';
    }
    return headers;
  }

  Future<bool> login({bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _accessToken != null &&
        _accessToken!.isNotEmpty &&
        _unifiedUserId != null &&
        _unifiedUserId!.isNotEmpty) {
      return true;
    }
    if (_inFlightAuth != null) {
      return await _inFlightAuth!;
    }
    _inFlightAuth = _performLogin();
    try {
      return await _inFlightAuth!;
    } finally {
      _inFlightAuth = null;
    }
  }

  Future<bool> ensureSession() async {
    if (_accessToken != null && _accessToken!.isNotEmpty) {
      return true;
    }
    if (_refreshToken != null && _refreshToken!.isNotEmpty) {
      if (await _refreshSession()) return true;
    }
    return await login(forceRefresh: true);
  }

  Future<bool> _performLogin() async {
    try {
      final activeTracker = _trackerName;
      final activeTok = await _authToken;
      final alTok = AuthKeys.authToken.get<String?>();
      final malTok = AuthKeys.malAuthToken.get<String?>();
      final simklTok = AuthKeys.simklAuthToken.get<String?>();

      final tokens = <Map<String, String>>[];
      if (activeTok != null && activeTok.trim().isNotEmpty) {
        tokens.add({'tracker': activeTracker, 'access_token': activeTok.trim()});
      }
      if (activeTracker != 'anilist' && alTok != null && alTok.trim().isNotEmpty) {
        tokens.add({'tracker': 'anilist', 'access_token': alTok.trim()});
      }
      if (activeTracker != 'mal' && malTok != null && malTok.trim().isNotEmpty) {
        tokens.add({'tracker': 'mal', 'access_token': malTok.trim()});
      }
      if (activeTracker != 'simkl' &&
          simklTok != null &&
          simklTok.trim().isNotEmpty) {
        tokens.add({'tracker': 'simkl', 'access_token': simklTok.trim()});
      }

      if (tokens.isEmpty) {
        _clearLocalSession();
        return false;
      }

      final response = await http
          .post(
            _v1Uri('/auth/login'),
            headers: _buildHeaders(includeAuth: false),
            body: json.encode({'tokens': tokens}),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final jwt = data['access_token']?.toString() ?? '';
        final refresh = data['refresh_token']?.toString() ?? '';
        if (jwt.isNotEmpty) {
          _accessToken = jwt;
          CommentKeys.commentumAccessToken.set(jwt);
        }
        if (refresh.isNotEmpty) {
          _refreshToken = refresh;
          CommentKeys.commentumRefreshToken.set(refresh);
        }
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
        }
        return _accessToken != null && _accessToken!.isNotEmpty;
      }
      Logger.i('Commentum v3 login failed (${response.statusCode}): ${response.body}');
      return false;
    } catch (e) {
      Logger.i('Commentum v3 login error: $e');
      return false;
    }
  }

  Future<bool> _refreshSession() async {
    final rt = _refreshToken;
    if (rt == null || rt.isEmpty) return false;
    try {
      final response = await http
          .post(
            _v1Uri('/auth/refresh'),
            headers: _buildHeaders(includeAuth: false),
            body: json.encode({'refresh_token': rt}),
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final jwt = data['access_token']?.toString() ?? '';
        final newRt = data['refresh_token']?.toString() ?? '';
        if (jwt.isNotEmpty) {
          _accessToken = jwt;
          CommentKeys.commentumAccessToken.set(jwt);
        }
        if (newRt.isNotEmpty) {
          _refreshToken = newRt;
          CommentKeys.commentumRefreshToken.set(newRt);
        }
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
        }
        return _accessToken != null && _accessToken!.isNotEmpty;
      }
    } catch (e) {
      Logger.i('Commentum v3 refresh error: $e');
    }
    _refreshToken = null;
    CommentKeys.commentumRefreshToken.delete();
    return false;
  }

  Future<void> logout() async {
    try {
      if (_accessToken != null && _accessToken!.isNotEmpty) {
        await http
            .post(
              _v1Uri('/auth/logout'),
              headers: _buildHeaders(includeAuth: true),
            )
            .timeout(const Duration(seconds: 8));
      }
    } catch (_) {}
    _clearLocalSession();
  }

  bool get _hasAnyTrackerToken =>
      (AuthKeys.authToken.get<String?>()?.trim().isNotEmpty ?? false) ||
      (AuthKeys.malAuthToken.get<String?>()?.trim().isNotEmpty ?? false) ||
      (AuthKeys.simklAuthToken.get<String?>()?.trim().isNotEmpty ?? false);

  Future<void> onTrackerLogout() async {
    if (!_hasAnyTrackerToken) {
      await logout();
      return;
    }
    await login(forceRefresh: true);
  }

  Future<http.Response?> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool authRequired = false,
    bool optionalAuth = true,
    bool retryOn401 = true,
  }) async {
    if (authRequired) {
      final ok = await ensureSession();
      if (!ok) return null;
    } else if (optionalAuth && _accessToken == null && _hasAnyTrackerToken) {
      await ensureSession();
    }

    final uri = _v1Uri(path, query);
    final encodedBody = body == null ? null : json.encode(body);
    final headers = _buildHeaders(includeAuth: authRequired || optionalAuth);

    Future<http.Response> send() {
      switch (method.toUpperCase()) {
        case 'GET':
          return http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
        case 'POST':
          return http
              .post(uri, headers: headers, body: encodedBody)
              .timeout(const Duration(seconds: 15));
        case 'PATCH':
          return http
              .patch(uri, headers: headers, body: encodedBody)
              .timeout(const Duration(seconds: 15));
        case 'PUT':
          return http
              .put(uri, headers: headers, body: encodedBody)
              .timeout(const Duration(seconds: 15));
        case 'DELETE':
          return http
              .delete(uri, headers: headers, body: encodedBody)
              .timeout(const Duration(seconds: 15));
        default:
          throw UnsupportedError('HTTP method $method not supported');
      }
    }

    var res = await send();
    if (res.statusCode == 401 && retryOn401 && (authRequired || optionalAuth)) {
      _accessToken = null;
      final refreshed = await _refreshSession() || await login(forceRefresh: true);
      if (refreshed) {
        final retryHeaders = _buildHeaders(includeAuth: true);
        switch (method.toUpperCase()) {
          case 'GET':
            res = await http.get(uri, headers: retryHeaders).timeout(const Duration(seconds: 15));
            break;
          case 'POST':
            res = await http
                .post(uri, headers: retryHeaders, body: encodedBody)
                .timeout(const Duration(seconds: 15));
            break;
          case 'PATCH':
            res = await http
                .patch(uri, headers: retryHeaders, body: encodedBody)
                .timeout(const Duration(seconds: 15));
            break;
          case 'PUT':
            res = await http
                .put(uri, headers: retryHeaders, body: encodedBody)
                .timeout(const Duration(seconds: 15));
            break;
          case 'DELETE':
            res = await http
                .delete(uri, headers: retryHeaders, body: encodedBody)
                .timeout(const Duration(seconds: 15));
            break;
        }
      }
    }
    return res;
  }

  Future<Map<String, dynamic>?> fetchMe() async {
    try {
      final res = await _request('GET', '/auth/me', authRequired: true);
      if (res != null && res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        if (data['user'] is Map) {
          final user = Map<String, dynamic>.from(data['user']);
          _applyUserProfilePayload(user);
          return user;
        }
      }
    } catch (e) {
      Logger.i('Error in fetchMe: $e');
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Comments, Media Resolve, Translation, Replies & Votes
  // ---------------------------------------------------------------------------

  List<Comment> organizeComments(List<Comment> comments, {String sort = 'newest'}) {
    final Map<int, Comment> commentMap = {};
    final List<Comment> parentComments = [];

    for (final comment in comments) {
      final commentId = int.tryParse(comment.id) ?? 0;
      commentMap[commentId] = comment;
    }

    for (final comment in comments) {
      final parentId = comment.parentId;
      if (parentId == null || parentId == 0) {
        parentComments.add(comment);
      } else {
        final parent = commentMap[parentId];
        if (parent != null) {
          parent.replies ??= [];
          if (!parent.replies!.any((r) => r.id == comment.id)) {
            parent.replies!.add(comment);
          }
        } else {
          parentComments.add(comment);
        }
      }
    }

    switch (sort) {
      case 'oldest':
        parentComments.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        break;
      case 'top':
      case 'highest_rated':
        parentComments.sort((a, b) {
          final scoreA = a.likes - a.dislikes;
          final scoreB = b.likes - b.dislikes;
          if (scoreB != scoreA) return scoreB.compareTo(scoreA);
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'controversial':
        parentComments.sort((a, b) {
          final totalA = a.likes + a.dislikes;
          final totalB = b.likes + b.dislikes;
          if (totalB != totalA) return totalB.compareTo(totalA);
          return b.createdAt.compareTo(a.createdAt);
        });
        break;
      case 'newest':
      default:
        parentComments.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        break;
    }

    for (final parent in parentComments) {
      if (parent.replies != null && parent.replies!.isNotEmpty) {
        parent.replies!.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      }
    }

    final pinned = parentComments.where((c) => c.pinned == true).toList();
    final unpinned = parentComments.where((c) => c.pinned != true).toList();
    return [...pinned, ...unpinned];
  }

  Future<CommentsPageResult> fetchCommentsPage(
    String mediaId, {
    int page = 1,
    int limit = 50,
    String sort = 'newest',
    Media? media,
    String? label,
    int? tag,
  }) async {
    try {
      final cleanId = _resolveMediaId(mediaId);
      final scope = _resolveScope(media, mediaId);
      final apiSort = sort == 'top' ? 'highest_rated' : sort;
      final query = <String, String>{
        'page': page.toString(),
        'limit': limit.clamp(1, 100).toString(),
        'sort': apiSort,
        if (scope != null && scope.isNotEmpty) 'scope': scope,
        if (label != null && label.isNotEmpty) 'label': label,
        if (tag != null) 'tag': tag.toString(),
      };

      final response = await _request(
        'GET',
        '/media/$_trackerName/$cleanId/comments',
        query: query,
        optionalAuth: true,
      );

      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final commentsList = data['comments'] as List<dynamic>? ?? [];
        final pagination = data['pagination'] as Map<String, dynamic>? ?? {};

        final mapped = <Comment>[];
        for (final c in commentsList) {
          try {
            mapped.add(
                _mapCommentumToAnymeXComment(Map<String, dynamic>.from(c as Map)));
          } catch (e) {
            Logger.i('Skipping malformed comment: $e | $c');
          }
        }
        Logger.i(
            'Commentum comments: ${commentsList.length} received, ${mapped.length} parsed ($_trackerName/$cleanId scope=$scope)');
        final organized = organizeComments(mapped, sort: sort);

        final total = (pagination['total_roots'] as num?)?.toInt() ??
            (data['stats']?['total_roots'] as num?)?.toInt() ??
            organized.length;
        final totalPages = (pagination['total_pages'] as num?)?.toInt() ??
            (limit > 0 ? (total / limit).ceil() : 1);
        final currentPage = (pagination['page'] as num?)?.toInt() ?? page;

        return CommentsPageResult(
          comments: organized,
          total: total,
          totalPages: totalPages < 1 ? 1 : totalPages,
          page: currentPage,
          limit: limit,
        );
      } else {
        final body = response?.body ?? '';
        Logger.i(
            'Failed to fetch comments: ${response?.statusCode} ${uriDebug(_trackerName, cleanId, scope)} ${body.length > 300 ? body.substring(0, 300) : body}');
        return CommentsPageResult.empty(page: page, limit: limit);
      }
    } catch (e) {
      Logger.i('Error fetching comments: $e');
      return CommentsPageResult.empty(page: page, limit: limit);
    }
  }

  String uriDebug(String tracker, String id, String? scope) =>
      '/media/$tracker/$id/comments?scope=$scope';

  Future<List<Comment>> fetchComments(
    String mediaId, {
    int page = 1,
    int limit = 50,
    String sort = 'newest',
  }) async {
    final pageResult =
        await fetchCommentsPage(mediaId, page: page, limit: limit, sort: sort);
    return pageResult.comments;
  }

  Future<Comment?> createComment({
    required String mediaId,
    required Media media,
    required String tag,
    required String content,
    int? parentId,
  }) async {
    if (currentUserId == null) return null;
    try {
      final cleanId = _resolveMediaId(mediaId);
      final scope = _resolveScope(media, mediaId);
      final tagMatch = RegExp(r'\d+').firstMatch(tag);
      final int? parsedTag =
          tagMatch != null ? int.tryParse(tagMatch.group(0)!) : null;
      final labels = <String>[
        if (tag.trim().isNotEmpty) tag.trim(),
      ];

      final body = <String, dynamic>{
        'tracker': _trackerName,
        'media_id': cleanId,
        if (scope != null && scope.isNotEmpty) 'scope': scope,
        'content': content,
        if (parsedTag != null) 'tag': parsedTag,
        if (labels.isNotEmpty) 'labels': labels,
        if (parentId != null) 'parent_id': parentId,
      };

      final response = await _request(
        'POST',
        '/comments',
        body: body,
        authRequired: true,
      );

      if (response != null && response.statusCode == 201) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final commentData = data['comment'];
        if (commentData is Map) {
          return _mapCommentumToAnymeXComment(
              Map<String, dynamic>.from(commentData));
        }
      } else if (response != null) {
        Logger.i('Failed to create comment (${response.statusCode}): ${response.body}');
      }
      return null;
    } catch (e) {
      Logger.i('Error creating comment: $e');
      return null;
    }
  }

  Future<Comment?> editComment({
    required int commentId,
    required String content,
  }) async {
    if (currentUserId == null) return null;
    try {
      final response = await _request(
        'PATCH',
        '/comments/$commentId',
        body: {'content': content},
        authRequired: true,
      );

      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final commentData = data['comment'];
        if (commentData is Map) {
          return _mapCommentumToAnymeXComment(
              Map<String, dynamic>.from(commentData));
        }
      } else if (response != null) {
        Logger.i('Failed to edit comment (${response.statusCode}): ${response.body}');
      }
      return null;
    } catch (e) {
      Logger.i('Error editing comment: $e');
      return null;
    }
  }

  Future<bool> deleteComment({
    required int commentId,
    String? userId,
    String? reason,
  }) async {
    if (currentUserId == null) return false;
    try {
      final response = await _request(
        'DELETE',
        '/comments/$commentId',
        body: (reason != null && reason.trim().isNotEmpty)
            ? {'reason': reason.trim()}
            : null,
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error deleting comment: $e');
      return false;
    }
  }

  /// Human-readable reason for the last failed translate call (for the UI).
  String? lastTranslateError;

  Future<Map<String, dynamic>?> translateComment({
    required int commentId,
    String targetLanguage = 'en',
  }) async {
    lastTranslateError = null;
    if (currentUserId == null) {
      lastTranslateError = 'not logged in to Commentum';
      return null;
    }
    try {
      final lang = targetLanguage.trim().isEmpty
          ? 'en'
          : targetLanguage.trim().toLowerCase();
      final response = await _request(
        'POST',
        '/comments/$commentId/translate',
        body: {'target_language': lang},
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      final body = response?.body ?? '';
      lastTranslateError = response == null
          ? 'could not start a Commentum session (login failed)'
          : '${response.statusCode}: ${body.length > 120 ? body.substring(0, 120) : body}';
      Logger.i(
          'Failed to translate comment $commentId (${response?.statusCode}): ${response?.body}');
      return null;
    } catch (e) {
      lastTranslateError = e.toString();
      Logger.i('Error translating comment: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> voteComment({
    required int commentId,
    required String voteType,
  }) async {
    if (currentUserId == null) return null;
    try {
      final response = await _request(
        'PUT',
        '/comments/$commentId/vote',
        body: {'vote_type': voteType},
        authRequired: true,
      );

      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final myVote = data['my_vote'];
        String userVoteStr = 'none';
        if (myVote == 1) userVoteStr = 'upvote';
        if (myVote == -1) userVoteStr = 'downvote';
        return {
          'upvotes': data['upvotes'] ?? 0,
          'downvotes': data['downvotes'] ?? 0,
          'voteScore': data['vote_score'] ?? 0,
          'userVote': userVoteStr,
          'my_vote': myVote ?? 0,
        };
      }
      return null;
    } catch (e) {
      Logger.i('Error voting on comment: $e');
      return null;
    }
  }

  Future<bool> reportComment({
    required int commentId,
    required String reason,
    String? notes,
  }) async {
    if (currentUserId == null) return false;
    try {
      final response = await _request(
        'POST',
        '/comments/$commentId/report',
        body: {
          'reason': reason,
          if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        },
        authRequired: true,
      );
      return response != null &&
          (response.statusCode == 201 || response.statusCode == 200);
    } catch (e) {
      Logger.i('Error reporting comment: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Reports & Moderation
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> getReportsQueue({
    String status = 'pending',
  }) async {
    if (currentUserId == null) return [];
    try {
      final response = await _request(
        'GET',
        '/reports',
        query: {'status': status, 'limit': '50'},
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final raw = List<Map<String, dynamic>>.from(data['reports'] ?? []);
        return raw.map((r) => _normalizeReportItem(r)).toList();
      }
      return [];
    } catch (e) {
      Logger.i('Error getting reports queue: $e');
      return [];
    }
  }

  Map<String, dynamic> _normalizeReportItem(Map<String, dynamic> r) {
    return {
      ...r,
      'id': r['id'],
      'comment_id': r['comment_id'],
      'reporter_id': r['reporter_id']?.toString() ?? '',
      'reporter_username': r['reporter_username']?.toString() ?? '',
      'comment_deleted': r['comment_deleted'] == 1 || r['comment_deleted'] == true,
      'username': r['author_username'] ?? r['username'],
    };
  }

  Future<bool> resolveReport({
    required int commentId,
    String? reporterId,
    int? reportId,
    required String resolution,
    String? reviewNotes,
    bool deleteComment = false,
  }) async {
    if (currentUserId == null) return false;
    try {
      int? targetReportId = reportId;
      if (targetReportId == null) {
        final queue = await getReportsQueue(status: 'pending');
        for (final r in queue) {
          final cid = int.tryParse(r['comment_id']?.toString() ?? '');
          if (cid == commentId) {
            targetReportId = int.tryParse(r['id']?.toString() ?? '');
            if (targetReportId != null) break;
          }
        }
      }
      if (targetReportId == null) return false;

      final response = await _request(
        'POST',
        '/reports/$targetReportId/resolve',
        body: {
          'resolution': resolution,
          if (reviewNotes != null && reviewNotes.trim().isNotEmpty)
            'review_notes': reviewNotes.trim(),
          if (deleteComment) 'delete_comment': true,
        },
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error resolving report: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getModerationQueue() async {
    if (currentUserId == null) return [];
    try {
      final response = await _request(
        'GET',
        '/moderation/comments',
        query: {'limit': '50'},
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final raw = List<Map<String, dynamic>>.from(data['comments'] ?? []);
        return raw.map((c) {
          final author = c['author'] is Map
              ? Map<String, dynamic>.from(c['author'])
              : <String, dynamic>{};
          return {
            ...c,
            'username': author['username'] ?? c['username'],
            'user_avatar': author['avatar_url'] ?? c['user_avatar'],
            'deleted': c['deleted'] == 1 || c['deleted'] == true,
            'pinned': c['pinned'] == 1 || c['pinned'] == true,
            'locked': c['locked'] == 1 || c['locked'] == true,
          };
        }).toList();
      }
      return [];
    } catch (e) {
      Logger.i('Error getting moderation queue: $e');
      return [];
    }
  }

  Future<bool> moderateComment({
    required String action,
    required int commentId,
    required String reason,
  }) async {
    if (currentUserId == null) return false;
    try {
      http.Response? response;
      switch (action) {
        case 'pin_comment':
          response = await _request(
            'POST',
            '/comments/$commentId/pin',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'unpin_comment':
          response = await _request(
            'DELETE',
            '/comments/$commentId/pin',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'lock_thread':
          response = await _request(
            'POST',
            '/comments/$commentId/lock',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'unlock_thread':
          response = await _request(
            'DELETE',
            '/comments/$commentId/lock',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'delete_comment':
        case 'mod_delete':
          return await deleteComment(commentId: commentId, reason: reason);
        default:
          Logger.i('Unsupported moderation action: $action');
          return false;
      }
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error moderating comment: $e');
      return false;
    }
  }

  Future<bool> manageUser({
    required String action,
    required String targetUserId,
    required String reason,
    String? severity,
    int? duration,
    bool shadowBan = false,
    String? targetClientType,
    String? role,
  }) async {
    if (currentUserId == null) return false;
    try {
      http.Response? response;
      switch (action) {
        case 'warn_user':
        case 'warn':
          response = await _request(
            'POST',
            '/users/$targetUserId/warn',
            body: {
              'reason': reason,
              if (severity != null) 'severity': severity,
            },
            authRequired: true,
          );
          break;
        case 'unwarn_user':
        case 'unwarn':
          response = await _request(
            'POST',
            '/users/$targetUserId/unwarn',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'mute_user':
        case 'mute':
          response = await _request(
            'POST',
            '/users/$targetUserId/mute',
            body: {
              'reason': reason,
              if (duration != null) 'duration_hours': duration,
            },
            authRequired: true,
          );
          break;
        case 'unmute_user':
        case 'unmute':
          response = await _request(
            'DELETE',
            '/users/$targetUserId/mute',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'ban_user':
        case 'ban':
        case 'shadow_ban':
          response = await _request(
            'POST',
            '/users/$targetUserId/ban',
            body: {
              'reason': reason,
              if (duration != null) 'duration_hours': duration,
            },
            authRequired: true,
          );
          break;
        case 'unban_user':
        case 'unban':
          response = await _request(
            'DELETE',
            '/users/$targetUserId/ban',
            body: {'reason': reason},
            authRequired: true,
          );
          break;
        case 'change_role':
        case 'promote_user':
        case 'demote_user':
          response = await _request(
            'PATCH',
            '/users/$targetUserId/role',
            body: {
              'role': role ?? 'user',
              'reason': reason,
            },
            authRequired: true,
          );
          break;
        default:
          Logger.i('Unsupported manageUser action: $action');
          return false;
      }
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error managing user: $e');
      return false;
    }
  }

  Future<bool> moderateUser({
    required String action,
    required String targetUserId,
    required String reason,
    int? duration,
    bool shadowBan = false,
  }) =>
      manageUser(
        action: action,
        targetUserId: targetUserId,
        reason: reason,
        duration: duration,
        shadowBan: shadowBan,
      );

  Future<bool> promoteUser({
    required String targetUserId,
    required String newRole,
    required String reason,
  }) =>
      manageUser(
        action: 'change_role',
        targetUserId: targetUserId,
        role: newRole,
        reason: reason,
      );

  Future<bool> demoteUser({
    required String targetUserId,
    required String newRole,
    required String reason,
  }) =>
      manageUser(
        action: 'change_role',
        targetUserId: targetUserId,
        role: newRole,
        reason: reason,
      );

  // ---------------------------------------------------------------------------
  // Users, Profiles & Lookup
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _normalizeUserProfile(Map<String, dynamic> u) {
    final customs = u['customizations'] is Map
        ? Map<String, dynamic>.from(u['customizations'])
        : <String, dynamic>{};
    final restrictions = u['restrictions'] is Map
        ? Map<String, dynamic>.from(u['restrictions'])
        : <String, dynamic>{};

    String role = u['role']?.toString() ?? '';
    if (role.isEmpty) {
      if (u['is_owner'] == 1 || u['is_owner'] == true) {
        role = 'owner';
      } else if (u['is_app_owner'] == 1 || u['is_app_owner'] == true) {
        role = 'app_owner';
      } else if (u['is_super_admin'] == 1 || u['is_super_admin'] == true) {
        role = 'super_admin';
      } else if (u['is_admin'] == 1 || u['is_admin'] == true) {
        role = 'admin';
      } else if (u['is_mod'] == 1 || u['is_mod'] == true) {
        role = 'moderator';
      } else {
        role = 'user';
      }
    }

    final bannerTheme = customs['banner_theme'] ?? u['banner_theme'];
    final bannerUrl = (bannerTheme != null && bannerTheme.toString().isNotEmpty)
        ? bannerTheme
        : u['banner_url'];

    return {
      ...u,
      'user_id': u['id']?.toString() ?? u['user_id']?.toString() ?? '',
      'avatar': u['avatar_url'] ?? u['avatar'],
      'role': role,
      'avatar_decoration':
          customs['avatar_decoration'] ?? u['avatar_decoration'],
      'banner_theme': bannerTheme,
      'banner_url': bannerUrl,
      'nameplate_theme': customs['nameplate_theme'] ?? u['nameplate_theme'],
      'profile_effect_url':
          customs['profile_effect_url'] ?? u['profile_effect_url'],
      'banned': restrictions['banned'] == 1 ||
          restrictions['banned'] == true ||
          u['banned'] == true,
      'banned_until': restrictions['banned_until'] ?? u['banned_until'],
      'banned_reason': restrictions['banned_reason'] ?? u['banned_reason'],
      'muted': restrictions['muted'] == 1 ||
          restrictions['muted'] == true ||
          u['muted'] == true,
      'muted_until': restrictions['muted_until'] ?? u['muted_until'],
      'muted_reason': restrictions['muted_reason'] ?? u['muted_reason'],
      'warnings': restrictions['warnings_count'] ?? u['warnings'] ?? 0,
      'client_type': u['primary_tracker'] ?? u['client_type'] ?? 'anilist',
    };
  }

  Future<Map<String, dynamic>?> getUserInfo({
    required String targetUserId,
    String? targetClientType,
  }) async {
    try {
      final query = <String, String>{
        if (targetClientType != null && targetClientType.trim().isNotEmpty)
          'tracker': targetClientType.trim().toLowerCase(),
      };
      final response = await _request(
        'GET',
        '/users/$targetUserId',
        query: query,
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final rawUser = data['user'];
        if (rawUser is Map) {
          final normalized =
              _normalizeUserProfile(Map<String, dynamic>.from(rawUser));
          return {
            ...normalized,
            'users': [normalized],
            'user': normalized,
          };
        }
      }
      return null;
    } catch (e) {
      Logger.i('Error getting user info: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> getUserHistory({
    required String targetUserId,
    String? targetClientType,
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final query = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (targetClientType != null && targetClientType.trim().isNotEmpty)
          'id_tracker': targetClientType.trim().toLowerCase(),
      };
      final response = await _request(
        'GET',
        '/users/$targetUserId/comments',
        query: query,
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      Logger.i('Error getting user history: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> listUsers({
    String? targetClientType,
    String? role,
    bool? banned,
    bool? muted,
    bool? shadowBanned,
    String? queryText,
    int page = 1,
    int limit = 50,
  }) async {
    try {
      final query = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (role != null && role.isNotEmpty) 'role': role,
        if (banned != null) 'banned': banned.toString(),
        if (muted != null) 'muted': muted.toString(),
        if (queryText != null && queryText.trim().isNotEmpty)
          'q': queryText.trim(),
      };
      final response = await _request(
        'GET',
        '/users',
        query: query,
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final rawList = List<Map<String, dynamic>>.from(data['users'] ?? []);
        final normalized = rawList.map(_normalizeUserProfile).toList();
        return {
          ...data,
          'users': normalized,
        };
      }
      return null;
    } catch (e) {
      Logger.i('Error listing users: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> searchUsers({
    required String username,
    String? targetClientType,
  }) async {
    return listUsers(
      targetClientType: targetClientType,
      queryText: username,
      page: 1,
      limit: 30,
    );
  }

  Future<List<Map<String, dynamic>>> searchUsersPublic({
    required String username,
  }) async {
    final q = username.trim();
    if (q.length < 2) return [];
    try {
      final response = await _request(
        'GET',
        '/users/search',
        query: {'q': q},
        optionalAuth: false,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final raw = List<Map<String, dynamic>>.from(data['users'] ?? []);
        return raw.map(_normalizeUserProfile).toList();
      }
      return [];
    } catch (e) {
      Logger.i('Error searching users publicly: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>?> getUserStats({
    String? targetClientType,
  }) async {
    try {
      final response =
          await _request('GET', '/ops/stats', optionalAuth: false);
      if (response != null && response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      Logger.i('Error getting stats: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> fetchUserProfile(
    String userId, {
    String? clientType,
    bool forceRefresh = false,
  }) async {
    final effectiveTracker = (clientType == 'unified' || clientType == null || clientType.trim().isEmpty)
        ? null
        : clientType.trim().toLowerCase();
    final cacheKey = '${effectiveTracker ?? 'unified'}:$userId';
    if (!forceRefresh && _publicProfileCache.containsKey(cacheKey)) {
      return _publicProfileCache[cacheKey];
    }

    final res = await getUserInfo(
      targetUserId: userId,
      targetClientType: effectiveTracker,
    );
    if (res != null && res['user'] is Map) {
      final profile = Map<String, dynamic>.from(res['user']);
      _publicProfileCache[cacheKey] = profile;
      return profile;
    }
    return null;
  }

  String? getCachedDecoration(String userId, {String? clientType}) {
    final effective =
        (clientType == null || clientType.trim().isEmpty) ? _trackerName : clientType.trim().toLowerCase();
    final cacheKey = '$effective:$userId';
    return (_publicProfileCache[cacheKey]?['avatar_decoration'] ??
            _publicProfileCache['unified:$userId']?['avatar_decoration'])
        as String?;
  }

  String? getCachedBanner(String userId, {String? clientType}) {
    final effective =
        (clientType == null || clientType.trim().isEmpty) ? _trackerName : clientType.trim().toLowerCase();
    final cacheKey = '$effective:$userId';
    return (_publicProfileCache[cacheKey]?['banner_url'] ??
            _publicProfileCache['unified:$userId']?['banner_url'])
        as String?;
  }

  Future<Map<String, dynamic>?> linkAccount({
    required String targetClientType,
    required String targetAccessToken,
  }) async {
    try {
      final response = await _request(
        'POST',
        '/auth/link',
        body: {
          'tracker': targetClientType,
          'access_token': targetAccessToken,
        },
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
          return Map<String, dynamic>.from(data['user']);
        }
        return data;
      } else if (response != null) {
        final err = json.decode(response.body);
        throw Exception(err['error'] ?? 'Failed to link account');
      }
    } catch (e) {
      Logger.i('Error linking account: $e');
      rethrow;
    }
    return null;
  }

  Future<bool> unlinkAccount(String serviceToUnlink) async {
    try {
      final response = await _request(
        'DELETE',
        '/auth/link/${serviceToUnlink.trim().toLowerCase()}',
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
        }
        return true;
      }
      return false;
    } catch (e) {
      Logger.i('Error unlinking account: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> linkDiscord({
    required String discordUserId,
    String? discordUsername,
    String? discordAvatar,
    String? accessToken,
  }) async {
    try {
      final response = await _request(
        'POST',
        '/auth/link/discord',
        body: {
          'discord_user_id': discordUserId.trim(),
          if (discordUsername != null && discordUsername.trim().isNotEmpty)
            'username': discordUsername.trim(),
          if (discordAvatar != null && discordAvatar.trim().isNotEmpty)
            'avatar_url': discordAvatar.trim(),
          if (accessToken != null && accessToken.trim().isNotEmpty)
            'access_token': accessToken.trim(),
        },
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
          return Map<String, dynamic>.from(data['user']);
        }
        return data;
      } else if (response != null) {
        final err = json.decode(response.body);
        throw Exception(err['error'] ?? 'Failed to link Discord');
      }
    } catch (e) {
      Logger.i('Error linking Discord: $e');
      rethrow;
    }
    return null;
  }

  /// Syncs the user's already-authenticated AnymeX Discord session
  /// (from [DiscordRPCController]) into Commentum without requiring a
  /// separate Discord ID dialog.
  Future<bool> syncDiscordFromAnymeX({bool force = false}) async {
    if (currentUserId == null) return false;
    if (!Get.isRegistered<DiscordRPCController>()) return false;
    final profile = DiscordRPCController.instance.profile.value;
    if (profile == null || profile.id.trim().isEmpty) return false;

    final alreadyLinkedId =
        currentUserDiscord.value?['discord_user_id']?.toString().trim();
    if (!force && alreadyLinkedId == profile.id.trim()) {
      return true;
    }

    try {
      await linkDiscord(
        discordUserId: profile.id,
        discordUsername: profile.displayName,
        discordAvatar: profile.avatarUrl,
      );
      return true;
    } catch (e) {
      Logger.i('Could not sync Discord from AnymeX: $e');
      return false;
    }
  }

  Future<bool> unlinkDiscord() async {
    try {
      final response = await _request(
        'DELETE',
        '/auth/link/discord',
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
        } else {
          currentUserDiscord.value = null;
        }
        return true;
      }
      return false;
    } catch (e) {
      Logger.i('Error unlinking Discord: $e');
      return false;
    }
  }

  Future<String?> getOAuthUrl(String provider, {String? redirectUri}) async {
    try {
      final query = <String, String>{
        if (redirectUri != null && redirectUri.trim().isNotEmpty)
          'redirect_uri': redirectUri.trim(),
      };
      final response = await _request(
        'GET',
        '/oauth/${provider.trim().toLowerCase()}/url',
        query: query,
        optionalAuth: false,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        return data['auth_url']?.toString() ?? data['url']?.toString();
      }
    } catch (e) {
      Logger.i('Error getting OAuth URL for $provider: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> oauthCallback({
    required String provider,
    required String code,
    required String state,
    String? redirectUri,
  }) async {
    try {
      final response = await _request(
        'POST',
        '/oauth/${provider.trim().toLowerCase()}/callback',
        body: {
          'code': code,
          'state': state,
          if (redirectUri != null && redirectUri.trim().isNotEmpty)
            'redirect_uri': redirectUri.trim(),
        },
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['access_token'] != null) {
          _accessToken = data['access_token'].toString();
          CommentKeys.commentumAccessToken.set(_accessToken!);
        }
        if (data['refresh_token'] != null) {
          _refreshToken = data['refresh_token'].toString();
          CommentKeys.commentumRefreshToken.set(_refreshToken!);
        }
        if (data['user'] is Map) {
          _applyUserProfilePayload(Map<String, dynamic>.from(data['user']));
        }
        return data;
      }
    } catch (e) {
      Logger.i('Error handling OAuth callback for $provider: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>?> resolveMedia(
    String tracker,
    String mediaId, {
    String? scope,
  }) async {
    try {
      final response = await _request(
        'GET',
        '/media/${tracker.trim().toLowerCase()}/$mediaId/resolve',
        query: (scope != null && scope.isNotEmpty) ? {'scope': scope} : null,
        optionalAuth: false,
      );
      if (response != null && response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      Logger.i('Error resolving media: $e');
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> getCommentEdits(int commentId) async {
    try {
      final response = await _request(
        'GET',
        '/comments/$commentId/edits',
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        return List<Map<String, dynamic>>.from(data['edits'] ?? []);
      }
    } catch (e) {
      Logger.i('Error loading comment edits: $e');
    }
    return [];
  }

  Future<List<Comment>> getCommentReplies(
    int commentId, {
    int page = 1,
    int limit = 20,
  }) async {
    try {
      final response = await _request(
        'GET',
        '/comments/$commentId/replies',
        query: {'page': page.toString(), 'limit': limit.toString()},
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final raw = data['replies'] as List? ?? [];
        return raw
            .whereType<Map>()
            .map((r) => _mapCommentumToAnymeXComment(Map<String, dynamic>.from(r)))
            .toList();
      }
    } catch (e) {
      Logger.i('Error loading comment replies: $e');
    }
    return [];
  }

  Future<Map<String, dynamic>?> claimPoints({
    required String refId,
    String mode = 'ad',
    int points = 10,
  }) async {
    try {
      final response = await _request(
        'POST',
        '/points/claim',
        body: {'ref_id': refId, 'mode': mode, 'points': points},
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        await fetchCurrentUserPoints();
        return json.decode(response.body) as Map<String, dynamic>;
      }
    } catch (e) {
      Logger.i('Error claiming points: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> fetchAnnouncements({
    int page = 1,
    int limit = 20,
    String? category,
  }) async {
    try {
      final response = await _request(
        'GET',
        '/announcements',
        query: {
          'page': page.toString(),
          'limit': limit.toString(),
          if (category != null && category.isNotEmpty) 'category': category,
        },
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final items = (data['announcements'] as List? ?? [])
            .whereType<Map>()
            .map((a) => Announcement.fromJson(Map<String, dynamic>.from(a)))
            .toList();
        return {
          'announcements': items,
          'total': data['total'] ?? items.length,
          'unread_count': data['unread_count'] ?? 0,
        };
      }
    } catch (e) {
      Logger.i('Error fetching announcements: $e');
    }
    return {'announcements': <Announcement>[], 'total': 0, 'unread_count': 0};
  }

  Future<List<Map<String, dynamic>>> getMyRequests() async {
    try {
      final response = await _request('GET', '/requests/me', authRequired: true);
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        return List<Map<String, dynamic>>.from(data['requests'] ?? []);
      }
    } catch (e) {
      Logger.i('Error fetching access requests: $e');
    }
    return [];
  }

  Future<bool> submitRoleRequest({
    required String requestedRole,
    required String reason,
    String? experience,
  }) async {
    try {
      final response = await _request(
        'POST',
        '/requests/role',
        body: {
          'requested_role': requestedRole,
          'reason': reason,
          if (experience != null && experience.trim().isNotEmpty)
            'experience': experience.trim(),
        },
        authRequired: true,
      );
      return response != null &&
          (response.statusCode == 200 || response.statusCode == 201);
    } catch (e) {
      Logger.i('Error submitting role request: $e');
      return false;
    }
  }

  Future<String> getUserRole() async {
    final me = await fetchMe();
    if (me != null) {
      return currentUserRole.value;
    }
    return currentUserRole.value;
  }

  Future<bool> isModerator() async {
    await getUserRole();
    return ['moderator', 'admin', 'super_admin', 'owner', 'app_owner']
        .contains(currentUserRole.value);
  }

  Future<bool> isAdmin() async {
    await getUserRole();
    return ['admin', 'super_admin', 'owner', 'app_owner']
        .contains(currentUserRole.value);
  }

  Future<bool> isSuperAdmin() async {
    await getUserRole();
    return ['super_admin', 'owner', 'app_owner']
        .contains(currentUserRole.value);
  }

  Future<bool> isOwner() async {
    await getUserRole();
    return ['owner', 'app_owner'].contains(currentUserRole.value);
  }

  // ---------------------------------------------------------------------------
  // Points & Leaderboard
  // ---------------------------------------------------------------------------

  Future<UserPoints?> fetchCurrentUserPoints() async {
    final uid = _unifiedUserId ?? currentUserId;
    if (uid == null) return null;
    final tracker = (_unifiedUserId == null || _unifiedUserId!.isEmpty)
        ? _trackerName
        : null;
    final points =
        await getUserPoints(targetUserId: uid, targetClientType: tracker);
    if (points != null) {
      currentUserPoints.value = points;
    }
    return points;
  }

  Future<UserPoints?> getUserPoints({
    required String targetUserId,
    String? targetClientType,
  }) async {
    try {
      final query = <String, String>{
        if (targetClientType != null && targetClientType.trim().isNotEmpty)
          'tracker': targetClientType.trim().toLowerCase(),
      };
      final response = await _request(
        'GET',
        '/users/$targetUserId/points',
        query: query,
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final pointsData = data['data'] as Map? ?? data;
        return UserPoints.fromMap(pointsData);
      }
      return null;
    } catch (e) {
      Logger.i('Error getting user points: $e');
      return null;
    }
  }

  Future<Map<String, UserPoints>> getBatchUserPoints({
    required List<String> userIds,
    String? targetClientType,
  }) async {
    try {
      final intIds = userIds
          .map((e) => int.tryParse(e.trim()))
          .whereType<int>()
          .take(100)
          .toList();
      if (intIds.isEmpty) return {};
      final response = await _request(
        'POST',
        '/users/points/batch',
        body: {'user_ids': intIds},
        optionalAuth: false,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final out = <String, UserPoints>{};
        final entries = data['users'] as Map? ?? {};
        entries.forEach((k, v) {
          if (v is Map) out[k.toString()] = UserPoints.fromMap(v);
        });
        return out;
      }
      return {};
    } catch (e) {
      Logger.i('Error getting batch user points: $e');
      return {};
    }
  }

  Future<Map<String, dynamic>> getLeaderboard({
    String? targetClientType,
    int page = 1,
    int limit = 50,
  }) async {
    try {
      final response = await _request(
        'GET',
        '/points/leaderboard',
        query: {'page': page.toString(), 'limit': limit.toString()},
        optionalAuth: false,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final entries =
            (data['leaderboard'] as List? ?? []).asMap().entries.map((entry) {
          return LeaderboardEntry.fromMap(
            entry.value as Map,
            rank: (entry.value['rank'] as num?)?.toInt() ??
                (entry.key + 1 + ((page - 1) * limit)),
          );
        }).toList();
        return {
          'entries': entries,
          'pagination': {
            'total': data['total'] ?? entries.length,
            'page': data['page'] ?? page,
            'limit': data['limit'] ?? limit,
          },
        };
      }
      return {'entries': <LeaderboardEntry>[], 'pagination': null};
    } catch (e) {
      Logger.i('Error getting leaderboard: $e');
      return {'entries': <LeaderboardEntry>[], 'pagination': null};
    }
  }

  Future<Map<String, dynamic>?> getPointsConfig({
    String? targetClientType,
  }) async {
    try {
      final response =
          await _request('GET', '/points/config', optionalAuth: false);
      if (response != null && response.statusCode == 200) {
        return json.decode(response.body) as Map<String, dynamic>;
      }
      return null;
    } catch (e) {
      Logger.i('Error getting points config: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Customizations Catalog, Owned (Already Bought) & Watchlist (Saved)
  // ---------------------------------------------------------------------------

  Future<void> fetchUserCustomizations() async {
    await fetchMe();
  }

  Future<List<CustomizationItem>> fetchCatalogItems({
    String? type,
    String? category,
    String? search,
    int page = 1,
    int limit = 2000,
  }) async {
    try {
      final query = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (type != null && type.isNotEmpty) 'type': type,
        if (category != null && category.isNotEmpty) 'category': category,
        if (search != null && search.isNotEmpty) 'search': search,
      };
      final response = await _request(
        'GET',
        '/customizations',
        query: query,
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final list = decoded is List
            ? decoded
            : (decoded is Map ? (decoded['items'] as List? ?? []) : []);
        if (decoded is Map) {
          if (decoded['unlocked_ids'] is List) {
            unlockedCustomizations.assignAll(
                (decoded['unlocked_ids'] as List).map((e) => e.toString()));
          }
          if (decoded['watchlist_ids'] is List) {
            watchlistCustomizations.assignAll(
                (decoded['watchlist_ids'] as List).map((e) => e.toString()));
          }
        }
        return list
            .whereType<Map>()
            .map((m) => CustomizationItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (e) {
      Logger.i('Error loading customizations catalog: $e');
    }
    return [];
  }

  Future<List<AvatarDecorationItem>> loadDecorations(
      {bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cachedDecorations != null &&
        _cachedDecorations!.isNotEmpty) {
      return _cachedDecorations!;
    }
    final items = await fetchCatalogItems(type: 'decoration', limit: 2000);
    _cachedDecorations = items
        .map((c) => AvatarDecorationItem(
              id: c.id,
              title: c.title,
              file: c.file ?? '',
              url: c.url,
              size: c.metadata['size'] is int ? c.metadata['size'] as int : 0,
              category: c.category,
              pointsRequired: c.pointsRequired,
            ))
        .toList();
    return _cachedDecorations!;
  }

  Future<List<CustomizationItem>> loadNameplates(
      {bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _cachedNameplates != null &&
        _cachedNameplates!.isNotEmpty) {
      return _cachedNameplates!;
    }
    _cachedNameplates = await fetchCatalogItems(type: 'nameplate', limit: 2000);
    return _cachedNameplates!;
  }

  Future<List<CustomizationItem>> loadEffects(
      {bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedEffects != null && _cachedEffects!.isNotEmpty) {
      return _cachedEffects!;
    }
    _cachedEffects = await fetchCatalogItems(type: 'effect', limit: 2000);
    return _cachedEffects!;
  }

  Future<List<AnimeBannerItem>> loadBanners({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedBanners != null && _cachedBanners!.isNotEmpty) {
      return _cachedBanners!;
    }
    final items = await fetchCatalogItems(type: 'banner', limit: 2000);
    final banners = <AnimeBannerItem>[];
    final map = <String, List<AnimeBannerItem>>{};
    for (final c in items) {
      if (c.title.toLowerCase().contains('featured block') ||
          c.url.contains('featured_block_url')) {
        continue;
      }
      final b = AnimeBannerItem(
        id: c.id,
        title: c.title,
        banner: c.url,
        author: c.metadata['author']?.toString() ?? '',
        series: c.category,
        pointsRequired: c.pointsRequired,
      );
      banners.add(b);
      map.putIfAbsent(b.series, () => []).add(b);
    }
    _cachedBanners = banners;
    _categorizedBanners = map;
    return _cachedBanners!;
  }

  Future<Map<String, List<AnimeBannerItem>>> loadCategorizedBanners(
      {bool forceRefresh = false}) async {
    if (!forceRefresh &&
        _categorizedBanners != null &&
        _categorizedBanners!.isNotEmpty) {
      return _categorizedBanners!;
    }
    await loadBanners(forceRefresh: forceRefresh);
    return _categorizedBanners ?? {};
  }

  Future<Map<String, dynamic>> getCustomizationLibrary() async {
    try {
      final res =
          await _request('GET', '/customizations/library', authRequired: true);
      if (res != null && res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        if (data['unlocked_ids'] is List) {
          unlockedCustomizations.assignAll(
              (data['unlocked_ids'] as List).map((e) => e.toString()));
        }
        if (data['watchlist_ids'] is List) {
          watchlistCustomizations.assignAll(
              (data['watchlist_ids'] as List).map((e) => e.toString()));
        }
        return data;
      }
    } catch (e) {
      Logger.i('Error loading customization library: $e');
    }
    return {};
  }

  Future<List<CustomizationItem>> getOwnedCustomizations({
    String? type,
    String? category,
    String? search,
    int page = 1,
    int limit = 500,
  }) async {
    try {
      final res = await _request(
        'GET',
        '/customizations/owned',
        query: {
          'page': page.toString(),
          'limit': limit.toString(),
          if (type != null && type.isNotEmpty) 'type': type,
          if (category != null && category.isNotEmpty) 'category': category,
          if (search != null && search.isNotEmpty) 'search': search,
        },
        authRequired: true,
      );
      if (res != null && res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        if (data['ids'] is List) {
          unlockedCustomizations
              .assignAll((data['ids'] as List).map((e) => e.toString()));
        }
        final list = data['items'] as List? ?? [];
        return list
            .whereType<Map>()
            .map((m) => CustomizationItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (e) {
      Logger.i('Error loading owned customizations: $e');
    }
    return [];
  }

  Future<List<CustomizationItem>> getWatchlistCustomizations({
    String? type,
    String? category,
    String? search,
    int page = 1,
    int limit = 500,
  }) async {
    try {
      final res = await _request(
        'GET',
        '/customizations/watchlist',
        query: {
          'page': page.toString(),
          'limit': limit.toString(),
          if (type != null && type.isNotEmpty) 'type': type,
          if (category != null && category.isNotEmpty) 'category': category,
          if (search != null && search.isNotEmpty) 'search': search,
        },
        authRequired: true,
      );
      if (res != null && res.statusCode == 200) {
        final data = json.decode(res.body) as Map<String, dynamic>;
        if (data['ids'] is List) {
          watchlistCustomizations
              .assignAll((data['ids'] as List).map((e) => e.toString()));
        }
        final list = data['items'] as List? ?? [];
        return list
            .whereType<Map>()
            .map((m) => CustomizationItem.fromJson(Map<String, dynamic>.from(m)))
            .toList();
      }
    } catch (e) {
      Logger.i('Error loading watchlist customizations: $e');
    }
    return [];
  }

  Future<bool> addToWatchlist(String customizationId) async {
    try {
      final res = await _request(
        'POST',
        '/customizations/${Uri.encodeComponent(customizationId)}/watchlist',
        authRequired: true,
      );
      if (res != null && res.statusCode == 200) {
        if (!watchlistCustomizations.contains(customizationId)) {
          watchlistCustomizations.insert(0, customizationId);
        }
        return true;
      }
    } catch (e) {
      Logger.i('Error adding to watchlist: $e');
    }
    return false;
  }

  Future<bool> removeFromWatchlist(String customizationId) async {
    try {
      final res = await _request(
        'DELETE',
        '/customizations/${Uri.encodeComponent(customizationId)}/watchlist',
        authRequired: true,
      );
      if (res != null && res.statusCode == 200) {
        watchlistCustomizations.remove(customizationId);
        return true;
      }
    } catch (e) {
      Logger.i('Error removing from watchlist: $e');
    }
    return false;
  }

  Future<bool> updateCustomizations({
    String? avatarDecoration,
    String? bannerUrl,
    String? bannerTheme,
    String? nameplateTheme,
    String? profileEffectUrl,
  }) async {
    if (currentUserId == null) return false;
    try {
      final effectiveBanner = bannerTheme ?? bannerUrl;
      final body = <String, dynamic>{
        if (avatarDecoration != null) 'avatar_decoration': avatarDecoration,
        if (effectiveBanner != null) 'banner_theme': effectiveBanner,
        if (nameplateTheme != null) 'nameplate_theme': nameplateTheme,
        if (profileEffectUrl != null) 'profile_effect_url': profileEffectUrl,
      };
      if (body.isEmpty) return true;

      final response = await _request(
        'PATCH',
        '/users/me/customizations',
        body: body,
        authRequired: true,
      );

      if (response != null && response.statusCode == 200) {
        if (avatarDecoration != null) {
          currentUserDecoration.value = avatarDecoration;
        }
        if (effectiveBanner != null) {
          currentUserBanner.value = effectiveBanner;
          currentUserBannerTheme.value = effectiveBanner;
        }
        if (nameplateTheme != null) {
          currentUserNameplateTheme.value = nameplateTheme;
        }
        if (profileEffectUrl != null) {
          currentUserProfileEffect.value = profileEffectUrl;
        }
        return true;
      }
      return false;
    } catch (e) {
      Logger.i('Error updating customizations: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> unlockCustomization(String customizationId) async {
    if (currentUserId == null) {
      return {'success': false, 'error': 'Not logged in'};
    }
    try {
      final response = await _request(
        'POST',
        '/customizations/${Uri.encodeComponent(customizationId)}/unlock',
        authRequired: true,
      );
      if (response == null) {
        return {'success': false, 'error': 'Authentication failed'};
      }
      final data = json.decode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200 && data['success'] == true) {
        if (!unlockedCustomizations.contains(customizationId)) {
          unlockedCustomizations.add(customizationId);
        }
        watchlistCustomizations.remove(customizationId);
        fetchCurrentUserPoints();
        return data;
      }
      return {'success': false, 'error': data['error'] ?? 'Unlock failed'};
    } catch (e) {
      Logger.i('Error unlocking customization: $e');
      return {'success': false, 'error': e.toString()};
    }
  }

  Future<Map<String, Map<String, dynamic>>> getBatchCustomizations({
    required List<String> userIds,
    String? targetClientType,
  }) async {
    final ids = userIds
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet()
        .take(100)
        .toList();
    if (ids.isEmpty) return {};

    try {
      final clientType = targetClientType ?? _trackerName;
      final response = await _request(
        'POST',
        '/users/customizations/batch',
        body: {
          'tracker': clientType,
          'external_ids': ids,
        },
        optionalAuth: false,
      );

      if (response == null || response.statusCode != 200) return {};
      final data = json.decode(response.body) as Map<String, dynamic>;
      final usersMap = data['users'] as Map? ?? {};
      final out = <String, Map<String, dynamic>>{};
      usersMap.forEach((key, value) {
        if (value is Map) {
          final id = key.toString();
          final v = Map<String, dynamic>.from(value);
          final customs = v['customizations'] is Map
              ? Map<String, dynamic>.from(v['customizations'])
              : v;
          final normalized = <String, dynamic>{
            ...customs,
            'banner_url': customs['banner_theme'] ?? v['banner_url'],
            if (v['linked_accounts'] is Map)
              'linked_accounts': v['linked_accounts'],
          };
          out[id] = normalized;
          final cacheKey = '$clientType:$id';
          _publicProfileCache[cacheKey] = {
            ...?_publicProfileCache[cacheKey],
            ...normalized,
          };
        }
      });
      return out;
    } catch (e) {
      Logger.i('Error getting batch customizations: $e');
      return {};
    }
  }

  Future<void> prefetchCustomizations(
    Iterable<String?> userIds, {
    String? targetClientType,
  }) async {
    final clientType = targetClientType ?? _trackerName;
    final missing = <String>{};
    for (final raw in userIds) {
      final id = (raw ?? '').trim();
      if (id.isEmpty || id == 'null') continue;
      if (_publicProfileCache.containsKey('$clientType:$id')) continue;
      missing.add(id);
    }
    if (missing.isEmpty) return;
    await getBatchCustomizations(
      userIds: missing.toList(),
      targetClientType: clientType,
    );
  }

  // ---------------------------------------------------------------------------
  // Notifications & Announcements
  // ---------------------------------------------------------------------------

  Future<void> _tryRegisterFcm() async {
    final clientType = _clientType;
    if (currentUserId == null) return;
    if (_registeredClientTypes.contains(clientType)) return;
    if (!Get.isRegistered<NotificationService>()) return;

    final ns = Get.find<NotificationService>();
    final token = ns.getToken();
    if (token == null) return;

    final success = await registerFcmToken(token);
    if (success) {
      _registeredClientTypes.add(clientType);
    }
  }

  Future<bool> registerFcmToken(String fcmToken) async {
    if (currentUserId == null) return false;
    try {
      String appVersion = 'unknown';
      try {
        final pkg = await PackageInfo.fromPlatform();
        appVersion = pkg.version;
      } catch (_) {}

      final response = await _request(
        'POST',
        '/notifications/devices',
        body: {
          'fcm_token': fcmToken,
          'platform': Platform.isAndroid
              ? 'android'
              : Platform.isIOS
                  ? 'ios'
                  : 'other',
          'app_version': appVersion,
        },
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error registering FCM token: $e');
      return false;
    }
  }

  Future<bool> unregisterFcmToken(String fcmToken) async {
    if (currentUserId == null) return false;
    try {
      final response = await _request(
        'DELETE',
        '/notifications/devices',
        body: {'fcm_token': fcmToken},
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error unregistering FCM token: $e');
      return false;
    }
  }

  Future<Map<String, bool>> getNotificationPreferences() async {
    if (currentUserId == null) return {};
    try {
      final response = await _request(
        'GET',
        '/notifications/preferences',
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final raw = data['preferences'] as Map? ?? {};
        final out = <String, bool>{};
        raw.forEach((k, v) {
          out[k.toString()] = v == true || v == 1;
        });
        return out;
      }
      return {};
    } catch (e) {
      Logger.i('Error getting notification preferences: $e');
      return {};
    }
  }

  Future<bool> updateNotificationPreferences(
      Map<String, bool> preferences) async {
    if (currentUserId == null) return false;
    try {
      final body = <String, int>{};
      preferences.forEach((k, v) => body[k] = v ? 1 : 0);
      final response = await _request(
        'PATCH',
        '/notifications/preferences',
        body: body,
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error updating notification preferences: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>> fetchNotificationHistory({
    int page = 1,
    int limit = 30,
    String? type,
    bool unreadOnly = false,
  }) async {
    if (currentUserId == null) {
      return {'notifications': [], 'total': 0, 'unread_count': 0};
    }
    try {
      final query = <String, String>{
        'page': page.toString(),
        'limit': limit.toString(),
        if (type != null && type.isNotEmpty)
          'type': type == 'announcement' ? 'announcement_published' : type,
        if (unreadOnly) 'unread': 'true',
      };
      final response = await _request(
        'GET',
        '/notifications',
        query: query,
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        return {
          'notifications': data['notifications'] as List? ?? [],
          'total': data['total'] ?? 0,
          'unread_count': data['unread_count'] ?? 0,
        };
      }
      return {'notifications': [], 'total': 0, 'unread_count': 0};
    } catch (e) {
      Logger.i('Error fetching notification history: $e');
      return {'notifications': [], 'total': 0, 'unread_count': 0};
    }
  }

  Future<bool> markNotificationRead(int notificationId,
      {String? clientType}) async {
    if (currentUserId == null) return false;
    try {
      final response = await _request(
        'POST',
        '/notifications/$notificationId/read',
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error marking notification as read: $e');
      return false;
    }
  }

  Future<bool> markAllNotificationsRead({String? type}) async {
    if (currentUserId == null) return false;
    try {
      final mappedType =
          type == 'announcement' ? 'announcement_published' : type;
      final response = await _request(
        'POST',
        '/notifications/read-all',
        query: (mappedType != null && mappedType.isNotEmpty)
            ? {'type': mappedType}
            : null,
        authRequired: true,
      );
      return response != null && response.statusCode == 200;
    } catch (e) {
      Logger.i('Error marking all notifications as read: $e');
      return false;
    }
  }

  Future<Announcement?> fetchAnnouncement(String announcementId) async {
    try {
      final response = await _request(
        'GET',
        '/announcements/$announcementId',
        optionalAuth: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final announcement = data['announcement'] as Map<String, dynamic>?;
        if (announcement != null) {
          return Announcement.fromJson(announcement);
        }
      }
      return null;
    } catch (e) {
      Logger.i('Error fetching announcement: $e');
      return null;
    }
  }

  Future<void> markAnnouncementRead(String announcementId, String appId) async {
    if (currentUserId == null) return;
    try {
      await _request(
        'POST',
        '/announcements/$announcementId/read',
        authRequired: true,
      );
    } catch (_) {}
  }

  Future<int> getUnreadNotificationCount() async {
    if (currentUserId == null) return 0;
    try {
      final response = await _request(
        'GET',
        '/notifications/unread',
        authRequired: true,
      );
      if (response != null && response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        final total = (data['unread_count'] as num?)?.toInt() ?? 0;
        unreadNotificationCount.value = total;
        return total;
      }
      return 0;
    } catch (e) {
      Logger.i('Error getting unread count: $e');
      return 0;
    }
  }

  Future<void> refreshUnreadCount() async {
    if (currentUserId == null) {
      unreadNotificationCount.value = 0;
      return;
    }
    await getUnreadNotificationCount();
  }

  // ---------------------------------------------------------------------------
  // Comment Mapper (Commentum v3 -> AnymeX Comment)
  // ---------------------------------------------------------------------------

  Comment _mapCommentumToAnymeXComment(Map<String, dynamic> commentData) {
    final mapped = Comment.fromMap(commentData);
    // Remap nested replies cleanly if any
    if (commentData['replies'] is List) {
      mapped.replies = (commentData['replies'] as List)
          .whereType<Map>()
          .map((r) => _mapCommentumToAnymeXComment(Map<String, dynamic>.from(r)))
          .toList();
    }
    if (mapped.tag == '0' &&
        (mapped.labels == null || mapped.labels!.isEmpty)) {
      mapped.tag = 'General';
    }
    return mapped;
  }
}
