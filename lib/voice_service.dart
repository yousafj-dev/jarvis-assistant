import 'dart:async';
import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'edge_tts.dart';
import 'language.dart';

/// Voice in (speech-to-text) and voice out (text-to-speech).
///
/// Speech out uses the Edge neural voices first — human-like Urdu
/// and English at natural 1x speed — and falls back to the
/// on-device voice on any failure, so Jarvis always answers aloud.
class VoiceService {
  /// Settings choice: female neural voice instead of male.
  bool femaleVoice = false;

  // Created lazily on first use (inside try/catch-guarded methods),
  // so constructing VoiceService can never break the first frame.
  late final SpeechToText _stt = SpeechToText();
  late final FlutterTts _deviceTts = FlutterTts();
  late final AudioPlayer _player = AudioPlayer();

  bool _sttReady = false;
  String? _sttLocaleId;
  String? _sttFallbackLocaleId;
  bool _usingUrduLocale = true;
  bool _retriedLocale = false;
  bool _retryPending = false;
  DateTime? _listenStartedAt;
  DateTime? _sessionStartedAt;
  int _restartCount = 0;
  bool _userStopped = false;

  // Active listening session callbacks.
  void Function(String partial)? _onPartial;
  void Function(String finalText)? _onFinal;
  void Function()? _onListenError;
  bool _sessionActive = false;
  bool _finalDelivered = false;
  String _lastPartial = '';

  bool _speaking = false;
  Completer<void>? _speakCompleter;

  bool get isListening => _stt.isListening;
  bool get isSpeaking => _speaking;

  /// Prepare speech in/out at app start so the first tap does not
  /// pay the plugin initialization cost. Never prompts for the
  /// microphone permission — that happens on the first listen.
  Future<void> warmUp() async {
    unawaited(_initStt());
    try {
      await _deviceTts.setSpeechRate(0.5);
      await _deviceTts.setPitch(1.0);
      await _deviceTts.setVolume(1.0);
      await _deviceTts.awaitSpeakCompletion(true);
    } catch (_) {
      // Device voice warms up on first use instead.
    }
  }

  // ------------------------------------------------------------------
  // Speech in
  // ------------------------------------------------------------------

  Future<bool> _initStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(
        onError: (error) => _handleListenError(error.errorMsg),
        onStatus: (status) {
          // Session ended without a final result: deliver whatever
          // partial text we have (may be empty) exactly once.
          if ((status == 'done' || status == 'notListening') &&
              _sessionActive &&
              !_finalDelivered &&
              !_retryPending) {
            final started = _listenStartedAt;
            if (started != null &&
                DateTime.now().difference(started) <
                    const Duration(milliseconds: 600)) {
              return; // Late status from the previous attempt.
            }
            if (_lastPartial.trim().isEmpty && _canRestart) {
              _restartListening();
              return;
            }
            _deliverFinal(_lastPartial);
          }
        },
      );
    } catch (_) {
      _sttReady = false;
    }
    if (_sttReady) {
      await _pickSttLocales();
    }
    return _sttReady;
  }

  /// Urdu first: the user speaks Urdu, so recognition must try
  /// ur-PK even when the phone does not list it (server recognition
  /// often accepts it). English stays as the one-time retry.
  Future<void> _pickSttLocales() async {
    _sttLocaleId = 'ur-PK';
    _sttFallbackLocaleId = null;
    try {
      final locales = await _stt.locales();
      String? english;
      for (final locale in locales) {
        final id = locale.localeId.replaceAll('_', '-').toLowerCase();
        if (id == 'ur-pk' || id.startsWith('ur')) {
          _sttLocaleId = locale.localeId;
        }
        if (id == 'en-us') english = locale.localeId;
        english ??= id.startsWith('en') ? locale.localeId : null;
      }
      _sttFallbackLocaleId = english;
    } catch (_) {
      // Keep the ur-PK attempt with device-default fallback.
    }
  }

  /// Start listening. Returns false (and calls [onError]) if the
  /// microphone permission is denied or recognition is unavailable.
  Future<bool> startListening({
    required void Function(String partial) onPartial,
    required void Function(String finalText) onFinal,
    required void Function() onError,
  }) async {
    try {
      var status = await Permission.microphone.status;
      if (!status.isGranted) {
        status = await Permission.microphone.request();
      }
      if (!status.isGranted) {
        onError();
        return false;
      }
    } catch (_) {
      onError();
      return false;
    }

    if (!await _initStt()) {
      onError();
      return false;
    }

    _onPartial = onPartial;
    _onFinal = onFinal;
    _onListenError = onError;
    _sessionActive = true;
    _finalDelivered = false;
    _lastPartial = '';
    _usingUrduLocale = true;
    _retriedLocale = false;
    _retryPending = false;
    _sessionStartedAt = DateTime.now();
    _restartCount = 0;
    _userStopped = false;

    try {
      await _beginListen();
      return true;
    } catch (_) {
      _sessionActive = false;
      onError();
      return false;
    }
  }

  Future<void> _beginListen() async {
    _listenStartedAt = DateTime.now();
    await _stt.listen(
      onResult: (result) {
        if (result.finalResult) {
          _deliverFinal(result.recognizedWords.trim());
        } else {
          _lastPartial = result.recognizedWords;
          _onPartial?.call(result.recognizedWords);
        }
      },
      listenOptions: SpeechListenOptions(
        localeId: _usingUrduLocale ? _sttLocaleId : _sttFallbackLocaleId,
        partialResults: true,
        cancelOnError: false,
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(milliseconds: 3000),
      ),
    );
  }

  bool get _canRetryLocale =>
      _sessionActive &&
      !_finalDelivered &&
      !_retriedLocale &&
      _usingUrduLocale;

  /// Urdu recognition came back empty: quietly try once more with
  /// the fallback locale instead of apologizing straight away.
  void _retryWithFallbackLocale() {
    _retriedLocale = true;
    _usingUrduLocale = false;
    _retryPending = true;
    _lastPartial = '';
    Future.delayed(const Duration(milliseconds: 450), () async {
      _retryPending = false;
      if (!_sessionActive || _finalDelivered) return;
      try {
        await _beginListen();
      } catch (_) {
        _finalDelivered = true;
        _sessionActive = false;
        _onListenError?.call();
      }
    });
  }

  /// Stop listening; the recognizer delivers its final result.
  Future<void> stopListening() async {
    _userStopped = true;
    try {
      await _stt.stop();
    } catch (_) {
      // Nothing to stop.
    }
    // Safety net: if no final result arrives shortly, deliver the
    // last partial so the UI never hangs in LISTENING.
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (_sessionActive && !_finalDelivered) {
        _deliverFinal(_lastPartial.trim());
      }
    });
  }

  void _deliverFinal(String text) {
    if (!_sessionActive || _finalDelivered) return;
    if (text.trim().isEmpty && _canRestart) {
      _restartListening();
      return;
    }
    _finalDelivered = true;
    _sessionActive = false;
    _onFinal?.call(text);
  }

  void _handleListenError(String errorMsg) {
    if (!_sessionActive || _finalDelivered) return;
    // If we already heard something usable, treat it as the result
    // instead of failing the whole turn.
    if (_lastPartial.trim().isNotEmpty) {
      _deliverFinal(_lastPartial.trim());
      return;
    }
    // Only a language problem switches locale. No-match, speech
    // timeout, busy and network errors usually mean the user had
    // not started speaking yet, so listening simply restarts.
    if (errorMsg.contains('language') && _canRetryLocale) {
      _retryWithFallbackLocale();
      return;
    }
    if (_canRestart) {
      _restartListening();
      return;
    }
    _finalDelivered = true;
    _sessionActive = false;
    _onListenError?.call();
  }

  /// A listening session may quietly restart while the user is
  /// still getting ready to speak: up to 6 restarts within 25
  /// seconds, never after the user tapped stop.
  bool get _canRestart {
    if (!_sessionActive || _finalDelivered || _userStopped) return false;
    if (_restartCount >= 6) return false;
    final started = _sessionStartedAt;
    if (started == null) return false;
    return DateTime.now().difference(started) <
        const Duration(seconds: 25);
  }

  void _restartListening() {
    _restartCount++;
    _retryPending = true;
    _lastPartial = '';
    Future.delayed(const Duration(milliseconds: 400), () async {
      _retryPending = false;
      if (!_sessionActive || _finalDelivered || _userStopped) return;
      try {
        await _beginListen();
      } catch (_) {
        if (_canRestart) {
          _restartListening();
        } else {
          _finalDelivered = true;
          _sessionActive = false;
          _onListenError?.call();
        }
      }
    });
  }

  // ------------------------------------------------------------------
  // Speech out
  // ------------------------------------------------------------------

  /// Speak [text] aloud. [hint] is the language the user used, so a
  /// Roman Urdu reply keeps the Urdu voice. Completes when speech
  /// finishes or [stopSpeaking] is called. Returns true when a
  /// voice actually played, false when every voice path failed.
  Future<bool> speak(String text, {JarvisLanguage? hint}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return true;
    await stopSpeaking();

    final language = _pickLanguage(trimmed, hint);
    final voice = language == JarvisLanguage.urdu
        ? (femaleVoice ? EdgeTts.urduVoiceFemale : EdgeTts.urduVoice)
        : (femaleVoice
              ? EdgeTts.englishVoiceFemale
              : EdgeTts.englishVoice);
    final langCode = language == JarvisLanguage.urdu ? 'ur-PK' : 'en-GB';

    _speaking = true;
    final completer = Completer<void>();
    _speakCompleter = completer;
    try {
      // Hard cap: if the human voice cannot start quickly, fall
      // back to the device voice instead of leaving silence.
      final bytes = await EdgeTts.synthesize(
        trimmed,
        voice: voice,
        lang: langCode,
      ).timeout(const Duration(seconds: 7), onTimeout: () => null);
      if (!_speaking) return true; // Stopped while synthesizing.
      if (bytes != null && bytes.isNotEmpty) {
        await _playMp3(bytes, trimmed, completer);
        return true;
      }
      return await _speakWithDeviceVoice(trimmed, langCode, completer);
    } catch (_) {
      // Edge path failed mid-way; still answer with the device voice.
      if (_speaking) {
        try {
          return await _speakWithDeviceVoice(trimmed, langCode, completer);
        } catch (_) {
          // Give up quietly; the reply is already on screen.
        }
      }
      return false;
    } finally {
      _speaking = false;
      if (!completer.isCompleted) completer.complete();
    }
  }

  JarvisLanguage _pickLanguage(String text, JarvisLanguage? hint) {
    if (containsUrduScript(text)) return JarvisLanguage.urdu;
    if (detectLanguage(text) == JarvisLanguage.urdu) {
      return JarvisLanguage.urdu;
    }
    // Short replies to an Urdu request stay in the Urdu voice even
    // when the wording itself carries no Roman Urdu markers.
    if (hint == JarvisLanguage.urdu &&
        text.split(RegExp(r'\s+')).length <= 14) {
      return JarvisLanguage.urdu;
    }
    return JarvisLanguage.english;
  }

  Future<void> _playMp3(
    List<int> bytes,
    String text,
    Completer<void> completer,
  ) async {
    final file = File('${Directory.systemTemp.path}/jarvis_voice.mp3');
    await file.writeAsBytes(bytes, flush: true);
    await _player.setFilePath(file.path);
    final finished = _player.processingStateStream.firstWhere(
      (state) => state == ProcessingState.completed,
    );
    await _player.play();
    // Safety timeout so the orb can never stick on SPEAKING.
    final estimateSeconds = (text.length / 11).clamp(4, 90).toDouble();
    await Future.any([
      finished,
      completer.future,
      Future.delayed(Duration(seconds: estimateSeconds.ceil())),
    ]);
  }

  /// On-device voice fallback. True when speech was queued.
  Future<bool> _speakWithDeviceVoice(
    String text,
    String langCode,
    Completer<void> completer,
  ) async {
    // Natural 1x speed: flutter_tts 0.5 is roughly normal on Android.
    await _deviceTts.setSpeechRate(0.5);
    await _deviceTts.setPitch(1.0);
    await _deviceTts.setVolume(1.0);
    // Try the reply language first, then English variants, so a
    // missing Urdu voice pack never means silence.
    var languageSet = false;
    for (final candidate in [langCode, 'en-GB', 'en-US']) {
      final set = await _deviceTts.setLanguage(candidate);
      if (set == 1) {
        languageSet = true;
        break;
      }
    }
    if (!languageSet) return false;
    await _deviceTts.awaitSpeakCompletion(true);
    // Safety timeout so the orb can never stick on SPEAKING.
    final estimateSeconds = (text.length / 11).clamp(4, 90).toDouble();
    final result = await Future.any<dynamic>([
      _deviceTts.speak(text),
      completer.future.then((_) => 1),
      Future.delayed(Duration(seconds: estimateSeconds.ceil()), () => 1),
    ]);
    return result == 1;
  }

  Future<void> stopSpeaking() async {
    if (!_speaking) return;
    _speaking = false;
    final completer = _speakCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    try {
      await _player.stop();
    } catch (_) {
      // Player was not running.
    }
    try {
      await _deviceTts.stop();
    } catch (_) {
      // Device voice was not running.
    }
  }

  Future<void> dispose() async {
    await stopSpeaking();
    try {
      await _stt.cancel();
    } catch (_) {
      // Nothing to cancel.
    }
    await _player.dispose();
  }
}
