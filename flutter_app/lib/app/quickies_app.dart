import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme/quickies_theme.dart';
import 'tab_shell.dart';

class QuickiesApp extends StatelessWidget {
  const QuickiesApp({
    this.audio = const MigrationScreen(label: 'Audio'),
    this.news = const MigrationScreen(label: 'My Feed'),
    this.profile = const MigrationScreen(label: 'Profile'),
    this.audioPlaying,
    this.reduceMotion = false,
    this.navigatorKey,
    this.onTabChanged,
    this.onHomePressed,
    this.theme = ThemeMode.dark,
    super.key,
  });

  final Widget audio;
  final Widget news;
  final Widget profile;
  final ValueListenable<bool>? audioPlaying;
  final bool reduceMotion;
  final GlobalKey<NavigatorState>? navigatorKey;
  final ValueChanged<QuickiesTab>? onTabChanged;
  final ValueChanged<bool>? onHomePressed;
  final ThemeMode theme;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Quickies',
    navigatorKey: navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: quickiesTheme(Brightness.light),
    darkTheme: quickiesTheme(Brightness.dark),
    themeMode: theme,
    home: TabShell(
      audio: audio,
      news: news,
      profile: profile,
      audioPlaying: audioPlaying,
      reduceMotion: reduceMotion,
      onTabChanged: onTabChanged,
      onHomePressed: onHomePressed,
    ),
  );
}
