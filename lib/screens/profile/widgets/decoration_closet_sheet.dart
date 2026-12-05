import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/database/comments/model/user_customization.dart';
import 'package:anymex/services/commentum_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_bottomsheet.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tabbar.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_decorated_avatar.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/linked_accounts_badges.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:expressive_loading_indicator/expressive_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:anymex/l10n/ui_labels.dart';

class DecorationClosetSheet extends StatefulWidget {
  const DecorationClosetSheet({super.key});

  static Future<void> show(BuildContext context) {
    return AnymeXSheet.custom(
      const DecorationClosetSheet(),
      context,
    );
  }

  @override
  State<DecorationClosetSheet> createState() => _DecorationClosetSheetState();
}

enum _ClosetViewFilter { store, owned, watchlist }

class _DecorationClosetSheetState extends State<DecorationClosetSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final CommentumService _commentumService = Get.find<CommentumService>();

  _ClosetViewFilter _viewFilter = _ClosetViewFilter.store;

  List<AvatarDecorationItem> _decorations = [];
  List<CustomizationItem> _nameplates = [];
  List<AnimeBannerItem> _allBanners = [];
  Map<String, List<AnimeBannerItem>> _categorizedBanners = {};
  List<CustomizationItem> _effects = [];
  String _selectedBannerCategory = 'All';

  bool _loadingCatalog = true;
  bool _isSaving = false;

  // Working preview state
  String? _previewDecorationUrl;
  String? _previewBannerUrl;
  String? _previewNameplateUrl;
  String? _previewEffectUrl;

  final TextEditingController _customBannerController =
      TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging && mounted) {
        setState(() {});
      }
    });
    _previewDecorationUrl =
        _commentumService.currentUserDecoration.value.isNotEmpty
            ? _commentumService.currentUserDecoration.value
            : null;
    _previewBannerUrl = _commentumService.currentUserBanner.value.isNotEmpty
        ? _commentumService.currentUserBanner.value
        : null;
    _previewNameplateUrl =
        _commentumService.currentUserNameplateTheme.value.isNotEmpty
            ? _commentumService.currentUserNameplateTheme.value
            : null;
    _previewEffectUrl =
        _commentumService.currentUserProfileEffect.value.isNotEmpty
            ? _commentumService.currentUserProfileEffect.value
            : null;

    _customBannerController.text = _previewBannerUrl ?? '';
    _loadCatalog();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _customBannerController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() => _loadingCatalog = true);
    _commentumService.fetchCurrentUserPoints();
    final results = await Future.wait([
      _commentumService.loadDecorations(),
      _commentumService.loadNameplates(),
      _commentumService.loadBanners(),
      _commentumService.loadCategorizedBanners(),
      _commentumService.loadEffects(),
      _commentumService.getCustomizationLibrary(),
    ]);

    if (mounted) {
      setState(() {
        _decorations = results[0] as List<AvatarDecorationItem>;
        _nameplates = results[1] as List<CustomizationItem>;
        _allBanners = results[2] as List<AnimeBannerItem>;
        _categorizedBanners =
            results[3] as Map<String, List<AnimeBannerItem>>;
        _effects = results[4] as List<CustomizationItem>;
        _loadingCatalog = false;
      });
    }
  }

  bool _isOwnedRecord(String id) {
    return id.isNotEmpty &&
        _commentumService.unlockedCustomizations.contains(id);
  }

  bool _isWatchlisted(String id) {
    return id.isNotEmpty &&
        _commentumService.watchlistCustomizations.contains(id);
  }

  bool _isUnlocked(String id, int pointsRequired) {
    if (pointsRequired <= 0) return true;
    final role = _commentumService.currentUserRole.value;
    if (['owner', 'app_owner', 'super_admin', 'admin', 'moderator'].contains(role)) {
      return true;
    }
    return _commentumService.unlockedCustomizations.contains(id);
  }

  List<T> _applyViewFilter<T>(
      List<T> items, String Function(T item) getId) {
    switch (_viewFilter) {
      case _ClosetViewFilter.owned:
        return items.where((it) => _isOwnedRecord(getId(it))).toList();
      case _ClosetViewFilter.watchlist:
        return items.where((it) => _isWatchlisted(getId(it))).toList();
      case _ClosetViewFilter.store:
        return items;
    }
  }

  Future<void> _toggleWatchlist(String id, String title) async {
    if (id.isEmpty) return;
    final saved = _isWatchlisted(id);
    final ok = saved
        ? await _commentumService.removeFromWatchlist(id)
        : await _commentumService.addToWatchlist(id);
    if (!mounted) return;
    setState(() {});
    if (ok) {
      snackBar(saved
          ? 'Removed "$title" from watchlist'
          : 'Saved "$title" to watchlist');
    } else {
      snackBar('Unable to update watchlist');
    }
  }

  Future<void> _onSavePressed() async {
    if (_isSaving) return;

    // Collect any locked items that are currently selected in preview
    final List<Map<String, dynamic>> lockedItemsToUnlock = [];

    if (_previewDecorationUrl != null && _previewDecorationUrl!.isNotEmpty) {
      final match = _decorations.firstWhereOrNull((d) => d.url == _previewDecorationUrl);
      if (match != null && !_isUnlocked(match.id, match.pointsRequired)) {
        lockedItemsToUnlock.add({
          'id': match.id,
          'title': match.title,
          'type': 'Avatar Decoration',
          'points': match.pointsRequired,
        });
      }
    }

    if (_previewNameplateUrl != null && _previewNameplateUrl!.isNotEmpty) {
      final match = _nameplates.firstWhereOrNull((n) =>
          n.url == _previewNameplateUrl || n.staticUrl == _previewNameplateUrl);
      if (match != null && !_isUnlocked(match.id, match.pointsRequired)) {
        lockedItemsToUnlock.add({
          'id': match.id,
          'title': match.title,
          'type': 'Nameplate',
          'points': match.pointsRequired,
        });
      }
    }

    if (_previewEffectUrl != null && _previewEffectUrl!.isNotEmpty) {
      final match = _effects.firstWhereOrNull((e) => e.url == _previewEffectUrl);
      if (match != null && !_isUnlocked(match.id, match.pointsRequired)) {
        lockedItemsToUnlock.add({
          'id': match.id,
          'title': match.title,
          'type': 'Profile Effect',
          'points': match.pointsRequired,
        });
      }
    }

    if (_previewBannerUrl != null && _previewBannerUrl!.isNotEmpty) {
      final match =
          _allBanners.firstWhereOrNull((b) => b.banner == _previewBannerUrl);
      if (match != null &&
          match.id.isNotEmpty &&
          !_isUnlocked(match.id, match.pointsRequired)) {
        lockedItemsToUnlock.add({
          'id': match.id,
          'title': match.title,
          'type': 'Profile Banner',
          'points': match.pointsRequired,
        });
      }
    }

    // If no locked items are selected, directly save & equip!
    if (lockedItemsToUnlock.isEmpty) {
      await _saveCustomizations();
      return;
    }

    // Locked items must be bought/unlocked first
    final int totalPointsNeeded =
        lockedItemsToUnlock.fold(0, (sum, item) => sum + (item['points'] as int));
    final currentPoints =
        _commentumService.currentUserPoints.value?.totalPoints ?? 0;
    final bool isInfinite =
        _commentumService.currentUserPoints.value?.isInfinite ?? false;
    final bool canAfford = isInfinite || currentPoints >= totalPointsNeeded;

    final colorScheme = context.colors;

    AnymeXDialog(
      title: context.l10n.unlockCustomizations,
      showCancelButton: true,
      cancelText: context.l10n.cancel,
      confirmText: canAfford
          ? uiLabel(context.l10n, 'Unlock & Equip')
          : uiLabel(context.l10n, 'Not Enough Points'),
      isConfirmEnabled: canAfford,
      contentWidget: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnymeXText(
            context.l10n.itemsRequireUnlocking(lockedItemsToUnlock.length),
            size: 13,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          ...lockedItemsToUnlock.map((item) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnymeXText(
                            item['title'].toString(),
                            variant: TextVariant.bold,
                            size: 13,
                            color: colorScheme.onSurface,
                          ),
                          AnymeXText(
                            item['type'].toString(),
                            size: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: AnymeXText(
                        '★ ${context.l10n.pointsShort(item['points'].toString())}',
                        variant: TextVariant.bold,
                        size: 11,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              )),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnymeXText(
                context.l10n.totalCost,
                variant: TextVariant.semiBold,
                size: 13,
                color: colorScheme.onSurfaceVariant,
              ),
              AnymeXText(
                '★ ${context.l10n.pointsShort(totalPointsNeeded.toString())}',
                variant: TextVariant.bold,
                size: 13,
                color: colorScheme.primary,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnymeXText(
                context.l10n.yourBalance,
                variant: TextVariant.semiBold,
                size: 13,
                color: colorScheme.onSurfaceVariant,
              ),
              AnymeXText(
                isInfinite ? '∞ ${context.l10n.pointsShort('').trim()}' : '★ ${context.l10n.pointsShort(currentPoints.toString())}',
                variant: TextVariant.bold,
                size: 13,
                color: canAfford ? colorScheme.onSurface : colorScheme.error,
              ),
            ],
          ),
          if (!canAfford) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colorScheme.error.withOpacity(0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: colorScheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: AnymeXText(
                      context.l10n.needMorePointsToUnlock(
                          totalPointsNeeded - currentPoints),
                      size: 11,
                      color: colorScheme.error,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      onConfirm: () async {
        setState(() => _isSaving = true);
        for (final item in lockedItemsToUnlock) {
          final res = await _commentumService
              .unlockCustomization(item['id'].toString());
          if (res['success'] != true) {
            setState(() => _isSaving = false);
            snackBar(res['error']?.toString() ??
                Get.context!.l10n
                    .failedToUnlockItem(item['title']?.toString() ?? ''));
            return;
          }
        }
        await _saveCustomizations();
      },
    ).show(context);
  }

  Future<void> _saveCustomizations() async {
    setState(() => _isSaving = true);
    final success = await _commentumService.updateCustomizations(
      avatarDecoration: _previewDecorationUrl ?? '',
      bannerUrl: _previewBannerUrl ?? '',
      nameplateTheme: _previewNameplateUrl ?? '',
      profileEffectUrl: _previewEffectUrl ?? '',
    );
    if (mounted) {
      setState(() => _isSaving = false);
      if (success) {
        Get.snackbar(
          context.l10n.profileUpdated,
          Get.context!.l10n.customizationsSavedAndApplied,
          snackPosition: SnackPosition.BOTTOM,
          backgroundColor: context.colors.surfaceContainerHighest,
          colorText: context.colors.onSurface,
        );
      } else {
        Get.snackbar(
          context.l10n.error,
          Get.context!.l10n.failedToUpdateCustomizations,
          snackPosition: SnackPosition.BOTTOM,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colors;
    final userAvatar = _commentumService.currentUserAvatar;
    final userName = _commentumService.currentUsername ?? context.l10n.you;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Center(
            child: Container(
              width: 38,
              height: 4.5,
              decoration: BoxDecoration(
                color: colorScheme.outlineVariant.withOpacity(0.35),
                borderRadius: BorderRadius.circular(2.5),
              ),
            ),
          ),
          const SizedBox(height: 8),

          // Header Live Preview
          _buildLivePreviewCard(colorScheme, userAvatar, userName),
          const SizedBox(height: 10),

          // Library Filter Switcher: Store / Owned / Watchlist
          _buildLibraryFilterBar(colorScheme),
          const SizedBox(height: 8),

          // 4 Tabs: Decorations, Nameplates, Banners, Effects
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AnymeXTabBar(
              selectTabs: [
                uiLabel(context.l10n, 'Decorations (${_applyViewFilter(_decorations, (d) => d.id).length})'),
                uiLabel(context.l10n, 'Nameplates (${_applyViewFilter(_nameplates, (n) => n.id).length})'),
                uiLabel(context.l10n, 'Banners (${_applyViewFilter(_allBanners, (b) => b.id).length})'),
                uiLabel(context.l10n, 'Effects (${_applyViewFilter(_effects, (e) => e.id).length})'),
              ],
              selectedIndex: _tabController.index,
              height: 44,
              activeColor: colorScheme.primary,
              activeTextColor: colorScheme.onPrimary,
              inactiveTextColor: colorScheme.onSurfaceVariant,
              onTabSelected: (index) {
                setState(() {
                  _tabController.animateTo(index);
                });
              },
            ),
          ),
          const SizedBox(height: 8),

          // Tab views
          Expanded(
            child: _loadingCatalog
                ? const Center(child: ExpressiveLoadingIndicator())
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildDecorationsTab(colorScheme),
                      _buildNameplatesTab(colorScheme),
                      _buildBannersTab(colorScheme),
                      _buildEffectsTab(colorScheme),
                    ],
                  ),
          ),

          // Bottom Action Bar
          _buildBottomActionBar(colorScheme),
        ],
      ),
    );
  }

  Widget _buildLivePreviewCard(
      ColorScheme colorScheme, String? userAvatar, String userName) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      height: 130,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: colorScheme.surfaceContainerHigh,
        border: Border.all(color: colorScheme.outline.withOpacity(0.12)),
        image: _previewBannerUrl != null && _previewBannerUrl!.isNotEmpty
            ? DecorationImage(
                image: CachedNetworkImageProvider(_previewBannerUrl!),
                fit: BoxFit.cover,
              )
            : null,
      ),
      child: Stack(
        children: [
          // Dark gradient overlay for banner text readability
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colorScheme.scrim.withOpacity(0.25),
                  colorScheme.scrim.withOpacity(0.72),
                ],
              ),
            ),
          ),

          // Effect overlay preview if chosen
          if (_previewEffectUrl != null && _previewEffectUrl!.isNotEmpty)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Opacity(
                  opacity: 0.5,
                  child: CachedNetworkImage(
                    imageUrl: _previewEffectUrl!,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),

          // User Info (Avatar + Decoration + Nameplate + Badges)
          Positioned(
            left: 16,
            bottom: 16,
            right: 16,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AnymeXDecoratedAvatar(
                  avatarUrl: userAvatar,
                  decorationUrl: _previewDecorationUrl,
                  size: 56,
                  decorationScale: 1.25,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Username with optional Nameplate background
                      _buildUsernameWithNameplate(userName, colorScheme),
                      const SizedBox(height: 4),
                      Obx(() {
                        final linked =
                            _commentumService.currentUserLinkedAccounts.value;
                        return LinkedAccountsBadges(
                          linkedAccounts: linked,
                          fontSize: 10,
                          interactive: false,
                        );
                      }),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Points balance chip
          Positioned(
            top: 10,
            left: 12,
            child: Obx(() {
              final pts = _commentumService.currentUserPoints.value;
              final ptsDisplay = pts != null ? pts.displayPoints : '...';
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colorScheme.surface.withOpacity(0.65),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                      color: colorScheme.outline.withOpacity(0.2), width: 0.8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.stars_rounded,
                        size: 13, color: colorScheme.primary),
                    const SizedBox(width: 4),
                    AnymeXText(
                      '$ptsDisplay pts',
                      size: 10,
                      variant: TextVariant.bold,
                      color: colorScheme.onSurface,
                    ),
                  ],
                ),
              );
            }),
          ),

          // Live Preview Chip
          Positioned(
            top: 10,
            right: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colorScheme.surface.withOpacity(0.65),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: colorScheme.outline.withOpacity(0.2), width: 0.8),
              ),
              child: AnymeXText(
                context.l10n.livePreview2,
                size: 10,
                variant: TextVariant.semiBold,
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _resolveNameplateImageUrl(String url) {
    if (url.endsWith('.webm')) {
      return url
          .replaceAll('asset.webm', 'static.png')
          .replaceAll('.webm', '.png');
    }
    return url;
  }

  Widget _buildUsernameWithNameplate(String userName, ColorScheme colorScheme) {
    if (_previewNameplateUrl != null && _previewNameplateUrl!.isNotEmpty) {
      final imgUrl = _resolveNameplateImageUrl(_previewNameplateUrl!);
      return AnymeXContainer(
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          image: DecorationImage(
            image: CachedNetworkImageProvider(imgUrl),
            fit: BoxFit.cover,
          ),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          color: Colors.black.withOpacity(0.35),
          child: AnymeXText(
            userName,
            variant: TextVariant.bold,
            size: 15,
            color: Colors.white,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }
    return AnymeXText(
      userName,
      variant: TextVariant.bold,
      size: 16,
      color: Colors.white,
      style: const TextStyle(
        shadows: [Shadow(color: Colors.black87, blurRadius: 4)],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  Widget _buildLibraryFilterBar(ColorScheme colorScheme) {
    final totalStore = _decorations.length +
        _nameplates.length +
        _allBanners.length +
        _effects.length;
    final totalOwned = _commentumService.unlockedCustomizations.length;
    final totalWatchlist = _commentumService.watchlistCustomizations.length;

    Widget chip(_ClosetViewFilter filter, String label, IconData icon) {
      final active = _viewFilter == filter;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _viewFilter = filter),
          child: AnymeXContainer(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            borderRadius: BorderRadius.circular(10),
            color: active
                ? colorScheme.primary.withValues(alpha: 0.16)
                : colorScheme.surfaceContainer,
            border: Border.all(
              color: active
                  ? colorScheme.primary
                  : colorScheme.outlineVariant.withValues(alpha: 0.2),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: active
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: AnymeXText(
                    label,
                    size: 11,
                    variant: active ? TextVariant.bold : TextVariant.semiBold,
                    color: active
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Obx(() {
        final ownedCount = _commentumService.unlockedCustomizations.length;
        final savedCount = _commentumService.watchlistCustomizations.length;
        return Row(
          children: [
            chip(_ClosetViewFilter.store, 'Store ($totalStore)', Icons.storefront_rounded),
            const SizedBox(width: 8),
            chip(_ClosetViewFilter.owned, 'Owned (${ownedCount > 0 ? ownedCount : totalOwned})', Icons.check_circle_outline_rounded),
            const SizedBox(width: 8),
            chip(_ClosetViewFilter.watchlist, 'Watchlist (${savedCount > 0 ? savedCount : totalWatchlist})', Icons.bookmark_outline_rounded),
          ],
        );
      }),
    );
  }

  Widget _buildWatchlistBadgeButton(
      ColorScheme colorScheme, String itemId, String title, bool isOwned) {
    if (itemId.isEmpty || isOwned) return const SizedBox.shrink();
    final saved = _isWatchlisted(itemId);
    return GestureDetector(
      onTap: () => _toggleWatchlist(itemId, title),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: saved
              ? colorScheme.primary.withValues(alpha: 0.88)
              : colorScheme.surface.withValues(alpha: 0.78),
          shape: BoxShape.circle,
          border: Border.all(
            color: saved
                ? colorScheme.primary
                : colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Icon(
          saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
          size: 13,
          color: saved ? colorScheme.onPrimary : colorScheme.onSurface,
        ),
      ),
    );
  }

  // --- TAB 1: DECORATIONS ---
  Widget _buildDecorationsTab(ColorScheme colorScheme) {
    final items = _applyViewFilter(_decorations, (d) => d.id);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnymeXText(
                context.l10n.avatarDecorationsCount(items.length),
                size: 12.5,
                variant: TextVariant.semiBold,
                color: colorScheme.onSurfaceVariant,
              ),
              if (_previewDecorationUrl != null)
                GestureDetector(
                  onTap: () => setState(() => _previewDecorationUrl = null),
                  child: AnymeXText(
                    context.l10n.removeDecoration,
                    size: 12,
                    variant: TextVariant.bold,
                    color: colorScheme.error,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: AnymeXText(
                    _viewFilter == _ClosetViewFilter.owned
                        ? 'No owned decorations yet'
                        : 'No decorations saved in your watchlist',
                    color: colorScheme.onSurfaceVariant,
                    size: 13,
                  ),
                )
              : GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              childAspectRatio: 0.85,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isSelected = _previewDecorationUrl == item.url;
              final unlocked = _isUnlocked(item.id, item.pointsRequired);
              final isOwned = _isOwnedRecord(item.id);

              return GestureDetector(
                onTap: () {
                  setState(() {
                    _previewDecorationUrl = isSelected ? null : item.url;
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.outline.withOpacity(0.08),
                      width: isSelected ? 2.2 : 1.0,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(6.0),
                              child: CachedNetworkImage(
                                imageUrl: item.url,
                                fit: BoxFit.contain,
                                placeholder: (_, __) => const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                                errorWidget: (_, __, ___) =>
                                    const Icon(Icons.broken_image, size: 20),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                            child: AnymeXText(
                              item.title,
                              size: 10.5,
                              variant: isSelected
                                  ? TextVariant.bold
                                  : TextVariant.regular,
                              color: isSelected
                                  ? colorScheme.primary
                                  : colorScheme.onSurface,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!unlocked)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1.5),
                              margin: const EdgeInsets.only(bottom: 4),
                              decoration: BoxDecoration(
                                color: colorScheme.primary.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: AnymeXText(
                                '★ ${item.pointsRequired}',
                                size: 9,
                                variant: TextVariant.bold,
                                color: colorScheme.primary,
                              ),
                            ),
                        ],
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: _buildWatchlistBadgeButton(
                            colorScheme, item.id, item.title, isOwned),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // --- TAB 2: NAMEPLATES ---
  Widget _buildNameplatesTab(ColorScheme colorScheme) {
    final items = _applyViewFilter(_nameplates, (n) => n.id);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnymeXText(
                context.l10n.collectibleNameplatesCount(items.length.toString()),
                size: 12.5,
                variant: TextVariant.semiBold,
                color: colorScheme.onSurfaceVariant,
              ),
              if (_previewNameplateUrl != null)
                GestureDetector(
                  onTap: () => setState(() => _previewNameplateUrl = null),
                  child: AnymeXText(
                    context.l10n.removeNameplate,
                    size: 12,
                    variant: TextVariant.bold,
                    color: colorScheme.error,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: AnymeXText(
                    _viewFilter == _ClosetViewFilter.owned
                        ? 'No owned nameplates yet'
                        : 'No nameplates saved in your watchlist',
                    color: colorScheme.onSurfaceVariant,
                    size: 13,
                  ),
                )
              : GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 2.8,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isSelected = _previewNameplateUrl == item.url ||
                  _previewNameplateUrl == item.staticUrl;
              final unlocked = _isUnlocked(item.id, item.pointsRequired);
              final isOwned = _isOwnedRecord(item.id);
              final displayUrl = item.staticUrl ?? item.url;

              return GestureDetector(
                onTap: () {
                  setState(() {
                    _previewNameplateUrl = isSelected ? null : item.url;
                  });
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.outline.withOpacity(0.1),
                      width: isSelected ? 2.0 : 1.0,
                    ),
                  ),
                  child: Row(
                    children: [
                      if (displayUrl.isNotEmpty)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: CachedNetworkImage(
                            imageUrl: displayUrl,
                            width: 44,
                            height: 28,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) =>
                                const Icon(Icons.badge_outlined, size: 20),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnymeXText(
                              item.title,
                              size: 11.5,
                              variant: isSelected
                                  ? TextVariant.bold
                                  : TextVariant.semiBold,
                              color: isSelected
                                  ? colorScheme.primary
                                  : colorScheme.onSurface,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            AnymeXText(
                              item.category,
                              size: 9.5,
                              color: colorScheme.onSurfaceVariant,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (!unlocked)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: AnymeXText(
                            '★ ${item.pointsRequired}',
                            size: 9,
                            variant: TextVariant.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                      _buildWatchlistBadgeButton(
                          colorScheme, item.id, item.title, isOwned),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // --- TAB 3: BANNERS ---
  Widget _buildBannersTab(ColorScheme colorScheme) {
    final categories = ['All', ..._categorizedBanners.keys];
    final baseBanners = _selectedBannerCategory == 'All'
        ? _allBanners
        : (_categorizedBanners[_selectedBannerCategory] ?? <AnimeBannerItem>[]);
    final displayedBanners = _applyViewFilter(baseBanners, (b) => b.id);

    return Column(
      children: [
        // Custom URL input
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customBannerController,
                  decoration: InputDecoration(
                    hintText: context.l10n.pasteCustomImageUrl,
                    hintStyle: TextStyle(
                      color: colorScheme.onSurfaceVariant.withOpacity(0.6),
                      fontSize: 12,
                    ),
                    isDense: true,
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    filled: true,
                    fillColor: colorScheme.surfaceContainer,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: () {
                  final text = _customBannerController.text.trim();
                  if (text.isNotEmpty) {
                    setState(() => _previewBannerUrl = text);
                  }
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(context.l10n.apply, style: const TextStyle(fontSize: 12)),
              ),
              if (_previewBannerUrl != null) ...[
                const SizedBox(width: 4),
                IconButton(
                  onPressed: () {
                    setState(() {
                      _previewBannerUrl = null;
                      _customBannerController.clear();
                    });
                  },
                  icon: Icon(Icons.clear, color: colorScheme.error, size: 20),
                  tooltip: context.l10n.removeBanner,
                ),
              ],
            ],
          ),
        ),

        // Category Chips
        SizedBox(
          height: 36,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (context, index) {
              final cat = categories[index];
              final isSelected = _selectedBannerCategory == cat;
              return ChoiceChip(
                label: Text(cat, style: const TextStyle(fontSize: 11)),
                selected: isSelected,
                onSelected: (_) {
                  setState(() => _selectedBannerCategory = cat);
                },
                selectedColor: colorScheme.primary,
                labelStyle: TextStyle(
                  color: isSelected
                      ? colorScheme.onPrimary
                      : colorScheme.onSurfaceVariant,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
                backgroundColor: colorScheme.surfaceContainer,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                side: BorderSide.none,
              );
            },
          ),
        ),
        const SizedBox(height: 6),

        // Grid of Banners
        Expanded(
          child: displayedBanners.isEmpty
              ? Center(
                  child: AnymeXText(
                    _viewFilter == _ClosetViewFilter.owned
                        ? 'No owned banners yet'
                        : 'No banners saved in your watchlist',
                    color: colorScheme.onSurfaceVariant,
                    size: 13,
                  ),
                )
              : GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 16 / 9,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: displayedBanners.length,
            itemBuilder: (context, index) {
              final item = displayedBanners[index];
              final isSelected = _previewBannerUrl == item.banner;
              final isOwned = _isOwnedRecord(item.id);
              final unlocked = _isUnlocked(item.id, item.pointsRequired);

              return GestureDetector(
                onTap: () {
                  setState(() {
                    _previewBannerUrl = isSelected ? null : item.banner;
                    _customBannerController.text = _previewBannerUrl ?? '';
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary
                          : Colors.transparent,
                      width: isSelected ? 2.5 : 0,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CachedNetworkImage(
                          imageUrl: item.banner,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            color: colorScheme.surfaceContainer,
                            child: const Center(
                              child: SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          ),
                          errorWidget: (_, __, ___) => Container(
                            color: colorScheme.surfaceContainer,
                            child: const Icon(Icons.broken_image, size: 24),
                          ),
                        ),
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 3),
                            color: colorScheme.scrim.withOpacity(0.65),
                            child: Row(
                              children: [
                                Expanded(
                                  child: AnymeXText(
                                    item.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    size: 9.5,
                                    color: Colors.white,
                                    variant: TextVariant.semiBold,
                                  ),
                                ),
                                if (!unlocked && item.pointsRequired > 0)
                                  AnymeXText(
                                    '★ ${item.pointsRequired}',
                                    size: 9,
                                    variant: TextVariant.bold,
                                    color: colorScheme.primary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Positioned(
                          top: 6,
                          left: 6,
                          child: _buildWatchlistBadgeButton(
                              colorScheme, item.id, item.title, isOwned),
                        ),
                        if (isSelected)
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: colorScheme.primary,
                              ),
                              child: Icon(Icons.check,
                                  color: colorScheme.onPrimary, size: 14),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // --- TAB 4: EFFECTS ---
  Widget _buildEffectsTab(ColorScheme colorScheme) {
    final items = _applyViewFilter(_effects, (e) => e.id);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnymeXText(
                context.l10n.profileEffectsCount(items.length),
                size: 12.5,
                variant: TextVariant.semiBold,
                color: colorScheme.onSurfaceVariant,
              ),
              if (_previewEffectUrl != null)
                GestureDetector(
                  onTap: () => setState(() => _previewEffectUrl = null),
                  child: AnymeXText(
                    context.l10n.removeEffect,
                    size: 12,
                    variant: TextVariant.bold,
                    color: colorScheme.error,
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: AnymeXText(
                    _viewFilter == _ClosetViewFilter.owned
                        ? 'No owned effects yet'
                        : 'No effects saved in your watchlist',
                    color: colorScheme.onSurfaceVariant,
                    size: 13,
                  ),
                )
              : GridView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: 0.9,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
            ),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isSelected = _previewEffectUrl == item.url;
              final unlocked = _isUnlocked(item.id, item.pointsRequired);
              final isOwned = _isOwnedRecord(item.id);
              final thumb = item.thumbnailUrl ?? item.url;

              return GestureDetector(
                onTap: () {
                  setState(() {
                    _previewEffectUrl = isSelected ? null : item.url;
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.outline.withOpacity(0.08),
                      width: isSelected ? 2.0 : 1.0,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: CachedNetworkImage(
                                imageUrl: thumb,
                                fit: BoxFit.contain,
                                placeholder: (_, __) => const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  ),
                                ),
                                errorWidget: (_, __, ___) =>
                                    const Icon(Icons.auto_awesome, size: 24),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                            child: AnymeXText(
                              item.title,
                              size: 10.5,
                              variant: isSelected
                                  ? TextVariant.bold
                                  : TextVariant.regular,
                              color: isSelected
                                  ? colorScheme.primary
                                  : colorScheme.onSurface,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!unlocked)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1.5),
                              margin: const EdgeInsets.only(bottom: 4),
                              decoration: BoxDecoration(
                                color: colorScheme.primary.withOpacity(0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: AnymeXText(
                                '★ ${item.pointsRequired}',
                                size: 9,
                                variant: TextVariant.bold,
                                color: colorScheme.primary,
                              ),
                            ),
                        ],
                      ),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: _buildWatchlistBadgeButton(
                            colorScheme, item.id, item.title, isOwned),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBottomActionBar(ColorScheme colorScheme) {
    return SafeArea(
      top: false,
      bottom: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(
            top: BorderSide(color: colorScheme.outline.withOpacity(0.08)),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: AnymeXButton(
                onTap: _isSaving ? () {} : _onSavePressed,
                backgroundColor: colorScheme.primary,
                child: _isSaving
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.onPrimary,
                        ),
                      )
                    : AnymeXText(
                        context.l10n.saveEquip,
                        color: colorScheme.onPrimary,
                        variant: TextVariant.bold,
                        size: 14,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
