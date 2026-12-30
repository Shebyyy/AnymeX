import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/widgets/pin_entry_dialog.dart';
import 'package:anymex/screens/profile/widgets/profile_edit_sheet.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_image.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_shape.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ProfileSelectionScreen extends StatefulWidget {
  final Future<void> Function(UserProfile profile) onProfileSelected;
  final bool showBackButton;
  final bool isOnboarding;

  const ProfileSelectionScreen({
    super.key,
    required this.onProfileSelected,
    this.showBackButton = false,
    this.isOnboarding = false,
  });

  @override
  State<ProfileSelectionScreen> createState() => _ProfileSelectionScreenState();
}

class _ProfileSelectionScreenState extends State<ProfileSelectionScreen> {
  bool _editMode = false;
  bool _switching = false;

  @override
  void initState() {
    super.initState();
    if (widget.isOnboarding) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ProfileEditSheet.show(
          context,
          profile: ProfileService.activeProfile,
          onSaved: () {
            if (mounted) setState(() {});
          },
        );
      });
    }
  }

  Future<void> _onTapProfile(UserProfile profile) async {
    if (_switching) return;
    if (_editMode) {
      await ProfileEditSheet.show(
        context,
        profile: profile,
        onSaved: () {
          if (mounted) setState(() {});
        },
      );
      return;
    }

    if (profile.hasPin) {
      final ok = await PinEntryDialog.verify(
        context,
        profileId: profile.id,
        profileName: profile.name,
      );
      if (!mounted) return;
      if (!ok) {
        snackBar(context.l10n.invalidPin);
        return;
      }
    }

    setState(() => _switching = true);
    try {
      await widget.onProfileSelected(profile);
    } finally {
      if (mounted) {
        setState(() => _switching = false);
      }
    }
  }

  Future<void> _onAddProfile() async {
    await ProfileEditSheet.show(
      context,
      onSaved: () {
        if (mounted) setState(() {});
      },
    );
  }

  Widget _buildAvatarContent(UserProfile profile) {
    final localPath = profile.localAvatarPath;
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      return Image.file(
        File(localPath),
        width: 92,
        height: 92,
        fit: BoxFit.cover,
      );
    }
    if (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty) {
      return AnymeXImage(
        imageUrl: profile.avatarUrl!,
        width: 92,
        height: 92,
        fit: BoxFit.cover,
      );
    }
    return Center(
      child: AnymeXText(
        profile.name.isNotEmpty
            ? profile.name.characters.first.toUpperCase()
            : '?',
        size: 36,
        variant: TextVariant.bold,
        color: Colors.white,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return AnymeXScaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 0),
              child: Row(
                children: [
                  if (widget.showBackButton)
                    IconButton(
                      onPressed: () => Get.back(),
                      icon: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: colors.onSurface,
                        size: 20,
                      ),
                    )
                  else
                    const SizedBox(width: 48),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => setState(() => _editMode = !_editMode),
                    icon: Icon(
                      _editMode ? Icons.check_rounded : Icons.edit_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                    label: AnymeXText(
                      _editMode
                          ? context.l10n.actionDone
                          : context.l10n.editProfile,
                      color: colors.primary,
                      variant: TextVariant.semiBold,
                    ),
                  ),
                ],
              ),
            ),
            const Spacer(),
            AnymeXText(
              widget.isOnboarding
                  ? context.l10n.setupProfileTitle
                  : (_editMode
                      ? context.l10n.manageProfiles
                      : context.l10n.whosWatching),
              size: 24,
              variant: TextVariant.bold,
            ),
            const SizedBox(height: 28),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Obx(() {
                final items = ProfileService.profiles;
                final canAdd = ProfileService.canAddProfile;

                return Wrap(
                  spacing: 24,
                  runSpacing: 24,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final profile in items) _buildProfileCard(profile),
                    if (canAdd) _buildAddCard(),
                  ],
                );
              }),
            ),
            if (widget.isOnboarding) ...[
              const SizedBox(height: 36),
              AnymeXButton(
                onTap: () => _onTapProfile(ProfileService.activeProfile),
                variant: ButtonVariant.simple,
                child: AnymeXText(
                  context.l10n.actionDone,
                  variant: TextVariant.bold,
                  color: colors.onPrimary,
                ),
              ),
            ],
            const Spacer(flex: 2),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileCard(UserProfile profile) {
    final bg = ProfileService.parseHexColor(profile.avatarColorHex);
    final isActive = profile.id == ProfileService.activeProfileId;

    return InkWell(
      onTap: () => _onTapProfile(profile),
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 108,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              children: [
                AnymeXShape(
                  size: 92,
                  color: bg,
                  child: _buildAvatarContent(profile),
                ),
                if (_editMode)
                  Positioned.fill(
                    child: AnymeXShape(
                      size: 92,
                      color: Colors.black.withValues(alpha: 0.45),
                      child: const Center(
                        child: Icon(
                          Icons.edit_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                  )
                else if (profile.hasPin)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.lock_rounded,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            AnymeXText(
              profile.name,
              size: 14,
              variant: isActive ? TextVariant.bold : TextVariant.semiBold,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddCard() {
    final colors = context.colors;
    return InkWell(
      onTap: _onAddProfile,
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 108,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnymeXShape(
              size: 92,
              color: colors.surfaceContainerHighest,
              child: Center(
                child: Icon(
                  Icons.add_rounded,
                  size: 36,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: 10),
            AnymeXText(
              context.l10n.addProfile,
              size: 14,
              variant: TextVariant.semiBold,
              color: colors.onSurfaceVariant,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
