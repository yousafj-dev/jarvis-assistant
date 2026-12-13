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
/// blue, violet and pink bands, glowing sound waves through it and
/// ripple rings expanding around it — matching the approved design
/// and the app logo, on a full black background.
///
/// Animation by state: idle = slow breathing and gentle waves,
/// listening/speaking = bigger faster waves and ripples,
/// thinking = faster swirling.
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
      JarvisState.listening => const Duration(seconds: 14),
      JarvisState.speaking => const Duration(seconds: 16),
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
              progress: _rotate.value,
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
    required this.progress,
  });

  final JarvisState state;
  final double pulse; // 0..1
  final double rotation; // radians
  final double progress; // 0..1 loop

  double get _amplitude => switch (state) {
    JarvisState.idle => 0.025,
    JarvisState.listening => 0.05,
    JarvisState.thinking => 0.035,
    JarvisState.speaking => 0.09,
  };

  /// How strong the sound waves and ripples are in this state.
  double get _waveStrength => switch (state) {
    JarvisState.idle => 0.45,
    JarvisState.listening => 1.0,
    JarvisState.thinking => 0.65,
    JarvisState.speaking => 1.0,
  };

  // Swirl bands: radius factor, start, sweep, gradient colors,
  // alpha, width factor, rotation speed/direction.
  static const _bands =
      <(double, double, double, List<Color>, double, double, double)>[
        (
          0.92,
          -2.6,
          3.4,
          [Color(0xFF22D3EE), Color(0xFF3B82F6), Color(0xFF8B5CF6), Color(0xFFEC4899)],
          0.80,
          0.30,
          1.0,
        ),
        (
          0.84,
          0.6,
          3.1,
          [Color(0xFFF472B6), Color(0xFFA855F7), Color(0xFF06B6D4)],
          0.75,
          0.25,
          -0.8,
        ),
        (
          0.72,
          -1.2,
          3.3,
          [Color(0xFF06B6D4), Color(0xFF6366F1), Color(0xFFF472B6)],
          0.70,
          0.20,
          1.2,
        ),
        (
          0.58,
          1.8,
          3.0,
          [Color(0xFF38BDF8), Color(0xFF818CF8), Color(0xFFDB2777)],
          0.65,
          0.16,
          -1.4,
        ),
        (
          0.44,
          -0.4,
          3.2,
          [Color(0xFF22D3EE), Color(0xFFA855F7), Color(0xFFF472B6)],
          0.60,
          0.13,
          1.7,
        ),
      ];

  static const _rippleColors = [
    Color(0xFFE0F2FE),
    Color(0xFF38BDF8),
    Color(0xFF818CF8),
    Color(0xFFA855F7),
    Color(0xFFF472B6),
  ];

  // Wave lines through the bubble: vertical offset factor, color,
  // alpha, width factor, phase offset.
  static const _waves = <(double, Color, double, double, double)>[
    (0.0, Color(0xFFE0F2FE), 0.90, 0.045, 0.0),
    (0.14, Color(0xFF22D3EE), 0.70, 0.038, 0.9),
    (-0.14, Color(0xFFF472B6), 0.65, 0.038, 1.8),
    (0.27, Color(0xFF818CF8), 0.55, 0.034, 2.7),
    (-0.27, Color(0xFF38BDF8), 0.55, 0.034, 3.6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = size.width / 2;
    final breathe = 1 + _amplitude * (pulse - 0.5) * 2;
    final sphereR = maxR * 0.78 * breathe;

    _paintHalo(canvas, center, maxR, breathe);
    _paintRipples(canvas, center, sphereR, maxR);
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
            const Color(0xFF38BDF8).withValues(alpha: 0.32),
            const Color(0xFF38BDF8).withValues(alpha: 0.08),
            const Color(0xFF38BDF8).withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 0.78],
        ).createShader(rect),
    );
  }

  /// Ripple rings expanding outward from the bubble, fading as
  /// they grow — the sound waves around it.
  void _paintRipples(
    Canvas canvas,
    Offset center,
    double sphereR,
    double maxR,
  ) {
    final strength = _waveStrength;
    for (var i = 0; i < _rippleColors.length; i++) {
      final phase = (progress * 2 + i / _rippleColors.length) % 1.0;
      final radius = sphereR * (1.04 + 0.24 * phase);
      if (radius > maxR * 0.995) continue;
      final alpha = (1 - phase) * 0.75 * strength;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6 - 1.1 * phase
          ..color = _rippleColors[i].withValues(alpha: alpha),
      );
    }
  }

  void _paintSphere(Canvas canvas, Offset center, double sphereR) {
    final rect = Rect.fromCircle(center: center, radius: sphereR);
    canvas.save();
    canvas.clipPath(Path()..addOval(rect));

    // Base sphere: deep indigo glass.
    canvas.drawCircle(
      center,
      sphereR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.38, -0.42),
          radius: 1.05,
          colors: const [
            Color(0xFF4F6BFF),
            Color(0xFF27348C),
            Color(0xFF141B4D),
            Color(0xFF070B24),
          ],
          stops: const [0, 0.38, 0.72, 1],
        ).createShader(rect),
    );

    final blur = MaskFilter.blur(BlurStyle.normal, sphereR * 0.07);
    final softBlur = MaskFilter.blur(BlurStyle.normal, sphereR * 0.04);

    // Color glows inside the glass.
    final glows = <(Offset, double, double, Color, double)>[
      (Offset(0.62, -0.6), 0.72, 0.52, const Color(0xFF06B6D4), 0.55),
      (Offset(-0.68, 0.64), 0.76, 0.55, const Color(0xFFDB2777), 0.50),
      (Offset(-0.6, -0.52), 0.6, 0.47, const Color(0xFF3B82F6), 0.55),
      (Offset(0.68, 0.68), 0.64, 0.52, const Color(0xFF7C3AED), 0.55),
    ];
    for (final (offset, w, h, color, alpha) in glows) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center + offset * sphereR,
          width: sphereR * 2 * w,
          height: sphereR * 2 * h,
        ),
        Paint()
          ..color = color.withValues(alpha: alpha)
          ..maskFilter = blur,
      );
    }

    // Iridescent swirl bands with gradient color, slowly turning.
    for (final (radiusFactor, start, sweep, colors, alpha, widthFactor, speed)
        in _bands) {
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
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              for (final c in colors) c.withValues(alpha: alpha),
            ],
          ).createShader(rect)
          ..maskFilter = softBlur,
      );
    }

    // Depth shadow lower-right.
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(sphereR * 0.46, sphereR * 0.55),
        width: sphereR * 1.36,
        height: sphereR * 1.05,
      ),
      Paint()
        ..color = const Color(0xFF05081C).withValues(alpha: 0.5)
        ..maskFilter = blur,
    );

    // Glowing sound waves through the bubble.
    _paintWaves(canvas, center, sphereR, softBlur);

    // Rim lights.
    final rims = <(double, double, Color, double)>[
      (-2.9, 1.85, const Color(0xFFE0F2FE), 0.9),
      (0.35, 1.7, const Color(0xFF22D3EE), 0.85),
      (2.15, 1.35, const Color(0xFFF472B6), 0.8),
    ];
    for (final (start, sweep, color, alpha) in rims) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: sphereR * 0.95),
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sphereR * 0.055
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: alpha)
          ..maskFilter = softBlur,
      );
    }

    // Specular highlights.
    canvas.save();
    canvas.translate(
      center.dx - sphereR * 0.4,
      center.dy - sphereR * 0.56,
    );
    canvas.rotate(-0.42);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: sphereR * 0.58,
        height: sphereR * 0.32,
      ),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..maskFilter = softBlur,
    );
    canvas.restore();
    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(-sphereR * 0.32, -sphereR * 0.46),
        width: sphereR * 0.26,
        height: sphereR * 0.14,
      ),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.7)
        ..maskFilter = softBlur,
    );

    canvas.restore();

    // Sphere outline.
    canvas.drawCircle(
      center,
      sphereR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = const Color(0xFFBAE6FD).withValues(alpha: 0.65),
    );
  }

  void _paintWaves(
    Canvas canvas,
    Offset center,
    double sphereR,
    MaskFilter softBlur,
  ) {
    final strength = _waveStrength;
    final phase = rotation * 3;
    for (final (offsetFactor, color, alpha, widthFactor, phaseOffset)
        in _waves) {
      final baseY = center.dy + sphereR * offsetFactor;
      final amplitude = sphereR * 0.16 * strength;
      final path = Path();
      const steps = 48;
      for (var i = 0; i <= steps; i++) {
        final xFactor = -1.05 + 2.1 * i / steps;
        final x = center.dx + sphereR * xFactor;
        final y =
            baseY +
            math.sin(xFactor * 4.4 + phase + phaseOffset) * amplitude;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sphereR * widthFactor
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: alpha * (0.55 + 0.45 * strength))
          ..maskFilter = softBlur,
      );
    }
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.pulse != pulse ||
      oldDelegate.rotation != rotation ||
      oldDelegate.progress != progress;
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
