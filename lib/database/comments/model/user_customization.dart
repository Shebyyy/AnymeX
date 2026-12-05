class CustomizationItem {
  final String id;
  final String type; // 'decoration', 'nameplate', 'banner', 'effect'
  final String title;
  final String category;
  final String url;
  final String? file;
  final String? assetId;
  final String? description;
  final int pointsRequired;
  final String? staticUrl;
  final String? webmUrl;
  final String? thumbnailUrl;
  final List<dynamic>? effects;
  final Map<String, dynamic> metadata;
  final bool unlocked;
  final bool watchlisted;
  final bool equipped;

  const CustomizationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.category,
    required this.url,
    this.file,
    this.assetId,
    this.description,
    this.pointsRequired = 0,
    this.staticUrl,
    this.webmUrl,
    this.thumbnailUrl,
    this.effects,
    this.metadata = const {},
    this.unlocked = false,
    this.watchlisted = false,
    this.equipped = false,
  });

  static bool _parseBool(dynamic v) =>
      v == true || v == 1 || v?.toString().toLowerCase() == 'true';

  factory CustomizationItem.fromJson(Map<String, dynamic> json) {
    final meta = json['metadata'] is Map
        ? Map<String, dynamic>.from(json['metadata'])
        : <String, dynamic>{};
    return CustomizationItem(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'decoration',
      title: json['title']?.toString() ?? '',
      category: json['category']?.toString() ?? 'General',
      url: json['url']?.toString() ?? json['banner']?.toString() ?? '',
      file: json['file']?.toString(),
      assetId: json['asset_id']?.toString(),
      description: json['description']?.toString(),
      pointsRequired: json['points_required'] is int
          ? json['points_required']
          : int.tryParse(json['points_required']?.toString() ?? '0') ?? 0,
      staticUrl:
          json['static_url']?.toString() ?? meta['static_url']?.toString(),
      webmUrl: json['webm_url']?.toString() ?? json['url']?.toString(),
      thumbnailUrl: json['thumbnail_url']?.toString() ??
          meta['thumbnailPreviewSrc']?.toString(),
      effects: json['effects'] is List
          ? json['effects']
          : (meta['effects'] is List ? meta['effects'] : null),
      metadata: meta,
      unlocked: _parseBool(json['unlocked']),
      watchlisted: _parseBool(json['watchlisted']),
      equipped: _parseBool(json['equipped']),
    );
  }
}

class AvatarDecorationItem {
  final String id;
  final String title;
  final String file;
  final String url;
  final int size;
  final String category;
  final int pointsRequired;

  const AvatarDecorationItem({
    required this.id,
    required this.title,
    required this.file,
    required this.url,
    required this.size,
    this.category = 'General',
    this.pointsRequired = 0,
  });

  factory AvatarDecorationItem.fromJson(Map<String, dynamic> json) {
    return AvatarDecorationItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      file: json['file']?.toString() ?? '',
      url: json['url']?.toString() ?? '',
      size: json['size'] is int
          ? json['size']
          : int.tryParse(json['size']?.toString() ?? '0') ?? 0,
      category: json['category']?.toString() ?? 'General',
      pointsRequired: json['points_required'] is int
          ? json['points_required']
          : int.tryParse(json['points_required']?.toString() ?? '0') ?? 0,
    );
  }
}

class AnimeBannerItem {
  final String id;
  final String title;
  final String banner;
  final String author;
  final String series;
  final int pointsRequired;

  const AnimeBannerItem({
    this.id = '',
    required this.title,
    required this.banner,
    required this.author,
    required this.series,
    this.pointsRequired = 0,
  });

  factory AnimeBannerItem.fromJson(Map<String, dynamic> json,
      {String series = 'General'}) {
    return AnimeBannerItem(
      id: json['id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      banner: json['banner']?.toString() ?? json['url']?.toString() ?? '',
      author: json['author']?.toString() ?? '',
      series: json['category']?.toString() ?? series,
      pointsRequired: json['points_required'] is int
          ? json['points_required']
          : int.tryParse(json['points_required']?.toString() ?? '0') ?? 0,
    );
  }
}
