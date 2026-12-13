import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:web_socket_channel/io.dart';

import 'sha256.dart';

/// Microsoft Edge "Read aloud" neural text-to-speech over websocket.
///
/// This is the primary Jarvis voice: free and human-like, with a
/// proper Urdu voice (ur-PK-AsadNeural) and a British English voice
/// (en-GB-RyanNeural), both at natural 1x speed. Returns MP3 bytes,
/// or null on any failure so the caller can fall back to the
/// on-device voice — the user must always hear a reply.
class EdgeTts {
  EdgeTts._();

  static const String urduVoice = 'ur-PK-AsadNeural';
  static const String urduVoiceFemale = 'ur-PK-UzmaNeural';
  static const String englishVoice = 'en-GB-RyanNeural';
  static const String englishVoiceFemale = 'en-GB-SoniaNeural';

  static const String _trustedClientToken = '6A5AA1D4EAFF4E9FB37E23D68491D6F4';

  // Edge version reported to the service; the Sec-MS-GEC token
  // below is versioned to match. Microsoft rejects the websocket
  // with HTTP 403 when Sec-MS-GEC is missing (verified Dec 2026),
  // so it is required for the human-like voice to work at all.
  static const String _edgeVersion = '143.0.3650.96';

  static const Map<String, String> _headers = {
    'Origin': 'chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold',
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 '
        'Edg/143.0.0.0',
    'Pragma': 'no-cache',
    'Cache-Control': 'no-cache',
  };

  /// Synthesize [text] with [voice] (e.g. [urduVoice]) and SSML
  /// language [lang] (e.g. 'ur-PK'). Null on any failure.
  static Future<Uint8List?> synthesize(
    String text, {
    required String voice,
    required String lang,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.parse(
      'wss://speech.platform.bing.com/consumer/speech/synthesize/'
      'readaloud/edge/v1?TrustedClientToken=$_trustedClientToken'
      '&Sec-MS-GEC=${_secMsGec()}'
      '&Sec-MS-GEC-Version=1-$_edgeVersion',
    );

    IOWebSocketChannel? channel;
    try {
      channel = IOWebSocketChannel.connect(uri, headers: _headers);
      await channel.ready.timeout(const Duration(seconds: 4));

      channel.sink.add(_configFrame());
      channel.sink.add(_ssmlFrame(trimmed, voice: voice, lang: lang));

      final audio = BytesBuilder(copy: false);
      await for (final message in channel.stream.timeout(
        const Duration(seconds: 8),
      )) {
        if (message is String) {
          if (message.contains('Path:turn.end')) break;
        } else if (message is List<int>) {
          // Binary frame: 2-byte big-endian header length, then the
          // header bytes, then MP3 audio bytes.
          if (message.length > 2) {
            final headerLength = (message[0] << 8) | message[1];
            final audioStart = 2 + headerLength;
            if (message.length > audioStart) {
              audio.add(message.sublist(audioStart));
            }
          }
        }
      }

      final bytes = audio.toBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      // No internet, timeout, server refusal — caller falls back.
      return null;
    } finally {
      try {
        await channel?.sink.close();
      } catch (_) {
        // Already closed; nothing to clean up.
      }
    }
  }

  /// Sec-MS-GEC auth token: SHA-256 of the current Windows file
  /// time (100ns ticks since 1601, rounded down to 5 minutes)
  /// concatenated with the trusted client token, uppercase hex.
  static String _secMsGec() {
    final unixMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    var ticks = (unixMs + 11644473600000) * 10000;
    ticks -= ticks % (5 * 60 * 10000000);
    return sha256Hex(utf8.encode('$ticks$_trustedClientToken')).toUpperCase();
  }

  static String _configFrame() {
    return 'X-Timestamp:${_timestamp()}\r\n'
        'Content-Type:application/json; charset=utf-8\r\n'
        'Path:speech.config\r\n'
        '\r\n'
        '{"context":{"synthesis":{"audio":{'
        '"metadataoptions":{"sentenceBoundaryEnabled":"false",'
        '"wordBoundaryEnabled":"false"},'
        '"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}';
  }

  static String _ssmlFrame(
    String text, {
    required String voice,
    required String lang,
  }) {
    return 'X-RequestId:${_requestId()}\r\n'
        'Content-Type:application/ssml+xml\r\n'
        'X-Timestamp:${_timestamp()}\r\n'
        'Path:ssml\r\n'
        '\r\n'
        "<speak version='1.0' "
        "xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='$lang'>"
        "<voice name='$voice'>"
        "<prosody pitch='+0Hz' rate='+0%' volume='+0%'>"
        '${_escapeXml(text)}'
        '</prosody></voice></speak>';
  }

  /// UTC date string, e.g. "Sun, 13 Dec 2026 17:51:36 GMT".
  static String _timestamp() {
    final now = DateTime.now().toUtc();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int v) => v.toString().padLeft(2, '0');
    return '${days[now.weekday - 1]}, ${two(now.day)} '
        '${months[now.month - 1]} ${now.year} '
        '${two(now.hour)}:${two(now.minute)}:${two(now.second)} GMT';
  }

  /// Random UUID without dashes, as the protocol expects.
  static String _requestId() {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static String _escapeXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
