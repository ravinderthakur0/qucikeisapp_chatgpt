import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app/quickies_runtime.dart';
import 'features/news/data/background_news_refresh.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const QuickiesRuntime());
  unawaited(scheduleBackgroundNewsRefresh());
}
