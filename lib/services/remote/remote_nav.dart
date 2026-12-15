import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

class RemoteNavTab {
  const RemoteNavTab(this.label, {this.active = false});

  final String label;
  final bool active;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'label': label,
        'active': active,
      };
}

class RemoteNavTabGroup {
  RemoteNavTabGroup(this.id, this.tabs);

  final String id;
  final List<RemoteNavTab> tabs;
}

class RemoteNav extends GetxService {
  static RemoteNav? get maybe =>
      Get.isRegistered<RemoteNav>() ? Get.find<RemoteNav>() : null;

  final RxList<RemoteNavTab> shellTabs = <RemoteNavTab>[].obs;
  final RxList<RemoteNavTabGroup> screenTabGroups = <RemoteNavTabGroup>[].obs;
  final RxInt tick = 0.obs;

  ValueChanged<int>? _onShell;
  final Map<String, ValueChanged<int>> _groupSelectors =
      <String, ValueChanged<int>>{};

  void reportShell(
    List<String> labels,
    int index,
    ValueChanged<int> onSelect,
  ) {
    _onShell = onSelect;
    _write(shellTabs, labels, index);
  }

  void reportScreen(
    List<String> labels,
    int index,
    ValueChanged<int> onSelect,
  ) {
    final id = labels.join('|');
    _groupSelectors[id] = onSelect;
    final group = RemoteNavTabGroup(
      id,
      <RemoteNavTab>[
        for (var i = 0; i < labels.length; i++)
          RemoteNavTab(labels[i], active: i == index),
      ],
    );
    final filtered = screenTabGroups.where((g) => g.id != id).toList();
    filtered.add(group);
    screenTabGroups.assignAll(filtered);
  }

  void clearScreen() {
    _onShell = null;
    _groupSelectors.clear();
    if (screenTabGroups.isNotEmpty) screenTabGroups.clear();
  }

  void selectShell(int index) {
    if (index < 0 || index >= shellTabs.length) return;
    _onShell?.call(index);
  }

  void selectScreen(int groupIndex, int tabIndex) {
    if (groupIndex < 0 || groupIndex >= screenTabGroups.length) return;
    final group = screenTabGroups[groupIndex];
    if (tabIndex < 0 || tabIndex >= group.tabs.length) return;
    final onSelect = _groupSelectors[group.id];
    onSelect?.call(tabIndex);
  }

  void refresh() => tick.value++;

  void _write(RxList<RemoteNavTab> target, List<String> labels, int index) {
    var same = target.length == labels.length;
    if (same) {
      for (var i = 0; i < labels.length; i++) {
        if (target[i].label != labels[i] || target[i].active != (i == index)) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    target.assignAll(<RemoteNavTab>[
      for (var i = 0; i < labels.length; i++)
        RemoteNavTab(labels[i], active: i == index),
    ]);
  }
}

class RemoteNavObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _sync();
  }

  void _sync() {
    final nav = RemoteNav.maybe;
    if (nav == null) return;
    nav.clearScreen();
    nav.refresh();
  }
}
