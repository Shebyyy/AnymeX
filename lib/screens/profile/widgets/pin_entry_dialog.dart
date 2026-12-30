import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/profile_service.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class PinEntryDialog {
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
            decoration: InputDecoration(
              hintText: ctx.l10n.enterPinHint,
              errorText: error,
              prefixIcon: const Icon(Icons.lock_rounded),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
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
            decoration: InputDecoration(
              hintText: ctx.l10n.enterPinHint,
              errorText: error,
              prefixIcon: const Icon(Icons.lock_rounded),
              border:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          );
        },
      ),
      onConfirm: () {
        final pin = pinController.text.trim();
        if (pin.length == 4) {
          result = pin;
          Get.back();
        } else {
          updateDialog?.call(() => error = context.l10n.pinMustBeDigits);
        }
      },
    ).show(context);

    pinController.dispose();
    return result;
  }
}
