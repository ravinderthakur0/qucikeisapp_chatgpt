import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';

import 'dart:io';
import 'package:http/http.dart' show ClientException;
import 'core/data/bounded_http.dart';
import 'package:flutter/widgets.dart';

import 'app/quickies_runtime.dart';
import 'features/news/data/background_news_refresh.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(tech.start());
  void record(Object error, StackTrace? stack, Stage stage) {
    final network = error is SocketException || error is ClientException ||
        error is HttpFailure || error is TimeoutException || error is HandshakeException;
    tech.event(network ? Op.network : stage == Stage.framework ? Op.framework : Op.crash,
        stage: stage, error: error, stack: stack,
        status: error is HttpFailure ? error.status : 0);
    if (!network) unawaited(tech.flush());
  }
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    record(details.exception, details.stack, Stage.framework);
    previous?.call(details);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    record(error, stack, Stage.unhandled);
    return false;
  };
  runApp(const QuickiesRuntime());
  unawaited(scheduleBackgroundNewsRefresh());
}
