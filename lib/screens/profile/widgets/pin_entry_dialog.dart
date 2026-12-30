import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PinEntryDialog {
  static Future<bool> verify(
    BuildContext context, {
    required int profileId,
    required String profileName,
  }) async {
    final pinController = TextEditingController();
    String? error;
    var unlocked = false;

    await AnymeXDialog(
      title: '${context.l10n.enterPin} · $profileName',
      confirmText: context.l10n.actionDone,
      cancelText: context.l10n.actionCancel,
      contentWidget: StatefulBuilder(
        builder: (ctx, setState) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: pinController,
                autofocus: true,
                obscureText: true,
                maxLength: 4,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: ctx.l10n.enterPinHint,
                  errorText: error,
                  filled: true,
                  fillColor: Theme.of(ctx).colorScheme.surfaceContainerHigh,
                  prefixIcon: Icon(
                    Icons.lock_rounded,
                    size: 19,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(18),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (_) {
                  if (error != null) {
                    setState(() => error = null);
                  }
                },
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: AnymeXText(
                    error!,
                    size: 12,
                    color: Theme.of(ctx).colorScheme.error,
                  ),
                ),
            ],
          );
        },
      ),
      onConfirm: () {
        if (ProfileService.verifyPin(profileId, pinController.text.trim())) {
          unlocked = true;
        }
      },
    ).show(context);

    final ok = unlocked ||
        ProfileService.verifyPin(profileId, pinController.text.trim());
    pinController.dispose();
    return ok && unlocked;
  }

  static Future<String?> promptNewPin(BuildContext context) async {
    final pinController = TextEditingController();
    String? result;

    await AnymeXDialog(
      title: context.l10n.setPin,
      confirmText: context.l10n.actionSave,
      cancelText: context.l10n.actionCancel,
      contentWidget: TextField(
        controller: pinController,
        autofocus: true,
        obscureText: true,
        maxLength: 4,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          hintText: context.l10n.enterPinHint,
          filled: true,
          fillColor: Theme.of(context).colorScheme.surfaceContainerHigh,
          prefixIcon: Icon(
            Icons.lock_rounded,
            size: 19,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 14,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      onConfirm: () {
        final pin = pinController.text.trim();
        if (pin.length == 4) {
          result = pin;
        }
      },
    ).show(context);

    pinController.dispose();
    return result;
  }
}
