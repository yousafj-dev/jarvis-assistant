import 'dart:convert';

import 'package:http/http.dart' as http;

import 'language.dart';

/// The Jarvis brain: Pollinations' free OpenAI-compatible endpoint
/// (no API key), with a short rolling conversation memory.
class BrainService {
  static final Uri _endpoint = Uri.parse('https://text.pollinations.ai/openai');

  /// What Jarvis calls the user (Settings, default name).
  String callName = 'Shahzada';

  String get _systemPrompt =>
      'You are JARVIS, a polite, witty British-butler AI assistant, '
      'like Iron Man\'s Jarvis. Address the user as "$callName", never "Sir". '
      'Be concise: 1-2 short sentences unless asked for more detail. '
      'ALWAYS reply in the same language the user used: Urdu script '
      'if they used Urdu script, Roman Urdu if they used Roman Urdu, '
      'English if they used English. '
      'The user is in Pakistan. For weather questions, give a '
      'sensible general answer for Pakistan if no city is given, '
      'and gently note you cannot see live conditions. '
      'Never mention that you are an AI model, and never mention '
      'Pollinations or any provider. You are simply Jarvis.';

  String get _fallbackReply =>
      "I'm having trouble reaching my systems, $callName. Please try again.";

  String get _fallbackReplyUrdu =>
      '$callName, mere system tak rasai nahi ho rahi. Dobara koshish karo.';

  String _fallback(JarvisLanguage? hint) =>
      hint == JarvisLanguage.urdu ? _fallbackReplyUrdu : _fallbackReply;

  /// Recent turns kept for context (~8 exchanges).
  final List<Map<String, String>> _history = [];

  /// Ask Jarvis. Always returns a speakable reply, even on failure.
  Future<String> ask(
    String userText, {
    JarvisLanguage? hint,
    JarvisLanguage? replyLanguage,
  }) async {
    final trimmed = userText.trim();
    if (trimmed.isEmpty) return _fallback(hint);
    try {
      final response = await http
          .post(
            _endpoint,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'model': 'openai',
              'messages': [
                {'role': 'system', 'content': _systemPrompt},
                if (replyLanguage != null)
                  {
                    'role': 'system',
                    'content': replyLanguage == JarvisLanguage.urdu
                        ? 'Reply in Roman Urdu.'
                        : 'Reply in English.',
                  },
                ..._history,
                {'role': 'user', 'content': trimmed},
              ],
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) return _fallback(hint);
      final reply = _extractReply(response.body);
      if (reply == null || reply.isEmpty) return _fallback(hint);

      _history.add({'role': 'user', 'content': trimmed});
      _history.add({'role': 'assistant', 'content': reply});
      while (_history.length > 16) {
        _history.removeAt(0);
      }
      return reply;
    } catch (_) {
      return _fallback(hint);
    }
  }

  /// Parse an OpenAI-style chat completion; tolerate a plain-text
  /// body as a last resort.
  String? _extractReply(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final choices = decoded['choices'];
        if (choices is List && choices.isNotEmpty) {
          final first = choices.first;
          if (first is Map<String, dynamic>) {
            final message = first['message'];
            if (message is Map<String, dynamic>) {
              final content = message['content'];
              if (content is String && content.trim().isNotEmpty) {
                return content.trim();
              }
            }
            final text = first['text'];
            if (text is String && text.trim().isNotEmpty) {
              return text.trim();
            }
          }
        }
        return null;
      }
    } catch (_) {
      // Not JSON; fall through to plain text handling.
    }
    final plain = body.trim();
    if (plain.isNotEmpty && !plain.startsWith('{')) return plain;
    return null;
  }
}
