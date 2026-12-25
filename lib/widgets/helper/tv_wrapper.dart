import 'package:anymex/controllers/settings/settings.dart';
import 'package:anymex/widgets/helper/tv_focus.dart';
import 'package:flutter/material.dart';
import 'package:anymex/utils/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class AnymexOnTap extends StatelessWidget {
  final VoidCallback? onTap;
  final GestureLongPressCallback? onLongPress;
  final GestureTapUpCallback? onTapUp;
  final GestureTapDownCallback? onTapDown;
  final GestureTapCancelCallback? onTapCancel;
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
    this.onLongPress,
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<Settings>();
    return Obx(() {
      final isTV = settings.isTV.value;
      if (isTV) {
        return TvSelfHighlight(
          child: FocusableActionDetector(
            actions: <Type, Action<Intent>>{
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (ActivateIntent intent) => onTap?.call(),
              ),
              ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
                onInvoke: (ButtonActivateIntent intent) => onTap?.call(),
              ),
            },
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.contextMenu):
                  _ContextMenuIntent(),
            },
            onFocusChange: (bool focused) {
              if (focused) {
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
                  onInvoke: (_) => onLongPress?.call(),
                ),
              },
              child: Builder(
                builder: (BuildContext context) {
                  final bool isFocused = Focus.of(context).hasFocus;
                  return GestureDetector(
                    onTap: onTap,
                    onTapUp: onTapUp,
                    onTapDown: onTapDown,
                    onTapCancel: onTapCancel,
                    onLongPress: onLongPress,
                    behavior: HitTestBehavior.opaque,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      transformAlignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..scale(
                            isFocused ? (scale == 1.0 ? 1.03 : scale) : 1.0),
                      decoration: BoxDecoration(
                        borderRadius: borderRadius ?? BorderRadius.circular(12),
                        color: isFocused
                            ? (bgColor ?? context.colors.secondaryContainer)
                            : Colors.transparent,
                        border: Border.all(
                          color: isFocused
                              ? (focusedBorderColor ?? context.colors.primary)
                              : Colors.transparent,
                          width: borderWidth,
                          strokeAlign: BorderSide.strokeAlignOutside,
                        ),
                      ),
                      child: child,
                    ),
                  );
                },
              ),
            ),
          ),
        );
      } else {
        if (inkWell ?? false) {
          return InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            borderRadius: borderRadius,
            child: child,
          );
        } else {
          return GestureDetector(
            onTap: onTap,
            onLongPress: onLongPress,
            behavior: HitTestBehavior.opaque,
            child: child,
          );
        }
      }
    });
  }
}

class _ContextMenuIntent extends Intent {
  const _ContextMenuIntent();
}

class AnymexOnTapAdv extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return TvSelfHighlight(
      child: Focus(
        onFocusChange: (bool focused) {
          if (focused) {
            Scrollable.ensureVisible(
              context,
              alignment: 0.5,
              duration: animationDuration,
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
            if (isSelect && onTap != null) {
              onTap!.call();
              return KeyEventResult.handled;
            }
          }
          return onKeyEvent?.call(node, event) ?? KeyEventResult.ignored;
        },
        child: Builder(
          builder: (BuildContext context) {
            final bool isFocused = Focus.of(context).hasFocus;
            return GestureDetector(
              onTap: onTap,
              child: AnimatedContainer(
                duration: animationDuration,
                transform: Matrix4.identity()..scale(isFocused ? scale : 1.0),
                padding: EdgeInsets.symmetric(
                    vertical: isFocused ? (margin ?? 5) : 0),
                margin: EdgeInsets.only(left: isFocused ? (margin ?? 5) : 0),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: isFocused
                      ? context.colors.secondaryContainer
                      : Colors.transparent,
                  border: Border.all(
                    color: isFocused
                        ? (focusedBorderColor ?? context.colors.primary)
                        : Colors.transparent,
                    width: borderWidth,
                    strokeAlign: BorderSide.strokeAlignOutside,
                  ),
                ),
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}
