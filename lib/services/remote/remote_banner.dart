import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/remote/remote_server.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class RemoteBanner extends StatefulWidget {
  const RemoteBanner({super.key});

  @override
  State<RemoteBanner> createState() => _RemoteBannerState();
}

class _RemoteBannerState extends State<RemoteBanner> {
  final ValueNotifier<Offset> _position =
      ValueNotifier<Offset>(const Offset(12, 60));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final server = RemoteServer.maybe;
      if (server == null) return;
      final name = server.connectedDevice.value;
      if (name == null) return;
      _position.value = Offset(
        12,
        MediaQuery.of(context).padding.top + 48,
      );
    });
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final server = RemoteServer.maybe;
    if (server == null) return const SizedBox.shrink();
    return Obx(() {
      final name = server.connectedDevice.value;
      if (name == null) return const SizedBox.shrink();
      final colors = Theme.of(context).colorScheme;
      return ValueListenableBuilder<Offset>(
        valueListenable: _position,
        builder: (context, pos, child) {
          return Positioned(
            left: pos.dx,
            top: pos.dy,
            child: GestureDetector(
              onPanUpdate: (details) {
                _position.value = Offset(
                  _position.value.dx + details.delta.dx,
                  _position.value.dy + details.delta.dy,
                );
              },
              child: child,
            ),
          );
        },
        child: Material(
          color: colors.surfaceContainerHighest,
          elevation: 6,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.smartphone_rounded,
                  size: 16,
                  color: colors.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  context.l10n.remoteConnectedTo(name),
                  style: TextStyle(fontSize: 12, color: colors.onSurface),
                ),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: server.disconnectAll,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}
