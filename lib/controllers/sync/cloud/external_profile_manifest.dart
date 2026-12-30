import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/services/profile_service.dart';

class ExternalProfileManifest {
  final int activeProfileId;
  final List<UserProfile> profiles;

  const ExternalProfileManifest({
    required this.activeProfileId,
    required this.profiles,
  });

  factory ExternalProfileManifest.fromLocal() {
    return ExternalProfileManifest(
      activeProfileId: ProfileService.activeProfileId,
      profiles: ProfileService.profiles.map(_sanitize).toList(),
    );
  }

  factory ExternalProfileManifest.fromJson(Map<String, dynamic> json) {
    final list = (json['profiles'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => UserProfile.fromJson(Map<String, dynamic>.from(e)))
        .toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final savedActive = (json['activeProfileId'] as num?)?.toInt() ?? 1;
    return ExternalProfileManifest(
      activeProfileId: list.any((p) => p.id == savedActive)
          ? savedActive
          : (list.isNotEmpty ? list.first.id : 1),
      profiles: list,
    );
  }

  Map<String, dynamic> toJson() => {
        'activeProfileId': activeProfileId,
        'profiles': profiles.map((p) => p.toJson()).toList(),
      };

  static UserProfile _sanitize(UserProfile profile) {
    if (profile.syncSecretsEnabled) return profile;
    return UserProfile(
      id: profile.id,
      name: profile.name,
      avatarColorHex: profile.avatarColorHex,
      avatarUrl: profile.avatarUrl,
      createdAt: profile.createdAt,
      syncSecretsEnabled: profile.syncSecretsEnabled,
      syncProfilesEnabled: profile.syncProfilesEnabled,
      syncProgressEnabled: profile.syncProgressEnabled,
      syncListsEnabled: profile.syncListsEnabled,
      syncSettingsEnabled: profile.syncSettingsEnabled,
      syncStatsEnabled: profile.syncStatsEnabled,
    );
  }
}
