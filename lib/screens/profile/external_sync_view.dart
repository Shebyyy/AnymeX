import 'package:anymex/controllers/sync/cloud/cloud_sync_controller.dart';
import 'package:anymex/controllers/sync/sync_coordinator.dart';
import 'package:anymex/database/data_keys/keys.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/screens/profile/sync_handoff_dialog.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_progress.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_shape.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_textfield.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/common/anymex_pills.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:anymex/screens/profile/external_sync_qr_page.dart';
import 'package:anymex/utils/function.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class ExternalSyncView extends StatefulWidget {
  const ExternalSyncView({super.key, required this.onSwitchToOurCloud});

  final VoidCallback onSwitchToOurCloud;

  @override
  State<ExternalSyncView> createState() => _ExternalSyncViewState();
}

class _ExternalSyncViewState extends State<ExternalSyncView> {
  late final CloudSyncController controller;
  final _urlController = TextEditingController();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _tokenController = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<CloudSyncController>()
        ? Get.find<CloudSyncController>()
        : Get.put(CloudSyncController());
    _urlController.text = controller.webdavUrl.value;
    _usernameController.text = controller.webdavUsername.value;
    _passwordController.text = controller.webdavPassword.value;
  }

  @override
  void dispose() {
    _urlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  String _providerName(BuildContext context) {
    return controller.selectedProvider.value == 'gist'
        ? context.l10n.accountSyncExternalGist
        : context.l10n.accountSyncExternalWebdav;
  }

  String _lastSync(BuildContext context) {
    final at = controller.lastSyncTime.value;
    if (at == null) return context.l10n.neverSynced;
    return DateFormat('MMM d, h:mm a').format(at.toLocal());
  }

  Future<void> _connect() async {
    if (_busy) return;
    final isWebDav = controller.selectedProvider.value != 'gist';
    final url = _urlController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text;
    final token = _tokenController.text.trim();

    if (isWebDav && (url.isEmpty || username.isEmpty || password.isEmpty)) {
      errorSnackBar(context.l10n.syncExternalAuthFailed);
      return;
    }
    if (!isWebDav &&
        token.isEmpty &&
        SyncKeys.gistGithubToken.get<String>('').isEmpty) {
      errorSnackBar(context.l10n.syncExternalAuthFailed);
      return;
    }

    final isHandoff = SyncCoordinator.isOurCloudActive;
    SyncHandoffDirection? direction;
    if (isHandoff) {
      direction = await SyncHandoffDialog.ask(context);
      if (direction == null || !mounted) return;
    }

    setState(() => _busy = true);
    final ok = isWebDav
        ? await controller.saveWebDavConfig(
            url: url,
            username: username,
            password: password,
            activate: !isHandoff,
          )
        : await controller.connectGist(
            token: token.isEmpty ? null : token,
            activate: !isHandoff,
          );
    if (!mounted) return;
    if (ok && isHandoff) {
      final error = await SyncCoordinator.switchTo(
        SyncBackend.external,
        direction: direction!,
      );
      if (!mounted) return;
      if (error != null) {
        errorSnackBar(error.message(context));
      } else {
        successSnackBar(context.l10n.accountSyncExternalConnected);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _syncNow() async {
    if (_busy) return;
    await SyncCoordinator.syncNow();
  }

  Future<void> _disconnect() async {
    var confirmed = false;
    await AnymeXDialog(
      title: context.l10n.accountSyncExternalDisconnect,
      message: context.l10n.accountSyncExternalDisconnectBody,
      confirmText: context.l10n.accountSyncExternalDisconnect,
      cancelText: context.l10n.actionCancel,
      onConfirm: () => confirmed = true,
    ).show(context);
    if (!confirmed || !mounted) return;
    await controller.disconnect();
  }

  Widget _buildStatusCard(BuildContext context) {
    final colors = context.colors;
    return Obx(() {
      final isActive = SyncCoordinator.isExternalActive;
      final provider = _providerName(context);
      return AnymeXContainer(
        padding: const EdgeInsets.all(20),
        radius: 24,
        color: colors.surfaceContainer,
        child: Row(
          children: [
            AnymeXShape(
              size: 56,
              color: colors.primaryContainer,
              child: Icon(
                Icons.storage_rounded,
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnymeXText(
                    context.l10n.accountSyncExternalStatus(provider),
                    size: 17,
                    variant: TextVariant.bold,
                  ),
                  const SizedBox(height: 6),
                  AnymeXContainer(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    borderRadius: BorderRadius.circular(999),
                    color: colors.primary.opaque(0.14, iReallyMeanIt: true),
                    child: AnymeXText(
                      isActive
                          ? context.l10n.accountSyncExternalConnected
                          : context.l10n.accountSyncStatusInactive,
                      size: 12,
                      variant: TextVariant.semiBold,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  AnymeXText(
                    context.l10n.accountSyncExternalProfileCount(
                      ProfileService.profiles.length.toString(),
                    ),
                    size: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget _buildConfigCard(BuildContext context) {
    final colors = context.colors;
    return Obx(() {
      final isWebDav = controller.selectedProvider.value != 'gist';
      return AnymeXContainer(
        padding: const EdgeInsets.all(20),
        radius: 24,
        color: colors.surfaceContainer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnymeXPills(
              expandEqually: true,
              scrollable: false,
              items: [
                PillItem(
                  label: context.l10n.accountSyncExternalWebdav,
                  isSelected: isWebDav,
                  onTap: () => setState(
                      () => controller.selectedProvider.value = 'webdav'),
                ),
                PillItem(
                  label: context.l10n.accountSyncExternalGist,
                  isSelected: !isWebDav,
                  onTap: () => setState(
                      () => controller.selectedProvider.value = 'gist'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (isWebDav) ...[
              AnymeXTextField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                hintText: context.l10n.accountSyncExternalWebdavUrl,
                prefixIcon: Icons.dns_rounded,
                autofillHints: const [AutofillHints.url],
              ),
              const SizedBox(height: 10),
              AnymeXTextField(
                controller: _usernameController,
                hintText: context.l10n.accountSyncExternalUsername,
                prefixIcon: Icons.person_rounded,
                autofillHints: const [AutofillHints.username],
              ),
              const SizedBox(height: 10),
              AnymeXTextField(
                controller: _passwordController,
                obscureText: true,
                showObscureToggle: true,
                hintText: context.l10n.accountSyncExternalPassword,
                prefixIcon: Icons.lock_rounded,
                autofillHints: const [AutofillHints.password],
              ),
            ] else
              AnymeXTextField(
                controller: _tokenController,
                obscureText: true,
                showObscureToggle: true,
                hintText: context.l10n.accountSyncExternalGistToken,
                prefixIcon: Icons.key_rounded,
              ),
            const SizedBox(height: 16),
            AnymeXButton(
              onTap: _busy ? () {} : _connect,
              variant: ButtonVariant.simple,
              width: double.infinity,
              child: _busy
                  ? const AnymeXProgressIndicator()
                  : AnymeXText(
                      context.l10n.accountSyncExternalConnect,
                      variant: TextVariant.bold,
                      color: colors.onPrimary,
                    ),
            ),
          ],
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildStatusCard(context),
        const SizedBox(height: 16),
        _buildConfigCard(context),
        const SizedBox(height: 16),
        Obx(() => AnymeXSectionBuilder(
              title: context.l10n.syncSection,
              margin: EdgeInsets.zero,
              children: [
                AnymeXTile(
                  icon: Icons.sync_rounded,
                  title: context.l10n.accountSyncExternalSyncNow,
                  subtitle: context.l10n
                      .accountSyncExternalLastSync(_lastSync(context)),
                  onTap: _busy ? null : _syncNow,
                ),
                AnymeXTile(
                  icon: Icons.health_and_safety_rounded,
                  title: context.l10n.accountSyncExternalTest,
                  onTap: _busy ? null : controller.testCurrentConnection,
                ),
                AnymeXTile(
                  icon: Icons.cloud_off_rounded,
                  title: context.l10n.accountSyncExternalDisconnect,
                  onTap: _busy ? null : _disconnect,
                ),
              ],
            )),
        const SizedBox(height: 16),
        AnymeXSectionBuilder(
          title: context.l10n.devicesAndLoginSection,
          margin: EdgeInsets.zero,
          children: [
            AnymeXTile(
              icon: Icons.qr_code_2_rounded,
              title: context.l10n.loginWithQr,
              subtitle: context.l10n.scanQrToLoginSubtitle,
              onTap: () =>
                  navigate(() => const ExternalSyncQrPage(isReceiver: true)),
            ),
            AnymeXTile(
              icon: Icons.qr_code_scanner_rounded,
              title: context.l10n.scanQrToLogin,
              subtitle: context.l10n.scanQrToLoginSubtitle,
              onTap: () =>
                  navigate(() => const ExternalSyncQrPage(isReceiver: false)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Obx(() => AnymeXSectionBuilder(
              title: context.l10n.autoSyncOnLaunch,
              margin: EdgeInsets.zero,
              children: [
                AnymeXTile.toggle(
                  icon: Icons.bolt_rounded,
                  title: context.l10n.autoSyncOnLaunch,
                  subtitle: context.l10n.autoSyncOnLaunchDesc,
                  value: controller.autoSyncOnLaunch.value,
                  onChanged: (v) => controller.autoSyncOnLaunch.value = v,
                ),
                AnymeXTile.toggle(
                  icon: Icons.exit_to_app_rounded,
                  title: context.l10n.autoSyncOnExit,
                  subtitle: context.l10n.autoSyncOnExitDesc,
                  value: controller.autoSyncOnExit.value,
                  onChanged: (v) => controller.autoSyncOnExit.value = v,
                ),
              ],
            )),
        const SizedBox(height: 16),
        Obx(() => AnymeXSectionBuilder(
              title: context.l10n.syncedData,
              margin: EdgeInsets.zero,
              children: [
                AnymeXTile.toggle(
                  icon: Icons.video_library_rounded,
                  title: context.l10n.library,
                  subtitle: context.l10n.librarySyncDesc,
                  value: controller.syncLibrary.value,
                  onChanged: (v) => controller.syncLibrary.value = v,
                ),
                AnymeXTile.toggle(
                  icon: Icons.history_rounded,
                  title: context.l10n.watchAndReadingHistory,
                  subtitle: context.l10n.watchAndReadingHistoryDesc,
                  value: controller.syncHistory.value,
                  onChanged: (v) => controller.syncHistory.value = v,
                ),
                AnymeXTile.toggle(
                  icon: Icons.tune_rounded,
                  title: context.l10n.appSettingsAndPreferences,
                  subtitle: context.l10n.appSettingsAndPreferencesDesc,
                  value: controller.syncSettings.value,
                  onChanged: (v) => controller.syncSettings.value = v,
                ),
                AnymeXTile.toggle(
                  icon: Icons.query_stats_rounded,
                  title: context.l10n.watchAndReadStatistics,
                  subtitle: context.l10n.watchAndReadStatisticsDesc,
                  value: controller.syncStats.value,
                  onChanged: (v) => controller.syncStats.value = v,
                ),
              ],
            )),
        const SizedBox(height: 20),
        AnymeXButton(
          onTap: widget.onSwitchToOurCloud,
          variant: ButtonVariant.outline,
          width: double.infinity,
          child: AnymeXText(
            context.l10n.accountSyncSwitchToOurCloud,
            color: context.colors.primary,
            variant: TextVariant.semiBold,
          ),
        ),
      ],
    );
  }
}
