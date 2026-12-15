import 'dart:io';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/screens/remote/remote_home.dart';
import 'package:anymex/services/remote/remote_server.dart';
import 'package:anymex/services/remote/remote_store.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_toast.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class SettingsRemote extends StatefulWidget {
  const SettingsRemote({super.key});

  @override
  State<SettingsRemote> createState() => _SettingsRemoteState();
}

class _SettingsRemoteState extends State<SettingsRemote> {
  late final RemoteServer _server =
      RemoteServer.maybe ?? Get.put(RemoteServer(), permanent: true);

  final TextEditingController _probeController = TextEditingController();
  final FocusNode _probeFocus = FocusNode();

  String _address = '';
  bool _requireConfirm = RemotePrefs.requireConfirm;

  @override
  void initState() {
    super.initState();
    _loadAddress();
  }

  @override
  void dispose() {
    _probeController.dispose();
    _probeFocus.dispose();
    super.dispose();
  }

  Future<void> _loadAddress() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback) {
            if (mounted) setState(() => _address = address.address);
            return;
          }
        }
      }
    } catch (_) {}
  }

  void _toast(String message) {
    AnymeXToast.show(message: message);
  }

  Future<void> _editPort() async {
    final l10n = context.l10n;
    final controller =
        TextEditingController(text: _server.port.value.toString());
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AnymeXDialog(
        title: l10n.remotePortTitle,
        contentWidget: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: l10n.remotePortTitle,
            border: const OutlineInputBorder(),
          ),
        ),
        confirmText: l10n.actionSave,
        cancelText: l10n.actionCancel,
        confirmResultGetter: () => controller.text,
        onConfirm: () {},
        onCancel: () {},
      ),
    );
    controller.dispose();
    final parsed = int.tryParse(value ?? '');
    if (parsed == null) return;
    await _server.setPort(parsed);
    if (!mounted) return;
    if (_server.lastError.value.isNotEmpty) {
      _toast(l10n.remotePortRange);
    }
  }

  Future<void> _editName() async {
    final l10n = context.l10n;
    final controller = TextEditingController(text: _server.displayName);
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AnymeXDialog(
        title: l10n.remoteRenameTitle,
        contentWidget: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: l10n.remoteServerName,
            hintText: l10n.remoteServerNameHint,
            border: const OutlineInputBorder(),
          ),
        ),
        confirmText: l10n.actionSave,
        cancelText: l10n.actionCancel,
        confirmResultGetter: () => controller.text,
        onConfirm: () {},
        onCancel: () {},
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty) return;
    await _server.setName(value);
    if (mounted) setState(() {});
  }

  Future<void> _revoke(RemoteClientRecord client) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AnymeXDialog(
        title: l10n.remoteRevokeTitle(client.name),
        message: l10n.remoteRevokeBody,
        confirmText: l10n.remoteRevokeConfirm,
        cancelText: l10n.actionCancel,
        confirmResultGetter: () => true,
        cancelResultGetter: () => false,
        onConfirm: () {},
        onCancel: () {},
      ),
    );
    if (confirmed != true) return;
    _server.revokeClient(client.id);
    if (mounted) _toast(l10n.remoteRevoked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AnymeXScaffold(
      showHeader: true,
      headerTitle: l10n.remoteControl,
      body: Builder(
        builder: (ctx) => ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            AnymeXHeaderScope.of(ctx),
            16,
            32,
          ),
          children: [
            AnymeXSectionBuilder(
              title: l10n.remotePhoneMode,
              children: [
                AnymeXTile(
                  icon: Icons.smartphone_rounded,
                  title: l10n.remoteUseAsPhone,
                  subtitle: l10n.remoteUseAsPhoneDesc,
                  onTap: () => Get.to<void>(() => const RemoteHomeScreen()),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Obx(() => AnymeXSectionBuilder(
                  title: l10n.phoneRemote,
                  children: [
                    AnymeXTile.toggle(
                      icon: Icons.settings_remote_rounded,
                      title: l10n.allowPhoneRemote,
                      subtitle: _server.running.value
                          ? l10n.remoteListeningOn(
                              'ws://${_address.isEmpty ? '0.0.0.0' : _address}:${_server.port.value}')
                          : l10n.remoteOff,
                      value: _server.enabled.value,
                      onChanged: (value) => _server.setEnabled(value),
                    ),
                    AnymeXTile(
                      icon: Icons.badge_rounded,
                      title: l10n.remoteServerName,
                      subtitle: _server.displayName,
                      trailing: const Icon(Icons.edit_rounded, size: 18),
                      onTap: _editName,
                    ),
                    AnymeXTile(
                      icon: Icons.dialpad_rounded,
                      title: l10n.pairingCode,
                      subtitle: l10n.pairingCodeHint,
                      trailing: AnymeXText(
                        _server.code.value,
                        size: 20,
                        variant: TextVariant.bold,
                        style: const TextStyle(letterSpacing: 4),
                      ),
                      onTap: () {
                        _server.rotateCode();
                        _toast(l10n.remoteNewCode(_server.code.value));
                      },
                    ),
                    AnymeXTile(
                      icon: Icons.settings_ethernet_rounded,
                      title: l10n.remotePort,
                      subtitle: l10n.remotePortHint,
                      trailing: AnymeXText(
                        '${_server.port.value}',
                        size: 14,
                        variant: TextVariant.semiBold,
                      ),
                      onTap: _editPort,
                    ),
                    AnymeXTile.toggle(
                      icon: Icons.verified_user_rounded,
                      title: l10n.remoteRequireConfirm,
                      subtitle: l10n.remoteRequireConfirmDesc,
                      value: _requireConfirm,
                      onChanged: (value) {
                        RemotePrefs.setRequireConfirm(value);
                        setState(() => _requireConfirm = value);
                      },
                    ),
                    if (_server.connectedDevice.value != null)
                      AnymeXTile(
                        icon: Icons.smartphone_rounded,
                        title: l10n.remoteConnected,
                        subtitle: _server.connectedDevice.value!,
                        trailing: TextButton(
                          onPressed: _server.disconnectAll,
                          child: Text(l10n.remoteDisconnect),
                        ),
                      ),
                    if (_server.lastError.value.isNotEmpty)
                      AnymeXTile(
                        icon: Icons.error_outline_rounded,
                        title: l10n.remoteProblem,
                        subtitle: _server.lastError.value,
                      ),
                  ],
                )),
            const SizedBox(height: 16),
            Obx(() => AnymeXSectionBuilder(
                  title: l10n.remotePairedPhones,
                  children: [
                    if (_server.pairedClients.isEmpty)
                      AnymeXTile(
                        icon: Icons.phonelink_lock_rounded,
                        title: l10n.remoteNoPairedPhones,
                        showChevron: false,
                      )
                    else
                      for (final client in _server.pairedClients)
                        AnymeXTile(
                          icon: Icons.smartphone_rounded,
                          title: client.name,
                          subtitle: client.platform.isEmpty
                              ? l10n.remoteClientLastSeen(
                                  _formatDate(client.lastSeen))
                              : '${client.platform} · ${l10n.remoteClientLastSeen(_formatDate(client.lastSeen))}',
                          trailing: TextButton(
                            onPressed: () => _revoke(client),
                            child: Text(l10n.remoteRevoke),
                          ),
                        ),
                  ],
                )),
            const SizedBox(height: 16),
            AnymeXSectionBuilder(
              title: l10n.remoteTestField,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                  child: TextField(
                    controller: _probeController,
                    focusNode: _probeFocus,
                    decoration: InputDecoration(
                      hintText: l10n.remoteTestFieldHint,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            AnymeXSectionBuilder(
              title: l10n.remoteGoodToKnow,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                  child: AnymeXText(
                    l10n.remoteGoodToKnowNote,
                    size: 12,
                    maxLines: 6,
                    softWrap: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hour:$minute';
  }
}
