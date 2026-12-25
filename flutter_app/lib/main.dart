import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app/quickies_runtime.dart';
import 'features/news/data/background_news_refresh.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(tech.start());
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    tech.event(Op.crash, error: details.exception, stack: details.stack);
    unawaited(tech.flush());
    previous?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    tech.event(Op.crash, error: error, stack: stack);
    unawaited(tech.flush());
    return false;
  };
  runApp(const QuickiesRuntime());
  unawaited(scheduleBackgroundNewsRefresh());
}
