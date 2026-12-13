import 'dart:async';

import 'package:flutter/material.dart';

import 'actions.dart';
import 'brain_service.dart';
import 'language.dart';
import 'orb.dart';
import 'voice_service.dart';

/// Jarvis home screen: arc-reactor orb, greeting, response card,
/// suggestion chips, text fallback and the glowing mic button.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final VoiceService _voice = VoiceService();
  final BrainService _brain = BrainService();
  final JarvisActions _actions = JarvisActions();
  final TextEditingController _textController = TextEditingController();

  JarvisState _state = JarvisState.idle;
  bool _voiceFailed = false;
  String _cardLabel = 'JARVIS';
  String _cardText =
      'At your service, Sir. Tap the microphone and tell me what you need.';

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning, Sir.';
    if (hour < 17) return 'Good afternoon, Sir.';
    return 'Good evening, Sir.';
  }

  @override
  void initState() {
    super.initState();
    // Warm up speech in/out so the first tap answers fast.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_voice.warmUp());
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    unawaited(_voice.dispose());
    super.dispose();
  }

  // ------------------------------------------------------------------
  // Interaction flow
  // ------------------------------------------------------------------

  Future<void> _onMicTap() async {
    if (_state == JarvisState.listening) {
      await _voice.stopListening();
      return;
    }
    if (_state == JarvisState.speaking) {
      await _voice.stopSpeaking();
      if (mounted) setState(() => _state = JarvisState.idle);
      return;
    }
    if (_state == JarvisState.thinking) return;

    setState(() {
      _state = JarvisState.listening;
      _cardLabel = 'YOU';
      _cardText = 'Listening…';
    });
    final started = await _voice.startListening(
      onPartial: (partial) {
        if (!mounted || _state != JarvisState.listening) return;
        setState(() {
          _cardLabel = 'YOU';
          _cardText = partial.isEmpty ? 'Listening…' : partial;
        });
      },
      onFinal: (finalText) {
        if (!mounted) return;
        if (finalText.trim().isEmpty) {
          unawaited(_apologize());
        } else {
          unawaited(_process(finalText.trim()));
        }
      },
      onError: () {
        if (!mounted) return;
        unawaited(_apologize());
      },
    );
    if (!started && mounted && _state == JarvisState.listening) {
      // startListening already routed the failure to onError.
    }
  }

  Future<void> _apologize() async {
    const reply =
        "I'm sorry, Sir. I couldn't hear that clearly. Please try again.";
    await _reply(reply);
  }

  Future<void> _process(String text) async {
    final hint = detectLanguage(text);
    setState(() {
      _state = JarvisState.thinking;
      _cardLabel = 'YOU';
      _cardText = text;
    });
    try {
      final action = await _actions.tryHandle(text);
      if (!mounted) return;
      if (action != null) {
        await _reply(action.reply, hint: hint, deferred: action.deferred);
        return;
      }
      final reply = await _brain.ask(text);
      if (!mounted) return;
      await _reply(reply, hint: hint);
    } catch (_) {
      if (!mounted) return;
      await _reply(
        "I'm having trouble reaching my systems, Sir. Please try again.",
        hint: hint,
      );
    }
  }

  /// Show a reply in the card and speak it; run any deferred phone
  /// action just after the confirmation starts speaking.
  Future<void> _reply(
    String reply, {
    JarvisLanguage? hint,
    Future<void> Function()? deferred,
  }) async {
    if (!mounted) return;
    setState(() {
      _cardLabel = 'JARVIS';
      _cardText = reply;
      _state = JarvisState.speaking;
    });
    if (deferred != null) {
      Future.delayed(const Duration(milliseconds: 900), () async {
        try {
          await deferred();
        } catch (_) {
          // The spoken confirmation already covered the attempt.
        }
      });
    }
    final spoke = await _voice.speak(reply, hint: hint);
    if (mounted && _state == JarvisState.speaking) {
      setState(() {
        _state = JarvisState.idle;
        _voiceFailed = !spoke;
      });
    }
  }

  void _onChipTap(String command) {
    if (_state == JarvisState.listening || _state == JarvisState.thinking) {
      return;
    }
    unawaited(_voice.stopSpeaking());
    unawaited(_process(command));
  }

  void _onTextSubmit(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    _textController.clear();
    FocusScope.of(context).unfocus();
    unawaited(_voice.stopSpeaking());
    unawaited(_process(text));
  }

  // ------------------------------------------------------------------
  // UI
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(child: _JarvisBackground()),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
              child: Column(
                children: [
                  _buildTopBar(),
                  const SizedBox(height: 30),
                  Text(
                    _greeting,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFF0F9FF),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'How may I assist you today?',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Color(0xFF7DD3FC)),
                  ),
                  const SizedBox(height: 26),
                  ArcReactorOrb(state: _state, size: 250),
                  const SizedBox(height: 18),
                  Text(
                    _state.label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3,
                      color: Color(0xFF7DD3FC),
                    ),
                  ),
                  const SizedBox(height: 10),
                  VoiceWaveform(
                    active:
                        _state == JarvisState.listening ||
                        _state == JarvisState.speaking,
                  ),
                  const SizedBox(height: 20),
                  _buildResponseCard(),
                  if (_voiceFailed) ...[
                    const SizedBox(height: 10),
                    const Text(
                      'Voice output failed — check media volume and '
                      'Text-to-speech in phone Settings.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  _buildChips(),
                  const SizedBox(height: 18),
                  _buildTextInput(),
                  const SizedBox(height: 24),
                  _buildMicButton(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        RichText(
          text: const TextSpan(
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: 4,
            ),
            children: [
              TextSpan(
                text: 'JAR',
                style: TextStyle(color: Color(0xFFBAE6FD)),
              ),
              TextSpan(
                text: 'VIS',
                style: TextStyle(color: Color(0xFF38BDF8)),
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF22C55E),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF22C55E).withValues(alpha: 0.9),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Text(
              'ALL SYSTEMS ONLINE',
              style: TextStyle(
                fontSize: 11,
                letterSpacing: 1,
                color: Color(0xFF7DD3FC),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildResponseCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF082F49).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF38BDF8).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _cardLabel,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
              color: Color(0xFF38BDF8),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            _cardText,
            style: const TextStyle(
              fontSize: 15,
              height: 1.55,
              color: Color(0xFFE0F2FE),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChips() {
    const chips = [
      'Call Ahmed',
      'Set alarm 7 AM',
      'Weather today',
      'Open WhatsApp',
    ];
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 9,
      runSpacing: 9,
      children: [
        for (final chip in chips)
          Material(
            color: const Color(0xFF082F49).withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              onTap: () => _onChipTap(chip),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: const Color(0xFF38BDF8).withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  chip,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFBAE6FD),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildTextInput() {
    return TextField(
      controller: _textController,
      onSubmitted: _onTextSubmit,
      textInputAction: TextInputAction.send,
      style: const TextStyle(color: Color(0xFFE0F2FE), fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Type instead…',
        hintStyle: TextStyle(
          color: const Color(0xFF7DD3FC).withValues(alpha: 0.6),
          fontSize: 14,
        ),
        filled: true,
        fillColor: const Color(0xFF082F49).withValues(alpha: 0.35),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(
            color: const Color(0xFF38BDF8).withValues(alpha: 0.3),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(
            color: const Color(0xFF38BDF8).withValues(alpha: 0.3),
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Color(0xFF38BDF8)),
        ),
        suffixIcon: IconButton(
          onPressed: () => _onTextSubmit(_textController.text),
          icon: const Icon(Icons.send, color: Color(0xFF7DD3FC), size: 20),
        ),
      ),
    );
  }

  Widget _buildMicButton() {
    final listening = _state == JarvisState.listening;
    return Column(
      children: [
        GestureDetector(
          onTap: () => unawaited(_onMicTap()),
          child: Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(0, -0.3),
                colors: [Color(0xFF7DD3FC), Color(0xFF0284C7)],
                stops: [0, 0.85],
              ),
              border: Border.all(
                color: const Color(0xFFE0F2FE).withValues(alpha: 0.8),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.9),
                  blurRadius: 34,
                ),
                BoxShadow(
                  color: const Color(0xFF0284C7).withValues(alpha: 0.5),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(
              listening ? Icons.stop : Icons.mic,
              color: Colors.white,
              size: 30,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          listening ? 'Tap to stop' : 'Tap to speak',
          style: const TextStyle(
            fontSize: 12,
            letterSpacing: 1,
            color: Color(0xFF7DD3FC),
          ),
        ),
      ],
    );
  }
}

/// Dark navy radial background with a faint cyan tech grid,
/// matching the approved design.
class _JarvisBackground extends StatelessWidget {
  const _JarvisBackground();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.35),
          radius: 1.25,
          colors: [Color(0xFF0B2A4A), Color(0xFF04121F), Color(0xFF010409)],
          stops: [0, 0.5, 1],
        ),
      ),
      child: CustomPaint(painter: _GridPainter()),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.05)
      ..strokeWidth = 1;
    const step = 34.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    // Fade the grid toward the edges like the design's mask.
    final fadeRect = Offset.zero & size;
    canvas.drawRect(
      fadeRect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.2),
          radius: 0.95,
          colors: [
            const Color(0xFF010409).withValues(alpha: 0),
            const Color(0xFF010409).withValues(alpha: 0.55),
          ],
          stops: const [0.45, 1],
        ).createShader(fadeRect),
    );
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => false;
}
