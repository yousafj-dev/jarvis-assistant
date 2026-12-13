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
}
