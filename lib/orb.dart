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

/// The premium HUD arc-reactor orb: segmented outer ring, tick ring,
/// rotating scanner arc, bright arc segments, dashed inner ring and
/// a glowing core with J.A.R.V.I.S at the center.
///
/// Animation by state: idle = slow breathing, listening = faster
/// pulse, thinking = fast rotating scanner, speaking = strong
/// core pulse.
class ArcReactorOrb extends StatefulWidget {
  const ArcReactorOrb({super.key, required this.state, this.size = 252});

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
      duration: const Duration(seconds: 24),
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
    _rotate.duration = state == JarvisState.thinking
        ? const Duration(milliseconds: 2600)
        : const Duration(seconds: 24);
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
          // Smooth the pulse with a sine ease.
          final t = 0.5 - 0.5 * math.cos(_pulse.value * math.pi);
          return CustomPaint(
            painter: _OrbPainter(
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

class _OrbPainter extends CustomPainter {
  _OrbPainter({
    required this.state,
    required this.pulse,
    required this.rotation,
  });

  final JarvisState state;
  final double pulse; // 0..1
  final double rotation; // radians

  static const _cyan = Color(0xFF38BDF8);
  static const _lightCyan = Color(0xFF7DD3FC);
  static const _paleCyan = Color(0xFFE0F2FE);
  static const _deepCyan = Color(0xFF0369A1);

  double get _amplitude => switch (state) {
    JarvisState.idle => 0.03,
    JarvisState.listening => 0.06,
    JarvisState.thinking => 0.04,
    JarvisState.speaking => 0.11,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;
    final breathe = 1 + _amplitude * (pulse - 0.5) * 2;

    _paintHalo(canvas, center, maxR, breathe);
    _paintSegmentedRing(canvas, center, maxR * 0.96, rotation * 0.35);
    _paintDashedRing(canvas, center, maxR * 0.885);
    _paintTicks(canvas, center, maxR);
    _paintScanner(canvas, center, maxR * 0.65, rotation);
    _paintArcSegments(canvas, center, maxR * 0.525, rotation);
    _paintDashedRing(canvas, center, maxR * 0.415, inner: true);
    _paintCore(canvas, center, maxR * 0.365 * breathe);
    _paintOrbitDots(canvas, center, maxR);
  }

  void _paintHalo(Canvas canvas, Offset center, double maxR, double breathe) {
    final r = maxR * breathe;
    final rect = Rect.fromCircle(center: center, radius: r);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          _cyan.withValues(alpha: 0.34),
          _cyan.withValues(alpha: 0.12),
          _cyan.withValues(alpha: 0),
        ],
        stops: const [0, 0.45, 0.72],
      ).createShader(rect);
    canvas.drawCircle(center, r, paint);
  }

  /// Outer HUD ring made of bright segments with gaps, slowly turning.
  void _paintSegmentedRing(
    Canvas canvas,
    Offset center,
    double radius,
    double startAngle,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..color = _lightCyan.withValues(alpha: 0.9);
    // Segment lengths as fractions of the full circle.
    const segments = [0.16, 0.09, 0.25, 0.08];
    const gap = 0.105;
    var angle = startAngle - math.pi / 2;
    for (final fraction in segments) {
      final sweep = fraction * 2 * math.pi;
      canvas.drawArc(rect, angle, sweep, false, paint);
      angle += sweep + gap * 2 * math.pi;
    }
  }

  void _paintDashedRing(
    Canvas canvas,
    Offset center,
    double radius, {
    bool inner = false,
  }) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = _lightCyan.withValues(alpha: inner ? 0.55 : 0.32);
    final dashCount = inner ? 36 : 64;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < dashCount; i++) {
      final start = i * 2 * math.pi / dashCount;
      canvas.drawArc(rect, start, 0.035, false, paint);
    }
  }

  void _paintTicks(Canvas canvas, Offset center, double maxR) {
    final paint = Paint()
      ..color = _paleCyan.withValues(alpha: 0.92)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    const tickCount = 48;
    for (var i = 0; i < tickCount; i++) {
      final angle = rotation * 0.15 + i * 2 * math.pi / tickCount;
      final dir = Offset(math.cos(angle), math.sin(angle));
      final inner = maxR * 0.715;
      final outer = maxR * (i % 4 == 0 ? 0.82 : 0.775);
      canvas.drawLine(center + dir * inner, center + dir * outer, paint);
    }
  }

  /// The scanner ring: one long arc with a gap, rotating.
  void _paintScanner(
    Canvas canvas,
    Offset center,
    double radius,
    double startAngle,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawArc(
      rect,
      startAngle,
      math.pi * 1.72,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = _cyan,
    );
  }

  void _paintArcSegments(
    Canvas canvas,
    Offset center,
    double radius,
    double startAngle,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.20
      ..strokeCap = StrokeCap.butt
      ..color = _paleCyan.withValues(alpha: 0.95);
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.32
      ..strokeCap = StrokeCap.butt
      ..color = _cyan.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    // Two bright segments opposite each other, as in the design.
    for (final offset in [0.0, math.pi]) {
      final start = startAngle + offset + 0.35;
      const sweep = 0.96; // ~55 degrees
      canvas.drawArc(rect, start, sweep, false, glowPaint);
      canvas.drawArc(rect, start, sweep, false, paint);
    }
  }

  void _paintCore(Canvas canvas, Offset center, double radius) {
    // Outer bloom.
    final bloomRect = Rect.fromCircle(center: center, radius: radius * 2.1);
    canvas.drawCircle(
      center,
      radius * 2.1,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _cyan.withValues(alpha: 0.55),
            _cyan.withValues(alpha: 0.18),
            _cyan.withValues(alpha: 0),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(bloomRect),
    );
    // Glowing core disc.
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            _paleCyan.withValues(alpha: 0.95),
            _cyan.withValues(alpha: 0.55),
            _deepCyan.withValues(alpha: 0.15),
          ],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );
    // J.A.R.V.I.S at the center, as in the reference design.
    final textPainter = TextPainter(
      text: TextSpan(
        text: 'J.A.R.V.I.S',
        style: TextStyle(
          fontSize: radius * 0.30,
          fontWeight: FontWeight.w800,
          letterSpacing: radius * 0.07,
          color: const Color(0xFFF0F9FF),
          shadows: [
            Shadow(color: _cyan.withValues(alpha: 0.9), blurRadius: 10),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    textPainter.paint(
      canvas,
      center - Offset(textPainter.width / 2, textPainter.height / 2),
    );
  }

  void _paintOrbitDots(Canvas canvas, Offset center, double maxR) {
    final paint = Paint()..color = _paleCyan;
    for (final angle in [-math.pi / 2, math.pi * 0.78, math.pi * 0.22]) {
      final pos = center + Offset(math.cos(angle), math.sin(angle)) * maxR;
      canvas.drawCircle(pos, maxR * 0.014, paint);
    }
  }

  @override
  bool shouldRepaint(_OrbPainter oldDelegate) =>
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
