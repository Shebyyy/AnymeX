import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_bottomsheet.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/common/anymex_pills.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class SyncAccountSheet extends StatefulWidget {
  const SyncAccountSheet({super.key});

  static Future<void> show(BuildContext context) {
    return AnymeXSheet.custom(
      const SyncAccountSheet(),
      context,
      showDragHandle: true,
    );
  }

  @override
  State<SyncAccountSheet> createState() => _SyncAccountSheetState();
}

class _SyncAccountSheetState extends State<SyncAccountSheet> {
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
  }

  @override
  void dispose() {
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
    final email = _emailController.text.trim();
    final password = _passwordController.text;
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
    if (err != null) {
      snackBar(err);
    } else {
      snackBar(context.l10n.resetEmailSent);
    }
  }

  Future<void> _saveServer() async {
    await PocketBaseSyncService.setCustomServerUrl(_serverController.text);
    if (!mounted) return;
    setState(() => _showServerInput = false);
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return SingleChildScrollView(
      child: Obx(() {
        final signedIn = PocketBaseSyncService.isSignedIn;
        final email = PocketBaseSyncService.userEmailRx.value ?? '';
        final statusText = _statusLabel(context);

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnymeXText(
              context.l10n.cloudSyncTitle,
              size: 18,
              variant: TextVariant.bold,
            ),
            const SizedBox(height: 12),
            if (signedIn) ...[
              AnymeXSectionBuilder(
                margin: EdgeInsets.zero,
                children: [
                  AnymeXTile(
                    icon: Icons.cloud_done_rounded,
                    title: email,
                    subtitle: statusText,
                    showChevron: false,
                  ),
                  AnymeXTile(
                    icon: Icons.sync_rounded,
                    title: context.l10n.syncNow,
                    onTap: () => PocketBaseSyncService.syncNow(),
                  ),
                ],
              ),
              const SizedBox(height: 16),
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
            ] else ...[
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
              const SizedBox(height: 14),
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
              const SizedBox(height: 12),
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
                  onTap: _saveServer,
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
          ],
        );
      }),
    );
  }
}
