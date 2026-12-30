import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/controllers/sync/sync_coordinator.dart';
import 'package:anymex/screens/profile/sync_handoff_dialog.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/services/sync_error.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_progress.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

class QrLoginDevicesPage extends StatefulWidget {
  const QrLoginDevicesPage({super.key});

  @override
  State<QrLoginDevicesPage> createState() => _QrLoginDevicesPageState();
}

class _QrLoginDevicesPageState extends State<QrLoginDevicesPage> {
  String? _loginCode;
  SyncError? _codeError;
  bool _loadingCode = false;

  @override
  void initState() {
    super.initState();
    if (PocketBaseSyncService.isSignedIn) {
      PocketBaseSyncService.loadDevices();
    } else {
      _generateCode();
    }
  }

  @override
  void dispose() {
    if (_loginCode != null) {
      PocketBaseSyncService.stopWatchingQrLoginCode();
    }
    super.dispose();
  }

  Future<void> _generateCode() async {
    setState(() {
      _loadingCode = true;
      _codeError = null;
    });
    final result = await PocketBaseSyncService.createQrLoginCode();
    if (!mounted) return;
    setState(() {
      _loginCode = result.code;
      _codeError = result.error;
      _loadingCode = false;
    });
    if (result.error != null) {
      errorSnackBar(result.error!.message(context));
      return;
    }
    final code = result.code;
    if (code != null) {
      final err =
          await PocketBaseSyncService.watchQrLoginCode(code, (token) async {
        SyncHandoffDirection? handoff;
        if (SyncCoordinator.isExternalActive) {
          if (!mounted) return;
          handoff = await SyncHandoffDialog.ask(context);
          if (handoff == null || !mounted) return;
        }
        final authErr = await PocketBaseSyncService.signInWithToken(
          token,
          handoffDirection: handoff,
        );
        if (!mounted) return;
        if (authErr != null) {
          errorSnackBar(authErr.message(context));
        } else {
          Get.back();
        }
      });
      if (err != null && mounted) {
        errorSnackBar(err.message(context));
      }
    }
  }

  Future<void> _approveByCode() async {
    final ctrl = TextEditingController();
    var confirmed = false;
    await AnymeXDialog(
      title: context.l10n.approveLoginTitle,
      confirmText: context.l10n.approveAction,
      cancelText: context.l10n.actionCancel,
      contentWidget: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        style: TextStyle(color: context.colors.onSurface, fontSize: 14),
        decoration: InputDecoration(
          hintText: context.l10n.enterQrCode,
          hintStyle: TextStyle(
            color: context.colors.onSurfaceVariant.opaque(0.5),
            fontSize: 13,
          ),
          prefixIcon: Icon(Icons.qr_code_rounded,
              size: 20, color: context.colors.onSurfaceVariant),
          filled: true,
          fillColor: context.colors.surfaceContainerHighest.opaque(0.3),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: context.colors.outline.opaque(0.2)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: context.colors.outline.opaque(0.2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: context.colors.primary, width: 1.5),
          ),
        ),
      ),
      onConfirm: () => confirmed = true,
    ).show(context);

    final code = ctrl.text.trim();
    ctrl.dispose();
    if (!confirmed || !mounted) return;
    if (code.isEmpty) {
      errorSnackBar(context.l10n.syncCodeRequired);
      return;
    }
    final err = await PocketBaseSyncService.approveQrLogin(code);
    if (!mounted) return;
    if (err != null) {
      errorSnackBar(err.message(context));
    } else {
      successSnackBar(context.l10n.qrApproved);
    }
  }

  Future<void> _revokeDevice(String recordId) async {
    final err = await PocketBaseSyncService.revokeDevice(recordId);
    if (!mounted) return;
    if (err != null) {
      errorSnackBar(err.message(context));
    } else {
      successSnackBar(context.l10n.deviceSignedOut);
    }
  }

  Future<void> _signOutOthers() async {
    final err = await PocketBaseSyncService.signOutOtherDevices();
    if (!mounted) return;
    if (err != null) {
      errorSnackBar(err.message(context));
    } else {
      successSnackBar(context.l10n.signOutOthers);
    }
  }

  String _formatDate(String raw) {
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return raw;
    return DateFormat('MMM d, h:mm a').format(dt);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnymeXScaffold(
      showHeader: true,
      headerTitle: context.l10n.qrLoginTitle,
      body: Builder(
        builder: (ctx) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, AnymeXHeaderScope.of(ctx), 16, 32),
          child: Obx(() {
            final signedIn = PocketBaseSyncService.isSignedIn;
            final devices = PocketBaseSyncService.devicesRx;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!signedIn)
                  AnymeXContainer(
                    padding: const EdgeInsets.all(24),
                    radius: 24,
                    color: colors.surfaceContainer,
                    child: Column(
                      children: [
                        Icon(
                          Icons.qr_code_2_rounded,
                          size: 72,
                          color: colors.primary,
                        ),
                        const SizedBox(height: 12),
                        if (_loadingCode)
                          const AnymeXProgressIndicator()
                        else if (_codeError != null) ...[
                          AnymeXText(
                            _codeError!.message(context),
                            size: 13,
                            textAlign: TextAlign.center,
                            color: colors.error,
                          ),
                          const SizedBox(height: 12),
                          AnymeXButton(
                            onTap: _generateCode,
                            variant: ButtonVariant.outline,
                            child: AnymeXText(
                              context.l10n.actionRetry,
                              color: colors.primary,
                              variant: TextVariant.semiBold,
                            ),
                          ),
                        ] else if (_loginCode != null) ...[
                          AnymeXText(
                            _loginCode!,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 4,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 8),
                          AnymeXText(
                            context.l10n.showQrInstructions,
                            size: 13,
                            textAlign: TextAlign.center,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(height: 14),
                          AnymeXButton(
                            onTap: () {
                              Clipboard.setData(
                                  ClipboardData(text: _loginCode!));
                              successSnackBar(context.l10n.actionCopied);
                            },
                            variant: ButtonVariant.outline,
                            child: AnymeXText(
                              _loginCode!,
                              size: 13,
                              variant: TextVariant.semiBold,
                            ),
                          ),
                          const SizedBox(height: 10),
                          AnymeXContainerButton(
                            onTap: _generateCode,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            radius: 10,
                            child: AnymeXText(
                              context.l10n.actionRefresh,
                              size: 12,
                              color: colors.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                else ...[
                  AnymeXSectionBuilder(
                    title: context.l10n.devicesAndLoginSection,
                    margin: EdgeInsets.zero,
                    children: [
                      AnymeXTile(
                        icon: Icons.qr_code_scanner_rounded,
                        title: context.l10n.scanQrToLogin,
                        subtitle: context.l10n.scanQrToLoginSubtitle,
                        onTap: _approveByCode,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  AnymeXSectionBuilder(
                    title: context.l10n.loggedInDevices,
                    margin: EdgeInsets.zero,
                    children: [
                      for (final d in devices)
                        AnymeXTile(
                          icon: Icons.devices_rounded,
                          title: d.deviceId ==
                                  PocketBaseSyncService.currentDeviceId
                              ? '${d.deviceName} · ${context.l10n.thisDeviceBadge}'
                              : d.deviceName,
                          subtitle:
                              '${d.platform} · ${_formatDate(d.lastActive)}',
                          showChevron: false,
                          trailing: d.deviceId ==
                                  PocketBaseSyncService.currentDeviceId
                              ? null
                              : AnymeXContainerButton(
                                  onTap: () => _revokeDevice(d.id),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  radius: 10,
                                  child: AnymeXText(
                                    context.l10n.signOut,
                                    size: 12,
                                    color: colors.error,
                                    variant: TextVariant.semiBold,
                                  ),
                                ),
                        ),
                    ],
                  ),
                  if (devices.length > 1) ...[
                    const SizedBox(height: 16),
                    AnymeXButton(
                      onTap: _signOutOthers,
                      variant: ButtonVariant.outline,
                      borderColor: colors.error,
                      width: double.infinity,
                      child: AnymeXText(
                        context.l10n.signOutOthers,
                        color: colors.error,
                        variant: TextVariant.semiBold,
                      ),
                    ),
                  ],
                ],
              ],
            );
          }),
        ),
      ),
    );
  }
}
