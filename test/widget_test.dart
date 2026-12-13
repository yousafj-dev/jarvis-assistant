// Unit tests for Jarvis language detection and command parsing,
// plus a widget smoke test that pumps the home screen so a
// first-frame throw (the blank gray screen bug) fails here first.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarvis_assistant/actions.dart';
import 'package:jarvis_assistant/home_screen.dart';
import 'package:jarvis_assistant/language.dart';
import 'package:jarvis_assistant/orb.dart';
import 'package:jarvis_assistant/sha256.dart';

void main() {
  group('home screen smoke test', () {
    testWidgets('orb pumps in every state without throwing', (tester) async {
      for (final state in JarvisState.values) {
        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: ArcReactorOrb(state: state))),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('home screen pumps without throwing', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('Call Contact'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
  group('detectLanguage', () {
    test('English stays English', () {
      expect(
        detectLanguage('What is the weather today?'),
        JarvisLanguage.english,
      );
      expect(detectLanguage('Call Ahmed please'), JarvisLanguage.english);
    });

    test('Urdu script is Urdu', () {
      expect(detectLanguage('احمد کو کال کرو'), JarvisLanguage.urdu);
    });

    test('Roman Urdu is Urdu', () {
      expect(detectLanguage('Ahmed ko call karo'), JarvisLanguage.urdu);
      expect(detectLanguage('alarm lagao'), JarvisLanguage.urdu);
      expect(detectLanguage('aaj mausam kaisa hai'), JarvisLanguage.urdu);
    });
  });

  group('normalizeDigits', () {
    test('Urdu digits become Latin digits', () {
      expect(normalizeDigits('۷ بجے'), '7 بجے');
      expect(normalizeDigits('١٢:٣٠'), '12:30');
    });
  });

  group('parseAlarmTime', () {
    test('parses am/pm', () {
      expect(parseAlarmTime('set alarm 7 AM'), (hour: 7, minute: 0));
      expect(parseAlarmTime('alarm 7:30 pm'), (hour: 19, minute: 30));
      expect(parseAlarmTime('12 am alarm'), (hour: 0, minute: 0));
      expect(parseAlarmTime('12 pm alarm'), (hour: 12, minute: 0));
    });

    test('parses Roman Urdu day parts', () {
      expect(parseAlarmTime('subah 7 ka alarm lagao'), (hour: 7, minute: 0));
      expect(parseAlarmTime('raat 10 baje alarm'), (hour: 22, minute: 0));
      expect(parseAlarmTime('sham 6 alarm'), (hour: 18, minute: 0));
    });

    test('no time returns null', () {
      expect(parseAlarmTime('alarm lagao'), isNull);
    });
  });

  group('sha256Hex', () {
    test('matches FIPS 180-4 known vectors', () {
      expect(
        sha256Hex(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        sha256Hex(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        sha256Hex(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });
  });
}
