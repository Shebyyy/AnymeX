import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/external_sync_transfer_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_button.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_container.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_progress.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:anymex/widgets/common/anymex_scaffold.dart';
import 'package:anymex/widgets/non_widgets/snackbar.dart';
import 'package:flutter/material.dart';

class ExternalSyncQrPage extends StatefulWidget {
  const ExternalSyncQrPage({super.key, required this.isReceiver});

  final bool isReceiver;

  @override
  State<ExternalSyncQrPage> createState() => _ExternalSyncQrPageState();
}

class _ExternalSyncQrPageState extends State<ExternalSyncQrPage> {
  String? _code;
  bool _busy = false;
  final _codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.isReceiver) {
      _startReceiver();
    }
  }

  @override
  void dispose() {
    _codeController.dispose();
    ExternalSyncTransferService.stop();
    super.dispose();
  }

  Future<void> _startReceiver() async {
    setState(() => _busy = true);
    final code = await ExternalSyncTransferService.startReceiver(
      onReceived: () {
        if (!mounted) return;
        successSnackBar(context.l10n.accountSyncExternalConnected);
        Navigator.of(context).pop();
      },
    );
    if (!mounted) return;
    setState(() {
      _code = code;
      _busy = false;
    });
  }

  Future<void> _approve() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      errorSnackBar(context.l10n.syncCodeRequired);
      return;
    }
    setState(() => _busy = true);
    final result = await ExternalSyncTransferService.sendSetup(code);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.ok) {
      successSnackBar(context.l10n.accountSyncExternalConnected);
      Navigator.of(context).pop();
    } else {
      errorSnackBar(result.message ?? context.l10n.syncRequestFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final title = widget.isReceiver
        ? context.l10n.loginWithQr
        : context.l10n.approveLoginTitle;
    return AnymeXScaffold(
      showHeader: true,
      headerTitle: title,
      body: Builder(
        builder: (ctx) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, AnymeXHeaderScope.of(ctx), 16, 32),
          child: AnymeXContainer(
            padding: const EdgeInsets.all(20),
            radius: 24,
            color: colors.surfaceContainer,
            child: widget.isReceiver
                ? _buildReceiver(colors)
                : _buildSender(colors),
          ),
        ),
      ),
    );
  }

  Widget _buildReceiver(ColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnymeXText(
          context.l10n.loginWithQr,
          size: 20,
          variant: TextVariant.bold,
        ),
        const SizedBox(height: 8),
        AnymeXText(
          context.l10n.scanQrToLoginSubtitle,
          size: 13,
          color: colors.onSurfaceVariant,
          maxLines: 4,
        ),
        const SizedBox(height: 24),
        if (_busy || _code == null)
          const Center(child: AnymeXProgressIndicator())
        else
          AnymeXContainer(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            radius: 20,
            color: colors.surfaceContainerHighest,
            child: Center(
              child: AnymeXText(
                _code!,
                size: 34,
                variant: TextVariant.bold,
                color: colors.primary,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildSender(ColorScheme colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnymeXText(
          context.l10n.approveLoginTitle,
          size: 20,
          variant: TextVariant.bold,
        ),
        const SizedBox(height: 8),
        AnymeXText(
          context.l10n.scanQrToLoginSubtitle,
          size: 13,
          color: colors.onSurfaceVariant,
          maxLines: 4,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _codeController,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          keyboardType: TextInputType.number,
          style: TextStyle(color: colors.onSurface, fontSize: 14),
          decoration: InputDecoration(
            hintText: context.l10n.enterQrCode,
            hintStyle: TextStyle(
              color: colors.onSurfaceVariant.opaque(0.5),
              fontSize: 13,
            ),
            prefixIcon: Icon(Icons.qr_code_rounded,
                size: 20, color: colors.onSurfaceVariant),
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
        ),
        const SizedBox(height: 16),
        AnymeXButton(
          onTap: _busy ? () {} : _approve,
          variant: ButtonVariant.simple,
          width: double.infinity,
          child: _busy
              ? const AnymeXProgressIndicator()
              : AnymeXText(
                  context.l10n.approveAction,
                  variant: TextVariant.bold,
                  color: colors.onPrimary,
                ),
        ),
      ],
    );
  }
}
