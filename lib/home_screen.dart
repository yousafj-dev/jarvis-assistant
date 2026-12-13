import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'actions.dart';
import 'brain_service.dart';
import 'language.dart';
import 'orb.dart';
import 'voice_service.dart';

/// One line of conversation history.
class ChatEntry {
  const ChatEntry({
    required this.fromUser,
    required this.text,
    required this.time,
  });

  final bool fromUser;
  final String text;
  final DateTime time;

  Map<String, dynamic> toJson() => {
    'u': fromUser,
    't': text,
    'ts': time.millisecondsSinceEpoch,
  };

  factory ChatEntry.fromJson(Map<String, dynamic> json) => ChatEntry(
    fromUser: json['u'] as bool? ?? false,
    text: json['t'] as String? ?? '',
    time: DateTime.fromMillisecondsSinceEpoch(json['ts'] as int? ?? 0),
  );
}

/// Jarvis premium home: HUD orb, glass quick actions, conversation
/// card, ask bar and a bottom bar (Home, History, mic, Tools,
/// Settings) — following the approved reference design.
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

  int _tab = 0;
  JarvisState _state = JarvisState.idle;
  bool _voiceFailed = false;
  // The user speaks Urdu first; apologies and fallbacks match the
  // last language he actually used.
  JarvisLanguage _lastLanguage = JarvisLanguage.urdu;
  String _cardLabel = 'JARVIS';
  String _cardText =
      'At your service, Shahzada. Tap the microphone and tell me what you need.';

  final List<ChatEntry> _history = [];
  String _langPref = 'auto'; // auto | urdu | english
  bool _femaleVoice = false;
  String _callName = 'Shahzada';
  final TextEditingController _nameController = TextEditingController();

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning,';
    if (hour < 17) return 'Good afternoon,';
    return 'Good evening,';
  }

  /// Language Jarvis should reply in, honoring the Settings choice.
  JarvisLanguage get _replyLanguage => switch (_langPref) {
    'urdu' => JarvisLanguage.urdu,
    'english' => JarvisLanguage.english,
    _ => _lastLanguage,
  };

  @override
  void initState() {
    super.initState();
    // Warm up speech in/out so the first tap answers fast.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_voice.warmUp());
    });
    unawaited(_loadSaved());
  }

  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedHistory = prefs.getString('history');
      if (!mounted) return;
      setState(() {
        _langPref = prefs.getString('langPref') ?? 'auto';
        _femaleVoice = prefs.getBool('femaleVoice') ?? false;
        _voice.femaleVoice = _femaleVoice;
        _callName = prefs.getString('callName') ?? 'Shahzada';
        _nameController.text = _callName;
        _actions.callName = _callName;
        _brain.callName = _callName;
        _cardText =
            'At your service, $_callName. Tap the microphone and tell me what you need.';
        if (savedHistory != null) {
          final list = jsonDecode(savedHistory) as List<dynamic>;
          _history
            ..clear()
            ..addAll(
              list.map(
                (e) => ChatEntry.fromJson(e as Map<String, dynamic>),
              ),
            );
        }
      });
    } catch (_) {
      // Defaults are fine if storage is unavailable.
    }
  }

  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('langPref', _langPref);
      await prefs.setBool('femaleVoice', _femaleVoice);
      await prefs.setString('callName', _callName);
    } catch (_) {
      // Non-fatal.
    }
  }

  void _record(bool fromUser, String text) {
    _history.add(
      ChatEntry(fromUser: fromUser, text: text, time: DateTime.now()),
    );
    while (_history.length > 100) {
      _history.removeAt(0);
    }
    unawaited(() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          'history',
          jsonEncode(_history.map((e) => e.toJson()).toList()),
        );
      } catch (_) {
        // Non-fatal.
      }
    }());
  }

  @override
  void dispose() {
    _textController.dispose();
    _nameController.dispose();
    unawaited(_voice.dispose());
    super.dispose();
  }

  // ------------------------------------------------------------------
  // Interaction flow
  // ------------------------------------------------------------------

  Future<void> _onMicTap() async {
    if (_tab != 0) setState(() => _tab = 0);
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
    await _voice.startListening(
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
  }

  Future<void> _apologize() async {
    if (_replyLanguage == JarvisLanguage.urdu) {
      await _reply(
        '$_callName, maaf karna, saaf sunai nahi diya. Dobara bolo.',
        hint: JarvisLanguage.urdu,
      );
    } else {
      await _reply(
        "I'm sorry, $_callName. I couldn't hear that clearly. Please try again.",
        hint: JarvisLanguage.english,
      );
    }
  }

  Future<void> _process(String text) async {
    final hint = detectLanguage(text);
    _lastLanguage = hint;
    _record(true, text);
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
      final reply = await _brain.ask(
        text,
        hint: _replyLanguage,
        replyLanguage: _langPref == 'auto' ? null : _replyLanguage,
      );
      if (!mounted) return;
      await _reply(reply, hint: _replyLanguage);
    } catch (_) {
      if (!mounted) return;
      await _reply(
        _replyLanguage == JarvisLanguage.urdu
            ? '$_callName, mere system tak rasai nahi ho rahi. Dobara koshish karo.'
            : "I'm having trouble reaching my systems, $_callName. Please try again.",
        hint: _replyLanguage,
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
    _record(false, reply);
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

  void _onTextSubmit(String value) {
    final text = value.trim();
    if (text.isEmpty) return;
    _textController.clear();
    FocusScope.of(context).unfocus();
    unawaited(_voice.stopSpeaking());
    unawaited(_process(text));
  }

  /// Quick action that needs a spoken detail: show a hint, then listen.
  void _hintAndListen(String hint) {
    setState(() {
      _tab = 0;
      _cardLabel = 'JARVIS';
      _cardText = hint;
    });
    unawaited(_voice.stopSpeaking());
    unawaited(_onMicTap());
  }

  void _runCommand(String command) {
    setState(() => _tab = 0);
    unawaited(_voice.stopSpeaking());
    unawaited(_process(command));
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
            bottom: false,
            child: IndexedStack(
              index: _tab,
              children: [
                _buildHomeTab(context),
                _buildHistoryTab(),
                _buildToolsTab(),
                _buildSettingsTab(),
              ],
            ),
          ),
        ],
      ),
      floatingActionButton: _buildMicButton(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildHomeTab(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final orbSize = (width * 0.57).clamp(190.0, 226.0);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
      child: Column(
        children: [
          _buildTopBar(),
          const SizedBox(height: 10),
          RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w300,
                color: Color(0xFFF0F9FF),
              ),
              children: [
                TextSpan(text: '$_greeting '),
                TextSpan(
                  text: '$_callName.',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'HOW MAY I ASSIST YOU TODAY?',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 2,
              color: Color(0xFF7DD3FC),
            ),
          ),
          const SizedBox(height: 2),
          ArcReactorOrb(state: _state, size: orbSize),
          _buildStatusRow(),
          const SizedBox(height: 5),
          VoiceWaveform(
            active:
                _state == JarvisState.listening ||
                _state == JarvisState.speaking,
          ),
          const SizedBox(height: 9),
          _buildResponseCard(),
          if (_voiceFailed) ...[
            const SizedBox(height: 10),
            const Text(
              'Voice output failed — check media volume and '
              'Text-to-speech in phone Settings.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFFFCA5A5)),
            ),
          ],
          const SizedBox(height: 10),
          _buildQuickActions(),
          const SizedBox(height: 10),
          _buildAskBar(),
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
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: 6,
            ),
            children: [
              TextSpan(text: 'JAR', style: TextStyle(color: Color(0xFFE0F2FE))),
              TextSpan(text: 'VIS', style: TextStyle(color: Color(0xFF38BDF8))),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _glassIconButton(
              Icons.settings,
              () => setState(() => _tab = 3),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: () => setState(() => _tab = 3),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    center: Alignment(-0.3, -0.3),
                    colors: [Color(0xFF7DD3FC), Color(0xFF0284C7)],
                  ),
                  border: Border.all(
                    color: const Color(0xFFE0F2FE).withValues(alpha: 0.75),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.65),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: const Center(
                  child: Text(
                    'Y',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _glassIconButton(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF104A78).withValues(alpha: 0.6),
                const Color(0xFF04182A).withValues(alpha: 0.6),
              ],
            ),
            border: Border.all(
              color: const Color(0xFF7DD3FC).withValues(alpha: 0.4),
            ),
          ),
          child: Icon(icon, color: const Color(0xFFA5E3FF), size: 19),
        ),
      ),
    );
  }

  Widget _buildStatusRow() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 32,
          height: 1,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Colors.transparent, Color(0xFF38BDF8)],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          _state.label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 6,
            color: Color(0xFFA5E3FF),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          width: 32,
          height: 1,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF38BDF8), Colors.transparent],
            ),
          ),
        ),
      ],
    );
  }

  BoxDecoration _glassDecoration({double radius = 20}) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          const Color(0xFF104A78).withValues(alpha: 0.55),
          const Color(0xFF04182A).withValues(alpha: 0.6),
        ],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: const Color(0xFF7DD3FC).withValues(alpha: 0.42),
      ),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF0284C7).withValues(alpha: 0.26),
          blurRadius: 28,
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 24,
          offset: const Offset(0, 12),
        ),
      ],
    );
  }

  Widget _buildResponseCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 14),
      decoration: _glassDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF38BDF8),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.9),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 7),
              Text(
                _cardLabel,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                  color: Color(0xFF38BDF8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            _cardText,
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.5,
              color: Color(0xFFF0F9FF),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions() {
    final urdu = _replyLanguage == JarvisLanguage.urdu;
    final actions = <(IconData, String, String, VoidCallback)>[
      (
        Icons.call,
        'Call Contact',
        'Voice calling',
        () => _hintAndListen(
          urdu
              ? '$_callName, kis ko call karun? Naam bolo, jaise: Ahmed ko call karo.'
              : 'Who shall I call, $_callName? Say a name, like: Call Ahmed.',
        ),
      ),
      (
        Icons.alarm,
        'Set Alarm',
        'Smart reminders',
        () => _hintAndListen(
          urdu
              ? '$_callName, kis time ka alarm lagaun? Bolo, jaise: subah 7 baje alarm lagao.'
              : 'What time, $_callName? Say it like: Set alarm 7 AM.',
        ),
      ),
      (
        Icons.cloud,
        'Weather',
        'Live weather',
        () => _runCommand(urdu ? 'Aaj mausam kaisa hai' : 'Weather today'),
      ),
      (
        Icons.chat_bubble,
        'Messages',
        'Smart messaging',
        () => _hintAndListen(
          urdu
              ? '$_callName, kis ko message bhejun? Bolo, jaise: Ahmed ko WhatsApp par hello bhejo.'
              : 'Who shall I message, $_callName? Say it like: WhatsApp Ahmed hello.',
        ),
      ),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 11,
      crossAxisSpacing: 11,
      childAspectRatio: 2.12,
      children: [
        for (final (icon, title, subtitle, onTap) in actions)
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(19),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 12,
                ),
                decoration: _glassDecoration(radius: 19),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      icon,
                      color: const Color(0xFF38BDF8),
                      size: 23,
                      shadows: [
                        Shadow(
                          color: const Color(0xFF38BDF8).withValues(alpha: 0.75),
                          blurRadius: 10,
                        ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFF0F9FF),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF8FD4F7),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAskBar() {
    return TextField(
      controller: _textController,
      onSubmitted: _onTextSubmit,
      textInputAction: TextInputAction.send,
      style: const TextStyle(color: Color(0xFFF0F9FF), fontSize: 14),
      decoration: InputDecoration(
        hintText: 'Ask anything…',
        hintStyle: TextStyle(
          color: const Color(0xFFA5E3FF).withValues(alpha: 0.7),
          fontSize: 14,
        ),
        filled: true,
        fillColor: const Color(0xFF0C3A60).withValues(alpha: 0.45),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 19,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(
            color: const Color(0xFF7DD3FC).withValues(alpha: 0.38),
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: BorderSide(
            color: const Color(0xFF7DD3FC).withValues(alpha: 0.38),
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
    return GestureDetector(
      onTap: () => unawaited(_onMicTap()),
      child: Container(
        width: 66,
        height: 66,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(0, -0.35),
            colors: [Color(0xFFA5E3FF), Color(0xFF0EA5E9), Color(0xFF0369A1)],
            stops: [0, 0.55, 1],
          ),
          border: Border.all(
            color: const Color(0xFFE0F2FE).withValues(alpha: 0.9),
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF38BDF8).withValues(alpha: 0.95),
              blurRadius: 40,
            ),
            BoxShadow(
              color: const Color(0xFF0284C7).withValues(alpha: 0.55),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Icon(
          listening ? Icons.stop : Icons.mic,
          color: Colors.white,
          size: 28,
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    Widget tab(int index, IconData icon, String label) {
      final active = _tab == index;
      final color = active
          ? const Color(0xFFE0F2FE)
          : const Color(0xFF7DD3FC);
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = index),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  color: color,
                  size: 22,
                  shadows: active
                      ? [
                          Shadow(
                            color: const Color(0xFF38BDF8)
                                .withValues(alpha: 0.9),
                            blurRadius: 10,
                          ),
                        ]
                      : null,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(fontSize: 10.5, color: color),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            const Color(0xFF082A48).withValues(alpha: 0.72),
            const Color(0xFF020A14).withValues(alpha: 0.96),
          ],
        ),
        border: Border(
          top: BorderSide(
            color: const Color(0xFF7DD3FC).withValues(alpha: 0.3),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            tab(0, Icons.home, 'Home'),
            tab(1, Icons.history, 'History'),
            const SizedBox(width: 76), // space for the center mic
            tab(2, Icons.build, 'Tools'),
            tab(3, Icons.settings, 'Settings'),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------
  // History / Tools / Settings tabs
  // ------------------------------------------------------------------

  Widget _tabHeader(String title, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF0F9FF),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  Widget _buildHistoryTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tabHeader(
          'History',
          trailing: _history.isEmpty
              ? null
              : TextButton(
                  onPressed: () {
                    setState(_history.clear);
                    unawaited(() async {
                      try {
                        final prefs =
                            await SharedPreferences.getInstance();
                        await prefs.remove('history');
                      } catch (_) {
                        // Non-fatal.
                      }
                    }());
                  },
                  child: const Text(
                    'Clear',
                    style: TextStyle(color: Color(0xFF7DD3FC)),
                  ),
                ),
        ),
        Expanded(
          child: _history.isEmpty
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(28),
                    child: Text(
                      'No conversation yet, $_callName.\nTap the microphone and say something.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.6,
                        color: Color(0xFF8FD4F7),
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 90),
                  itemCount: _history.length,
                  itemBuilder: (context, index) {
                    final entry = _history[_history.length - 1 - index];
                    final time =
                        '${entry.time.hour.toString().padLeft(2, '0')}:'
                        '${entry.time.minute.toString().padLeft(2, '0')}';
                    return Align(
                      alignment: entry.fromUser
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 11,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
                        ),
                        decoration: _glassDecoration(radius: 17).copyWith(
                          border: Border.all(
                            color: entry.fromUser
                                ? const Color(0xFF38BDF8)
                                      .withValues(alpha: 0.65)
                                : const Color(0xFF7DD3FC)
                                      .withValues(alpha: 0.32),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.fromUser ? 'YOU · $time' : 'JARVIS · $time',
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 2,
                                color: Color(0xFF38BDF8),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              entry.text,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 1.45,
                                color: Color(0xFFF0F9FF),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildToolsTab() {
    // (icon, title, example phrase, action) grouped by section.
    final sections =
        <(String, List<(IconData, String, String, VoidCallback)>)>[
          (
            'PHONE CONTROL',
            [
              (
                Icons.flashlight_on,
                'Torch on / off',
                '“Torch on karo” / “Torch band karo”',
                () => _runCommand('Torch'),
              ),
              (
                Icons.volume_up,
                'Volume up',
                '“Awaz barhao”',
                () => _runCommand('Volume up'),
              ),
              (
                Icons.volume_down,
                'Volume down',
                '“Awaz kam karo”',
                () => _runCommand('Volume down'),
              ),
              (
                Icons.volume_off,
                'Mute',
                '“Mute karo”',
                () => _runCommand('Mute karo'),
              ),
              (
                Icons.music_note,
                'Music play / pause',
                '“Gana chalao” / “Gana roko”',
                () => _runCommand('Gana chalao'),
              ),
              (
                Icons.skip_next,
                'Next song',
                '“Agla gana”',
                () => _runCommand('Agla gana'),
              ),
              (
                Icons.vibration,
                'Vibrate mode',
                '“Vibrate par lagao”',
                () => _runCommand('Vibrate par lagao'),
              ),
              (
                Icons.notifications_off,
                'Silent mode',
                '“Silent karo”',
                () => _runCommand('Silent karo'),
              ),
              (
                Icons.battery_charging_full,
                'Battery',
                '“Battery kitni hai”',
                () => _runCommand('Battery kitni hai'),
              ),
            ],
          ),
          (
            'SETTINGS PANELS',
            [
              (
                Icons.wifi,
                'Wi-Fi',
                '“WiFi kholo” — panel se on/off',
                () => _runCommand('WiFi kholo'),
              ),
              (
                Icons.bluetooth,
                'Bluetooth',
                '“Bluetooth kholo” — panel se on/off',
                () => _runCommand('Bluetooth kholo'),
              ),
              (
                Icons.signal_cellular_alt,
                'Mobile data',
                '“Mobile data kholo” — panel se on/off',
                () => _runCommand('Mobile data kholo'),
              ),
              (
                Icons.airplanemode_active,
                'Airplane mode',
                '“Airplane mode kholo” — panel se on/off',
                () => _runCommand('Airplane mode kholo'),
              ),
              (
                Icons.wifi_tethering,
                'Hotspot',
                '“Hotspot kholo” — panel se on/off',
                () => _runCommand('Hotspot kholo'),
              ),
              (
                Icons.location_on,
                'Location / GPS',
                '“GPS kholo” — panel se on/off',
                () => _runCommand('GPS kholo'),
              ),
              (
                Icons.brightness_6,
                'Brightness',
                '“Brightness kholo” — panel se set karo',
                () => _runCommand('Brightness kholo'),
              ),
            ],
          ),
          (
            'DAILY',
            [
              (
                Icons.call,
                'Call a contact',
                '“Ahmed ko call karo”',
                () => _hintAndListen('$_callName, kis ko call karun? Naam bolo.'),
              ),
              (
                Icons.chat_bubble,
                'WhatsApp message',
                '“Ahmed ko WhatsApp par hello bhejo”',
                () => _hintAndListen(
                  '$_callName, kis ko message bhejun? Naam aur message bolo.',
                ),
              ),
              (
                Icons.sms,
                'SMS',
                '“Ahmed ko SMS bhejo”',
                () => _hintAndListen('$_callName, kis ko SMS karun? Naam bolo.'),
              ),
              (
                Icons.alarm,
                'Set an alarm',
                '“Subah 7 baje alarm lagao”',
                () => _hintAndListen('$_callName, kis time ka alarm lagaun?'),
              ),
              (
                Icons.timer,
                'Timer',
                '“5 minute ka timer lagao”',
                () => _hintAndListen('$_callName, timer kitne minute ka lagaun?'),
              ),
              (
                Icons.cloud,
                'Live weather',
                '“Aaj mausam kaisa hai”',
                () => _runCommand('Aaj mausam kaisa hai'),
              ),
              (
                Icons.photo_camera,
                'Camera',
                '“Camera kholo”',
                () => _runCommand('Camera kholo'),
              ),
              (
                Icons.apps,
                'Open an app',
                '“WhatsApp kholo”',
                () => _hintAndListen('$_callName, konsi app kholun? Naam bolo.'),
              ),
              (
                Icons.directions,
                'Directions',
                '“Lahore ka rasta batao”',
                () => _hintAndListen(
                  '$_callName, kahan ka rasta bataun? Jagah ka naam bolo.',
                ),
              ),
              (
                Icons.schedule,
                'Time and date',
                '“Time kia hai”',
                () => _runCommand('Time kia hai'),
              ),
            ],
          ),
        ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tabHeader('Tools'),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text(
            'Tap a tool, or just say the command.',
            style: TextStyle(fontSize: 13, color: Color(0xFF8FD4F7)),
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 90),
            children: [
              for (final (section, tools) in sections) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 10),
                  child: Text(
                    section,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 3,
                      color: Color(0xFF38BDF8),
                    ),
                  ),
                ),
                for (final (icon, title, example, onTap) in tools)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: onTap,
                        borderRadius: BorderRadius.circular(17),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 15,
                            vertical: 13,
                          ),
                          decoration: _glassDecoration(radius: 17),
                          child: Row(
                            children: [
                              Icon(
                                icon,
                                color: const Color(0xFF38BDF8),
                                size: 24,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFF0F9FF),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      example,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: Color(0xFF8FD4F7),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(
                                Icons.arrow_forward_ios,
                                color: Color(0xFF7DD3FC),
                                size: 15,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsTab() {
    Widget optionRow<T>(
      String title,
      String subtitle,
      List<(T, String)> options,
      T selected,
      ValueChanged<T> onChanged,
    ) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: _glassDecoration(radius: 19),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Color(0xFFF0F9FF),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12.5,
                color: Color(0xFF8FD4F7),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 9,
              children: [
                for (final (value, label) in options)
                  ChoiceChip(
                    label: Text(label),
                    selected: value == selected,
                    onSelected: (_) => onChanged(value),
                    selectedColor: const Color(0xFF0284C7),
                    backgroundColor: const Color(0xFF082F49)
                        .withValues(alpha: 0.55),
                    labelStyle: TextStyle(
                      color: value == selected
                          ? Colors.white
                          : const Color(0xFFBAE6FD),
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: const Color(0xFF38BDF8).withValues(alpha: 0.5),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 90),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _tabHeader('Settings'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: _glassDecoration(radius: 19),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'What should Jarvis call you?',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF0F9FF),
                        ),
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Jarvis will use this name instead of Sir.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF8FD4F7),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _nameController,
                              style: const TextStyle(
                                color: Color(0xFFF0F9FF),
                                fontSize: 15,
                              ),
                              decoration: InputDecoration(
                                hintText: 'Shahzada',
                                hintStyle: TextStyle(
                                  color: const Color(0xFFA5E3FF)
                                      .withValues(alpha: 0.55),
                                ),
                                filled: true,
                                fillColor: const Color(0xFF082F49)
                                    .withValues(alpha: 0.55),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 12,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: BorderSide(
                                    color: const Color(0xFF38BDF8)
                                        .withValues(alpha: 0.5),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  borderSide: const BorderSide(
                                    color: Color(0xFF38BDF8),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          FilledButton(
                            onPressed: () {
                              final name = _nameController.text.trim();
                              if (name.isEmpty) return;
                              setState(() {
                                _callName = name;
                                _actions.callName = name;
                                _brain.callName = name;
                              });
                              unawaited(_saveSettings());
                              FocusScope.of(context).unfocus();
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0284C7),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text('Save'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                optionRow<String>(
                  'Reply language',
                  'Auto matches the language you speak, $_callName.',
                  const [
                    ('auto', 'Auto'),
                    ('urdu', 'Urdu'),
                    ('english', 'English'),
                  ],
                  _langPref,
                  (value) {
                    setState(() => _langPref = value);
                    unawaited(_saveSettings());
                  },
                ),
                const SizedBox(height: 12),
                optionRow<bool>(
                  'Jarvis voice',
                  'Human-like Urdu and English voice at natural speed.',
                  const [(false, 'Male'), (true, 'Female')],
                  _femaleVoice,
                  (value) {
                    setState(() {
                      _femaleVoice = value;
                      _voice.femaleVoice = value;
                    });
                    unawaited(_saveSettings());
                  },
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: _glassDecoration(radius: 19),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'About Jarvis',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF0F9FF),
                        ),
                      ),
                      SizedBox(height: 6),
                      Text(
                        'Version 1.2.0\n\n'
                        'Your voice assistant, $_callName. The microphone only '
                        'listens when you tap it, contacts stay on this '
                        'phone, and nothing is stored anywhere else. '
                        'Spoken words are sent as text to the AI and '
                        'voice services so Jarvis can answer aloud.',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.55,
                          color: Color(0xFFBAE6FD),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Dark navy background with aurora glows and a faint tech grid,
/// matching the approved premium design.
class _JarvisBackground extends StatelessWidget {
  const _JarvisBackground();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.55),
          radius: 1.3,
          colors: [Color(0xFF0B2A4A), Color(0xFF04121F), Color(0xFF010409)],
          stops: [0, 0.52, 1],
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
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.04)
      ..strokeWidth = 1;
    const step = 32.0;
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
          center: const Alignment(0, -0.25),
          radius: 0.95,
          colors: [
            const Color(0xFF010409).withValues(alpha: 0),
            const Color(0xFF010409).withValues(alpha: 0.6),
          ],
          stops: const [0.42, 1],
        ).createShader(fadeRect),
    );
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => false;
}
