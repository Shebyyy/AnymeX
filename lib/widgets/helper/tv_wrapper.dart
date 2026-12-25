import 'package:anymex/controllers/settings/settings.dart';
import 'package:anymex/widgets/helper/tv_focus.dart';
import 'package:flutter/material.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class AnymexOnTap extends StatefulWidget {
  final VoidCallback? onTap;
  final GestureLongPressCallback? onLongPress;
  final GestureTapUpCallback? onTapUp;
  final GestureTapDownCallback? onTapDown;
  final GestureTapCancelCallback? onTapCancel;
  final GestureTapCallback? onSecondaryTap;
  final Widget child;
  final double scale;
  final Duration animationDuration;
  final Color? focusedBorderColor;
  final bool? inkWell;
  final Color? bgColor;
  final double borderWidth;
  final double? margin;
  final BorderRadius? borderRadius;

  const AnymexOnTap({
    super.key,
    this.onTap,
    required this.child,
    this.scale = 1.0,
    this.animationDuration = const Duration(milliseconds: 200),
    this.focusedBorderColor,
    this.borderWidth = 2.0,
    this.margin,
    this.bgColor,
    this.inkWell,
    this.onTapUp,
    this.onTapDown,
    this.onTapCancel,
    this.onSecondaryTap,
    this.onLongPress,
    this.borderRadius,
  });

  @override
  State<AnymexOnTap> createState() => _AnymexOnTapState();
}

class _AnymexOnTapState extends State<AnymexOnTap> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'AnymexOnTap');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<Settings>();
    return Obx(() {
      final isTV = settings.isTV.value;
      if (isTV) {
        final hasPointerHandler = widget.onTapUp != null ||
            widget.onTapDown != null ||
            widget.onTapCancel != null ||
            widget.onSecondaryTap != null;
        if (widget.onTap == null && widget.onLongPress == null) {
          if (!hasPointerHandler) return widget.child;
          return GestureDetector(
            onTapUp: widget.onTapUp,
            onTapDown: widget.onTapDown,
            onTapCancel: widget.onTapCancel,
            onSecondaryTap: widget.onSecondaryTap,
            behavior: HitTestBehavior.opaque,
            child: widget.child,
          );
        }
        return TvSelfHighlight(
          focusNode: _focusNode,
          child: FocusableActionDetector(
            focusNode: _focusNode,
            actions: <Type, Action<Intent>>{
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (ActivateIntent intent) =>
                    (widget.onTap ?? widget.onLongPress)?.call(),
              ),
              ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
                onInvoke: (ButtonActivateIntent intent) =>
                    (widget.onTap ?? widget.onLongPress)?.call(),
              ),
            },
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.contextMenu):
                  _ContextMenuIntent(),
            },
            onFocusChange: (bool focused) {
              if (focused && _focusNode.hasPrimaryFocus) {
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.5,
                  duration: const Duration(milliseconds: 100),
                );
              }
            },
            child: Actions(
              actions: <Type, Action<Intent>>{
                _ContextMenuIntent: CallbackAction<_ContextMenuIntent>(
                  onInvoke: (_) => widget.onLongPress?.call(),
                ),
              },
              child: Builder(
                builder: (BuildContext context) {
                  final bool isFocused = Focus.of(context).hasPrimaryFocus;
                  return GestureDetector(
                    onTap: widget.onTap,
                    onTapUp: widget.onTapUp,
                    onTapDown: widget.onTapDown,
                    onTapCancel: widget.onTapCancel,
                    onSecondaryTap: widget.onSecondaryTap,
                    onLongPress: widget.onLongPress,
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      transformAlignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..scale(isFocused
                            ? (widget.scale == 1.0 ? 1.03 : widget.scale)
                            : 1.0),
                      decoration: BoxDecoration(
                        borderRadius:
                            widget.borderRadius ?? BorderRadius.circular(12),
                        color: isFocused
                            ? (widget.bgColor ??
                                context.colors.secondaryContainer)
                            : Colors.transparent,
                        border: Border.all(
                          color: isFocused
                              ? (widget.focusedBorderColor ??
                                  context.colors.primary)
                              : Colors.transparent,
                          width: widget.borderWidth,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        ),
                      ),
                      child: widget.child,
                    ),
                  );
                },
              ),
            ),
          ),
        );
      } else {
        if (widget.inkWell ?? false) {
          return InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            borderRadius: widget.borderRadius,
            child: widget.child,
          );
        } else {
          return GestureDetector(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onSecondaryTap: widget.onSecondaryTap,
            behavior: HitTestBehavior.opaque,
            child: widget.child,
          );
        }
      }
    });
  }
}

class _ContextMenuIntent extends Intent {
  const _ContextMenuIntent();
}

class AnymexOnTapAdv extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget child;
  final double scale;
  final Duration animationDuration;
  final Color? focusedBorderColor;
  final double borderWidth;
  final double? margin;
  final KeyEventResult Function(FocusNode, KeyEvent)? onKeyEvent;

  const AnymexOnTapAdv({
    super.key,
    this.onTap,
    required this.child,
    this.scale = 1.0,
    this.animationDuration = const Duration(milliseconds: 200),
    this.focusedBorderColor,
    this.borderWidth = 2.0,
    this.margin,
    this.onKeyEvent,
  });

  @override
  State<AnymexOnTapAdv> createState() => _AnymexOnTapAdvState();
}

class _AnymexOnTapAdvState extends State<AnymexOnTapAdv> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'AnymexOnTapAdv');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TvSelfHighlight(
      focusNode: _focusNode,
      child: Focus(
        focusNode: _focusNode,
        onFocusChange: (bool focused) {
          if (focused && _focusNode.hasPrimaryFocus) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.5,
              duration: widget.animationDuration,
            );
          }
        },
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            final isSelect = event.logicalKey == LogicalKeyboardKey.select ||
                event.logicalKey == LogicalKeyboardKey.enter ||
                event.logicalKey == LogicalKeyboardKey.space ||
                event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                event.logicalKey == LogicalKeyboardKey.gameButtonA;
            if (isSelect && widget.onTap != null) {
              widget.onTap!.call();
              return KeyEventResult.handled;
            }
          }
          return widget.onKeyEvent?.call(node, event) ?? KeyEventResult.ignored;
        },
        child: Builder(
          builder: (BuildContext context) {
            final bool isFocused = Focus.of(context).hasPrimaryFocus;
            return GestureDetector(
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: widget.animationDuration,
                transform: Matrix4.identity()
                  ..scale(isFocused ? widget.scale : 1.0),
                padding: EdgeInsets.symmetric(
                    vertical: isFocused ? (widget.margin ?? 5) : 0),
                margin:
                    EdgeInsets.only(left: isFocused ? (widget.margin ?? 5) : 0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: isFocused
                      ? context.colors.secondaryContainer
                      : Colors.transparent,
                  border: Border.all(
                    color: isFocused
                        ? (widget.focusedBorderColor ?? context.colors.primary)
                        : Colors.transparent,
                    width: widget.borderWidth,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
                child: widget.child,
              ),
            );
          },
        ),
      ),
    );
  }
}
