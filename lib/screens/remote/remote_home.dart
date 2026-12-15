import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/screens/remote/remote_errors.dart';
import 'package:anymex/screens/remote/remote_pad.dart';
import 'package:anymex/services/remote/remote_client.dart';
import 'package:anymex/services/remote/remote_device_info.dart';
import 'package:anymex/services/remote/remote_discovery.dart';
import 'package:anymex/services/remote/remote_protocol.dart';
import 'package:anymex/services/remote/remote_store.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_section_builder.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_tile.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_toast.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class RemoteHomeScreen extends StatefulWidget {
  const RemoteHomeScreen({super.key});

  @override
  State<RemoteHomeScreen> createState() => _RemoteHomeScreenState();
}

class _RemoteHomeScreenState extends State<RemoteHomeScreen> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _portController =
      TextEditingController(text: '${RemoteProtocol.defaultPort}');
  final TextEditingController _codeController = TextEditingController();

  List<RemotePairedDevice> _paired = <RemotePairedDevice>[];
  bool _connecting = false;

  @override
  void initState() {
    super.initState();
    _paired = RemoteStore.loadDevices();
    RemoteDiscovery.instance.startScanning();
  }

  @override
  void dispose() {
    RemoteDiscovery.instance.stopScanning();
    _hostController.dispose();
    _portController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  void _toast(String message) {
    AnymeXToast.show(message: message);
  }

  Future<void> _openManual() async {
    final l10n = context.l10n;
    final host = _hostController.text.trim();
    final port =
        int.tryParse(_portController.text.trim()) ?? RemoteProtocol.defaultPort;
    final code = _codeController.text.trim();
    if (host.isEmpty) {
      _toast(l10n.remoteInvalidAddress);
      return;
    }
    if (code.length != 6) {
      _toast(l10n.remoteInvalidCode);
      return;
    }
    await _connect(host: host, port: port, code: code);
  }

  Future<void> _askCodeAndConnect(RemoteBeacon beacon) async {
    final l10n = context.l10n;
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AnymeXDialog(
        title: l10n.remoteEnterCodeTitle(beacon.name),
        contentWidget: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.remoteEnterCodeBody,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: InputDecoration(
                labelText: l10n.remoteCodeField,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        confirmText: l10n.remoteConnect,
        cancelText: l10n.actionCancel,
        confirmResultGetter: () => controller.text,
        onConfirm: () {},
        onCancel: () {},
      ),
    );
    controller.dispose();
    final trimmed = code?.trim() ?? '';
    if (trimmed.length != 6) return;
    await _connect(host: beacon.host, port: beacon.port, code: trimmed);
  }

  Future<void> _connect({
    required String host,
    required int port,
    String? code,
    RemotePairedDevice? device,
  }) async {
    final l10n = context.l10n;
    if (_connecting) return;
    setState(() => _connecting = true);
    final client = RemoteClient(host: host, port: port);
    final info = await RemoteDeviceInfo.load();
    final ok = await client.connect(
      code: code,
      device: device,
      name: info['name'],
      platform: info['platform'],
    );
    if (!mounted) {
      await client.dispose();
      return;
    }
    setState(() => _connecting = false);
    if (!ok) {
      _toast(remoteErrorText(
        l10n,
        client.lastErrorCode.value,
        client.lastError.value,
      ));
      await client.dispose();
      return;
    }
    final saved = client.device;
    if (saved != null) {
      _paired = RemoteStore.loadDevices();
      if (mounted) setState(() {});
    }
    RemoteDiscovery.instance.stopScanning();
    await Get.to<void>(
      () => RemotePadScreen(
        client: client,
        deviceName: client.serverName.value ?? saved?.name ?? host,
      ),
    );
    await client.dispose();
    RemoteDiscovery.instance.startScanning();
    if (mounted) setState(() => _paired = RemoteStore.loadDevices());
  }

  Future<void> _forget(RemotePairedDevice device) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AnymeXDialog(
        title: l10n.remoteForgetTitle(device.name),
        message: l10n.remoteForgetBody,
        confirmText: l10n.remoteForgetConfirm,
        cancelText: l10n.actionCancel,
        confirmResultGetter: () => true,
        cancelResultGetter: () => false,
        onConfirm: () {},
        onCancel: () {},
      ),
    );
    if (confirmed == true) {
      RemoteStore.removeDevice(device.id);
      setState(() => _paired = RemoteStore.loadDevices());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final selfId = RemoteStore.deviceId();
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
              title: l10n.remoteNearby,
              children: [
                ValueListenableBuilder<Map<String, RemoteBeacon>>(
                  valueListenable: RemoteDiscovery.instance.devices,
                  builder: (context, beacons, child) {
                    final found = beacons.values
                        .where((beacon) => beacon.id != selfId)
                        .toList()
                      ..sort((a, b) => a.name.compareTo(b.name));
                    if (found.isEmpty) {
                      return AnymeXTile(
                        icon: Icons.radar_rounded,
                        title: l10n.remoteScanning,
                        subtitle: l10n.remoteScanningDesc,
                        showChevron: false,
                      );
                    }
                    return Column(
                      children: [
                        for (final beacon in found)
                          AnymeXTile(
                            icon: Icons.cast_rounded,
                            title: beacon.name,
                            subtitle:
                                '${beacon.host}:${beacon.port} · ${l10n.remoteTapToPair}',
                            onTap: _connecting
                                ? null
                                : () => _askCodeAndConnect(beacon),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: 16),
            AnymeXSectionBuilder(
              title: l10n.remotePairedDevices,
              children: [
                if (_paired.isEmpty)
                  AnymeXTile(
                    icon: Icons.phonelink_off_rounded,
                    title: l10n.remoteNoPairedDevices,
                    showChevron: false,
                  )
                else
                  for (final device in _paired)
                    AnymeXTile(
                      icon: Icons.devices_rounded,
                      title: device.name,
                      subtitle:
                          '${device.host}:${device.port} · ${l10n.remoteTapToReconnect}',
                      trailing: IconButton(
                        tooltip: l10n.remoteForget,
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => _forget(device),
                      ),
                      onTap: _connecting
                          ? null
                          : () => _connect(
                                host: device.host,
                                port: device.port,
                                device: device,
                              ),
                    ),
              ],
            ),
            const SizedBox(height: 16),
            AnymeXSectionBuilder(
              title: l10n.remoteManualTitle,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _hostController,
                        keyboardType: TextInputType.url,
                        decoration: InputDecoration(
                          labelText: l10n.remoteAddress,
                          hintText: '192.168.1.20',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _portController,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                labelText: l10n.remotePort,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _codeController,
                              keyboardType: TextInputType.number,
                              maxLength: 6,
                              decoration: InputDecoration(
                                labelText: l10n.remoteCodeField,
                                counterText: '',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: _connecting ? null : _openManual,
                        icon: _connecting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.link_rounded),
                        label: Text(
                          _connecting
                              ? l10n.remoteConnecting
                              : l10n.remoteConnect,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            AnymeXSectionBuilder(
              title: l10n.remoteGoodToKnow,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: AnymeXText(
                    l10n.remotePhonePrivacyNote,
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
}
