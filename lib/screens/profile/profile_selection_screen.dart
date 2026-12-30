import 'dart:async';
import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/profile_sync_page.dart';
import 'package:anymex/screens/profile/widgets/pin_entry_dialog.dart';
import 'package:anymex/screens/profile/widgets/profile_edit_sheet.dart';
import 'package:anymex/services/image_upload_service.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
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
  final TextEditingController _onboardNameController = TextEditingController();
  String _onboardColor = kProfileColors.first;
  PickedImage? _onboardImage;
  String? _onboardPin;
  bool _creatingFirst = false;

  @override
  void dispose() {
    _onboardNameController.dispose();
    super.dispose();
  }

  Future<void> _pickOnboardingAvatar() async {
    try {
      final image = await PickedImageReader.pick();
      if (image == null || !mounted) return;
      setState(() => _onboardImage = image);
    } on ImageAttachmentException catch (e) {
      if (mounted) {
        snackBar(ImageAttachmentHelper.message(e, context.l10n));
      }
    } catch (_) {
      if (mounted) {
        snackBar(context.l10n.imageAttachmentFailed);
      }
    }
  }

  Future<void> _createFirstProfile() async {
    if (_creatingFirst) return;
    setState(() => _creatingFirst = true);
    final rawName = _onboardNameController.text.trim();
    final name = rawName.isNotEmpty ? rawName : 'Profile 1';
    final picked = _onboardImage;
    String? localPath;
    if (picked != null) {
      localPath = await ProfileService.saveLocalAvatar(
        profileId: 1,
        bytes: picked.bytes,
        fileName: picked.fileName,
      );
    }
    await ProfileService.updateProfile(
      id: 1,
      name: name,
      avatarColorHex: _onboardColor,
      localAvatarPath: localPath,
      newPin: _onboardPin,
    );
    if (picked != null) {
      unawaited(() async {
        try {
          final outcome = await ImageUploader.shared.upload(
            picked.bytes,
            picked.fileName,
            picked.mimeType,
          );
          final current = ProfileService.profiles.firstWhereOrNull(
            (p) => p.id == 1,
          );
          if (current == null) return;
          await ProfileService.updateProfile(
            id: 1,
            name: current.name,
            avatarColorHex: current.avatarColorHex,
            avatarUrl: outcome.url,
            localAvatarPath: current.localAvatarPath,
          );
        } catch (_) {}
      }());
    }
    if (!mounted) return;
    await widget.onProfileSelected(ProfileService.activeProfile);
    if (mounted) setState(() => _creatingFirst = false);
  }

  Widget _buildOnboarding(BuildContext context) {
    final colors = context.colors;
    final displayName = _onboardNameController.text.trim();
    final previewColor = ProfileService.parseHexColor(_onboardColor);

    return AnymeXScaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnymeXText(
                    context.l10n.setupProfileTitle,
                    size: 24,
                    variant: TextVariant.bold,
                  ),
                  const SizedBox(height: 24),
                  GestureDetector(
                    onTap: _pickOnboardingAvatar,
                    child: Stack(
                      children: [
                        AnymeXShape(
                          size: 96,
                          color: previewColor,
                          child: _onboardImage != null
                              ? Image.memory(
                                  _onboardImage!.bytes,
                                  width: 96,
                                  height: 96,
                                  fit: BoxFit.cover,
                                )
                              : Center(
                                  child: AnymeXText(
                                    displayName.isNotEmpty
                                        ? displayName.characters.first
                                            .toUpperCase()
                                        : '?',
                                    size: 36,
                                    variant: TextVariant.bold,
                                    color: Colors.white,
                                  ),
                                ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: AnymeXContainer(
                            padding: const EdgeInsets.all(6),
                            color: colors.primaryContainer,
                            shape: BoxShape.circle,
                            child: Icon(
                              Icons.photo_camera_rounded,
                              size: 16,
                              color: colors.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _onboardNameController,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: context.l10n.profileName,
                      filled: true,
                      fillColor: colors.surfaceContainerHigh,
                      prefixIcon: Icon(
                        Icons.person_rounded,
                        size: 19,
                        color: colors.onSurfaceVariant,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(18),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: kProfileColors.map((hex) {
                      final isSelected = hex == _onboardColor;
                      return GestureDetector(
                        onTap: () => setState(() => _onboardColor = hex),
                        child: AnymeXContainer(
                          width: 32,
                          height: 32,
                          color: ProfileService.parseHexColor(hex),
                          shape: BoxShape.circle,
                          border: isSelected
                              ? Border.all(color: colors.onSurface, width: 3)
                              : null,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  TextButton.icon(
                    onPressed: () async {
                      final pin = await PinEntryDialog.promptNewPin(context);
                      if (pin != null && mounted) {
                        setState(() => _onboardPin = pin);
                      }
                    },
                    icon: Icon(
                      Icons.lock_rounded,
                      size: 16,
                      color: colors.primary,
                    ),
                    label: AnymeXText(
                      _onboardPin != null
                          ? context.l10n.changePin
                          : context.l10n.setPin,
                      color: colors.primary,
                      variant: TextVariant.semiBold,
                    ),
                  ),
                  const SizedBox(height: 18),
                  AnymeXButton(
                    onTap: () {
                      if (!_creatingFirst) _createFirstProfile();
                    },
                    variant: ButtonVariant.simple,
                    width: double.infinity,
                    child: AnymeXText(
                      context.l10n.addProfile,
                      variant: TextVariant.bold,
                      color: colors.onPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton.icon(
                    onPressed: () => Get.to(() => const ProfileSyncPage()),
                    icon: Icon(
                      Icons.cloud_sync_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                    label: AnymeXText(
                      context.l10n.cloudSyncTitle,
                      color: colors.primary,
                      variant: TextVariant.semiBold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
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
    if (widget.isOnboarding) {
      return _buildOnboarding(context);
    }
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
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () => Get.to(() => const ProfileSyncPage()),
                icon: Icon(
                  Icons.cloud_sync_rounded,
                  size: 18,
                  color: colors.primary,
                ),
                label: AnymeXText(
                  context.l10n.cloudSyncTitle,
                  color: colors.primary,
                  variant: TextVariant.semiBold,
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
