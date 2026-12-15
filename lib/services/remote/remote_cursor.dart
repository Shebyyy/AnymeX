import 'dart:async';

import 'package:anymex/services/remote/remote_store.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class RemoteCursor {
  RemoteCursor._();

  static final RemoteCursor instance = RemoteCursor._();

  final ValueNotifier<Offset?> position = ValueNotifier<Offset?>(null);

  OverlayEntry? _entry;
  Timer? _idleTimer;

  bool get isVisible => position.value != null;

  void attach() {
    if (_entry != null) return;
    final overlay = Get.key.currentState?.overlay;
    if (overlay == null) return;
    final entry = OverlayEntry(builder: _build);
    _entry = entry;
    overlay.insert(entry);
  }

  void moveTo(Offset point, {Duration idle = const Duration(seconds: 4)}) {
    attach();
    position.value = point;
    _idleTimer?.cancel();
    _idleTimer = Timer(idle, hide);
  }

  void hide() {
    _idleTimer?.cancel();
    _idleTimer = null;
    position.value = null;
  }

  void refresh() => _entry?.markNeedsBuild();

  void dispose() {
    hide();
    _entry?.remove();
    _entry = null;
  }

  Widget _build(BuildContext context) {
    return ValueListenableBuilder<Offset?>(
      valueListenable: position,
      builder: (context, value, child) {
        if (value == null) return const SizedBox.shrink();
        return IgnorePointer(
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.only(left: value.dx, top: value.dy),
              child: RemotePrefs.cursorStyle == 1
                  ? const LogoCursor()
                  : const ArrowCursor(),
            ),
          ),
        );
      },
    );
  }
}

class ArrowCursor extends StatelessWidget {
  const ArrowCursor({super.key});

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(
      size: Size(20, 22),
      painter: _ArrowCursorPainter(),
    );
  }
}

class _ArrowCursorPainter extends CustomPainter {
  const _ArrowCursorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 20);
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(0, 17.6)
      ..lineTo(4.5, 13.4)
      ..lineTo(7.4, 19.9)
      ..lineTo(10.6, 18.3)
      ..lineTo(7.7, 12.1)
      ..lineTo(13.6, 11.8)
      ..close();
    canvas.drawShadow(path, Colors.black, 3, false);
    canvas.drawPath(path, Paint()..color = Colors.white);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.black87,
    );
  }

  @override
  bool shouldRepaint(_ArrowCursorPainter oldDelegate) => false;
}

class LogoCursor extends StatelessWidget {
  const LogoCursor({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 26,
      height: 26,
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.black26),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 6),
        ],
      ),
      child: ClipOval(
        child: Image.asset(
          'assets/images/logo.png',
          fit: BoxFit.cover,
          errorBuilder: (context, error, stack) => const Icon(
            Icons.mouse_rounded,
            size: 16,
            color: Colors.black87,
          ),
        ),
      ),
    );
  }
}
