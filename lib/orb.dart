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

/// The glowing arc-reactor orb from the approved design.
///
/// Concentric cyan rings, tick marks, two bright arc segments and a
/// white-cyan core with an outer halo. Animation by state:
/// idle = slow breathing, listening = faster pulse,
/// thinking = rotating arc segments, speaking = strong core pulse.
class ArcReactorOrb extends StatefulWidget {
  const ArcReactorOrb({super.key, required this.state, this.size = 250});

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
  static const _lightCyan = Color(0xFFBAE6FD);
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
    _paintOuterRing(canvas, center, maxR * 0.985);
    _paintTicks(canvas, center, maxR);
    _paintMidRing(canvas, center, maxR * 0.705 * breathe);
    _paintArcSegments(canvas, center, maxR * 0.565);
    _paintCore(canvas, center, maxR * 0.368 * breathe);
  }

  void _paintHalo(Canvas canvas, Offset center, double maxR, double breathe) {
    final r = maxR * breathe;
    final rect = Rect.fromCircle(center: center, radius: r);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          _cyan.withValues(alpha: 0.35),
          _cyan.withValues(alpha: 0.12),
          _cyan.withValues(alpha: 0),
        ],
        stops: const [0, 0.45, 0.72],
      ).createShader(rect);
    canvas.drawCircle(center, r, paint);
  }

  void _glowRing(
    Canvas canvas,
    Offset center,
    double radius, {
    required Color color,
    required double strokeWidth,
    required double glowAlpha,
  }) {
    // Wide soft under-stroke for the glow, then the crisp ring.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * 5
        ..color = color.withValues(alpha: glowAlpha)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = color,
    );
  }

  void _paintOuterRing(Canvas canvas, Offset center, double radius) {
    _glowRing(
      canvas,
      center,
      radius,
      color: const Color(0xFF7DD3FC).withValues(alpha: 0.75),
      strokeWidth: 2,
      glowAlpha: 0.20,
    );
  }

  void _paintTicks(Canvas canvas, Offset center, double maxR) {
    final paint = Paint()
      ..color = _lightCyan.withValues(alpha: 0.9)
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    const tickCount = 30;
    final inner = maxR * 0.80;
    final outer = maxR * 0.885;
    for (var i = 0; i < tickCount; i++) {
      final angle = rotation * 0.15 + i * 2 * math.pi / tickCount;
      final dir = Offset(math.cos(angle), math.sin(angle));
      canvas.drawLine(center + dir * inner, center + dir * outer, paint);
    }
  }

  void _paintMidRing(Canvas canvas, Offset center, double radius) {
    _glowRing(
      canvas,
      center,
      radius,
      color: _cyan.withValues(alpha: 0.9),
      strokeWidth: 3,
      glowAlpha: 0.30,
    );
  }

  void _paintArcSegments(Canvas canvas, Offset center, double radius) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.20
      ..strokeCap = StrokeCap.butt
      ..color = _paleCyan.withValues(alpha: 0.95);
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.30
      ..strokeCap = StrokeCap.butt
      ..color = _cyan.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
    // Two bright segments opposite each other, as in the design.
    for (final offset in [0.0, math.pi]) {
      final start = rotation + offset + 0.35;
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
    // Bright white-cyan core.
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = const RadialGradient(
          colors: [Colors.white, _lightCyan, _cyan, _deepCyan],
          stops: [0, 0.34, 0.68, 1],
        ).createShader(rect),
    );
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
  static const _maxHeight = 30.0;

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
        opacity: widget.active ? 1 : 0,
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
                        colors: [Color(0xFFBAE6FD), Color(0xFF0284C7)],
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
