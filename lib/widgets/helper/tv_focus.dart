import 'package:anymex/controllers/settings/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

class TvSelfHighlight extends StatelessWidget {
  final Widget child;
  final FocusNode? focusNode;

  const TvSelfHighlight({
    super.key,
    required this.child,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) => child;
}

bool _isSelfHighlightedFocus(BuildContext focusContext, FocusNode? focus) {
  final marker = focusContext.findAncestorWidgetOfExactType<TvSelfHighlight>();
  if (marker == null) return false;
  if (marker.focusNode == null) return true;
  return marker.focusNode == focus;
}

class TvFocusTap extends StatelessWidget {
  final VoidCallback? onTap;
  final VoidCallback? onActivate;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onTapDown;
  final GestureTapUpCallback? onTapUp;
  final GestureTapCancelCallback? onTapCancel;
  final GestureTapCallback? onSecondaryTap;
  final Widget child;
  final bool enabled;
  final bool autofocus;
  final bool ensureVisible;
  final FocusNode? focusNode;
  final HitTestBehavior behavior;
  final ValueChanged<bool>? onFocusChange;

  const TvFocusTap({
    super.key,
    this.onTap,
    this.onActivate,
    this.onLongPress,
    this.onTapDown,
    this.onTapUp,
    this.onTapCancel,
    this.onSecondaryTap,
    required this.child,
    this.enabled = true,
    this.autofocus = false,
    this.ensureVisible = true,
    this.focusNode,
    this.behavior = HitTestBehavior.deferToChild,
    this.onFocusChange,
  });

  @override
  Widget build(BuildContext context) {
    final active =
        enabled && (onTap != null || onLongPress != null || onActivate != null);
    return Builder(
      builder: (tapContext) => FocusableActionDetector(
        enabled: active,
        autofocus: autofocus,
        focusNode: focusNode,
        onFocusChange: (focused) {
          if (focused && ensureVisible) {
            Scrollable.ensureVisible(
              tapContext,
              alignment: 0.5,
              duration: const Duration(milliseconds: 120),
            );
          }
          onFocusChange?.call(focused);
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              (onActivate ?? onTap ?? onLongPress)?.call();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (_) {
              (onActivate ?? onTap ?? onLongPress)?.call();
              return null;
            },
          ),
          _TvContextMenuIntent: CallbackAction<_TvContextMenuIntent>(
            onInvoke: (_) {
              onLongPress?.call();
              return null;
            },
          ),
        },
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.contextMenu):
              _TvContextMenuIntent(),
        },
        child: GestureDetector(
          behavior: behavior,
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          onTapDown: enabled ? onTapDown : null,
          onTapUp: enabled ? onTapUp : null,
          onTapCancel: enabled ? onTapCancel : null,
          onSecondaryTap: enabled ? onSecondaryTap : null,
          child: child,
        ),
      ),
    );
  }
}

class _TvContextMenuIntent extends Intent {
  const _TvContextMenuIntent();
}

class TvFocusHost extends StatefulWidget {
  final Widget child;

  const TvFocusHost({super.key, required this.child});

  @override
  State<TvFocusHost> createState() => _TvFocusHostState();
}

class _TvFocusHostState extends State<TvFocusHost> {
  bool _isTv = false;
  Worker? _worker;
  int _autoFocusToken = 0;

  @override
  void initState() {
    super.initState();
    if (Get.isRegistered<Settings>()) {
      final settings = Get.find<Settings>();
      _isTv = settings.isTV.value;
      _worker = ever<bool>(settings.isTV, (value) {
        if (!mounted) return;
        setState(() => _isTv = value);
        _applyFocusMode();
      });
    }
    FocusManager.instance.addListener(_onFocusChanged);
    _applyFocusMode();
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    _worker?.dispose();
    _autoFocusToken++;
    super.dispose();
  }

  void _applyFocusMode() {
    FocusManager.instance.highlightStrategy = _isTv
        ? FocusHighlightStrategy.alwaysTraditional
        : FocusHighlightStrategy.automatic;
    if (_isTv) _scheduleAutoFocus();
  }

  void _onFocusChanged() {
    if (!_isTv) return;
    _scheduleAutoFocus();
    _ensureFocusedVisible();
  }

  void _ensureFocusedVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isTv) return;
      final focus = FocusManager.instance.primaryFocus;
      final focusContext = focus?.context;
      if (focus == null ||
          focus is FocusScopeNode ||
          focusContext == null ||
          !focusContext.mounted ||
          _isSelfHighlightedFocus(focusContext, focus)) {
        return;
      }
      Scrollable.ensureVisible(
        focusContext,
        alignment: 0.5,
        duration: const Duration(milliseconds: 120),
      );
    });
  }

  void _scheduleAutoFocus() {
    final token = ++_autoFocusToken;
    _tryAutoFocus(token, 0);
  }

  void _tryAutoFocus(int token, int attempt) {
    if (!mounted || !_isTv || token != _autoFocusToken) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_isTv || token != _autoFocusToken) return;
      final focus = FocusManager.instance.primaryFocus;
      if (focus is FocusScopeNode && focus.focusedChild == null) {
        final moved = focus.nextFocus();
        if (!moved && attempt < 3) {
          _tryAutoFocus(token, attempt + 1);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(),
      child: TvFocusOverlay(
        enabled: _isTv,
        child: widget.child,
      ),
    );
  }
}

class TvFocusOverlay extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const TvFocusOverlay({
    super.key,
    required this.child,
    required this.enabled,
  });

  @override
  State<TvFocusOverlay> createState() => _TvFocusOverlayState();
}

class _TvFocusOverlayState extends State<TvFocusOverlay> {
  final GlobalKey _stackKey = GlobalKey();
  final ValueNotifier<Rect?> _rect = ValueNotifier<Rect?>(null);
  int _trackFrames = 0;
  bool _tracking = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleMeasure());
  }

  @override
  void didUpdateWidget(TvFocusOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      if (!widget.enabled) _rect.value = null;
      _onFocusChanged();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    _rect.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (!widget.enabled) {
      if (_rect.value != null) _rect.value = null;
      return;
    }
    _trackFrames = 20;
    _scheduleMeasure();
  }

  void _scheduleMeasure() {
    if (_tracking || !mounted) return;
    _tracking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tracking = false;
      if (!mounted) return;
      _measure();
      if (_trackFrames > 0 && widget.enabled) {
        _trackFrames--;
        _scheduleMeasure();
      }
    });
  }

  void _measure() {
    final focus = FocusManager.instance.primaryFocus;
    final focusContext = focus?.context;
    if (!widget.enabled ||
        focus == null ||
        focus is FocusScopeNode ||
        focusContext == null ||
        _isSelfHighlightedFocus(focusContext, focus)) {
      if (_rect.value != null) _rect.value = null;
      return;
    }
    final renderObject = focusContext.findRenderObject();
    final overlayBox = _stackKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize ||
        overlayBox is! RenderBox ||
        !overlayBox.hasSize) {
      if (_rect.value != null) _rect.value = null;
      return;
    }
    final topLeft =
        renderObject.localToGlobal(Offset.zero, ancestor: overlayBox);
    final rect = topLeft & renderObject.size;
    if (rect.isEmpty ||
        rect.width > overlayBox.size.width ||
        rect.height > overlayBox.size.height ||
        (rect.width >= overlayBox.size.width - 1 &&
            rect.height >= overlayBox.size.height - 1)) {
      if (_rect.value != null) _rect.value = null;
      return;
    }
    if (_rect.value != rect) _rect.value = rect;
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: _stackKey,
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (_) {
            if (widget.enabled) _scheduleMeasure();
            return false;
          },
          child: widget.child,
        ),
        if (widget.enabled)
          ValueListenableBuilder<Rect?>(
            valueListenable: _rect,
            builder: (context, rect, _) {
              if (rect == null) return const SizedBox.shrink();
              final primary = Theme.of(context).colorScheme.primary;
              const inflate = 3.0;
              final height = rect.height + inflate * 2;
              final width = rect.width + inflate * 2;
              final radius = BorderRadius.circular(
                (height / 2).clamp(8.0, 16.0),
              );
              return Positioned(
                left: rect.left - inflate,
                top: rect.top - inflate,
                width: width,
                height: height,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(color: primary, width: 2.5),
                      boxShadow: [
                        BoxShadow(
                          color: primary.withValues(alpha: 0.45),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
