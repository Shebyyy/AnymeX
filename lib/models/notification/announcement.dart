class Announcement {
  final int id;
  final String appId;
  final String title;
  final String shortDescription;
  final String fullContent;
  final String category;
  final int priority;
  final bool pinned;
  final bool featured;
  final String? authorName;
  final String status;
  final DateTime? publishedAt;
  final DateTime? expiresAt;
  final int viewCount;
  final DateTime? createdAt;
  final bool isRead;

  const Announcement({
    required this.id,
    required this.appId,
    required this.title,
    required this.shortDescription,
    required this.fullContent,
    this.category = 'general',
    this.priority = 0,
    this.pinned = false,
    this.featured = false,
    this.authorName,
    this.status = 'published',
    this.publishedAt,
    this.expiresAt,
    this.viewCount = 0,
    this.createdAt,
    this.isRead = false,
  });

  factory Announcement.fromJson(Map<String, dynamic> json) {
    DateTime? tryDate(dynamic value) {
      if (value == null) return null;
      return DateTime.tryParse(value.toString());
    }

    bool parseFlag(dynamic v) => v == true || v == 1;
    return Announcement(
      id: json['id'] as int? ?? int.tryParse(json['id']?.toString() ?? '') ?? 0,
      appId: json['app_id']?.toString() ??
          json['client_id']?.toString() ??
          'anymex',
      title: json['title']?.toString() ?? '',
      shortDescription: json['short_description']?.toString() ?? '',
      fullContent: json['full_content']?.toString() ?? '',
      category: json['category']?.toString() ?? 'general',
      priority: json['priority'] is int
          ? json['priority'] as int
          : int.tryParse(json['priority']?.toString() ?? '0') ?? 0,
      pinned: parseFlag(json['pinned']),
      featured: parseFlag(json['featured']),
      authorName: json['author_name']?.toString(),
      status: json['status']?.toString() ?? 'published',
      publishedAt: tryDate(json['published_at']) ?? tryDate(json['created_at']),
      expiresAt: tryDate(json['expires_at']),
      viewCount: json['view_count'] is int
          ? json['view_count'] as int
          : int.tryParse(json['view_count']?.toString() ?? '0') ?? 0,
      createdAt: tryDate(json['created_at']),
      isRead: parseFlag(json['is_read']),
    );
  }
}
