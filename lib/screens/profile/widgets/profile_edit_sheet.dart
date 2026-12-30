import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/widgets/pin_entry_dialog.dart';
import 'package:anymex/services/image_upload_service.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_bottomsheet.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_image.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_shape.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class ProfileEditSheet extends StatefulWidget {
  final UserProfile? profile;
  final VoidCallback onSaved;

  const ProfileEditSheet({
    super.key,
    this.profile,
    required this.onSaved,
  });

  static Future<void> show(
    BuildContext context, {
    UserProfile? profile,
    required VoidCallback onSaved,
  }) {
    return AnymeXSheet.custom(
      ProfileEditSheet(profile: profile, onSaved: onSaved),
      context,
      showDragHandle: true,
    );
  }

  @override
  State<ProfileEditSheet> createState() => _ProfileEditSheetState();
}

class _ProfileEditSheetState extends State<ProfileEditSheet> {
  late final TextEditingController _nameController;
  late String _selectedColor;
  PickedImage? _pickedImage;
  bool _clearPhoto = false;
  String? _pendingPin;
  bool _clearPin = false;
  bool _saving = false;

  bool get _isEditing => widget.profile != null;
  bool get _effectiveHasPin =>
      !_clearPin && (_pendingPin != null || (widget.profile?.hasPin ?? false));

  bool get _hasAnyPhoto {
    if (_clearPhoto) return false;
    if (_pickedImage != null) return true;
    final local = widget.profile?.localAvatarPath;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      return true;
    }
    final url = widget.profile?.avatarUrl;
    return url != null && url.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile?.name ?? '');
    _selectedColor = widget.profile?.avatarColorHex ??
        kProfileColors[ProfileService.profiles.length % kProfileColors.length];
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    try {
      final image = await PickedImageReader.pick();
      if (image == null || !mounted) return;
      setState(() {
        _pickedImage = image;
        _clearPhoto = false;
      });
    } on ImageAttachmentException catch (e) {
      if (mounted) {
        errorSnackBar(ImageAttachmentHelper.message(e, context.l10n));
      }
    } catch (_) {
      if (mounted) {
        errorSnackBar(context.l10n.imageAttachmentFailed);
      }
    }
  }

  void _uploadAvatarInBackground(int profileId, PickedImage image) {
    unawaited(() async {
      try {
        final outcome = await ImageUploader.shared.upload(
          image.bytes,
          image.fileName,
          image.mimeType,
        );
        final current = ProfileService.profiles.firstWhereOrNull(
          (p) => p.id == profileId,
        );
        if (current == null) return;
        await ProfileService.updateProfile(
          id: profileId,
          name: current.name,
          avatarColorHex: current.avatarColorHex,
          avatarUrl: outcome.url,
          localAvatarPath: current.localAvatarPath,
        );
      } catch (_) {}
    }());
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);
    final name = _nameController.text.trim();
    final picked = _pickedImage;

    if (_isEditing) {
      final id = widget.profile!.id;
      String? localPath;
      if (picked != null) {
        localPath = await ProfileService.saveLocalAvatar(
          profileId: id,
          bytes: picked.bytes,
          fileName: picked.fileName,
        );
      }
      await ProfileService.updateProfile(
        id: id,
        name: name.isNotEmpty ? name : widget.profile!.name,
        avatarColorHex: _selectedColor,
        clearAvatarUrl: _clearPhoto,
        localAvatarPath: localPath,
        clearLocalAvatarPath: _clearPhoto,
        newPin: _pendingPin,
        clearPin: _clearPin,
      );
      if (picked != null) {
        _uploadAvatarInBackground(id, picked);
      }
    } else {
      final created = await ProfileService.createProfile(
        name: name.isNotEmpty
            ? name
            : context.l10n.defaultProfileName(
                (ProfileService.profiles.length + 1).toString(),
              ),
        avatarColorHex: _selectedColor,
        pin: _pendingPin,
      );
      if (created == null) {
        if (mounted) errorSnackBar(context.l10n.maxProfilesReached);
      } else if (picked != null) {
        final localPath = await ProfileService.saveLocalAvatar(
          profileId: created.id,
          bytes: picked.bytes,
          fileName: picked.fileName,
        );
        await ProfileService.updateProfile(
          id: created.id,
          name: created.name,
          avatarColorHex: created.avatarColorHex,
          localAvatarPath: localPath,
        );
        _uploadAvatarInBackground(created.id, picked);
      }
    }

    if (!mounted) return;
    widget.onSaved();
    Navigator.of(context).pop();
  }

  Future<void> _handleDelete() async {
    final profile = widget.profile;
    if (profile == null || profile.id == 1) return;
    var confirmed = false;
    await AnymeXDialog(
      title: context.l10n.deleteProfile,
      message: context.l10n.deleteProfileConfirm,
      confirmText: context.l10n.deleteProfile,
      cancelText: context.l10n.actionCancel,
      onConfirm: () => confirmed = true,
    ).show(context);

    if (!confirmed || !mounted) return;
    await ProfileService.deleteProfile(profile.id);
    if (!mounted) return;
    widget.onSaved();
    Navigator.of(context).pop();
  }

  Future<void> _handleSetPin() async {
    final pin = await PinEntryDialog.promptNewPin(context);
    if (pin == null || !mounted) return;
    if (pin.length != 4) {
      errorSnackBar(context.l10n.pinMustBeDigits);
      return;
    }
    setState(() {
      _pendingPin = pin;
      _clearPin = false;
    });
  }

  Widget _buildAvatarPreview(Color previewColor, String displayName) {
    if (!_clearPhoto && _pickedImage != null) {
      return AnymeXImage(
        imageUrl:
            'data:${_pickedImage!.mimeType};base64,${base64Encode(_pickedImage!.bytes)}',
        width: 84,
        height: 84,
        radius: 0,
        fit: BoxFit.cover,
      );
    }
    final localPath = widget.profile?.localAvatarPath;
    if (!_clearPhoto &&
        localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      return AnymeXImage(
        imageUrl: localPath,
        width: 84,
        height: 84,
        radius: 0,
        fit: BoxFit.cover,
      );
    }
    final remoteUrl = widget.profile?.avatarUrl;
    if (!_clearPhoto && remoteUrl != null && remoteUrl.isNotEmpty) {
      return AnymeXImage(
        imageUrl: remoteUrl,
        width: 84,
        height: 84,
        fit: BoxFit.cover,
      );
    }
    return Center(
      child: AnymeXText(
        displayName.isNotEmpty
            ? displayName.characters.first.toUpperCase()
            : '?',
        size: 32,
        variant: TextVariant.bold,
        color: Colors.white,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final previewColor = ProfileService.parseHexColor(_selectedColor);
    final displayName = _nameController.text.trim();

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnymeXText(
            _isEditing ? context.l10n.editProfile : context.l10n.addProfile,
            size: 18,
            variant: TextVariant.bold,
          ),
          const SizedBox(height: 16),
          Center(
            child: Column(
              children: [
                AnymeXContainerButton(
                  onTap: _pickAvatar,
                  width: 84,
                  height: 84,
                  radius: 42,
                  child: Stack(
                    children: [
                      AnymeXShape(
                        size: 84,
                        color: previewColor,
                        child: _buildAvatarPreview(previewColor, displayName),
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
                if (_hasAnyPhoto)
                  AnymeXContainerButton(
                    onTap: () => setState(() {
                      _pickedImage = null;
                      _clearPhoto = true;
                    }),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    radius: 10,
                    child: AnymeXText(
                      context.l10n.removePhoto,
                      size: 12,
                      color: colors.error,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
            style: TextStyle(color: colors.onSurface, fontSize: 14),
            decoration: InputDecoration(
              hintText: context.l10n.profileName,
              hintStyle: TextStyle(
                color: colors.onSurfaceVariant.opaque(0.5),
                fontSize: 13,
              ),
              prefixIcon: Icon(Icons.person_rounded,
                  size: 20, color: colors.onSurfaceVariant),
              filled: true,
              fillColor: colors.surfaceContainerHighest.opaque(0.3),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colors.outline.opaque(0.2)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colors.outline.opaque(0.2)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: colors.primary, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          AnymeXText(
            context.l10n.avatarColor,
            size: 13,
            variant: TextVariant.semiBold,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: kProfileColors.map((hex) {
              final isSelected = hex == _selectedColor;
              return AnymeXContainerButton(
                onTap: () => setState(() => _selectedColor = hex),
                width: 34,
                height: 34,
                radius: 17,
                color: ProfileService.parseHexColor(hex),
                border: isSelected
                    ? BorderSide(color: colors.onSurface, width: 3)
                    : null,
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: AnymeXText(
                  context.l10n.pinLock,
                  size: 14,
                  variant: TextVariant.semiBold,
                ),
              ),
              AnymeXContainerButton(
                onTap: _handleSetPin,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                radius: 10,
                child: AnymeXText(
                  _effectiveHasPin
                      ? context.l10n.changePin
                      : context.l10n.setPin,
                  color: colors.primary,
                ),
              ),
              if (_effectiveHasPin)
                AnymeXContainerButton(
                  onTap: () => setState(() {
                    _pendingPin = null;
                    _clearPin = true;
                  }),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  radius: 10,
                  child: AnymeXText(
                    context.l10n.removePin,
                    color: colors.error,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (_isEditing && widget.profile!.id != 1) ...[
                Expanded(
                  child: AnymeXButton(
                    onTap: () {
                      if (!_saving) _handleDelete();
                    },
                    variant: ButtonVariant.outline,
                    borderColor: colors.error,
                    child: AnymeXText(
                      context.l10n.deleteProfile,
                      color: colors.error,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: AnymeXButton(
                  onTap: () {
                    if (!_saving) _handleSave();
                  },
                  variant: ButtonVariant.simple,
                  child: AnymeXText(
                    context.l10n.actionSave,
                    variant: TextVariant.bold,
                    color: colors.onPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
