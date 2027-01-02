// Needs: custom_refresh_indicator: ^4.0.1
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:custom_refresh_indicator/custom_refresh_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

// AnymeX logo outline, from anymex_animated_logo.dart (x, y pairs)
const _shape = <List<double>>[
  [112.215, 360.035, 112.834, 357.67, 126.867, 336.96, 140.899, 316.25, 150.631, 303.52, 160.363, 290.789, 168.307, 283.587, 176.25, 276.384, 184.31, 271.867, 192.37, 267.349, 199.374, 264.887, 206.378, 262.426, 217.512, 261.042, 228.647, 259.658, 238.69, 257.09, 248.733, 254.521, 258.326, 249.907, 267.919, 245.293, 276.548, 237.222, 285.177, 229.15, 292.543, 219.4, 299.91, 209.65, 312.802, 190.8, 325.695, 171.95, 330.184, 166.981, 334.673, 162.012, 339.472, 159.563, 344.271, 157.115, 364.911, 156.999, 385.55, 156.882, 388.475, 156.941, 391.4, 157, 391.4, 159.646, 369.718, 191.148, 348.035, 222.65, 336.893, 237.56, 325.75, 252.47, 313.464, 265.291, 301.178, 278.112, 290.714, 285.915, 280.25, 293.719, 269.85, 298.742, 259.45, 303.766, 249.7, 306.419, 239.95, 309.072, 216.032, 312.843, 192.114, 316.613, 191.115, 318.382, 190.116, 320.15, 179.758, 336.4, 169.4, 352.65, 164.279, 356.31, 159.158, 359.97, 154.054, 361.154, 148.95, 362.338, 130.273, 362.369, 111.597, 362.4],
  [354.35, 361.163, 340.05, 360.376, 334.745, 357.574, 329.439, 354.771, 326.192, 350.461, 322.946, 346.15, 309.3, 324.7, 295.655, 303.25, 294.722, 301.66, 293.79, 300.07, 310.397, 283.785, 327.005, 267.5, 328.601, 267.5, 347.325, 297.412, 366.05, 327.324, 376.125, 342.995, 386.2, 358.665, 386.2, 360.797, 383.275, 361.581, 380.35, 362.364, 374.5, 362.157, 368.65, 361.95],
  [160, 276.894, 160, 275.816, 173.147, 253.133, 186.294, 230.45, 201.904, 203.8, 217.514, 177.15, 222.484, 170.478, 227.454, 163.806, 234.282, 160.403, 241.11, 157, 245.73, 157.008, 250.35, 157.016, 255.094, 158.333, 259.838, 159.651, 264.844, 164.589, 269.85, 169.527, 278.625, 184.093, 287.4, 198.658, 287.4, 203.413, 281.073, 211.732, 274.746, 220.051, 266.869, 227.526, 258.993, 235.001, 256.327, 235.001, 251.608, 226.563, 246.889, 218.124, 245.89, 217.507, 244.89, 216.889, 235.474, 233.745, 226.058, 250.6, 213.898, 250.6, 204.407, 253.23, 194.915, 255.86, 186.072, 260.314, 177.229, 264.767, 168.614, 271.37, 160, 277.972],
];

class AnymexRefresh extends StatefulWidget {
  const AnymexRefresh(
      {super.key, required this.onRefresh, required this.child, this.color});
  final Future<void> Function() onRefresh;
  final Widget child; // scrollable with AlwaysScrollableScrollPhysics
  final Color? color;
  @override
  State<AnymexRefresh> createState() => _AnymexRefreshState();
}

enum _Phase { pulling, refreshing, crouching, launching }

class _Spring {
  double x = 0, v = 0;
  void step(double target, double k, double damping, double dt) {
    v += (-k * (x - target) - damping * v) * dt;
    x += v * dt;
  }
}

class _Sim {
  _Phase phase = _Phase.pulling;
  final sag = _Spring(), top = _Spring(), height = _Spring();
  double t = 0, since = 0, swirl = 0, turn = 0, wipe = 1;
  double? armedAt, releasedAt;
  double ripple = 0;

  void go(_Phase p) {
    phase = p;
    since = t;
    if (p == _Phase.refreshing) {
      releasedAt = t;
      ripple = math.min(9.0, sag.x * .6);
    }
    if (p == _Phase.launching) {
      releasedAt = t;
      ripple = 3;
      top.v = -30;
    }
  }

  void step(double pull, double dt) {
    t += dt;
    final age = t - since;
    switch (phase) {
      case _Phase.pulling:
        sag.x = pull * .14;
        final room = math.max(0.0, pull - sag.x - 11);
        final h = room <= 30 ? room : math.min(38.4, 30 + (room - 30) * .2);
        height.x = h;
        top.x = room + 10 - h;
        sag.v = top.v = height.v = 0;
        swirl = armedAt == null ? 0 : .06;
        turn = 42 * t;
      case _Phase.refreshing:
        sag.step(0, 300, 9, dt);
        top.step(pull / 2 - 18 + 4 * math.sin(2.7 * age), 210, 13, dt);
        height.step(30, 330, 10, dt);
        swirl += (.22 - swirl) * math.min(1.0, 5 * dt);
        turn += 7 * dt;
      case _Phase.crouching:
        sag.step(-2, 620, 34, dt);
        top.step(pull / 2 - 10.9, 620, 34, dt);
        height.step(25.8, 620, 34, dt);
        swirl *= math.pow(.8, 60 * dt);
      case _Phase.launching:
        sag.step(0, 300, 9, dt);
        top.v -= 420 * dt;
        top.x += top.v * dt;
        height.step(33.6, 420, 22, dt);
        wipe = math.max(0.0, wipe - dt / .85);
    }
  }

  double get glow {
    final age = t - since;
    return switch (phase) {
      _Phase.pulling => 0,
      _Phase.refreshing =>
        math.min(1.0, 1.5 * age) * .22 * (.82 + .18 * math.sin(2.7 * age)),
      _Phase.crouching => .22 + .1 * math.min(1.0, age / .24),
      _Phase.launching => math.max(0.0, 1 - age / 1.25) *
          (math.min(1.0, age / .16) *
                  math.exp(-2.6 * math.max(0.0, age - .16)) *
                  .68 +
              .32),
    };
  }
}

class _AnymexRefreshState extends State<AnymexRefresh>
    with SingleTickerProviderStateMixin {
  static const _arm = 78.0; // overscroll at which it arms
  final _c = IndicatorController();
  final _frame = ValueNotifier<int>(0);
  var _sim = _Sim();
  Duration _last = Duration.zero;
  late final Ticker _ticker = createTicker((now) {
    final dt = math.min((now - _last).inMicroseconds / 1e6, 1 / 30);
    _last = now;
    _sim.step(_c.value.clamp(0.0, 1.5) * _arm, dt);
    _frame.value++;
    if (_c.value == 0) _ticker.stop();
  });

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_c.value > 0 && !_ticker.isActive) {
        _sim = _Sim();
        _last = Duration.zero;
        _ticker.start();
      }
      if (_c.value >= 1 && _sim.armedAt == null) {
        _sim.armedAt = _sim.t;
        HapticFeedback.mediumImpact();
      }
    });
  }

  Future<void> _wait(int ms) => Future.delayed(Duration(milliseconds: ms));

  Future<void> _refresh() async {
    final sim = _sim..go(_Phase.refreshing);
    try {
      // like the original, show the loading state for at least 0.8 s
      await Future.wait([widget.onRefresh(), _wait(800)]);
    } finally {
      if (mounted) {
        sim.go(_Phase.crouching);
        await _wait(240);
      }
      if (mounted) {
        sim.go(_Phase.launching);
        await _wait(650);
      }
    }
  }

  @override
  Widget build(BuildContext context) => CustomRefreshIndicator(
        controller: _c,
        onRefresh: _refresh,
        offsetToArmed: 120,
        builder: (context, child, c) => AnimatedBuilder(
          animation: Listenable.merge([c, _frame]),
          child: child,
          builder: (context, stableChild) {
            final pull = c.value.clamp(0.0, 1.5) * _arm;
            final top = MediaQuery.paddingOf(context).top;
            return Stack(children: [
              Positioned.fill(
                child: pull > 0
                    ? ColoredBox(
                        color: Theme.of(context).scaffoldBackgroundColor,
                      )
                    : const SizedBox.shrink(),
              ),
              Transform.translate(
                offset: Offset(0, pull),
                child: stableChild,
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: pull > .5
                      ? CustomPaint(
                          painter: _Liftoff(
                            _sim,
                            pull,
                            top,
                            widget.color ??
                                Theme.of(context).colorScheme.primary,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ),
            ]);
          },
        ),
        child: widget.child,
      );

  @override
  void dispose() {
    _ticker.dispose();
    _c.dispose();
    _frame.dispose();
    super.dispose();
  }
}

class _Liftoff extends CustomPainter {
  _Liftoff(this.sim, this.pull, this.inset, this.color);
  final _Sim sim;
  final double pull, inset;
  final Color color;

  Color _a(double v) => color.withValues(alpha: v.clamp(0.0, 1.0));

  Paint _fade(Offset from, Offset to, double v) => Paint()
    ..strokeWidth = 1.2
    ..style = PaintingStyle.stroke
    ..shader = ui.Gradient.linear(
        from, to, [_a(0), _a(v), _a(v), _a(0)], [0, .3, .7, 1]);

  // The logo path fitted into [r]; [swirl] bends the lower part like liquid
  Path _logo(Rect r, double swirl) {
    final path = Path();
    for (final p in _shape) {
      path.addPolygon([
        for (var i = 0; i < p.length; i += 2)
          () {
            final u = (p[i] - 111.6) / 279.8;
            final v = (p[i + 1] - 156.9) / 205.5;
            final k = 1 +
                swirl *
                    math.pow(math.max(0.0, v), 1.5) *
                    math.sin(3.4 * v - sim.turn);
            return Offset(
                r.center.dx + (u - .5) * r.width * k, r.top + v * r.height);
          }()
      ], true);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(0, inset); // stay below the status bar
    final mid = size.width / 2;

    // Water surface
    final line = Path()..moveTo(0, pull);
    final released = sim.releasedAt == null ? 9.0 : sim.t - sim.releasedAt!;
    for (var x = 0.0; x <= size.width + 6; x += 6) {
      final d = (x - mid).abs();
      var y = pull - sim.sag.x * math.exp(-math.pow(d / 54, 2));
      if (released < 2.2) {
        y += sim.ripple * math.exp(-2.4 * released - d / 180) *
            math.sin(.07 * d - 13 * released);
      }
      if (sim.phase == _Phase.refreshing) {
        final age = sim.t - sim.since;
        y += 1.6 * math.sin(.085 * d - 5 * age) * math.exp(-d / 120) *
            math.min(1.0, 2 * age);
      }
      if (x == 0) {
        line.reset();
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    canvas.drawPath(line,
        _fade(Offset.zero, Offset(size.width, 0), math.min(1.0, pull / 24) * .16));

    final h = math.max(0.0, sim.height.x);
    final box =
        Rect.fromLTWH(mid - h * .68, sim.top.x, h * 1.36, h);
    final center = box.center;

    // Glow
    final g = sim.glow;
    if (g > .005) {
      final r = g * 30 + 30;
      canvas.drawCircle(
          center,
          r,
          Paint()
            ..shader = ui.Gradient.radial(
                center, r, [_a(g * .2), _a(g * .07), _a(0)], [0, .45, 1]));
    }

    // Flare and six sparks at lift-off
    if (sim.phase == _Phase.launching && g > .005) {
      final half = 78 * g + 18;
      final a = center - Offset(half, 0), b = center + Offset(half, 0);
      canvas.drawLine(a, b, _fade(a, b, g * .5));
      for (var i = 0; i < 6; i++) {
        final q = i * math.pi / 3 + math.pi / 6 + (sim.t - sim.since) * .22;
        final v = Offset(math.cos(q), math.sin(q));
        canvas.drawLine(center + v * 13, center + v * (g * 30 + 16),
            Paint()..color = _a(g * .16)..strokeWidth = 1);
      }
    }

    if (h <= 0 || sim.wipe <= 0) return;

    // Outline echo when armed
    final e = sim.armedAt == null ? 1.0 : (sim.t - sim.armedAt!) / 1.15;
    if (e < 1) {
      final k = 1 + 1.9 * e;
      canvas.drawPath(
          _logo(
              Rect.fromCenter(
                  center: center, width: box.width * k, height: h * k),
              0),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = _a(.42 * (1 - e) * (1 - e)));
    }

    // Solid logo; during launch it dissolves from the bottom up
    final alpha = math.min(1.0, h / 14);
    final paint = Paint()..color = _a(alpha);
    if (sim.wipe < 1) {
      paint.shader = ui.Gradient.linear(box.topCenter, box.bottomCenter, [
        _a(alpha),
        _a(0)
      ], [
        math.max(0.0, sim.wipe - .22),
        sim.wipe
      ]);
      paint.color = const Color(0xFF000000);
    }
    canvas.drawPath(_logo(box, sim.swirl), paint);
  }

  @override
  bool shouldRepaint(_Liftoff old) => true;
}
