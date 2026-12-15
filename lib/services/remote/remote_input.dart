import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class RemoteInput {
  RemoteInput._();

  static final RemoteInput instance = RemoteInput._();

  static const int _pointerBase = 6000;
  static const int _pointerSpan = 400;
  static const Duration _frame = Duration(milliseconds: 16);

  int _nextPointer = _pointerBase;
  int _mousePointer = -1;
  bool _mouseAdded = false;
  bool _mouseDown = false;

  void _send(PointerEvent event) {
    GestureBinding.instance.handlePointerEvent(event);
  }

  int _allocatePointer() {
    _nextPointer =
        _pointerBase + ((_nextPointer - _pointerBase + 1) % _pointerSpan);
    return _nextPointer;
  }

  void _ensureMouse(Offset position) {
    if (_mousePointer == -1) _mousePointer = _allocatePointer();
    if (_mouseAdded) return;
    _send(PointerAddedEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
    ));
    _mouseAdded = true;
  }

  void moveTo(Offset position) {
    _ensureMouse(position);
    if (_mouseDown) {
      _send(PointerMoveEvent(
        pointer: _mousePointer,
        position: position,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      ));
      return;
    }
    _send(PointerHoverEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
    ));
  }

  void tap(Offset position, {bool secondary = false}) {
    _ensureMouse(position);
    moveTo(position);
    final buttons = secondary ? kSecondaryMouseButton : kPrimaryMouseButton;
    _mouseDown = true;
    _send(PointerDownEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    ));
    _mouseDown = false;
    _send(PointerUpEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
      buttons: 0,
    ));
  }

  Future<void> doubleTap(Offset position) async {
    tap(position);
    await Future<void>.delayed(const Duration(milliseconds: 90));
    tap(position);
  }

  Future<void> longPress(Offset position) async {
    _ensureMouse(position);
    moveTo(position);
    _send(PointerDownEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryMouseButton,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 650));
    _send(PointerUpEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
      buttons: 0,
    ));
  }

  Future<void> drag(Offset from, Offset to) async {
    _ensureMouse(from);
    moveTo(from);
    _send(PointerDownEvent(
      pointer: _mousePointer,
      position: from,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryMouseButton,
    ));
    const steps = 8;
    for (var i = 1; i <= steps; i++) {
      final position = Offset.lerp(from, to, i / steps) ?? to;
      _send(PointerMoveEvent(
        pointer: _mousePointer,
        position: position,
        kind: PointerDeviceKind.mouse,
        buttons: kPrimaryMouseButton,
      ));
      await Future<void>.delayed(_frame);
    }
    _send(PointerUpEvent(
      pointer: _mousePointer,
      position: to,
      kind: PointerDeviceKind.mouse,
      buttons: 0,
    ));
  }

  void scroll(Offset position, double deltaY, {double deltaX = 0}) {
    _ensureMouse(position);
    moveTo(position);
    _send(PointerScrollEvent(
      position: position,
      kind: PointerDeviceKind.mouse,
      scrollDelta: Offset(deltaX, deltaY),
    ));
  }

  void pointerDown(Offset position) {
    _ensureMouse(position);
    _mouseDown = false;
    moveTo(position);
    _mouseDown = true;
    _send(PointerDownEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryMouseButton,
    ));
  }

  void pointerUp(Offset position) {
    _ensureMouse(position);
    _mouseDown = false;
    _send(PointerUpEvent(
      pointer: _mousePointer,
      position: position,
      kind: PointerDeviceKind.mouse,
      buttons: 0,
    ));
  }

  static const int _touchBase = 9000;
  final Set<int> _activeTouches = <int>{};

  void touchDown(int id, Offset position) {
    final pointer = _touchBase + id;
    if (_activeTouches.add(pointer)) {
      _send(PointerAddedEvent(
        pointer: pointer,
        position: position,
        kind: PointerDeviceKind.touch,
      ));
    }
    _send(PointerDownEvent(
      pointer: pointer,
      position: position,
      kind: PointerDeviceKind.touch,
      buttons: kPrimaryButton,
    ));
  }

  void touchMove(int id, Offset position) {
    final pointer = _touchBase + id;
    if (!_activeTouches.contains(pointer)) return;
    _send(PointerMoveEvent(
      pointer: pointer,
      position: position,
      kind: PointerDeviceKind.touch,
      buttons: kPrimaryButton,
    ));
  }

  void touchUp(int id, Offset position) {
    final pointer = _touchBase + id;
    if (!_activeTouches.remove(pointer)) return;
    _send(PointerUpEvent(
      pointer: pointer,
      position: position,
      kind: PointerDeviceKind.touch,
      buttons: 0,
    ));
    _send(PointerRemovedEvent(pointer: pointer));
  }

  Future<void> pinch(Offset center, double scale) async {
    final first = _allocatePointer();
    final second = _allocatePointer();
    const kind = PointerDeviceKind.touch;
    const spread = 30.0;

    _send(PointerAddedEvent(
        pointer: first,
        position: center - const Offset(spread, 0),
        kind: kind));
    _send(PointerAddedEvent(
        pointer: second,
        position: center + const Offset(spread, 0),
        kind: kind));
    _send(PointerDownEvent(
        pointer: first,
        position: center - const Offset(spread, 0),
        kind: kind));
    _send(PointerDownEvent(
        pointer: second,
        position: center + const Offset(spread, 0),
        kind: kind));

    const steps = 8;
    for (var i = 1; i <= steps; i++) {
      final factor = 1 + (scale - 1) * (i / steps);
      final offset = Offset(spread * factor, 0);
      _send(PointerMoveEvent(
          pointer: first, position: center - offset, kind: kind));
      _send(PointerMoveEvent(
          pointer: second, position: center + offset, kind: kind));
      await Future<void>.delayed(_frame);
    }

    final end = Offset(spread * scale, 0);
    _send(PointerUpEvent(pointer: first, position: center - end, kind: kind));
    _send(PointerUpEvent(pointer: second, position: center + end, kind: kind));
    _send(PointerRemovedEvent(pointer: first));
    _send(PointerRemovedEvent(pointer: second));
  }

  EditableTextState? get _focusedEditor {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return null;
    return focusContext.findAncestorStateOfType<EditableTextState>();
  }

  bool get hasEditableFocus => _focusedEditor != null;

  bool typeText(String text) {
    final editor = _focusedEditor;
    if (editor == null) return false;
    final controller = editor.widget.controller;
    final value = controller.value;
    final selection = value.selection;
    final start = selection.isValid ? selection.start : value.text.length;
    final end = selection.isValid ? selection.end : value.text.length;
    final next = value.text.replaceRange(start, end, text);
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
    return true;
  }

  bool setText(String text) {
    final editor = _focusedEditor;
    if (editor == null) return false;
    editor.widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    return true;
  }

  bool backspace() {
    final editor = _focusedEditor;
    if (editor == null) return false;
    final controller = editor.widget.controller;
    final value = controller.value;
    final selection = value.selection;
    if (!selection.isValid) {
      if (value.text.isEmpty) return true;
      final next = value.text.substring(0, value.text.length - 1);
      controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      return true;
    }
    if (!selection.isCollapsed) {
      final next = value.text.replaceRange(selection.start, selection.end, '');
      controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: selection.start),
      );
      return true;
    }
    final cursor = selection.start;
    if (cursor <= 0) return true;
    final next = value.text.replaceRange(cursor - 1, cursor, '');
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: cursor - 1),
    );
    return true;
  }

  bool moveCaret(int delta) {
    final editor = _focusedEditor;
    if (editor == null) return false;
    final value = editor.widget.controller.value;
    final selection = value.selection;
    final base = selection.isValid
        ? (delta < 0 ? selection.start : selection.end)
        : value.text.length;
    final next = (base + delta).clamp(0, value.text.length);
    editor.widget.controller.selection = TextSelection.collapsed(offset: next);
    return true;
  }

  bool moveCaretToEdge({required bool end}) {
    final editor = _focusedEditor;
    if (editor == null) return false;
    final text = editor.widget.controller.text;
    editor.widget.controller.selection =
        TextSelection.collapsed(offset: end ? text.length : 0);
    return true;
  }

  bool deleteForward() {
    final editor = _focusedEditor;
    if (editor == null) return false;
    final controller = editor.widget.controller;
    final value = controller.value;
    final selection = value.selection;
    if (!selection.isValid) return true;
    if (!selection.isCollapsed) return backspace();
    final cursor = selection.start;
    if (cursor >= value.text.length) return true;
    final next = value.text.replaceRange(cursor, cursor + 1, '');
    controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: cursor),
    );
    return true;
  }

  bool _ensureFocus() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null) return true;
    final context = Get.context;
    if (context == null || !context.mounted) return false;
    FocusScope.of(context).nextFocus();
    return FocusManager.instance.primaryFocus != null;
  }

  bool focusNext() {
    _ensureFocus();
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null) {
      primary.nextFocus();
      return true;
    }
    return _invoke(const NextFocusIntent());
  }

  bool focusPrevious() {
    _ensureFocus();
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null) {
      primary.previousFocus();
      return true;
    }
    return _invoke(const PreviousFocusIntent());
  }

  bool focusInDirection(TraversalDirection direction) {
    _ensureFocus();
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null) {
      primary.focusInDirection(direction);
      return true;
    }
    return _invoke(DirectionalFocusIntent(direction));
  }

  bool activate() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null) {
      final context = primary.context;
      if (context != null && context.mounted) {
        final action = Actions.maybeFind<ActivateIntent>(
          context,
          intent: const ActivateIntent(),
        );
        if (action != null) {
          Actions.of(context)
              .invokeAction(action, const ActivateIntent(), context);
          return true;
        }
      }
    }
    return _invoke(const ActivateIntent());
  }

  bool back() {
    final navigator = Get.key.currentState;
    if (navigator == null) return false;
    navigator.maybePop();
    return true;
  }

  bool sendKeyName(String name) {
    switch (name.toLowerCase()) {
      case 'escape':
      case 'back':
        return back();
      case 'enter':
      case 'select':
      case 'ok':
      case 'activate':
      case 'space':
        return activate();
      case 'tab':
      case 'next':
        return focusNext();
      case 'shift_tab':
      case 'prev':
        return focusPrevious();
      case 'up':
        if (_focusedEditor != null) {
          return moveCaretToEdge(end: false) ||
              focusInDirection(TraversalDirection.up);
        }
        return focusInDirection(TraversalDirection.up);
      case 'down':
        if (_focusedEditor != null) {
          return moveCaretToEdge(end: true) ||
              focusInDirection(TraversalDirection.down);
        }
        return focusInDirection(TraversalDirection.down);
      case 'left':
        return moveCaret(-1) || focusInDirection(TraversalDirection.left);
      case 'right':
        return moveCaret(1) || focusInDirection(TraversalDirection.right);
      case 'start':
        return moveCaretToEdge(end: false);
      case 'end':
        return moveCaretToEdge(end: true);
      case 'backspace':
        return backspace();
      case 'delete':
        return deleteForward();
      default:
        return false;
    }
  }

  bool focusByName(String name) {
    switch (name.toLowerCase()) {
      case 'next':
        return focusNext();
      case 'prev':
        return focusPrevious();
      case 'up':
        return focusInDirection(TraversalDirection.up);
      case 'down':
        return focusInDirection(TraversalDirection.down);
      case 'left':
        return moveCaret(-1) || focusInDirection(TraversalDirection.left);
      case 'right':
        return moveCaret(1) || focusInDirection(TraversalDirection.right);
      case 'start':
        return moveCaretToEdge(end: false);
      case 'end':
        return moveCaretToEdge(end: true);
      case 'activate':
        return activate();
      default:
        return false;
    }
  }

  bool _invoke(Intent intent, {BuildContext? target}) {
    final context = target ??
        FocusManager.instance.primaryFocus?.context ??
        (Get.context?.mounted ?? false ? Get.context : null);
    if (context == null || !context.mounted) return false;
    try {
      Actions.invoke(context, intent);
      return true;
    } catch (_) {
      return false;
    }
  }
}
