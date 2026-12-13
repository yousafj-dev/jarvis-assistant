import 'package:flutter/services.dart';

/// Dart side of the "jarvis/phone" platform channel implemented in
/// MainActivity.kt: launch apps, set alarms, toggle the flashlight.
class PhoneChannel {
  PhoneChannel._();

  static const MethodChannel _channel = MethodChannel('jarvis/phone');

  /// Launch an app by package name. False if it is not installed.
  static Future<bool> openApp(String packageName) async {
    try {
      return await _channel.invokeMethod<bool>('openApp', {
            'packageName': packageName,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Whether an app can be launched (installed and visible).
  static Future<bool> isAppInstalled(String packageName) async {
    try {
      return await _channel.invokeMethod<bool>('isAppInstalled', {
            'packageName': packageName,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Place a phone call directly to [number].
  /// False if the call permission is missing or the call fails.
  static Future<bool> callNumber(String number) async {
    try {
      return await _channel.invokeMethod<bool>('callNumber', {
            'number': number,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Open the system camera via intent.
  static Future<bool> openCamera() async {
    try {
      return await _channel.invokeMethod<bool>('openCamera') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Set an alarm for [hour]:[minute] (24-hour clock).
  static Future<bool> setAlarm(int hour, int minute, String message) async {
    try {
      return await _channel.invokeMethod<bool>('setAlarm', {
            'hour': hour,
            'minute': minute,
            'message': message,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Turn the camera flash torch on or off.
  static Future<bool> setFlashlight(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setFlashlight', {'on': on}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Media volume: 'up', 'down', 'mute' or 'max'.
  static Future<bool> volume(String action) async {
    try {
      return await _channel.invokeMethod<bool>('volume', {
            'action': action,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Music control: 'playPause', 'next' or 'previous'.
  static Future<bool> media(String action) async {
    try {
      return await _channel.invokeMethod<bool>('media', {
            'action': action,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Battery percentage 0-100, or -1 if unknown.
  static Future<int> batteryLevel() async {
    try {
      return await _channel.invokeMethod<int>('batteryLevel') ?? -1;
    } catch (_) {
      return -1;
    }
  }

  /// Open a system settings panel (wifi, bluetooth, data, airplane,
  /// hotspot, location, dnd, display, sound). Android does not let
  /// apps flip these directly; the panel is where the user taps.
  static Future<bool> settingsPanel(String type) async {
    try {
      return await _channel.invokeMethod<bool>('settingsPanel', {
            'type': type,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Ringer mode: 'normal', 'vibrate' or 'silent'.
  static Future<bool> ringer(String mode) async {
    try {
      return await _channel.invokeMethod<bool>('ringer', {'mode': mode}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Start a countdown timer of [seconds].
  static Future<bool> setTimer(int seconds, String message) async {
    try {
      return await _channel.invokeMethod<bool>('setTimer', {
            'seconds': seconds,
            'message': message,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Open the SMS composer with [number] and [body] ready.
  static Future<bool> sendSms(String number, String body) async {
    try {
      return await _channel.invokeMethod<bool>('sendSms', {
            'number': number,
            'body': body,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
