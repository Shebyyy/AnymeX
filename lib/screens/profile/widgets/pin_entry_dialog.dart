import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class PinEntryDialog {
  static InputDecoration _decoration(
    BuildContext context, {
    required String hintText,
    String? errorText,
  }) {
    final colors = Theme.of(context).colorScheme;
    return InputDecoration(
      hintText: hintText,
      errorText: errorText,
      hintStyle: TextStyle(
        color: colors.onSurfaceVariant.opaque(0.5),
        fontSize: 13,
      ),
      prefixIcon:
          Icon(Icons.lock_rounded, size: 20, color: colors.onSurfaceVariant),
      filled: true,
      fillColor: colors.surfaceContainerHighest.opaque(0.3),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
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
    );
  }

  static Future<bool> verify(
    BuildContext context, {
    required int profileId,
    required String profileName,
  }) async {
    final pinController = TextEditingController();
    String? error;
    StateSetter? updateDialog;
    var unlocked = false;

    await AnymeXDialog(
      title: '${context.l10n.enterPin} · $profileName',
      confirmText: context.l10n.actionDone,
      cancelText: context.l10n.actionCancel,
      autoDismiss: false,
      contentWidget: StatefulBuilder(
        builder: (ctx, setState) {
          updateDialog = setState;
          return TextField(
            controller: pinController,
            autofocus: true,
            obscureText: true,
            maxLength: 4,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) {
              if (error != null) {
                setState(() => error = null);
              }
            },
            style: TextStyle(
                color: Theme.of(ctx).colorScheme.onSurface, fontSize: 14),
            decoration: _decoration(
              ctx,
              hintText: ctx.l10n.enterPinHint,
              errorText: error,
            ),
          );
        },
      ),
      onConfirm: () {
        if (ProfileService.verifyPin(profileId, pinController.text.trim())) {
          unlocked = true;
          Get.back();
        } else {
          updateDialog?.call(() => error = context.l10n.invalidPin);
        }
      },
    ).show(context);

    pinController.dispose();
    return unlocked;
  }

  static Future<String?> promptNewPin(BuildContext context) async {
    final pinController = TextEditingController();
    String? result;
    String? error;
    StateSetter? updateDialog;

    await AnymeXDialog(
      title: context.l10n.setPin,
      confirmText: context.l10n.actionSave,
      cancelText: context.l10n.actionCancel,
      autoDismiss: false,
      contentWidget: StatefulBuilder(
        builder: (ctx, setState) {
          updateDialog = setState;
          return TextField(
            controller: pinController,
            autofocus: true,
            obscureText: true,
            maxLength: 4,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) {
              if (error != null) {
                setState(() => error = null);
              }
            },
            style: TextStyle(
                color: Theme.of(ctx).colorScheme.onSurface, fontSize: 14),
            decoration: _decoration(
              ctx,
              hintText: ctx.l10n.enterPinHint,
              errorText: error,
            ),
          );
        },
      ),
      onConfirm: () {
        final pin = pinController.text.trim();
        if (pin.isEmpty || pin.length < 4) {
          updateDialog?.call(() => error = context.l10n.pinMustBeDigits);
          return;
        }
        result = pin;
        Get.back();
      },
    ).show(context);

    pinController.dispose();
    return result;
  }
}
