import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Assistant states that drive the orb animation and label.
enum JarvisState { idle, listening, thinking, speaking }

extension JarvisStateLabel on JarvisState {
  String get label => switch (this) {
    JarvisState.idle => 'READY',
    JarvisState.listening => 'LISTENING',
    JarvisState.thinking => 'THINKING',
    JarvisState.speaking => 'SPEAKING',
  };
}

/// The Jarvis orb: a glossy iridescent glass bubble with swirling
/// blue, violet and pink bands, matching the app logo and the
/// reference design. Swirls rotate slowly, faster while thinking;
/// the sphere breathes, strongest while speaking.
class ArcReactorOrb extends StatefulWidget {
  const ArcReactorOrb({super.key, required this.state, this.size = 226});

  final JarvisState state;
  final double size;

  @override
  State<ArcReactorOrb> createState() => _ArcReactorOrbState();
}

class _ArcReactorOrbState extends State<ArcReactorOrb>
    with TickerProviderStateMixin {
  late final AnimationController _pulse;
  late final AnimationController _rotate;

  @override
  void initState() {
    super.initState();
    // Duration must be set before repeat(): repeating a controller
    // with no duration throws, which aborted the whole first frame
    // (blank gray screen in release builds).
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _rotate = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 36),
    )..repeat();
    _applyState(widget.state);
  }

  @override
  void didUpdateWidget(ArcReactorOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _applyState(widget.state);
  }

  void _applyState(JarvisState state) {
    _pulse.duration = switch (state) {
      JarvisState.idle => const Duration(milliseconds: 2400),
      JarvisState.listening => const Duration(milliseconds: 900),
      JarvisState.thinking => const Duration(milliseconds: 1400),
      JarvisState.speaking => const Duration(milliseconds: 550),
    };
    if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
    _rotate.duration = switch (state) {
      JarvisState.thinking => const Duration(seconds: 7),
      JarvisState.listening => const Duration(seconds: 18),
      JarvisState.speaking => const Duration(seconds: 22),
      JarvisState.idle => const Duration(seconds: 36),
    };
    if (!_rotate.isAnimating) _rotate.repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _rotate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: Listenable.merge([_pulse, _rotate]),
        builder: (context, _) {
          final t = 0.5 - 0.5 * math.cos(_pulse.value * math.pi);
          return CustomPaint(
            painter: _BubblePainter(
              state: widget.state,
              pulse: t,
              rotation: _rotate.value * 2 * math.pi,
            ),
          );
        },
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  _BubblePainter({
    required this.state,
    required this.pulse,
    required this.rotation,
  });

  final JarvisState state;
  final double pulse; // 0..1
  final double rotation; // radians

  double get _amplitude => switch (state) {
    JarvisState.idle => 0.025,
    JarvisState.listening => 0.05,
    JarvisState.thinking => 0.035,
    JarvisState.speaking => 0.09,
  };

  // Iridescent swirl bands: radius factor, start angle, sweep,
  // color, alpha, stroke factor, rotation speed/direction.
  static const _swirls = <(double, double, double, Color, double, double, double)>[
    (0.90, -2.79, 3.67, Color(0xFF2563EB), 0.85, 0.33, 1.0),
    (0.85, -1.05, 2.97, Color(0xFF06B6D4), 0.75, 0.28, -0.7),
    (0.77, 0.52, 3.32, Color(0xFF7C3AED), 0.80, 0.31, 0.85),
    (0.69, 2.09, 3.14, Color(0xFFDB2777), 0.70, 0.26, -0.9),
    (0.62, -2.09, 2.79, Color(0xFF38BDF8), 0.75, 0.23, 1.15),
    (0.54, 1.05, 2.97, Color(0xFFA855F7), 0.70, 0.21, -1.2),
    (0.46, 2.97, 2.62, Color(0xFFF472B6), 0.65, 0.18, 1.3),
    (0.38, -0.70, 3.14, Color(0xFF22D3EE), 0.70, 0.18, -1.45),
    (0.28, 1.57, 2.97, Color(0xFF818CF8), 0.75, 0.15, 1.6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;
    final breathe = 1 + _amplitude * (pulse - 0.5) * 2;
    final sphereR = maxR * 0.80 * breathe;

    _paintHalo(canvas, center, maxR, breathe);
    _paintOrbit(canvas, center, maxR, rotation);
    _paintSphere(canvas, center, sphereR);
  }

  void _paintHalo(Canvas canvas, Offset center, double maxR, double breathe) {
    final r = maxR * breathe;
    final rect = Rect.fromCircle(center: center, radius: r);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF38BDF8).withValues(alpha: 0.36),
            const Color(0xFF7C3AED).withValues(alpha: 0.16),
            const Color(0xFF38BDF8).withValues(alpha: 0),
          ],
          stops: const [0, 0.5, 0.75],
        ).createShader(rect),
    );
  }

  /// Thin orbit ring with dots around the bubble.
  void _paintOrbit(
    Canvas canvas,
    Offset center,
    double maxR,
    double rotation,
  ) {
    final radius = maxR * 0.96;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF7DD3FC).withValues(alpha: 0.5);
    // Two long arcs with gaps, slowly turning.
    for (final offset in [0.0, math.pi]) {
      canvas.drawArc(rect, rotation * 0.4 + offset, 2.2, false, paint);
    }
    final dotPaint = Paint()..color = const Color(0xFFE0F2FE);
    for (final offset in [2.35, 2.35 + math.pi]) {
      final angle = rotation * 0.4 + offset;
      final pos = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      canvas.drawCircle(pos, maxR * 0.016, dotPaint);
    }
  }

  void _paintSphere(Canvas canvas, Offset center, double sphereR) {
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: sphereR)),
    );

    // Base sphere: deep indigo glass.
    final rect = Rect.fromCircle(center: center, radius: sphereR);
    canvas.drawCircle(
      center,
      sphereR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.4),
          colors: const [
            Color(0xFF2B3A8F),
            Color(0xFF172554),
            Color(0xFF0B1026),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );

    // Iridescent swirl bands, each turning at its own speed.
    for (final (radiusFactor, start, sweep, color, alpha, widthFactor, speed)
        in _swirls) {
      final r = sphereR * radiusFactor;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        start + rotation * speed,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sphereR * widthFactor
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: alpha),
      );
    }

    // Depth shadow lower-right.
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(sphereR * 0.34, sphereR * 0.38),
        width: sphereR * 1.35,
        height: sphereR * 1.12,
      ),
      Paint()..color = const Color(0xFF0B1026).withValues(alpha: 0.45),
    );

    // Rim lights.
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: sphereR * 0.94),
      -3.05,
      2.1,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sphereR * 0.075
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFE0F2FE).withValues(alpha: 0.85),
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: sphereR * 0.94),
      0.44,
      1.92,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = sphereR * 0.07
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF22D3EE).withValues(alpha: 0.8),
    );

    // Specular highlights.
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(-sphereR * 0.38, -sphereR * 0.52),
        width: sphereR * 0.56,
        height: sphereR * 0.33,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(-sphereR * 0.26, -sphereR * 0.36),
        width: sphereR * 0.26,
        height: sphereR * 0.15,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );

    canvas.restore();

    // Sphere outline.
    canvas.drawCircle(
      center,
      sphereR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0xFF7DD3FC).withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.pulse != pulse ||
      oldDelegate.rotation != rotation;
}

/// Animated voice waveform bars, shown while listening or speaking.
class VoiceWaveform extends StatefulWidget {
  const VoiceWaveform({super.key, required this.active});

  final bool active;

  @override
  State<VoiceWaveform> createState() => _VoiceWaveformState();
}

class _VoiceWaveformState extends State<VoiceWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const _barCount = 13;
  static const _maxHeight = 26.0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.active) _controller.repeat();
  }

  @override
  void didUpdateWidget(VoiceWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _maxHeight,
      child: AnimatedOpacity(
        opacity: widget.active ? 1 : 0.55,
        duration: const Duration(milliseconds: 250),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final phase = _controller.value * 2 * math.pi;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < _barCount; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Container(
                    width: 4,
                    height: _barHeight(i, phase),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFE0F2FE), Color(0xFF0284C7)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.8),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  double _barHeight(int index, double phase) {
    // Taller in the middle, like the design, with a travelling wave.
    final centerWeight =
        1 - (index - (_barCount - 1) / 2).abs() / ((_barCount - 1) / 2);
    final wave = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase + index * 0.75));
    return 6 + (_maxHeight - 6) * (0.35 + 0.65 * centerWeight) * wave;
  }
}
