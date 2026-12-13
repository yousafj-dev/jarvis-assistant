import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'home_screen.dart';

void main() {
  // Any unexpected error is shown on screen in plain text instead of
  // a blank gray screen, so a screenshot always reveals the cause.
  ErrorWidget.builder = (details) {
    return Material(
      color: const Color(0xFF010409),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Text(
            'Jarvis hit a problem, Sir.\n\n${details.exception}',
            style: const TextStyle(color: Color(0xFFE0F2FE), fontSize: 14),
          ),
        ),
      ),
    );
  };

  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Color(0xFF010409),
          systemNavigationBarIconBrightness: Brightness.light,
        ),
      );
      runApp(const JarvisApp());
    },
    (error, stack) {
      // Last-resort guard: never die silently on a blank screen.
      runApp(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            backgroundColor: const Color(0xFF010409),
            body: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Text(
                  'Jarvis hit a problem, Sir.\n\n$error',
                  style: const TextStyle(
                    color: Color(0xFFE0F2FE),
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Jarvis — a voice-first AI assistant for Android. Speaks Urdu and
/// English in a human-like voice and controls the phone by voice.
class JarvisApp extends StatelessWidget {
  const JarvisApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Jarvis',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF010409),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF38BDF8),
          secondary: Color(0xFF7DD3FC),
          surface: Color(0xFF04121F),
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}
