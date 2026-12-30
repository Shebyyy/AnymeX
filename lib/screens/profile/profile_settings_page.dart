import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/widgets/pin_entry_dialog.dart';
import 'package:anymex/screens/profile/widgets/profile_edit_sheet.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_image.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_shape.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ProfileSettingsPage extends StatelessWidget {
  final int profileId;

  const ProfileSettingsPage({super.key, required this.profileId});

  static Future<void> open(BuildContext context, UserProfile profile) async {
    if (profile.hasPin) {
      final ok = await PinEntryDialog.verify(
        context,
        profileId: profile.id,
        profileName: profile.name,
      );
      if (!ok || !context.mounted) return;
    }
    await Get.to(() => ProfileSettingsPage(profileId: profile.id));
  }

  Widget _buildAvatar(UserProfile profile) {
    final localPath = profile.localAvatarPath;
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      return Image.file(
        File(localPath),
        width: 56,
        height: 56,
        fit: BoxFit.cover,
      );
    }
    if (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty) {
      return AnymeXImage(
        imageUrl: profile.avatarUrl!,
        width: 56,
        height: 56,
        fit: BoxFit.cover,
      );
    }
    return Center(
      child: AnymeXText(
        profile.name.isNotEmpty
            ? profile.name.characters.first.toUpperCase()
            : '?',
        size: 22,
        variant: TextVariant.bold,
        color: Colors.white,
      ),
    );
  }

  Future<void> _toggleSecrets(
    BuildContext context,
    UserProfile profile,
    bool nextValue,
  ) async {
    if (nextValue) {
      var confirmed = false;
      await AnymeXDialog(
        title: context.l10n.syncSecretsWarningTitle,
        contentWidget: AnymeXText(
          context.l10n.syncSecretsWarningBody,
          size: 13,
          color: context.colors.onSurfaceVariant,
        ),
        confirmText: context.l10n.syncSecretsEnableAction,
        cancelText: context.l10n.actionCancel,
        onConfirm: () => confirmed = true,
      ).show(context);
      if (!confirmed) return;
      await ProfileService.updateSyncPreferences(
        id: profile.id,
        syncSecretsEnabled: true,
      );
      if (PocketBaseSyncService.isSignedIn &&
          profile.id == ProfileService.activeProfileId) {
        await PocketBaseSyncService.enqueueAllLocalDataForProfile(profile.id);
        await PocketBaseSyncService.syncNow();
      }
    } else {
      await ProfileService.updateSyncPreferences(
        id: profile.id,
        syncSecretsEnabled: false,
      );
      if (!context.mounted) return;
      var deleteRemote = false;
      await AnymeXDialog(
        title: context.l10n.removeSecretsTitle,
        contentWidget: AnymeXText(
          context.l10n.removeSecretsBody,
          size: 13,
          color: context.colors.onSurfaceVariant,
        ),
        confirmText: context.l10n.removeSecretsAction,
        cancelText: context.l10n.keepSecretsAction,
        onConfirm: () => deleteRemote = true,
      ).show(context);
      if (deleteRemote) {
        final err =
            await PocketBaseSyncService.deleteProfileSecretsOnServer(profile.id);
        if (context.mounted) {
          snackBar(err ?? context.l10n.secretsDeleted);
        }
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, UserProfile profile) async {
    var confirmed = false;
    await AnymeXDialog(
      title: context.l10n.deleteProfile,
      contentWidget: AnymeXText(
        context.l10n.deleteProfileConfirm,
        size: 13,
        color: context.colors.onSurfaceVariant,
      ),
      confirmText: context.l10n.deleteProfile,
      cancelText: context.l10n.actionCancel,
      onConfirm: () => confirmed = true,
    ).show(context);
    if (!confirmed) return;
    final deleted = await ProfileService.deleteProfile(profile.id);
    if (deleted && context.mounted) {
      Get.back();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnymeXScaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Get.back(),
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: colors.onSurface,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnymeXText(
                    context.l10n.profileSettingsTitle,
                    size: 18,
                    variant: TextVariant.bold,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Obx(() {
                final profile = ProfileService.profiles.firstWhereOrNull(
                  (p) => p.id == profileId,
                );
                if (profile == null) {
                  return const SizedBox.shrink();
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              AnymeXContainer(
                padding: const EdgeInsets.all(18),
                radius: 24,
                color: colors.surfaceContainer,
                child: Row(
                  children: [
                    AnymeXShape(
                      size: 56,
                      color: ProfileService.parseHexColor(profile.avatarColorHex),
                      child: _buildAvatar(profile),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnymeXText(
                            profile.name,
                            size: 18,
                            variant: TextVariant.bold,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          AnymeXText(
                            profile.hasPin
                                ? context.l10n.pinLock
                                : context.l10n.editProfile,
                            size: 12,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                    AnymeXButton(
                      onTap: () => ProfileEditSheet.show(
                        context,
                        profile: profile,
                        onSaved: () {},
                      ),
                      variant: ButtonVariant.outline,
                      child: AnymeXText(
                        context.l10n.editProfile,
                        size: 12,
                        variant: TextVariant.semiBold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              AnymeXSectionBuilder(
                title: context.l10n.syncSection,
                margin: EdgeInsets.zero,
                children: [
                  AnymeXTile(
                    icon: Icons.vpn_key_rounded,
                    title: context.l10n.syncSecretsTitle,
                    subtitle: context.l10n.syncSecretsSubtitle,
                    showChevron: false,
                    trailing: Switch(
                      value: profile.syncSecretsEnabled,
                      onChanged: (val) => _toggleSecrets(context, profile, val),
                    ),
                    onTap: () => _toggleSecrets(
                      context,
                      profile,
                      !profile.syncSecretsEnabled,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AnymeXSectionBuilder(
                title: context.l10n.whatSyncsSection,
                margin: EdgeInsets.zero,
                children: [
                  AnymeXTile(
                    icon: Icons.person_rounded,
                    title: context.l10n.scopeProfilesTitle,
                    subtitle: context.l10n.scopeProfilesSubtitle,
                    showChevron: false,
                    trailing: Switch(
                      value: profile.syncProfilesEnabled,
                      onChanged: (val) => ProfileService.updateSyncPreferences(
                        id: profile.id,
                        syncProfilesEnabled: val,
                      ),
                    ),
                  ),
                  AnymeXTile(
                    icon: Icons.history_rounded,
                    title: context.l10n.scopeProgressTitle,
                    subtitle: context.l10n.scopeProgressSubtitle,
                    showChevron: false,
                    trailing: Switch(
                      value: profile.syncProgressEnabled,
                      onChanged: (val) => ProfileService.updateSyncPreferences(
                        id: profile.id,
                        syncProgressEnabled: val,
                      ),
                    ),
                  ),
                  AnymeXTile(
                    icon: Icons.playlist_play_rounded,
                    title: context.l10n.scopeListsTitle,
                    subtitle: context.l10n.scopeListsSubtitle,
                    showChevron: false,
                    trailing: Switch(
                      value: profile.syncListsEnabled,
                      onChanged: (val) => ProfileService.updateSyncPreferences(
                        id: profile.id,
                        syncListsEnabled: val,
                      ),
                    ),
                  ),
                  AnymeXTile(
                    icon: Icons.tune_rounded,
                    title: context.l10n.scopeSettingsTitle,
                    subtitle: context.l10n.scopeSettingsSubtitle,
                    showChevron: false,
                    trailing: Switch(
                      value: profile.syncSettingsEnabled,
                      onChanged: (val) => ProfileService.updateSyncPreferences(
                        id: profile.id,
                        syncSettingsEnabled: val,
                      ),
                    ),
                  ),
                  AnymeXTile(
                    icon: Icons.bar_chart_rounded,
                    title: context.l10n.scopeStatsTitle,
                    subtitle: context.l10n.scopeStatsSubtitle,
                    showChevron: false,
                    trailing: Switch(
                      value: profile.syncStatsEnabled,
                      onChanged: (val) => ProfileService.updateSyncPreferences(
                        id: profile.id,
                        syncStatsEnabled: val,
                      ),
                    ),
                  ),
                ],
              ),
              if (profile.id != 1) ...[
                const SizedBox(height: 20),
                AnymeXButton(
                  onTap: () => _confirmDelete(context, profile),
                  variant: ButtonVariant.outline,
                  borderColor: colors.error,
                  width: double.infinity,
                  child: AnymeXText(
                    context.l10n.deleteProfile,
                    color: colors.error,
                    variant: TextVariant.semiBold,
                  ),
                ),
              ],
            ],
          ),
        );
      }),
            ),
          ],
        ),
      ),
    );
  }
}
