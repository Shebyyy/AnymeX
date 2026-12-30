const int kMaxProfiles = 6;

const List<String> kProfileColors = [
  '#1E88E5',
  '#E53935',
  '#43A047',
  '#FB8C00',
  '#8E24AA',
  '#00ACC1',
  '#F4511E',
  '#3949AB',
  '#C0CA33',
  '#D81B60',
  '#00897B',
  '#5E35B1',
  '#7CB342',
  '#039BE5',
  '#FFB300',
  '#6D4C41',
];

class UserProfile {
  final int id;
  final String name;
  final String avatarColorHex;
  final String? avatarUrl;
  final String? localAvatarPath;
  final String? pinSalt;
  final String? pinHash;
  final String createdAt;

  const UserProfile({
    required this.id,
    required this.name,
    this.avatarColorHex = '#1E88E5',
    this.avatarUrl,
    this.localAvatarPath,
    this.pinSalt,
    this.pinHash,
    this.createdAt = '',
  });

  bool get hasPin =>
      pinSalt != null &&
      pinSalt!.isNotEmpty &&
      pinHash != null &&
      pinHash!.isNotEmpty;

  UserProfile copyWith({
    int? id,
    String? name,
    String? avatarColorHex,
    String? avatarUrl,
    bool clearAvatarUrl = false,
    String? localAvatarPath,
    bool clearLocalAvatarPath = false,
    String? pinSalt,
    String? pinHash,
    bool clearPin = false,
    String? createdAt,
  }) {
    return UserProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      avatarColorHex: avatarColorHex ?? this.avatarColorHex,
      avatarUrl: clearAvatarUrl ? null : (avatarUrl ?? this.avatarUrl),
      localAvatarPath: clearLocalAvatarPath
          ? null
          : (localAvatarPath ?? this.localAvatarPath),
      pinSalt: clearPin ? null : (pinSalt ?? this.pinSalt),
      pinHash: clearPin ? null : (pinHash ?? this.pinHash),
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'avatarColorHex': avatarColorHex,
      'avatarUrl': avatarUrl,
      'localAvatarPath': localAvatarPath,
      'pinSalt': pinSalt,
      'pinHash': pinHash,
      'createdAt': createdAt,
    };
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: (json['id'] as num?)?.toInt() ?? 1,
      name: (json['name'] as String?)?.trim().isNotEmpty == true
          ? (json['name'] as String).trim()
          : 'Profile 1',
      avatarColorHex: (json['avatarColorHex'] as String?)?.isNotEmpty == true
          ? json['avatarColorHex'] as String
          : '#1E88E5',
      avatarUrl: (json['avatarUrl'] as String?)?.trim().isNotEmpty == true
          ? (json['avatarUrl'] as String).trim()
          : null,
      localAvatarPath:
          (json['localAvatarPath'] as String?)?.trim().isNotEmpty == true
              ? (json['localAvatarPath'] as String).trim()
              : null,
      pinSalt: json['pinSalt'] as String?,
      pinHash: json['pinHash'] as String?,
      createdAt: (json['createdAt'] as String?) ?? '',
    );
  }
}
