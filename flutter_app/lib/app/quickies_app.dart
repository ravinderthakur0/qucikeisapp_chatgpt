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
    this.playerBar,
    this.homeRevision = 0,
    this.cover,
    this.showReader = true,
    this.navigatorKey,
    this.scaffoldMessengerKey,
    this.onTabChanged,
    this.onHomePressed,
    this.theme = ThemeMode.dark,
    super.key,
  });

  final Widget? playerBar;
  final Widget audio;
  final Widget news;
  final Widget profile;
  final ValueListenable<bool>? audioPlaying;
  final int homeRevision;
  final Widget? cover;
  final bool showReader;
  final GlobalKey<NavigatorState>? navigatorKey;
  final GlobalKey<ScaffoldMessengerState>? scaffoldMessengerKey;
  final ValueChanged<QuickiesTab>? onTabChanged;
  final ValueChanged<bool>? onHomePressed;
  final ThemeMode theme;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Quickies',
    navigatorKey: navigatorKey,
    scaffoldMessengerKey: scaffoldMessengerKey,
    debugShowCheckedModeBanner: false,
    theme: quickiesTheme(Brightness.light),
    darkTheme: quickiesTheme(Brightness.dark),
    themeMode: theme,
    home: Stack(
      fit: StackFit.expand,
      children: [
        if (showReader)
          ExcludeSemantics(
            excluding: cover != null,
            child: IgnorePointer(
              ignoring: cover != null,
              child: TabShell(
                guardExit: cover == null,
                audio: audio,
                news: news,
                profile: profile,
                audioPlaying: audioPlaying,
                playerBar: playerBar,
                homeRevision: homeRevision,
                onTabChanged: onTabChanged,
                onHomePressed: onHomePressed,
              ),
            ),
          ),
        ?cover,
      ],
    ),
  );
}
