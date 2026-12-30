import 'dart:convert';
import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/models/profile/user_profile.dart';
import 'package:anymex/screens/profile/profile_settings_page.dart';
import 'package:anymex/screens/profile/qr_login_devices_page.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/function.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_image.dart';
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
  late final TextEditingController _serverController;
  bool _isSignUp = false;
  bool _busy = false;
  bool _obscurePassword = true;
  bool _showServerInput = false;

  @override
  void initState() {
    super.initState();
    _serverController =
        TextEditingController(text: PocketBaseSyncService.serverUrlRx.value);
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
    _serverController.dispose();
    super.dispose();
  }

  InputDecoration _fieldDecoration({
    required String hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    final colors = context.colors;
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: colors.surfaceContainerHigh,
      prefixIcon: Icon(icon, size: 19, color: colors.onSurfaceVariant),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide.none,
      ),
    );
  }

  Future<void> _submitAuth() async {
    if (_busy) return;
    final username = _usernameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    if (_isSignUp && username.isEmpty) {
      snackBar(context.l10n.enterUsername);
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      snackBar(context.l10n.enterValidEmail);
      return;
    }
    if (_isSignUp && password != _confirmController.text) {
      snackBar(context.l10n.passwordsDoNotMatch);
      return;
    }

    setState(() => _busy = true);
    final err = _isSignUp
        ? await PocketBaseSyncService.signUp(
            username: username,
            email: email,
            password: password,
            passwordConfirm: _confirmController.text,
          )
        : await PocketBaseSyncService.signIn(
            email: email,
            password: password,
          );
    if (!mounted) return;
    setState(() => _busy = false);
    if (err != null) {
      snackBar(err);
    }
  }

  Future<void> _forgotPassword() async {
    if (_busy) return;
    final email = _emailController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      snackBar(context.l10n.enterValidEmail);
      return;
    }
    setState(() => _busy = true);
    final err = await PocketBaseSyncService.requestPasswordReset(email);
    if (!mounted) return;
    setState(() => _busy = false);
    snackBar(err ?? context.l10n.resetEmailSent);
  }

  Future<void> _sendResetForCurrentAccount() async {
    final email = PocketBaseSyncService.userEmailRx.value?.trim() ?? '';
    if (email.isEmpty) return;
    final err = await PocketBaseSyncService.requestPasswordReset(email);
    if (!mounted) return;
    snackBar(err ?? context.l10n.resetEmailSent);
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
      contentWidget: TextField(
        controller: ctrl,
        autofocus: true,
        decoration: _fieldDecoration(
          hint: context.l10n.usernameLabel,
          icon: Icons.alternate_email_rounded,
        ),
      ),
      onConfirm: () => saved = true,
    ).show(context);

    final nextName = ctrl.text.trim();
    ctrl.dispose();
    if (!saved || nextName.isEmpty || !mounted) return;
    final err = await PocketBaseSyncService.updateUsername(nextName);
    if (err != null && mounted) {
      snackBar(err);
    }
  }

  Future<void> _changeEmail() async {
    final ctrl = TextEditingController();
    var saved = false;
    await AnymeXDialog(
      title: context.l10n.changeEmail,
      confirmText: context.l10n.actionSave,
      cancelText: context.l10n.actionCancel,
      contentWidget: TextField(
        controller: ctrl,
        autofocus: true,
        keyboardType: TextInputType.emailAddress,
        decoration: _fieldDecoration(
          hint: context.l10n.changeEmailHint,
          icon: Icons.email_rounded,
        ),
      ),
      onConfirm: () => saved = true,
    ).show(context);

    final nextEmail = ctrl.text.trim();
    ctrl.dispose();
    if (!saved || !nextEmail.contains('@') || !mounted) return;
    final err = await PocketBaseSyncService.requestEmailChange(nextEmail);
    if (!mounted) return;
    snackBar(err ?? context.l10n.changeEmailSent);
  }

  Future<void> _editServerUrl() async {
    final ctrl = TextEditingController(
      text: PocketBaseSyncService.serverUrlRx.value,
    );
    var saved = false;
    await AnymeXDialog(
      title: context.l10n.customServerUrl,
      confirmText: context.l10n.actionSave,
      cancelText: context.l10n.actionCancel,
      contentWidget: TextField(
        controller: ctrl,
        keyboardType: TextInputType.url,
        decoration: _fieldDecoration(
          hint: PocketBaseSyncService.defaultServerUrl,
          icon: Icons.dns_rounded,
        ),
      ),
      onConfirm: () => saved = true,
    ).show(context);

    final nextUrl = ctrl.text.trim();
    ctrl.dispose();
    if (!saved || nextUrl.isEmpty) return;
    await PocketBaseSyncService.setCustomServerUrl(nextUrl);
    _serverController.text = PocketBaseSyncService.serverUrlRx.value;
    await PocketBaseSyncService.checkServerHealth();
  }

  Future<void> _exportBackup() async {
    final title = context.l10n.exportLocalBackup;
    try {
      final raw = await PocketBaseSyncService.exportBackupJson();
      final bytes = utf8.encode(raw);
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: title,
        fileName: 'anymex_backup.json',
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: bytes,
      );
      if (savedPath != null && mounted) {
        snackBar(context.l10n.backupExported);
      }
    } catch (e) {
      if (mounted) snackBar(e.toString());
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
      if (mounted) snackBar(context.l10n.backupImported);
    } catch (e) {
      if (mounted) snackBar(e.toString());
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
    if (!confirmed) return;
    final err = await PocketBaseSyncService.deleteAccount();
    if (!mounted) return;
    snackBar(err ?? context.l10n.accountDeleted);
  }

  String _statusLabel(BuildContext context) {
    final pending = PocketBaseSyncService.pendingCountRx.value;
    return switch (PocketBaseSyncService.statusRx.value) {
      SyncConnectionState.signedOut => context.l10n.cloudSyncSignedOut,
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
      return Image.file(
        File(localPath),
        width: 40,
        height: 40,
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
        AnymeXContainer(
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
        ),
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
              trailing: TextButton(
                onPressed: () => PocketBaseSyncService.syncNow(),
                child: AnymeXText(
                  context.l10n.retryQueue,
                  size: 12,
                  color: colors.primary,
                  variant: TextVariant.semiBold,
                ),
              ),
            ),
            AnymeXTile(
              icon: Icons.autorenew_rounded,
              title: context.l10n.autoSyncLabel,
              subtitle: context.l10n.autoSyncSubtitle,
              showChevron: false,
              trailing: Switch(
                value: PocketBaseSyncService.autoSyncRx.value,
                onChanged: PocketBaseSyncService.setAutoSync,
              ),
            ),
            AnymeXTile(
              icon: Icons.wifi_rounded,
              title: context.l10n.wifiOnlySyncLabel,
              subtitle: context.l10n.wifiOnlySyncSubtitle,
              showChevron: false,
              trailing: Switch(
                value: PocketBaseSyncService.wifiOnlyRx.value,
                onChanged: PocketBaseSyncService.setWifiOnly,
              ),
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
                subtitle: profile.id == activeId
                    ? context.l10n.currentLabel
                    : null,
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
              onTap: () => PocketBaseSyncService.checkServerHealth(),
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
            AnymeXTile(
              icon: Icons.security_rounded,
              title: context.l10n.twoFactorTitle,
              subtitle: context.l10n.twoFactorSubtitle,
              showChevron: false,
              trailing: Switch(
                value: PocketBaseSyncService.twoFactorEnabledRx.value,
                onChanged: PocketBaseSyncService.setTwoFactorEnabled,
              ),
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

  Widget _buildSignedOutView(BuildContext context) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnymeXPills(
          expandEqually: true,
          scrollable: false,
          items: [
            PillItem(
              label: context.l10n.signIn,
              isSelected: !_isSignUp,
              onTap: () => setState(() => _isSignUp = false),
            ),
            PillItem(
              label: context.l10n.signUp,
              isSelected: _isSignUp,
              onTap: () => setState(() => _isSignUp = true),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_isSignUp) ...[
          TextField(
            controller: _usernameController,
            decoration: _fieldDecoration(
              hint: context.l10n.usernameLabel,
              icon: Icons.alternate_email_rounded,
            ),
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: _fieldDecoration(
            hint: context.l10n.emailAddress,
            icon: Icons.email_rounded,
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _passwordController,
          obscureText: _obscurePassword,
          decoration: _fieldDecoration(
            hint: context.l10n.passwordLabel,
            icon: Icons.lock_rounded,
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_rounded
                    : Icons.visibility_off_rounded,
                size: 19,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
        if (_isSignUp) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _confirmController,
            obscureText: _obscurePassword,
            decoration: _fieldDecoration(
              hint: context.l10n.confirmPasswordLabel,
              icon: Icons.lock_outline_rounded,
            ),
          ),
        ] else ...[
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _busy ? null : _forgotPassword,
              child: AnymeXText(
                context.l10n.forgotPassword,
                size: 12,
                color: colors.primary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        AnymeXButton(
          onTap: () {
            if (!_busy) _submitAuth();
          },
          variant: ButtonVariant.simple,
          width: double.infinity,
          child: AnymeXText(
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
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.center,
          child: TextButton(
            onPressed: () =>
                setState(() => _showServerInput = !_showServerInput),
            child: AnymeXText(
              context.l10n.customServerUrl,
              size: 12,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        if (_showServerInput) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _serverController,
            keyboardType: TextInputType.url,
            decoration: _fieldDecoration(
              hint: PocketBaseSyncService.defaultServerUrl,
              icon: Icons.dns_rounded,
            ),
          ),
          const SizedBox(height: 8),
          AnymeXButton(
            onTap: () async {
              await PocketBaseSyncService.setCustomServerUrl(
                _serverController.text,
              );
              if (mounted) setState(() => _showServerInput = false);
            },
            variant: ButtonVariant.outline,
            width: double.infinity,
            child: AnymeXText(
              context.l10n.saveServerUrl,
              color: colors.primary,
              variant: TextVariant.semiBold,
            ),
          ),
        ],
      ],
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
                    context.l10n.cloudSyncTitle,
                    size: 18,
                    variant: TextVariant.bold,
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                child: Obx(() {
                  return PocketBaseSyncService.isSignedIn
                      ? _buildSignedInView(context)
                      : _buildSignedOutView(context);
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
