import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/widgets/pin_entry_dialog.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_bottomsheet.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_shape.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';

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
  late final TextEditingController _avatarUrlController;
  late String _selectedColor;
  String? _pendingPin;
  bool _clearPin = false;
  bool _saving = false;

  bool get _isEditing => widget.profile != null;
  bool get _effectiveHasPin =>
      !_clearPin && (_pendingPin != null || (widget.profile?.hasPin ?? false));

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile?.name ?? '');
    _avatarUrlController =
        TextEditingController(text: widget.profile?.avatarUrl ?? '');
    _selectedColor = widget.profile?.avatarColorHex ??
        kProfileColors[ProfileService.profiles.length % kProfileColors.length];
  }

  @override
  void dispose() {
    _nameController.dispose();
    _avatarUrlController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);
    final name = _nameController.text.trim();
    final avatarUrl = _avatarUrlController.text.trim();

    if (_isEditing) {
      await ProfileService.updateProfile(
        id: widget.profile!.id,
        name: name.isNotEmpty ? name : widget.profile!.name,
        avatarColorHex: _selectedColor,
        avatarUrl: avatarUrl,
        clearAvatarUrl: avatarUrl.isEmpty,
        newPin: _pendingPin,
        clearPin: _clearPin,
      );
    } else {
      final created = await ProfileService.createProfile(
        name: name.isNotEmpty
            ? name
            : 'Profile ${ProfileService.profiles.length + 1}',
        avatarColorHex: _selectedColor,
        avatarUrl: avatarUrl.isNotEmpty ? avatarUrl : null,
        pin: _pendingPin,
      );
      if (created == null && mounted) {
        snackBar(context.l10n.maxProfilesReached);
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
      snackBar(context.l10n.pinMustBeDigits);
      return;
    }
    setState(() {
      _pendingPin = pin;
      _clearPin = false;
    });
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
            child: AnymeXShape(
              size: 72,
              color: previewColor,
              child: Center(
                child: AnymeXText(
                  displayName.isNotEmpty
                      ? displayName.characters.first.toUpperCase()
                      : '?',
                  size: 28,
                  variant: TextVariant.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameController,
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
          const SizedBox(height: 12),
          TextField(
            controller: _avatarUrlController,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              hintText: context.l10n.customAvatarUrl,
              filled: true,
              fillColor: colors.surfaceContainerHigh,
              prefixIcon: Icon(
                Icons.image_rounded,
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
              return GestureDetector(
                onTap: () => setState(() => _selectedColor = hex),
                child: AnymeXContainer(
                  width: 34,
                  height: 34,
                  color: ProfileService.parseHexColor(hex),
                  shape: BoxShape.circle,
                  border: isSelected
                      ? Border.all(color: colors.onSurface, width: 3)
                      : null,
                ),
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
              TextButton(
                onPressed: _handleSetPin,
                child: AnymeXText(
                  _effectiveHasPin
                      ? context.l10n.changePin
                      : context.l10n.setPin,
                  color: colors.primary,
                ),
              ),
              if (_effectiveHasPin)
                TextButton(
                  onPressed: () => setState(() {
                    _pendingPin = null;
                    _clearPin = true;
                  }),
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
