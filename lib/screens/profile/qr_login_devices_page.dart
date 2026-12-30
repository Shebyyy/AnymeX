import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/pocketbase_sync_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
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
    setState(() => _loadingCode = true);
    final code = await PocketBaseSyncService.createQrLoginCode();
    if (!mounted) return;
    setState(() {
      _loginCode = code;
      _loadingCode = false;
    });
    if (code != null) {
      await PocketBaseSyncService.watchQrLoginCode(code, (token) async {
        final err = await PocketBaseSyncService.signInWithToken(token);
        if (!mounted) return;
        if (err != null) {
          snackBar(err);
        } else {
          Get.back();
        }
      });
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
        decoration: InputDecoration(
          hintText: context.l10n.enterQrCode,
          filled: true,
          fillColor: context.colors.surfaceContainerHigh,
          prefixIcon: Icon(
            Icons.qr_code_rounded,
            size: 19,
            color: context.colors.onSurfaceVariant,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      onConfirm: () => confirmed = true,
    ).show(context);

    final code = ctrl.text.trim();
    ctrl.dispose();
    if (!confirmed || code.isEmpty || !mounted) return;
    final err = await PocketBaseSyncService.approveQrLogin(code);
    if (!mounted) return;
    snackBar(err ?? context.l10n.qrApproved);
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
                    context.l10n.qrLoginTitle,
                    size: 18,
                    variant: TextVariant.bold,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Obx(() {
                final signedIn = PocketBaseSyncService.isSignedIn;
                final devices = PocketBaseSyncService.devicesRx;
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  child: Column(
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
                        const CircularProgressIndicator()
                      else if (_loginCode != null) ...[
                        SelectableText(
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
                            Clipboard.setData(ClipboardData(text: _loginCode!));
                          },
                          variant: ButtonVariant.outline,
                          child: AnymeXText(
                            _loginCode!,
                            size: 13,
                            variant: TextVariant.semiBold,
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
                        subtitle: '${d.platform} · ${_formatDate(d.lastActive)}',
                        showChevron: false,
                        trailing: d.deviceId ==
                                PocketBaseSyncService.currentDeviceId
                            ? null
                            : TextButton(
                                onPressed: () async {
                                  await PocketBaseSyncService.revokeDevice(d.id);
                                  if (context.mounted) {
                                    snackBar(context.l10n.deviceSignedOut);
                                  }
                                },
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
                    onTap: () => PocketBaseSyncService.signOutOtherDevices(),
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
