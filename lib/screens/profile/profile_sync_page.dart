import 'dart:convert';
import 'dart:io';

import 'package:anymex/controllers/sync/sync_coordinator.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/external_sync_view.dart';
import 'package:anymex/screens/profile/profile_settings_page.dart';
import 'package:anymex/screens/profile/qr_login_devices_page.dart';
import 'package:anymex/screens/profile/sync_handoff_dialog.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/services/sync_error.dart';
import 'package:anymex/utils/function.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_image.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_progress.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_shape.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/common/anymex_pills.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class ProfileSyncPage extends StatefulWidget {
  const ProfileSyncPage({super.key});

  @override
  State<ProfileSyncPage> createState() => _ProfileSyncPageState();
}

class _ProfileSyncPageState extends State<ProfileSyncPage> {
  final _usernameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final Map<String, String> _fieldErrors = {};
  bool _isSignUp = false;
  bool _busy = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  SyncBackend _backendTab = SyncBackend.ourCloud;
  SyncHandoffDirection? _pendingHandoffDirection;

  @override
  void initState() {
    super.initState();
    _backendTab = SyncCoordinator.isExternalActive
        ? SyncBackend.external
        : SyncBackend.ourCloud;
    if (PocketBaseSyncService.isSignedIn) {
      PocketBaseSyncService.checkServerHealth();
      PocketBaseSyncService.loadDevices();
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _showSyncError(SyncError error, {Map<String, String>? fields}) {
    final message = error.message(context);
    String? field = fields?[error.kind.name];
    if (field != null && mounted) {
      setState(() => _fieldErrors[field] = message);
    }
    errorSnackBar(message);
  }

  bool _validateAuth() {
    _fieldErrors.clear();
    final username = _usernameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;

    SyncError? error;
    if (_isSignUp && username.isEmpty) {
      error = const SyncError(SyncErrorKind.nameRequired);
    } else if (email.isEmpty) {
      error = const SyncError(SyncErrorKind.emailRequired);
    } else if (!_isValidEmail(email)) {
      error = const SyncError(SyncErrorKind.emailInvalid);
    } else if (password.isEmpty) {
      error = const SyncError(SyncErrorKind.passwordRequired);
    } else if (_isSignUp && password.length < 8) {
      error = const SyncError(SyncErrorKind.passwordTooShort, minLength: 8);
    } else if (_isSignUp && password != confirm) {
      error = const SyncError(SyncErrorKind.passwordsMismatch);
    }

    if (error != null) {
      _showSyncError(error, fields: const {
        'nameRequired': 'username',
        'emailRequired': 'email',
        'emailInvalid': 'email',
        'passwordRequired': 'password',
        'passwordTooShort': 'password',
        'passwordsMismatch': 'confirm',
      });
      return false;
    }
    return true;
  }

  bool _isValidEmail(String value) {
    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value);
  }

  Future<void> _submitAuth() async {
    if (_busy || !_validateAuth()) return;
    if (SyncCoordinator.isExternalActive && _pendingHandoffDirection == null) {
      final direction = await SyncHandoffDialog.ask(context);
      if (direction == null || !mounted) return;
      _pendingHandoffDirection = direction;
    }
    setState(() => _busy = true);
    final err = _isSignUp
        ? await PocketBaseSyncService.signUp(
            username: _usernameController.text.trim(),
            email: _emailController.text.trim(),
            password: _passwordController.text,
            passwordConfirm: _confirmController.text,
            handoffDirection: _pendingHandoffDirection,
          )
        : await PocketBaseSyncService.signIn(
            email: _emailController.text.trim(),
            password: _passwordController.text,
            handoffDirection: _pendingHandoffDirection,
          );
    _pendingHandoffDirection = null;
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      _showSyncError(err, fields: const {
        'nameRequired': 'username',
        'emailRequired': 'email',
        'emailInvalid': 'email',
        'emailInUse': 'email',
        'passwordRequired': 'password',
        'passwordTooShort': 'password',
        'passwordsMismatch': 'confirm',
      });
    } else {
      successSnackBar(
        _isSignUp ? context.l10n.accountCreated : context.l10n.signedIn,
      );
    }
  }

  Future<void> _forgotPassword() async {
    if (_busy) return;
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      _showSyncError(const SyncError(SyncErrorKind.emailRequired),
          fields: const {'emailRequired': 'email'});
      return;
    }
    if (!_isValidEmail(email)) {
      _showSyncError(const SyncError(SyncErrorKind.emailInvalid),
          fields: const {'emailInvalid': 'email'});
      return;
    }
    setState(() => _busy = true);
    final err = await PocketBaseSyncService.requestPasswordReset(email);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      _showSyncError(err);
    } else {
      successSnackBar(context.l10n.resetEmailSent);
    }
  }

  Future<void> _sendResetForCurrentAccount() async {
    final email = PocketBaseSyncService.userEmailRx.value?.trim() ?? '';
    if (email.isEmpty) return;
    final err = await PocketBaseSyncService.requestPasswordReset(email);
    if (!mounted) return;
    if (err != null) {
      _showSyncError(err);
    } else {
      successSnackBar(context.l10n.resetEmailSent);
    }
  }

  Future<void> _editUsername() async {
    final ctrl = TextEditingController(
      text: PocketBaseSyncService.usernameRx.value ?? '',
    );
    var saved = false;
    await AnymeXDialog(
      title: context.l10n.editUsername,
      confirmText: context.l10n.actionSave,
      cancelText: context.l10n.actionCancel,
      contentWidget: _buildField(
        context,
        controller: ctrl,
        autofocus: true,
        label: context.l10n.usernameLabel,
        icon: Icons.alternate_email_rounded,
      ),
      onConfirm: () => saved = true,
    ).show(context);

    final nextName = ctrl.text.trim();
    ctrl.dispose();
    if (!saved || !mounted) return;
    if (nextName.isEmpty) {
      errorSnackBar(context.l10n.syncNameRequired);
      return;
    }
    final err = await PocketBaseSyncService.updateUsername(nextName);
    if (err != null && mounted) {
      _showSyncError(err);
    } else if (mounted) {
      successSnackBar(context.l10n.settingsSavedSuccessfully);
    }
  }

  Future<void> _changeEmail() async {
    final ctrl = TextEditingController();
    var saved = false;
    await AnymeXDialog(
      title: context.l10n.changeEmail,
      confirmText: context.l10n.actionSave,
      cancelText: context.l10n.actionCancel,
      contentWidget: _buildField(
        context,
        controller: ctrl,
        autofocus: true,
        keyboardType: TextInputType.emailAddress,
        label: context.l10n.changeEmailHint,
        icon: Icons.email_rounded,
      ),
      onConfirm: () => saved = true,
    ).show(context);

    final nextEmail = ctrl.text.trim();
    ctrl.dispose();
    if (!saved || !mounted) return;
    if (nextEmail.isEmpty) {
      errorSnackBar(context.l10n.syncEmailRequired);
      return;
    }
    if (!_isValidEmail(nextEmail)) {
      errorSnackBar(context.l10n.syncEmailInvalid);
      return;
    }
    final err = await PocketBaseSyncService.requestEmailChange(nextEmail);
    if (!mounted) return;
    if (err != null) {
      _showSyncError(err);
    } else {
      successSnackBar(context.l10n.changeEmailSent);
    }
  }

  Future<void> _editServerUrl() async {
    final ctrl = TextEditingController(
      text: PocketBaseSyncService.serverUrlRx.value,
    );
    var saved = false;
    await AnymeXDialog(
      title: context.l10n.customServerUrl,
      confirmText: context.l10n.saveServerUrl,
      cancelText: context.l10n.actionCancel,
      contentWidget: _buildField(
        context,
        controller: ctrl,
        keyboardType: TextInputType.url,
        label: PocketBaseSyncService.defaultServerUrl,
        icon: Icons.dns_rounded,
      ),
      onConfirm: () => saved = true,
    ).show(context);

    final nextUrl = ctrl.text.trim();
    ctrl.dispose();
    if (!saved || !mounted || nextUrl.isEmpty) return;
    final err = await PocketBaseSyncService.setCustomServerUrl(nextUrl);
    if (!mounted) return;
    if (err != null) {
      _showSyncError(err);
    } else {
      successSnackBar(context.l10n.settingsSavedSuccessfully);
    }
  }

  Future<void> _exportBackup() async {
    final dialogTitle = context.l10n.exportLocalBackup;
    try {
      final raw = await PocketBaseSyncService.exportBackupJson();
      final bytes = utf8.encode(raw);
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: dialogTitle,
        fileName: 'anymex_backup.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (savedPath != null && mounted) {
        successSnackBar(context.l10n.backupExported);
      }
    } catch (e) {
      debugPrint('[ProfileSyncPage] export backup failed: $e');
      if (mounted) errorSnackBar(context.l10n.syncBackupExportFailed);
    }
  }

  Future<void> _importBackup() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;
      final file = picked.files.first;
      final raw = file.bytes != null
          ? utf8.decode(file.bytes!)
          : await File(file.path!).readAsString();
      await PocketBaseSyncService.importBackupJson(raw);
      if (mounted) successSnackBar(context.l10n.backupImported);
    } catch (e) {
      debugPrint('[ProfileSyncPage] import backup failed: $e');
      if (mounted) errorSnackBar(context.l10n.syncBackupImportFailed);
    }
  }

  Future<void> _deleteAccount() async {
    var confirmed = false;
    await AnymeXDialog(
      title: context.l10n.deleteAccount,
      contentWidget: AnymeXText(
        context.l10n.deleteAccountConfirm,
        size: 13,
        color: context.colors.onSurfaceVariant,
      ),
      confirmText: context.l10n.deleteAccount,
      cancelText: context.l10n.actionCancel,
      onConfirm: () => confirmed = true,
    ).show(context);
    if (!confirmed || !mounted) return;
    final err = await PocketBaseSyncService.deleteAccount();
    if (!mounted) return;
    if (err != null) {
      _showSyncError(err);
    } else {
      successSnackBar(context.l10n.accountDeleted);
    }
  }

  String _statusLabel(BuildContext context) {
    final pending = PocketBaseSyncService.pendingCountRx.value;
    return switch (PocketBaseSyncService.statusRx.value) {
      SyncConnectionState.signedOut => context.l10n.accountSyncSignedOut,
      SyncConnectionState.synced => context.l10n.cloudSyncSynced,
      SyncConnectionState.syncing => context.l10n.cloudSyncSyncing,
      SyncConnectionState.offline =>
        context.l10n.cloudSyncOffline(pending.toString()),
    };
  }

  String _formatLastSync(BuildContext context) {
    final raw = PocketBaseSyncService.lastSyncAtRx.value;
    if (raw == null || raw.isEmpty) return context.l10n.neverSynced;
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return context.l10n.neverSynced;
    return DateFormat('MMM d, h:mm a').format(dt);
  }

  Widget _buildAvatar(UserProfile profile) {
    final localPath = profile.localAvatarPath;
    if (localPath != null &&
        localPath.isNotEmpty &&
        File(localPath).existsSync()) {
      return AnymeXImage(
        imageUrl: localPath,
        width: 40,
        height: 40,
        radius: 0,
        fit: BoxFit.cover,
      );
    }
    if (profile.avatarUrl != null && profile.avatarUrl!.isNotEmpty) {
      return AnymeXImage(
        imageUrl: profile.avatarUrl!,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
      );
    }
    return Center(
      child: AnymeXText(
        profile.name.isNotEmpty
            ? profile.name.characters.first.toUpperCase()
            : '?',
        size: 16,
        variant: TextVariant.bold,
        color: Colors.white,
      ),
    );
  }

  Widget _buildStatusCard(BuildContext context) {
    final colors = context.colors;
    final displayName = PocketBaseSyncService.displayName;
    return AnymeXContainer(
      padding: const EdgeInsets.all(20),
      radius: 24,
      color: colors.surfaceContainer,
      child: Row(
        children: [
          AnymeXShape(
            size: 64,
            color: colors.primaryContainer,
            child: Center(
              child: AnymeXText(
                displayName.characters.first.toUpperCase(),
                size: 26,
                variant: TextVariant.bold,
                color: colors.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnymeXText(
                  '@$displayName',
                  size: 18,
                  variant: TextVariant.bold,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                AnymeXContainer(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  color: colors.primary.opaque(0.14, iReallyMeanIt: true),
                  child: AnymeXText(
                    _statusLabel(context),
                    size: 12,
                    variant: TextVariant.semiBold,
                    color: colors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignedInView(BuildContext context) {
    final colors = context.colors;
    final displayName = PocketBaseSyncService.displayName;
    final pending = PocketBaseSyncService.pendingCountRx.value;
    final profiles = ProfileService.profiles;
    final activeId = ProfileService.activeProfileId;
    final pingMs = PocketBaseSyncService.serverPingMsRx.value;
    final deviceCount = PocketBaseSyncService.devicesRx.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildStatusCard(context),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.syncSection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.sync_rounded,
              title: context.l10n.syncNow,
              subtitle:
                  '${context.l10n.lastSynced}: ${_formatLastSync(context)}',
              onTap: () => PocketBaseSyncService.syncNow(),
            ),
            AnymeXTile(
              icon: Icons.cloud_upload_rounded,
              title: context.l10n.pendingChanges,
              subtitle: '$pending',
              showChevron: false,
              trailing: AnymeXContainerButton(
                onTap: () => PocketBaseSyncService.syncNow(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                radius: 12,
                color: colors.primary.opaque(0.12, iReallyMeanIt: true),
                child: AnymeXText(
                  context.l10n.retryQueue,
                  size: 12,
                  color: colors.primary,
                  variant: TextVariant.semiBold,
                ),
              ),
            ),
            AnymeXTile.toggle(
              icon: Icons.autorenew_rounded,
              title: context.l10n.autoSyncLabel,
              subtitle: context.l10n.autoSyncSubtitle,
              value: PocketBaseSyncService.autoSyncRx.value,
              onChanged: PocketBaseSyncService.setAutoSync,
            ),
            AnymeXTile.toggle(
              icon: Icons.wifi_rounded,
              title: context.l10n.wifiOnlySyncLabel,
              subtitle: context.l10n.wifiOnlySyncSubtitle,
              value: PocketBaseSyncService.wifiOnlyRx.value,
              onChanged: PocketBaseSyncService.setWifiOnly,
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.devicesAndLoginSection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.qr_code_scanner_rounded,
              title: context.l10n.scanQrToLogin,
              subtitle: context.l10n.scanQrToLoginSubtitle,
              onTap: () => navigate(() => const QrLoginDevicesPage()),
            ),
            AnymeXTile(
              icon: Icons.devices_rounded,
              title: context.l10n.loggedInDevices,
              subtitle:
                  context.l10n.activeSessionsCount(deviceCount.toString()),
              onTap: () => navigate(() => const QrLoginDevicesPage()),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.profilesTitle,
          margin: EdgeInsets.zero,
          children: [
            for (final profile in profiles)
              AnymeXTile(
                leading: AnymeXShape(
                  size: 40,
                  color: ProfileService.parseHexColor(profile.avatarColorHex),
                  child: _buildAvatar(profile),
                ),
                title: profile.name,
                subtitle:
                    profile.id == activeId ? context.l10n.currentLabel : null,
                trailing: profile.hasPin
                    ? Icon(
                        Icons.lock_rounded,
                        size: 18,
                        color: colors.onSurfaceVariant,
                      )
                    : null,
                onTap: () => ProfileSettingsPage.open(context, profile),
              ),
          ],
        ),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.backupAndRecoverySection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.upload_file_rounded,
              title: context.l10n.exportLocalBackup,
              subtitle: context.l10n.exportLocalBackupSubtitle,
              onTap: _exportBackup,
            ),
            AnymeXTile(
              icon: Icons.download_rounded,
              title: context.l10n.importLocalBackup,
              subtitle: context.l10n.importLocalBackupSubtitle,
              onTap: _importBackup,
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.serverSection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.dns_rounded,
              title: context.l10n.customServerUrl,
              subtitle: PocketBaseSyncService.serverUrlRx.value,
              onTap: _editServerUrl,
            ),
            AnymeXTile(
              icon: Icons.health_and_safety_rounded,
              title: context.l10n.serverStatusTitle,
              subtitle: pingMs != null
                  ? context.l10n.serverOnline(pingMs.toString())
                  : context.l10n.serverOffline,
              showChevron: false,
              trailing: AnymeXContainerButton(
                onTap: () => PocketBaseSyncService.checkServerHealth(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                radius: 12,
                color: colors.primary.opaque(0.12, iReallyMeanIt: true),
                child: AnymeXText(
                  context.l10n.actionRefresh,
                  size: 12,
                  color: colors.primary,
                  variant: TextVariant.semiBold,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.accountSection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.alternate_email_rounded,
              title: context.l10n.editUsername,
              subtitle: '@$displayName',
              onTap: _editUsername,
            ),
            AnymeXTile(
              icon: Icons.mark_email_read_rounded,
              title: context.l10n.changeEmail,
              onTap: _changeEmail,
            ),
            AnymeXTile(
              icon: Icons.lock_reset_rounded,
              title: context.l10n.resetPassword,
              onTap: _sendResetForCurrentAccount,
            ),
            AnymeXTile.toggle(
              icon: Icons.security_rounded,
              title: context.l10n.twoFactorTitle,
              subtitle: context.l10n.twoFactorSubtitle,
              value: PocketBaseSyncService.twoFactorEnabledRx.value,
              onChanged: PocketBaseSyncService.setTwoFactorEnabled,
            ),
            AnymeXTile(
              icon: Icons.delete_forever_rounded,
              title: context.l10n.deleteAccount,
              onTap: _deleteAccount,
            ),
          ],
        ),
        const SizedBox(height: 20),
        AnymeXButton(
          onTap: () => PocketBaseSyncService.signOut(),
          variant: ButtonVariant.outline,
          borderColor: colors.error,
          width: double.infinity,
          child: AnymeXText(
            context.l10n.signOut,
            color: colors.error,
            variant: TextVariant.semiBold,
          ),
        ),
      ],
    );
  }

  Widget _buildField(
    BuildContext context, {
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    TextCapitalization textCapitalization = TextCapitalization.none,
    bool autofocus = false,
    bool obscureText = false,
    Widget? suffixIcon,
    List<String>? autofillHints,
    String? errorText,
    ValueChanged<String>? onChanged,
  }) {
    final colors = context.colors;
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      autofocus: autofocus,
      obscureText: obscureText,
      autofillHints: autofillHints,
      onChanged: onChanged,
      style: TextStyle(color: colors.onSurface, fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        labelStyle: TextStyle(color: colors.onSurfaceVariant, fontSize: 13),
        prefixIcon: Icon(icon, size: 20, color: colors.onSurfaceVariant),
        suffixIcon: suffixIcon,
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
    );
  }

  Widget _buildSignedOutView(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnymeXContainer(
          padding: const EdgeInsets.all(20),
          radius: 24,
          color: colors.surfaceContainer,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AnymeXShape(
                    size: 48,
                    color: colors.primaryContainer,
                    child: Icon(
                      Icons.cloud_sync_rounded,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnymeXText(
                          context.l10n.accountSyncTitle,
                          size: 18,
                          variant: TextVariant.bold,
                        ),
                        const SizedBox(height: 2),
                        AnymeXText(
                          context.l10n.accountSyncSignedOut,
                          size: 12,
                          color: colors.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              AnymeXPills(
                expandEqually: true,
                scrollable: false,
                items: [
                  PillItem(
                    label: context.l10n.signIn,
                    isSelected: !_isSignUp,
                    onTap: () => setState(() {
                      _isSignUp = false;
                      _fieldErrors.clear();
                    }),
                  ),
                  PillItem(
                    label: context.l10n.signUp,
                    isSelected: _isSignUp,
                    onTap: () => setState(() {
                      _isSignUp = true;
                      _fieldErrors.clear();
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (_isSignUp) ...[
                _buildField(
                  context,
                  controller: _usernameController,
                  label: context.l10n.usernameLabel,
                  icon: Icons.alternate_email_rounded,
                  errorText: _fieldErrors['username'],
                  autofillHints: const [AutofillHints.username],
                ),
                const SizedBox(height: 10),
              ],
              _buildField(
                context,
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                label: context.l10n.emailAddress,
                icon: Icons.email_rounded,
                errorText: _fieldErrors['email'],
                autofillHints: const [AutofillHints.email],
              ),
              const SizedBox(height: 10),
              _buildField(
                context,
                controller: _passwordController,
                obscureText: _obscurePassword,
                label: context.l10n.passwordLabel,
                icon: Icons.lock_rounded,
                errorText: _fieldErrors['password'],
                autofillHints: _isSignUp
                    ? const [AutofillHints.newPassword]
                    : const [AutofillHints.password],
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    size: 20,
                    color: context.colors.onSurfaceVariant,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              if (_isSignUp) ...[
                const SizedBox(height: 10),
                _buildField(
                  context,
                  controller: _confirmController,
                  obscureText: _obscureConfirm,
                  label: context.l10n.confirmPasswordLabel,
                  icon: Icons.lock_outline_rounded,
                  errorText: _fieldErrors['confirm'],
                  autofillHints: const [AutofillHints.newPassword],
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscureConfirm
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                      size: 20,
                      color: context.colors.onSurfaceVariant,
                    ),
                    onPressed: () =>
                        setState(() => _obscureConfirm = !_obscureConfirm),
                  ),
                ),
              ] else ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: AnymeXContainerButton(
                    onTap: _busy ? null : _forgotPassword,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    radius: 10,
                    child: AnymeXText(
                      context.l10n.forgotPassword,
                      size: 12,
                      color: colors.primary,
                      variant: TextVariant.semiBold,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              AnymeXButton(
                onTap: _busy ? () {} : _submitAuth,
                variant: ButtonVariant.simple,
                width: double.infinity,
                child: _busy
                    ? const AnymeXProgressIndicator()
                    : AnymeXText(
                        _isSignUp ? context.l10n.signUp : context.l10n.signIn,
                        variant: TextVariant.bold,
                        color: colors.onPrimary,
                      ),
              ),
              const SizedBox(height: 10),
              AnymeXButton(
                onTap: () => navigate(() => const QrLoginDevicesPage()),
                variant: ButtonVariant.outline,
                width: double.infinity,
                child: AnymeXText(
                  context.l10n.loginWithQr,
                  color: colors.primary,
                  variant: TextVariant.semiBold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.serverSection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.dns_rounded,
              title: context.l10n.customServerUrl,
              subtitle: PocketBaseSyncService.serverUrlRx.value,
              onTap: _editServerUrl,
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _switchToOurCloud() async {
    if (SyncCoordinator.isExternalActive) {
      final direction = await SyncHandoffDialog.ask(context);
      if (direction == null || !mounted) return;
      if (PocketBaseSyncService.isSignedIn) {
        setState(() => _busy = true);
        final error = await SyncCoordinator.switchTo(
          SyncBackend.ourCloud,
          direction: direction,
        );
        if (!mounted) return;
        setState(() => _busy = false);
        if (error != null) {
          _showSyncError(error);
        } else {
          successSnackBar(context.l10n.accountSyncBackendOurCloud);
        }
      } else {
        _pendingHandoffDirection = direction;
      }
    }
    if (mounted) setState(() => _backendTab = SyncBackend.ourCloud);
  }

  Widget _buildBackendSelector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnymeXPills(
          expandEqually: true,
          scrollable: false,
          items: [
            PillItem(
              label: context.l10n.accountSyncBackendOurCloud,
              isSelected: _backendTab == SyncBackend.ourCloud,
              onTap: () => setState(() => _backendTab = SyncBackend.ourCloud),
            ),
            PillItem(
              label: context.l10n.accountSyncBackendExternal,
              isSelected: _backendTab == SyncBackend.external,
              onTap: () => setState(() => _backendTab = SyncBackend.external),
            ),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnymeXScaffold(
      showHeader: true,
      headerTitle: context.l10n.accountSyncTitle,
      body: Builder(
        builder: (ctx) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, AnymeXHeaderScope.of(ctx), 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildBackendSelector(),
              if (_backendTab == SyncBackend.external)
                ExternalSyncView(onSwitchToOurCloud: _switchToOurCloud)
              else
                Obx(() => PocketBaseSyncService.isSignedIn
                    ? _buildSignedInView(context)
                    : _buildSignedOutView(context)),
            ],
          ),
        ),
      ),
    );
  }
}
