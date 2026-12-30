import 'package:anymex/controllers/sync/sync_coordinator.dart';
import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_dialog.dart';
import 'package:anymex/widgets/common/anymex_pills.dart';
import 'package:flutter/material.dart';

class SyncHandoffDialog {
  SyncHandoffDialog._();

  static Future<SyncHandoffDirection?> ask(BuildContext context) async {
    var chosen = SyncHandoffDirection.keepLocal;
    var confirmed = false;
    await AnymeXDialog(
      title: context.l10n.accountSyncHandoffTitle,
      message: context.l10n.accountSyncHandoffBody,
      confirmText: context.l10n.accountSyncHandoffConfirm,
      cancelText: context.l10n.actionCancel,
      contentWidget: StatefulBuilder(
        builder: (ctx, setDialogState) => AnymeXPills(
          expandEqually: true,
          scrollable: false,
          items: [
            PillItem(
              label: ctx.l10n.accountSyncHandoffKeepLocal,
              isSelected: chosen == SyncHandoffDirection.keepLocal,
              onTap: () =>
                  setDialogState(() => chosen = SyncHandoffDirection.keepLocal),
            ),
            PillItem(
              label: ctx.l10n.accountSyncHandoffUseRemote,
              isSelected: chosen == SyncHandoffDirection.useRemote,
              onTap: () =>
                  setDialogState(() => chosen = SyncHandoffDirection.useRemote),
            ),
          ],
        ),
      ),
      onConfirm: () => confirmed = true,
    ).show(context);
    return confirmed ? chosen : null;
  }
}
