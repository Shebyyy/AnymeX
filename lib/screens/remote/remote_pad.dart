import 'dart:async';

import 'package:anymex/l10n/l10n_extension.dart';
import 'package:anymex/screens/remote/remote_errors.dart';
import 'package:anymex/screens/remote/remote_shortcuts.dart';
import 'package:anymex/services/remote/remote_client.dart';
import 'package:anymex/services/remote/remote_cursor.dart';
import 'package:anymex/services/remote/remote_store.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:anymex/widgets/anymex_widgets/anymex_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class RemotePadScreen extends StatefulWidget {
  const RemotePadScreen({
    super.key,
    required this.client,
    required this.deviceName,
  });

  final RemoteClient client;
  final String deviceName;

  @override
  State<RemotePadScreen> createState() => _RemotePadScreenState();
}

class _RemotePadScreenState extends State<RemotePadScreen>
    with WidgetsBindingObserver {
  final GlobalKey _padKey = GlobalKey();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocusNode = FocusNode();

  Offset _cursor = const Offset(0.5, 0.5);
  final ValueNotifier<Offset> _cursorView =
      ValueNotifier<Offset>(const Offset(0.5, 0.5));
  String _mirror = '';
  String? _lastShownError;

  int? _pointerA;
  int? _pointerB;
  Offset _startA = Offset.zero;
  Offset _lastA = Offset.zero;
  Offset _startB = Offset.zero;
  Offset _lastB = Offset.zero;
  DateTime _downA = DateTime.now();
  DateTime _downB = DateTime.now();
  bool _movedA = false;
  bool _movedB = false;
  bool _dragMode = false;
  bool _twoFingers = false;
  bool _touchMode = false;
  bool _scrollMode = false;
  double _span0 = 0;

  bool _showKeyboard = false;
  bool _showKeys = false;

  RemoteClient get _client => widget.client;

  RemoteClientState get _state => _client.state.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastShownError = _client.lastError.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _client.requestActions();
      _client.revision.addListener(_onRevision);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _client.revision.removeListener(_onRevision);
    _cursorView.dispose();
    _textController.dispose();
    _textFocusNode.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_client.isConnected &&
        !_client.remoteClosed &&
        _client.device != null) {
      _reconnect(allowBack: false);
    }
  }

  void _onRevision() {
    if (!mounted) return;
    final error = _client.lastError.value;
    if (error != null && error != _lastShownError) {
      _lastShownError = error;
      AnymeXToast.show(
        message: remoteErrorText(
          context.l10n,
          _client.lastErrorCode.value,
          error,
        ),
      );
    }
    if (_client.remoteInputFocused.value && !_showKeyboard) {
      _showKeyboard = true;
      _showKeys = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _textFocusNode.requestFocus();
      });
    }
    if (_client.remoteClosed) {
      if (mounted && Navigator.of(context).canPop()) {
        Get.back();
      }
      return;
    }
    setState(() {});
  }

  void _haptic() {
    if (RemotePrefs.haptics) HapticFeedback.lightImpact();
  }

  Size get _padSize {
    final box = _padKey.currentContext?.findRenderObject();
    if (box is RenderBox && box.hasSize) return box.size;
    return Size.zero;
  }

  Offset _toScreen(Offset local) {
    final size = _padSize;
    if (size.isEmpty) return _cursor;
    return Offset(
      (local.dx / size.width).clamp(0.0, 1.0).toDouble(),
      (local.dy / size.height).clamp(0.0, 1.0).toDouble(),
    );
  }

  void _moveCursor(Offset delta) {
    final size = _padSize;
    if (size.isEmpty) return;
    var speed = RemotePrefs.cursorSpeed;
    if (RemotePrefs.acceleration) {
      speed *= 1 + (delta.distance / 26).clamp(0.0, 1.0);
    }
    final next = Offset(
      (_cursor.dx + delta.dx / size.width * speed).clamp(0.0, 1.0).toDouble(),
      (_cursor.dy + delta.dy / size.height * speed).clamp(0.0, 1.0).toDouble(),
    );
    _cursor = next;
    _cursorView.value = next;
    _client.move(next.dx, next.dy);
  }

  void _beginTouch() {
    if (_pointerA == null || _pointerB == null) return;
    _touchMode = true;
    _scrollMode = false;
    _dragMode = false;
    final a = _toScreen(_lastA);
    final b = _toScreen(_lastB);
    _client.touchDown(1, a.dx, a.dy);
    _client.touchDown(2, b.dx, b.dy);
  }

  void _onDown(PointerDownEvent event) {
    if (_pointerA == null) {
      _pointerA = event.pointer;
      _startA = event.localPosition;
      _lastA = event.localPosition;
      _downA = DateTime.now();
      _movedA = false;
      _dragMode = false;
      return;
    }
    if (_pointerB == null) {
      _pointerB = event.pointer;
      _startB = event.localPosition;
      _lastB = event.localPosition;
      _downB = DateTime.now();
      _movedB = false;
      _twoFingers = true;
      _touchMode = false;
      _scrollMode = false;
      _span0 = (_lastB - _lastA).distance;
      return;
    }
  }

  void _onMove(PointerMoveEvent event) {
    if (_pointerB != null) {
      final isA = event.pointer == _pointerA;
      final isB = event.pointer == _pointerB;
      if (!isA && !isB) return;
      final previous = isA ? _lastA : _lastB;
      final current = event.localPosition;
      if (isA) {
        _lastA = current;
      } else {
        _lastB = current;
      }
      final delta = current - previous;
      if (delta.distance > 0.5) {
        if (isA) {
          _movedA = true;
        } else {
          _movedB = true;
        }
      }
      if (_touchMode) {
        final point = _toScreen(current);
        _client.touchMove(isA ? 1 : 2, point.dx, point.dy);
        return;
      }
      if (_span0 > 20) {
        final span = (_lastB - _lastA).distance;
        if ((span / _span0 - 1).abs() > 0.18) {
          _beginTouch();
          return;
        }
      }
      final travel = (_lastA - _startA).distance + (_lastB - _startB).distance;
      if (!_scrollMode && travel > 10) _scrollMode = true;
      if (_scrollMode) {
        var dy = -delta.dy * 2.4;
        if (RemotePrefs.invertScroll) dy = -dy;
        final node = _toScreen((_lastA + _lastB) / 2);
        _client.scroll(node.dx, node.dy, dy, dx: -delta.dx * 0.8);
      }
      return;
    }
    if (event.pointer != _pointerA) return;
    final delta = event.localPosition - _lastA;
    _lastA = event.localPosition;
    if ((event.localPosition - _startA).distance > 8) _movedA = true;
    if (_movedA && !_dragMode) {
      final held = DateTime.now().difference(_downA);
      if (held > const Duration(milliseconds: 320)) {
        _dragMode = true;
        _client.pointerDown(_cursor.dx, _cursor.dy);
      }
    }
    _moveCursor(delta);
  }

  void _onUp(PointerUpEvent event) {
    if (_pointerB != null && _twoFingers) {
      final isA = event.pointer == _pointerA;
      final isB = event.pointer == _pointerB;
      if (!isA && !isB) return;
      if (isA) {
        _lastA = event.localPosition;
        _pointerA = null;
      } else {
        _lastB = event.localPosition;
        _pointerB = null;
      }
      if (_touchMode) {
        final point = _toScreen(event.localPosition);
        _client.touchUp(isA ? 1 : 2, point.dx, point.dy);
      }
      if (_pointerA == null && _pointerB == null) {
        final quick = DateTime.now().difference(_downB) <
            const Duration(milliseconds: 280);
        if (!_touchMode && !_scrollMode && !_movedA && !_movedB && quick) {
          _client.rightClick(_cursor.dx, _cursor.dy);
          _haptic();
        }
        _twoFingers = false;
        _touchMode = false;
        _scrollMode = false;
        _span0 = 0;
      }
      return;
    }
    if (event.pointer != _pointerA) return;
    final duration = DateTime.now().difference(_downA);
    if (_dragMode) {
      _client.pointerUp(_cursor.dx, _cursor.dy);
      _dragMode = false;
    } else if (!_movedA) {
      if (duration > const Duration(milliseconds: 520)) {
        _client.longPress(_cursor.dx, _cursor.dy);
      } else {
        _client.tap(_cursor.dx, _cursor.dy);
      }
      _haptic();
    }
    _pointerA = null;
    _movedA = false;
  }

  void _onCancel(PointerCancelEvent event) {
    if (event.pointer == _pointerA) {
      if (_touchMode) {
        _client.touchUp(1, _cursor.dx, _cursor.dy);
      }
      _pointerA = null;
      _dragMode = false;
    }
    if (event.pointer == _pointerB) {
      if (_touchMode) {
        _client.touchUp(2, _cursor.dx, _cursor.dy);
      }
      _pointerB = null;
    }
    if (_pointerA == null && _pointerB == null) {
      _touchMode = false;
      _twoFingers = false;
      _scrollMode = false;
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _client.typeText(text);
    final next = _textController.text + text;
    _mirror = next;
    _textController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _onMirrorChanged(String value) {
    final previous = _mirror;
    var prefix = 0;
    final limit =
        previous.length < value.length ? previous.length : value.length;
    while (prefix < limit && previous[prefix] == value[prefix]) {
      prefix++;
    }
    final deletes = previous.length - prefix;
    for (var i = 0; i < deletes; i++) {
      _client.backspace();
    }
    if (value.length > prefix) {
      _client.typeText(value.substring(prefix));
    }
    _mirror = value;
  }

  Future<void> _reconnect({bool allowBack = true}) async {
    final device = _client.device;
    if (device == null) {
      if (mounted && allowBack) Get.back();
      return;
    }
    final ok = await _client.connect(device: device);
    if (!ok && mounted) {
      AnymeXToast.show(message: context.l10n.remoteReconnectFailed);
    }
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.remotePadSettings,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(context.l10n.remoteSpeed),
                Row(
                  children: [
                    const Icon(Icons.speed_rounded, size: 18),
                    Expanded(
                      child: Slider(
                        value:
                            RemotePrefs.cursorSpeed.clamp(0.4, 2.6).toDouble(),
                        min: 0.4,
                        max: 2.6,
                        divisions: 11,
                        label: RemotePrefs.cursorSpeed.toStringAsFixed(1),
                        onChanged: (value) {
                          RemotePrefs.setCursorSpeed(value);
                          setSheetState(() {});
                        },
                      ),
                    ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.remoteAcceleration),
                  subtitle: Text(context.l10n.remoteAccelerationDesc),
                  value: RemotePrefs.acceleration,
                  onChanged: (value) {
                    RemotePrefs.setAcceleration(value);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.remoteInvertScroll),
                  subtitle: Text(context.l10n.remoteInvertScrollDesc),
                  value: RemotePrefs.invertScroll,
                  onChanged: (value) {
                    RemotePrefs.setInvertScroll(value);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.l10n.remoteHaptics),
                  subtitle: Text(context.l10n.remoteHapticsDesc),
                  value: RemotePrefs.haptics,
                  onChanged: (value) {
                    RemotePrefs.setHaptics(value);
                    setSheetState(() {});
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.remoteCursorStyle,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text(context.l10n.remoteCursorArrow),
                            selected: RemotePrefs.cursorStyle == 0,
                            onSelected: (value) {
                              RemotePrefs.setCursorStyle(0);
                              RemoteCursor.instance.refresh();
                              setSheetState(() {});
                            },
                          ),
                          ChoiceChip(
                            label: Text(context.l10n.remoteCursorLogo),
                            selected: RemotePrefs.cursorStyle == 1,
                            onSelected: (value) {
                              RemotePrefs.setCursorStyle(1);
                              RemoteCursor.instance.refresh();
                              setSheetState(() {});
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openShortcuts() async {
    _client.requestActions();
    await showRemoteShortcuts(context, _client);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _header(context, colors),
            _mirrorStrip(colors),
            Expanded(
              child: _showKeys
                  ? _keysPad(context, colors)
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: Listener(
                          key: _padKey,
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: _onDown,
                          onPointerMove: _onMove,
                          onPointerUp: _onUp,
                          onPointerCancel: _onCancel,
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest
                                  .withValues(alpha: 0.25),
                              border: Border.all(
                                color: colors.outlineVariant
                                    .withValues(alpha: 0.4),
                              ),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: Stack(
                              children: [
                                ValueListenableBuilder<Offset>(
                                  valueListenable: _cursorView,
                                  builder: (context, cursor, child) =>
                                      Positioned(
                                    left: cursor.dx * (_padSize.width - 28),
                                    top: cursor.dy * (_padSize.height - 28),
                                    child: IgnorePointer(
                                      child: RemotePrefs.cursorStyle == 1
                                          ? const LogoCursor()
                                          : const ArrowCursor(),
                                    ),
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 14),
                                    child: Text(
                                      l10n.remotePadHint,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Colors.white38,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
            if (_showKeyboard) _keyboardBar(context, colors),
            _bottomBar(context, colors),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context, ColorScheme colors) {
    final l10n = context.l10n;
    final connected = _state == RemoteClientState.connected;
    final label = connected
        ? l10n.remoteConnectedTo(widget.deviceName)
        : _state == RemoteClientState.reconnecting
            ? l10n.remoteReconnecting
            : l10n.remoteDisconnected;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: connected ? Colors.greenAccent : Colors.redAccent,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
          if (!connected)
            IconButton(
              tooltip: l10n.remoteReconnect,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
              onPressed: () => _reconnect(),
            ),
          IconButton(
            tooltip: l10n.remotePadSettings,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(Icons.tune_rounded, color: Colors.white70),
            onPressed: _openSettings,
          ),
          IconButton(
            tooltip: l10n.actionClose,
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(Icons.close_rounded, color: Colors.white70),
            onPressed: () => Get.back(),
          ),
        ],
      ),
    );
  }

  Widget _mirrorStrip(ColorScheme colors) {
    return ListenableBuilder(
      listenable: Listenable.merge([_client.shellTabs, _client.screenTabs]),
      builder: (context, child) {
        final shell = _client.shellTabs.value;
        final screen = _client.screenTabs.value;
        if (shell.isEmpty && screen.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (shell.isNotEmpty) _tabRow(colors, shell, 'shell'),
              for (var g = 0; g < screen.length; g++)
                Padding(
                  padding: EdgeInsets.only(top: shell.isEmpty ? 0 : 6),
                  child: _tabRow(colors, screen[g], 'screen', group: g),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _tabRow(
    ColorScheme colors,
    List<Map<String, dynamic>> tabs,
    String kind, {
    int group = 0,
  }) {
    return SizedBox(
      height: 32,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: tabs.length,
        separatorBuilder: (context, index) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final tab = tabs[index];
          final active = tab['active'] == true;
          final label = tab['label']?.toString() ?? '';
          return GestureDetector(
            onTap: () {
              _client.selectTab(kind, index, group: group);
              _haptic();
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? colors.primary
                    : colors.surfaceContainerHighest.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: active
                      ? colors.primary
                      : colors.outlineVariant.withValues(alpha: 0.4),
                ),
              ),
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? colors.onPrimary : Colors.white70,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _keysPad(BuildContext context, ColorScheme colors) {
    final l10n = context.l10n;
    final button = _padButton(context, colors);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(l10n.remoteKeyUp, Icons.keyboard_arrow_up_rounded,
                    () => _client.focus('up'))
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(l10n.remoteKeyLeft, Icons.keyboard_arrow_left_rounded,
                    () => _client.focus('left')),
                const SizedBox(width: 10),
                button(l10n.remoteOk, Icons.check_circle_outline_rounded, () {
                  _client.sendKey('enter');
                }),
                const SizedBox(width: 10),
                button(l10n.remoteKeyRight, Icons.keyboard_arrow_right_rounded,
                    () => _client.focus('right')),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(l10n.remoteKeyDown, Icons.keyboard_arrow_down_rounded,
                    () => _client.focus('down')),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                button(l10n.remoteBack, Icons.arrow_back_rounded, _client.back),
                const SizedBox(width: 10),
                button(l10n.remoteHome, Icons.home_rounded, _client.home),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget Function(String, IconData, VoidCallback) _padButton(
    BuildContext context,
    ColorScheme colors,
  ) {
    return (label, icon, onTap) => Padding(
          padding: const EdgeInsets.all(3),
          child: SizedBox(
            width: 74,
            child: Column(
              children: [
                IconButton.filledTonal(
                  onPressed: onTap,
                  icon: Icon(icon, size: 22),
                ),
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        );
  }

  Widget _keyboardBar(BuildContext context, ColorScheme colors) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _keyChip(l10n.remoteKeyEsc, 'escape'),
                _keyChip(l10n.remoteKeyTab, 'tab'),
                _keyChip(l10n.remoteKeyEnter, 'enter'),
                _keyChip('⌫', 'backspace'),
                _keyChip(l10n.remoteKeyDelete, 'delete'),
                _keyChip('↑', 'up'),
                _keyChip('↓', 'down'),
                _keyChip('←', 'left'),
                _keyChip('→', 'right'),
              ],
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            controller: _textController,
            focusNode: _textFocusNode,
            onChanged: _onMirrorChanged,
            style: const TextStyle(color: Colors.white, fontSize: 14),
            decoration: InputDecoration(
              hintText: l10n.remoteTextHint,
              hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
              isDense: true,
              filled: true,
              fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.3),
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: l10n.remotePaste,
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                onPressed: _paste,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _keyChip(String label, String key) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onPressed: () => _client.sendKey(key),
      ),
    );
  }

  Widget _bottomBar(BuildContext context, ColorScheme colors) {
    final l10n = context.l10n;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        2,
        12,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Row(
        children: [
          Expanded(
            child: _barButton(
                l10n.remoteBack, Icons.arrow_back_rounded, _client.back),
          ),
          Expanded(
            child:
                _barButton(l10n.remoteHome, Icons.home_rounded, _client.home),
          ),
          Expanded(
            child: _barButton(
              l10n.remoteKeyboard,
              Icons.keyboard_rounded,
              () {
                setState(() {
                  _showKeyboard = !_showKeyboard;
                  if (_showKeyboard) _showKeys = false;
                });
                if (_showKeyboard) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _textFocusNode.requestFocus();
                  });
                }
              },
              active: _showKeyboard,
            ),
          ),
          Expanded(
            child: _barButton(
              l10n.remoteKeys,
              Icons.gamepad_rounded,
              () => setState(() {
                _showKeys = !_showKeys;
                if (_showKeys) _showKeyboard = false;
              }),
              active: _showKeys,
            ),
          ),
          Expanded(
            child: _barButton(
                l10n.remoteShortcuts, Icons.bolt_rounded, _openShortcuts),
          ),
        ],
      ),
    );
  }

  Widget _barButton(
    String label,
    IconData icon,
    VoidCallback onTap, {
    bool active = false,
  }) {
    final colors = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 22,
              color: active ? colors.primary : Colors.white70,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                color: active ? colors.primary : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
