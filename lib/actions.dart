import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import 'language.dart';
import 'phone_channel.dart';
import 'weather_service.dart';

/// Result of a handled phone action: what Jarvis says, plus an
/// optional deferred step (e.g. opening the dialer) that runs just
/// after the confirmation starts speaking.
class ActionResult {
  const ActionResult(this.reply, {this.deferred});

  final String reply;
  final Future<void> Function()? deferred;
}

/// Convert Urdu / Arabic-Indic digits to Latin digits so times and
/// numbers parse the same however they were spoken or typed.
String normalizeDigits(String text) {
  final buffer = StringBuffer();
  for (final unit in text.codeUnits) {
    if (unit >= 0x06F0 && unit <= 0x06F9) {
      buffer.writeCharCode(0x30 + unit - 0x06F0); // Urdu digits
    } else if (unit >= 0x0660 && unit <= 0x0669) {
      buffer.writeCharCode(0x30 + unit - 0x0660); // Arabic-Indic digits
    } else {
      buffer.writeCharCode(unit);
    }
  }
  return buffer.toString();
}

/// Parse an alarm time like "7 am", "7:30 pm", "subah 7", "raat 10".
/// Returns (hour, minute) in 24-hour form, or null if none found.
({int hour, int minute})? parseAlarmTime(String text) {
  final lower = normalizeDigits(text).toLowerCase();
  final match = RegExp(r'(\d{1,2})(?:[:.](\d{2}))?').firstMatch(lower);
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2) ?? '0');
  if (hour > 23 || minute > 59) return null;
  final isPm =
      RegExp(r'\bpm\b').hasMatch(lower) ||
      lower.contains('sham') ||
      lower.contains('شام') ||
      lower.contains('raat') ||
      lower.contains('رات') ||
      lower.contains('dopahar') ||
      lower.contains('دوپہر');
  final isAm =
      RegExp(r'\bam\b').hasMatch(lower) ||
      lower.contains('subah') ||
      lower.contains('صبح');
  if (isPm && hour < 12) hour += 12;
  if (isAm && hour == 12) hour = 0;
  return (hour: hour, minute: minute);
}

/// "7:00 AM" style formatting for spoken confirmations.
String formatTime12(int hour, int minute) {
  final period = hour >= 12 ? 'PM' : 'AM';
  var h = hour % 12;
  if (h == 0) h = 12;
  return '$h:${minute.toString().padLeft(2, '0')} $period';
}

/// Local phone actions, parsed before the AI brain so commands work
/// instantly and offline. Understands English, Roman Urdu and Urdu.
class JarvisActions {
  /// What Jarvis calls the user (Settings, default Shahzada).
  String callName = 'Shahzada';

  bool _flashlightOn = false;

  static const Map<String, String> _appPackages = {
    'whatsapp': 'com.whatsapp',
    'youtube': 'com.google.android.youtube',
    'facebook': 'com.facebook.katana',
    'instagram': 'com.instagram.android',
    'chrome': 'com.android.chrome',
    'google maps': 'com.google.android.apps.maps',
    'maps': 'com.google.android.apps.maps',
    'spotify': 'com.spotify.music',
    'gallery': 'com.google.android.apps.photos',
    'photos': 'com.google.android.apps.photos',
    'settings': 'com.android.settings',
    'play store': 'com.android.vending',
    'gmail': 'com.google.android.gm',
    'tiktok': 'com.zhiliaoapp.musically',
    'telegram': 'org.telegram.messenger',
    'snapchat': 'com.snapchat.android',
    'messenger': 'com.facebook.orca',
    'calculator': 'com.google.android.calculator',
    'calendar': 'com.google.android.calendar',
    'clock': 'com.google.android.deskclock',
    'files': 'com.google.android.apps.nbu.files',
    'drive': 'com.google.android.apps.docs',
    'contacts': 'com.google.android.contacts',
    'phone': 'com.google.android.dialer',
    'messages': 'com.google.android.apps.messaging',
    'youtube music': 'com.google.android.apps.youtube.music',
  };

  /// Handle [rawText] as a phone action, or return null to let the
  /// AI brain answer (questions, weather, chat, ...).
  Future<ActionResult?> tryHandle(String rawText) async {
    final text = normalizeDigits(rawText).trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();

    if (_isFlashlight(lower)) return _flashlight(text, lower);
    if (_isTimer(lower)) return _timer(text, lower);
    if (_isAlarm(lower)) return _alarm(text);
    if (_isVolume(lower)) return _volume(text, lower);
    if (_isMedia(lower)) return _media(text, lower);
    if (_isBattery(lower)) return _battery(text);
    if (_isRinger(lower)) return _ringer(text, lower);
    if (_isSettingsPanel(lower)) return _settingsPanel(text, lower);
    if (_isWeather(lower)) return _weather(text, lower);
    if (_isSms(lower)) return _sms(text, lower);
    if (_isOpenApp(lower)) return _openApp(text, lower);
    if (_isWhatsApp(lower)) return _whatsApp(text, lower);
    if (_isCall(lower)) return _call(text, lower);
    if (_isNavigate(lower)) return _navigate(text, lower);
    if (_isTimeOrDate(lower)) return _timeOrDate(text, lower);
    return null;
  }

  // ------------------------------------------------------------------
  // Flashlight
  // ------------------------------------------------------------------

  bool _isFlashlight(String lower) =>
      lower.contains('flashlight') ||
      lower.contains('flash light') ||
      lower.contains('torch') ||
      lower.contains('tarch') ||
      lower.contains('batti') ||
      lower.contains('ٹارچ') ||
      lower.contains('فلیش') ||
      lower.contains('لائٹ');

  Future<ActionResult> _flashlight(String text, String lower) async {
    final turnOff =
        lower.contains('off') ||
        lower.contains('band') ||
        lower.contains('بند') ||
        lower.contains('bujhao') ||
        lower.contains('بجھاؤ');
    final turnOn =
        lower.contains(' on') ||
        lower.endsWith('on') ||
        lower.contains('jalao') ||
        lower.contains('جلاؤ') ||
        lower.contains('chalao') ||
        lower.contains('چلاؤ');
    final target = turnOff ? false : (turnOn ? true : !_flashlightOn);
    final ok = await PhoneChannel.setFlashlight(target);
    if (ok) _flashlightOn = target;
    if (!ok) {
      return ActionResult(
        localizedReply(
          text,
          english: "I couldn't reach the flashlight, $callName.",
          romanUrdu: '$callName, flashlight tak pohanch nahi saka.',
          urduScript: 'سر، ٹارچ تک پہنچ نہیں سکا۔',
        ),
      );
    }
    return ActionResult(
      localizedReply(
        text,
        english: target ? 'Flashlight on, $callName.' : 'Flashlight off, $callName.',
        romanUrdu: target
            ? 'Flashlight on kar di, $callName.'
            : 'Flashlight band kar di, $callName.',
        urduScript: target ? 'ٹارچ آن کر دی، سر۔' : 'ٹارچ بند کر دی، سر۔',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Alarm
  // ------------------------------------------------------------------

  bool _isAlarm(String lower) =>
      lower.contains('alarm') || lower.contains('الارم');

  Future<ActionResult> _alarm(String text) async {
    final time = parseAlarmTime(text);
    if (time == null) {
      return ActionResult(
        localizedReply(
          text,
          english: 'What time shall I set the alarm for, $callName?',
          romanUrdu: '$callName, alarm kis time ka lagaun?',
          urduScript: 'سر، الارم کس وقت کا لگاؤں؟',
        ),
      );
    }
    final ok = await PhoneChannel.setAlarm(
      time.hour,
      time.minute,
      'Jarvis alarm',
    );
    final label = formatTime12(time.hour, time.minute);
    if (!ok) {
      return ActionResult(
        localizedReply(
          text,
          english: "I couldn't set the alarm, $callName.",
          romanUrdu: '$callName, alarm nahi lag saka.',
          urduScript: 'سر، الارم نہیں لگ سکا۔',
        ),
      );
    }
    return ActionResult(
      localizedReply(
        text,
        english: 'Alarm set for $label, $callName.',
        romanUrdu: '$callName, $label ka alarm laga diya hai.',
        urduScript: 'سر، $label کا الارم لگا دیا ہے۔',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Open app
  // ------------------------------------------------------------------

  bool _isOpenApp(String lower) {
    final app = _matchApp(lower);
    if (app == null && !lower.contains('camera') && !lower.contains('کیمرہ')) {
      return false;
    }
    // A bare app name ("WhatsApp") opens the app.
    if (_appPackages.containsKey(lower.trim()) || lower.trim() == 'camera') {
      return true;
    }
    final hasOpenVerb =
        RegExp(r'\b(open|launch|start)\b').hasMatch(lower) ||
        lower.contains('kholo') ||
        lower.contains('کھولو') ||
        lower.contains('chalao') ||
        lower.contains('چلاؤ');
    if (!hasOpenVerb) return false;
    // "open whatsapp and message Ahmed" is a messaging request.
    final hasMessageIntent =
        lower.contains('message') ||
        lower.contains('mesage') ||
        lower.contains('bhejo') ||
        lower.contains('میسج') ||
        lower.contains('بھیجو');
    return !hasMessageIntent;
  }

  String? _matchApp(String lower) {
    // Longest key first so "google maps" wins over "maps".
    final keys = _appPackages.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    for (final key in keys) {
      if (lower.contains(key)) return key;
    }
    return null;
  }

  Future<ActionResult> _openApp(String text, String lower) async {
    if (lower.contains('camera') || lower.contains('کیمرہ')) {
      final ok = await PhoneChannel.openCamera();
      return ActionResult(
        localizedReply(
          text,
          english: ok
              ? 'Opening the camera, $callName.'
              : "I couldn't open the camera, $callName.",
          romanUrdu: ok
              ? 'Camera khol raha hun, $callName.'
              : '$callName, camera nahi khul saka.',
          urduScript: ok
              ? 'کیمرہ کھول رہا ہوں، سر۔'
              : 'سر، کیمرہ نہیں کھل سکا۔',
        ),
      );
    }
    final app = _matchApp(lower)!;
    final packageName = _appPackages[app]!;
    final displayName = _displayAppName(app);
    final installed = await PhoneChannel.isAppInstalled(packageName);
    if (!installed) {
      return ActionResult(
        localizedReply(
          text,
          english: "$displayName doesn't seem to be installed, $callName.",
          romanUrdu: '$callName, $displayName installed nahi lagta.',
          urduScript: 'سر، $displayName انسٹال نہیں لگتا۔',
        ),
      );
    }
    return ActionResult(
      localizedReply(
        text,
        english: 'Opening $displayName, $callName.',
        romanUrdu: '$displayName khol raha hun, $callName.',
        urduScript: '$displayName کھول رہا ہوں، سر۔',
      ),
      deferred: () => PhoneChannel.openApp(packageName),
    );
  }

  String _displayAppName(String key) => switch (key) {
    'whatsapp' => 'WhatsApp',
    'youtube' => 'YouTube',
    'facebook' => 'Facebook',
    'instagram' => 'Instagram',
    'chrome' => 'Chrome',
    'maps' || 'google maps' => 'Maps',
    'spotify' => 'Spotify',
    'gallery' || 'photos' => 'Gallery',
    'settings' => 'Settings',
    'play store' => 'Play Store',
    'gmail' => 'Gmail',
    'tiktok' => 'TikTok',
    'telegram' => 'Telegram',
    'snapchat' => 'Snapchat',
    'messenger' => 'Messenger',
    'calculator' => 'Calculator',
    'calendar' => 'Calendar',
    'clock' => 'Clock',
    'files' => 'Files',
    'drive' => 'Drive',
    'contacts' => 'Contacts',
    'phone' => 'Phone',
    'messages' => 'Messages',
    'youtube music' => 'YouTube Music',
    _ => key,
  };

  // ------------------------------------------------------------------
  // WhatsApp / message
  // ------------------------------------------------------------------

  bool _isWhatsApp(String lower) =>
      lower.contains('whatsapp') ||
      RegExp(r'^(message|mesage|text)\b').hasMatch(lower) ||
      lower.contains('message bhejo') ||
      lower.contains('message karo') ||
      lower.contains('message to') ||
      lower.contains('میسج کرو') ||
      lower.contains('میسج بھیجو') ||
      lower.contains('کو میسج');

  Future<ActionResult> _whatsApp(String text, String lower) async {
    final parsed = _parseRecipient(text);
    if (parsed.name.isEmpty) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Who shall I message on WhatsApp, $callName?',
          romanUrdu: '$callName, WhatsApp par kis ko message karun?',
          urduScript: 'سر، واٹس ایپ پر کس کو میسج کروں؟',
        ),
      );
    }
    if (!await _ensureContactsPermission()) {
      return ActionResult(_contactsPermissionReply(text));
    }
    final contact = await _findContact(parsed.name);
    if (contact == null) {
      return ActionResult(
        localizedReply(
          text,
          english: "I couldn't find ${parsed.name} in your contacts, $callName.",
          romanUrdu: '$callName, ${parsed.name} contacts me nahi mila.',
          urduScript: 'سر، ${parsed.name} کانٹیکٹس میں نہیں ملا۔',
        ),
      );
    }
    final number = _whatsAppNumber(contact.number);
    final uri = Uri.parse(
      'https://wa.me/$number'
      '${parsed.message != null ? '?text=${Uri.encodeComponent(parsed.message!)}' : ''}',
    );
    final reply = parsed.message != null
        ? localizedReply(
            text,
            english:
                'Opening WhatsApp with your message to ${contact.name} ready, $callName.',
            romanUrdu:
                '$callName, ${contact.name} ke liye message tayyar karke WhatsApp khol raha hun.',
            urduScript:
                'سر، ${contact.name} کے لیے میسج تیار کر کے واٹس ایپ کھول رہا ہوں۔',
          )
        : localizedReply(
            text,
            english: 'Opening your WhatsApp chat with ${contact.name}, $callName.',
            romanUrdu: '$callName, ${contact.name} ki WhatsApp chat khol raha hun.',
            urduScript: 'سر، ${contact.name} کی واٹس ایپ چیٹ کھول رہا ہوں۔',
          );
    return ActionResult(reply, deferred: () => _launch(uri));
  }

  // ------------------------------------------------------------------
  // Call
  // ------------------------------------------------------------------

  bool _isCall(String lower) =>
      RegExp(r'^(call|phone)\b').hasMatch(lower) ||
      lower.contains('call karo') ||
      lower.contains('phone karo') ||
      lower.contains('call kar') ||
      lower.contains('ko call') ||
      lower.contains('کال کرو') ||
      lower.contains('کال کریں') ||
      lower.contains('فون کرو') ||
      lower.startsWith('کال');

  Future<ActionResult> _call(String text, String lower) async {
    final parsed = _parseRecipient(text);
    final digits = parsed.name.replaceAll(RegExp(r'\D'), '');
    // A spoken/typed number is dialled directly.
    if (digits.length >= 7) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Calling $digits, $callName.',
          romanUrdu: '$callName, $digits par call kar raha hun.',
          urduScript: 'سر، $digits پر کال کر رہا ہوں۔',
        ),
        deferred: () => _placeCall(digits),
      );
    }
    if (parsed.name.isEmpty) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Who shall I call, $callName?',
          romanUrdu: '$callName, kis ko call karun?',
          urduScript: 'سر، کس کو کال کروں؟',
        ),
      );
    }
    if (!await _ensureContactsPermission()) {
      return ActionResult(_contactsPermissionReply(text));
    }
    final contact = await _findContact(parsed.name);
    if (contact == null) {
      return ActionResult(
        localizedReply(
          text,
          english: "I couldn't find ${parsed.name} in your contacts, $callName.",
          romanUrdu: '$callName, ${parsed.name} contacts me nahi mila.',
          urduScript: 'سر، ${parsed.name} کانٹیکٹس میں نہیں ملا۔',
        ),
      );
    }
    final number = contact.number.replaceAll(RegExp(r'[^\d+]'), '');
    return ActionResult(
      localizedReply(
        text,
        english: 'Calling ${contact.name}, $callName.',
        romanUrdu: '$callName, ${contact.name} ko call kar raha hun.',
        urduScript: 'سر، ${contact.name} کو کال کر رہا ہوں۔',
      ),
      deferred: () => _placeCall(number),
    );
  }

  // ------------------------------------------------------------------
  // Navigate
  // ------------------------------------------------------------------

  bool _isNavigate(String lower) =>
      RegExp(r'\b(navigate|directions)\b').hasMatch(lower) ||
      lower.contains('rasta') ||
      lower.contains('راستہ') ||
      lower.contains('لے چلو');

  Future<ActionResult> _navigate(String text, String lower) async {
    var place = lower;
    for (final filler in [
      'navigate',
      'directions',
      'to',
      'the',
      'rasta',
      'batao',
      'btao',
      'ka',
      'ki',
      'ke',
      'mujhe',
      'please',
      'jarvis',
      'sir',
      'راستہ',
      'بتاؤ',
      'کا',
      'کی',
      'مجھے',
      'لے چلو',
    ]) {
      place = place.replaceAll(filler, ' ');
    }
    place = place.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (place.isEmpty) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Where shall I navigate to, $callName?',
          romanUrdu: '$callName, kahan ka rasta dikhaun?',
          urduScript: 'سر، کہاں کا راستہ دکھاؤں؟',
        ),
      );
    }
    final uri = Uri.parse('geo:0,0?q=${Uri.encodeComponent(place)}');
    return ActionResult(
      localizedReply(
        text,
        english: 'Showing directions to $place, $callName.',
        romanUrdu: '$callName, $place ka rasta dikha raha hun.',
        urduScript: 'سر، $place کا راستہ دکھا رہا ہوں۔',
      ),
      deferred: () => _launch(uri),
    );
  }

  // ------------------------------------------------------------------
  // Time / date (answered locally, no network needed)
  // ------------------------------------------------------------------

  bool _isTimeOrDate(String lower) =>
      RegExp(r'\b(time|date)\b').hasMatch(lower) ||
      lower.contains('waqt') ||
      lower.contains('وقت') ||
      lower.contains('tareekh') ||
      lower.contains('تاریخ') ||
      lower.contains('kitne baje') ||
      lower.contains('کتنے بجے');

  Future<ActionResult> _timeOrDate(String text, String lower) async {
    final now = DateTime.now();
    final timeLabel = formatTime12(now.hour, now.minute);
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    final dateLabel =
        '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]} ${now.year}';
    final wantsDate =
        RegExp(r'\bdate\b').hasMatch(lower) ||
        lower.contains('tareekh') ||
        lower.contains('تاریخ');
    final wantsTime =
        RegExp(r'\btime\b').hasMatch(lower) ||
        lower.contains('waqt') ||
        lower.contains('وقت') ||
        lower.contains('kitne baje') ||
        lower.contains('کتنے بجے');

    if (wantsDate && !wantsTime) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Today is $dateLabel, $callName.',
          romanUrdu: '$callName, aaj $dateLabel hai.',
          urduScript: 'سر، آج $dateLabel ہے۔',
        ),
      );
    }
    if (wantsDate && wantsTime) {
      return ActionResult(
        localizedReply(
          text,
          english: "It's $timeLabel on $dateLabel, $callName.",
          romanUrdu: '$callName, abhi $timeLabel hain, $dateLabel.',
          urduScript: 'سر، ابھی $timeLabel ہیں، $dateLabel۔',
        ),
      );
    }
    return ActionResult(
      localizedReply(
        text,
        english: "It's $timeLabel, $callName.",
        romanUrdu: '$callName, abhi $timeLabel hain.',
        urduScript: 'سر، ابھی $timeLabel ہیں۔',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Helpers
  // ------------------------------------------------------------------

  static const Set<String> _recipientFillers = {
    'whatsapp',
    'message',
    'mesage',
    'text',
    'sms',
    'send',
    'bhejo',
    'karo',
    'kar',
    'do',
    'ko',
    'par',
    'pe',
    'please',
    'jarvis',
    'sir',
    'a',
    'an',
    'the',
    'to',
    'for',
    'bolo',
    'likho',
    'call',
    'phone',
    'میسج',
    'واٹس',
    'ایپ',
    'کرو',
    'کو',
    'بھیجو',
    'پر',
    'کال',
    'فون',
    'کریں',
    'بولو',
  };

  /// Extract a recipient name (and optional message) from commands
  /// like "whatsapp Ahmed: hello", "Ahmed ko call karo",
  /// "message Ahmed saying I'll be late".
  ({String name, String? message}) _parseRecipient(String text) {
    var working = text;
    String? message;
    for (final separator in [':', ' saying ', ' bolo ke ', ' ke ']) {
      final index = working.toLowerCase().indexOf(separator);
      if (index > 0) {
        message = working.substring(index + separator.length).trim();
        working = working.substring(0, index);
        break;
      }
    }
    final words = working
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'^[.,!?]+|[.,!?]+$'), ''))
        .where((w) => w.isNotEmpty && !_recipientFillers.contains(w))
        .toList();
    if (words.length > 2 && message == null) {
      // Names are one or two words; the rest is the message.
      message = words.sublist(2).join(' ');
      return (name: words.take(2).join(' '), message: message);
    }
    return (
      name: words.join(' '),
      message: (message == null || message.isEmpty) ? null : message,
    );
  }

  Future<bool> _ensureContactsPermission() async {
    try {
      var status = await Permission.contacts.status;
      if (!status.isGranted) {
        status = await Permission.contacts.request();
      }
      return status.isGranted;
    } catch (_) {
      return false;
    }
  }

  String _contactsPermissionReply(String text) => localizedReply(
    text,
    english: 'I need contacts permission for that, $callName. Please allow it and ask again.',
    romanUrdu: '$callName, is ke liye contacts ki permission chahiye. Allow karke phir kahen.',
    urduScript: 'سر، اس کے لیے کانٹیکٹس کی اجازت چاہیے۔ اجازت دے کر پھر کہیں۔',
  );

  Future<({String name, String number})?> _findContact(String query) async {
    try {
      final contacts = await FlutterContacts.getContacts(withProperties: true);
      final q = query.toLowerCase().trim();
      ({String name, String number})? best;
      var bestScore = -1;
      for (final contact in contacts) {
        if (contact.phones.isEmpty) continue;
        final name = contact.displayName.toLowerCase().trim();
        if (name.isEmpty) continue;
        int? score;
        if (name == q) {
          score = 3;
        } else if (name.startsWith(q) || q.startsWith(name)) {
          score = 2;
        } else if (name.contains(q) || q.contains(name)) {
          score = 1;
        }
        if (score != null && score > bestScore) {
          bestScore = score;
          best = (
            name: contact.displayName,
            number: contact.phones.first.number,
          );
          if (score == 3) break;
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }

  /// wa.me needs full international format; local Pakistani numbers
  /// starting with 0 get the 92 country code.
  String _whatsAppNumber(String number) {
    var digits = number.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('0')) {
      digits = '92${digits.substring(1)}';
    }
    return digits;
  }

  /// Place the call directly so it connects at once; only if the
  /// call permission is refused do we open the dialer pad instead.
  Future<void> _placeCall(String number) async {
    try {
      var status = await Permission.phone.status;
      if (!status.isGranted) {
        status = await Permission.phone.request();
      }
      if (status.isGranted && await PhoneChannel.callNumber(number)) {
        return;
      }
    } catch (_) {
      // Fall through to the dialer.
    }
    await _launch(Uri(scheme: 'tel', path: number));
  }

  Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
  // ------------------------------------------------------------------
  // Timer
  // ------------------------------------------------------------------

  bool _isTimer(String lower) =>
      lower.contains('timer') || lower.contains('ٹائمر');

  Future<ActionResult> _timer(String text, String lower) async {
    final match = RegExp(r'(\d+)\s*(minute|min|second|sec|منٹ|سیکنڈ)')
        .firstMatch(lower);
    if (match == null) {
      return ActionResult(
        localizedReply(
          text,
          english: 'How many minutes for the timer, $callName?',
          romanUrdu: '$callName, timer kitne minute ka lagaun?',
          urduScript: '',
        ),
      );
    }
    final amount = int.parse(match.group(1)!);
    final unit = match.group(2)!;
    final seconds = (unit.startsWith('sec') || unit == 'سیکنڈ')
        ? amount
        : amount * 60;
    final ok = await PhoneChannel.setTimer(seconds, 'Jarvis timer');
    final label = seconds >= 60 ? '${seconds ~/ 60} minute' : '$seconds second';
    return ActionResult(
      localizedReply(
        text,
        english: ok
            ? 'Timer set for $label, $callName.'
            : "I couldn't set the timer, $callName.",
        romanUrdu: ok
            ? '$callName, $label ka timer laga diya hai.'
            : '$callName, timer nahi lag saka.',
        urduScript: '',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Volume
  // ------------------------------------------------------------------

  bool _isVolume(String lower) =>
      lower.contains('volume') ||
      lower.contains('awaz') ||
      lower.contains('آواز') ||
      lower.contains('mute');

  Future<ActionResult> _volume(String text, String lower) async {
    final String action;
    final String doneEn;
    final String doneUr;
    if (lower.contains('mute') ||
        lower.contains('khamosh') ||
        lower.contains('خاموش') ||
        lower.contains('band')) {
      action = 'mute';
      doneEn = 'Volume muted, $callName.';
      doneUr = '$callName, awaz band kar di hai.';
    } else if (lower.contains('full') ||
        lower.contains('max') ||
        lower.contains('puri') ||
        lower.contains('پوری')) {
      action = 'max';
      doneEn = 'Volume at full, $callName.';
      doneUr = '$callName, awaz puri kar di hai.';
    } else if (lower.contains('kam') ||
        lower.contains('down') ||
        lower.contains('low') ||
        lower.contains('کم')) {
      action = 'down';
      doneEn = 'Volume down, $callName.';
      doneUr = '$callName, awaz kam kar di hai.';
    } else {
      action = 'up';
      doneEn = 'Volume up, $callName.';
      doneUr = '$callName, awaz barha di hai.';
    }
    final ok = await PhoneChannel.volume(action);
    return ActionResult(
      localizedReply(
        text,
        english: ok ? doneEn : "I couldn't change the volume, $callName.",
        romanUrdu: ok ? doneUr : '$callName, awaz nahi badal saka.',
        urduScript: '',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Music control
  // ------------------------------------------------------------------

  bool _isMedia(String lower) =>
      lower.contains('gana') ||
      lower.contains('گانا') ||
      lower.contains('music') ||
      lower.contains('pause') ||
      lower.contains('next song') ||
      lower.contains('agla gana');

  Future<ActionResult> _media(String text, String lower) async {
    final String action;
    final String doneEn;
    final String doneUr;
    if (lower.contains('next') || lower.contains('agla')) {
      action = 'next';
      doneEn = 'Next song, $callName.';
      doneUr = '$callName, agla gana laga diya hai.';
    } else if (lower.contains('previous') ||
        lower.contains('pichla') ||
        lower.contains('back')) {
      action = 'previous';
      doneEn = 'Previous song, $callName.';
      doneUr = '$callName, pichla gana laga diya hai.';
    } else if (lower.contains('pause') ||
        lower.contains('roko') ||
        lower.contains('روکو') ||
        lower.contains('band')) {
      action = 'playPause';
      doneEn = 'Paused, $callName.';
      doneUr = '$callName, gana rok diya hai.';
    } else {
      action = 'playPause';
      doneEn = 'Playing, $callName.';
      doneUr = '$callName, gana chala diya hai.';
    }
    final ok = await PhoneChannel.media(action);
    return ActionResult(
      localizedReply(
        text,
        english: ok ? doneEn : "I couldn't control the music, $callName.",
        romanUrdu: ok ? doneUr : '$callName, gana control nahi ho saka.',
        urduScript: '',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Battery
  // ------------------------------------------------------------------

  bool _isBattery(String lower) =>
      lower.contains('battery') || lower.contains('بیٹری');

  Future<ActionResult> _battery(String text) async {
    final level = await PhoneChannel.batteryLevel();
    if (level < 0) {
      return ActionResult(
        localizedReply(
          text,
          english: "I couldn't read the battery, $callName.",
          romanUrdu: '$callName, battery nahi parh saka.',
          urduScript: '',
        ),
      );
    }
    return ActionResult(
      localizedReply(
        text,
        english: 'Battery is at $level percent, $callName.',
        romanUrdu: '$callName, battery $level percent hai.',
        urduScript: '',
      ),
    );
  }

  // ------------------------------------------------------------------
  // Ringer mode
  // ------------------------------------------------------------------

  bool _isRinger(String lower) =>
      lower.contains('vibrate') ||
      lower.contains('silent') ||
      lower.contains('ring par') ||
      lower.contains('وائبریٹ');

  Future<ActionResult> _ringer(String text, String lower) async {
    final String mode;
    final String doneEn;
    final String doneUr;
    if (lower.contains('vibrate') || lower.contains('وائبریٹ')) {
      mode = 'vibrate';
      doneEn = 'Phone is on vibrate, $callName.';
      doneUr = '$callName, phone vibrate par laga diya hai.';
    } else if (lower.contains('silent')) {
      mode = 'silent';
      doneEn = 'Phone is silent, $callName.';
      doneUr = '$callName, phone silent kar diya hai.';
    } else {
      mode = 'normal';
      doneEn = 'Ringer is back on, $callName.';
      doneUr = '$callName, ring wapas on kar di hai.';
    }
    final ok = await PhoneChannel.ringer(mode);
    if (!ok) {
      // Silent often needs Do Not Disturb access; open that panel.
      return ActionResult(
        localizedReply(
          text,
          english:
              '$callName, Android needs permission for that. Opening the panel — allow it there once.',
          romanUrdu:
              '$callName, is ke liye Android ki permission chahiye. Panel khol raha hun, wahan ek dafa allow kar do.',
          urduScript: '',
        ),
        deferred: () => PhoneChannel.settingsPanel('dnd'),
      );
    }
    return ActionResult(
      localizedReply(text, english: doneEn, romanUrdu: doneUr, urduScript: ''),
    );
  }

  // ------------------------------------------------------------------
  // Settings panels (Wi-Fi, Bluetooth, data, ...)
  // Android does not let apps flip these directly, so Jarvis opens
  // the exact panel where the user taps on/off.
  // ------------------------------------------------------------------

  static const Map<String, List<String>> _panelKeywords = {
    'wifi': ['wifi', 'wi-fi', 'وائی فائی'],
    'bluetooth': ['bluetooth', 'بلوٹوتھ'],
    'data': ['mobile data', 'data on', 'data off', 'data kholo'],
    'airplane': ['airplane', 'flight mode', 'جہاز'],
    'hotspot': ['hotspot', 'ہاٹ سپاٹ'],
    'location': ['gps', 'location on', 'location off', 'لوکیشن'],
    'dnd': ['do not disturb', 'dnd'],
    'display': ['brightness', 'display settings', 'روشنی'],
    'sound': ['sound settings'],
  };

  String? _matchPanel(String lower) {
    for (final entry in _panelKeywords.entries) {
      for (final keyword in entry.value) {
        if (lower.contains(keyword)) return entry.key;
      }
    }
    return null;
  }

  bool _isSettingsPanel(String lower) => _matchPanel(lower) != null;

  Future<ActionResult> _settingsPanel(String text, String lower) async {
    final type = _matchPanel(lower)!;
    final names = {
      'wifi': 'Wi-Fi',
      'bluetooth': 'Bluetooth',
      'data': 'Mobile data',
      'airplane': 'Airplane mode',
      'hotspot': 'Hotspot',
      'location': 'Location',
      'dnd': 'Do Not Disturb',
      'display': 'Display',
      'sound': 'Sound',
    };
    final name = names[type] ?? 'Settings';
    return ActionResult(
      localizedReply(
        text,
        english:
            '$callName, Android does not let me flip $name myself, so I am opening its panel — tap on or off there.',
        romanUrdu:
            '$callName, Android mujhe $name khud on/off nahi karne deta, is liye panel khol raha hun — wahan se on ya off kar lo.',
        urduScript: '',
      ),
      deferred: () => PhoneChannel.settingsPanel(type),
    );
  }

  // ------------------------------------------------------------------
  // Live weather
  // ------------------------------------------------------------------

  bool _isWeather(String lower) =>
      lower.contains('weather') ||
      lower.contains('mausam') ||
      lower.contains('موسم');

  Future<ActionResult> _weather(String text, String lower) async {
    var city = 'Dera Ghazi Khan';
    final inMatch = RegExp(r'weather in ([a-z ]+)').firstMatch(lower);
    final kaMatch = RegExp(r'^([a-z ]+?) (ka|ki) (mausam|weather)')
        .firstMatch(lower);
    if (inMatch != null) {
      city = inMatch.group(1)!.trim();
    } else if (kaMatch != null && kaMatch.group(1)!.trim().isNotEmpty) {
      city = kaMatch.group(1)!.trim();
    }
    final urdu = detectLanguage(text) == JarvisLanguage.urdu;
    final reply = await WeatherService.currentWeather(
      city,
      urdu: urdu,
      callName: callName,
    );
    if (reply != null) return ActionResult(reply);
    return ActionResult(
      localizedReply(
        text,
        english:
            "$callName, I couldn't fetch live weather right now. Check the internet and try again.",
        romanUrdu:
            '$callName, abhi live mausam nahi mil saka. Internet check karke dobara bolo.',
        urduScript: '',
      ),
    );
  }

  // ------------------------------------------------------------------
  // SMS composer
  // ------------------------------------------------------------------

  bool _isSms(String lower) =>
      lower.contains('sms') || lower.contains('ایس ایم ایس');

  Future<ActionResult> _sms(String text, String lower) async {
    final parsed = _parseRecipient(text);
    final digits = parsed.name.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 7) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Opening SMS to $digits, $callName.',
          romanUrdu: '$callName, $digits ke liye SMS khol raha hun.',
          urduScript: '',
        ),
        deferred: () => PhoneChannel.sendSms(digits, parsed.message ?? ''),
      );
    }
    if (parsed.name.isEmpty) {
      return ActionResult(
        localizedReply(
          text,
          english: 'Who shall I SMS, $callName?',
          romanUrdu: '$callName, kis ko SMS karun?',
          urduScript: '',
        ),
      );
    }
    if (!await _ensureContactsPermission()) {
      return ActionResult(_contactsPermissionReply(text));
    }
    final contact = await _findContact(parsed.name);
    if (contact == null) {
      return ActionResult(
        localizedReply(
          text,
          english: "I couldn't find ${parsed.name} in your contacts, $callName.",
          romanUrdu: '$callName, ${parsed.name} contacts me nahi mila.',
          urduScript: '',
        ),
      );
    }
    return ActionResult(
      localizedReply(
        text,
        english: 'Opening SMS to ${contact.name}, $callName.',
        romanUrdu: '$callName, ${contact.name} ke liye SMS khol raha hun.',
        urduScript: '',
      ),
      deferred: () =>
          PhoneChannel.sendSms(contact.number, parsed.message ?? ''),
    );
  }

}
