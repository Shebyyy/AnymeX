import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/services/remote/remote_client.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:flutter/material.dart';

Future<void> showRemoteShortcuts(
  BuildContext context,
  RemoteClient client,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (sheetContext) => FractionallySizedBox(
      heightFactor: 0.85,
      child: _RemoteShortcutsSheet(client: client),
    ),
  );
}

class _RemoteShortcutsSheet extends StatefulWidget {
  const _RemoteShortcutsSheet({required this.client});

  final RemoteClient client;

  @override
  State<_RemoteShortcutsSheet> createState() => _RemoteShortcutsSheetState();
}

class _RemoteShortcutsSheetState extends State<_RemoteShortcutsSheet> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.client.requestActions();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Row(
            children: [
              Text(
                l10n.remoteShortcuts,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const Spacer(),
              IconButton(
                tooltip: l10n.actionClose,
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TextField(
            controller: _search,
            onChanged: (value) => setState(() => _query = value.trim()),
            decoration: InputDecoration(
              hintText: l10n.remoteSearchShortcuts,
              prefixIcon: const Icon(Icons.search_rounded),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ValueListenableBuilder<List<Map<String, dynamic>>>(
            valueListenable: widget.client.shortcuts,
            builder: (context, actions, child) {
              if (actions.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      l10n.remoteNoShortcuts,
                      style: TextStyle(color: colors.onSurfaceVariant),
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              final query = _query.toLowerCase();
              final filtered = actions.where((action) {
                if (query.isEmpty) return true;
                final title = action['title']?.toString().toLowerCase() ?? '';
                final category =
                    action['category']?.toString().toLowerCase() ?? '';
                final scope = action['scope']?.toString().toLowerCase() ?? '';
                return title.contains(query) ||
                    category.contains(query) ||
                    scope.contains(query);
              }).toList();
              if (filtered.isEmpty) {
                return Center(
                  child: Text(
                    l10n.remoteNoShortcuts,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                );
              }
              final groups = <String, List<Map<String, dynamic>>>{};
              for (final action in filtered) {
                final category = action['category']?.toString() ?? '';
                groups
                    .putIfAbsent(category, () => <Map<String, dynamic>>[])
                    .add(action);
              }
              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                children: [
                  for (final entry in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                      child: Text(
                        entry.key,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    for (final action in entry.value)
                      ListTile(
                        dense: true,
                        title: Text(action['title']?.toString() ?? ''),
                        subtitle: Text(
                          action['scope']?.toString() ?? '',
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        trailing: const Icon(Icons.play_arrow_rounded),
                        onTap: () {
                          widget.client
                              .runAction(action['id']?.toString() ?? '');
                          Navigator.pop(context);
                        },
                      ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
