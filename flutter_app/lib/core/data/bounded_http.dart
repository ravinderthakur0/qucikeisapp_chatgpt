import 'package:quickies/core/data/technical_log.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class HttpFailure implements Exception {
  const HttpFailure(this.status, [this.retryAfter]);
  final String? retryAfter;

  final int status;
}

class HttpPayload {
  const HttpPayload(this.bytes, this.headers, this.status);

  final Uint8List bytes;
  final Map<String, String> headers;
  final int status;
}

class BoundedHttp {
  BoundedHttp(this.client, {this.timeout = const Duration(seconds: 12)});

  final http.Client client;
  final Duration timeout;

  Future<Uint8List> bytes(
    Uri url, {
    Duration? deadline,
    int limit = 2 * 1024 * 1024,
    Map<String, String> headers = const <String, String>{},
    Future<void>? cancellation,
  }) async => (await get(url, limit: limit, headers: headers, cancellation: cancellation, deadline: deadline)).bytes;

  Future<HttpPayload> get(
    Uri url, {
    int limit = 2 * 1024 * 1024,
    Map<String, String> headers = const <String, String>{},
    bool prefixOnly = false,
    Object? jsonQuery,
    Duration? deadline,
    Future<void>? cancellation,
  }) async {
    if (url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        (url.scheme != 'https' && url.scheme != 'http')) {
      throw const FormatException('Only HTTP or HTTPS URLs are supported');
    }
    final operation = switch (url.host) {
      'firestore.googleapis.com' => Op.firebase,
      'identitytoolkit.googleapis.com' => Op.authentication,
      'terminal.quickies.online' => url.path.contains('weather') ? Op.weather : Op.cloudflare,
      'us-central1-quickiesnewsapp.cloudfunctions.net' => Op.firebase,
      _ => Op.network,
    };
    final stage = switch (url.pathSegments.lastOrNull) {
      'audio_directory' => Stage.audioDirectory,
      'radio' => Stage.stations,
      'editorial' => Stage.editorial,
      'documents:runQuery' => Stage.audioSources,
      'reportRssHealth' => Stage.upload,
      _ when url.path.contains('/reader_content/') => Stage.readerContent,
      _ when url.path.contains('/public_config/rss-') => Stage.catalogue,
      _ => Stage.fetch,
    };
    final watch = Stopwatch()..start();
    final Completer<void> abort = Completer<void>();
    void cancel() {
      if (!abort.isCompleted) abort.complete();
    }
    if (cancellation != null) unawaited(cancellation.then((_) => cancel()));
    final http.AbortableRequest request = http.AbortableRequest(
      jsonQuery == null ? 'GET' : 'POST',
      url,
      abortTrigger: abort.future,
    );
    // Never forward authorization or attestation headers through redirects.
    if (headers.keys.any((key) =>
        const {'authorization', 'x-firebase-appcheck'}.contains(key.toLowerCase()))) {
      request.followRedirects = false;
    }
    request.headers.addAll(<String, String>{
      'User-Agent': 'Quickies/2.1 (+https://quickies.online)',
      ...headers,
    });
    if (jsonQuery != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(jsonQuery);
    }
    var expired = false;
    final Timer? timer = deadline == null
        ? null
        : Timer(deadline, () { expired = true; cancel(); });
    final requestLimit = deadline != null && deadline < timeout ? deadline : timeout;
    try {
      final http.StreamedResponse response = await client
          .send(request)
          .timeout(requestLimit, onTimeout: () {
            cancel();
            throw TimeoutException('Request timed out', requestLimit);
          });
      if (response.statusCode == 304) {
        await response.stream.listen(null).cancel();
        return HttpPayload(Uint8List(0), response.headers, 304);
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.stream.listen(null).cancel();
        throw HttpFailure(response.statusCode, response.headers['retry-after']);
      }
      if (!prefixOnly && (response.contentLength ?? 0) > limit) {
        await response.stream.listen(null).cancel();
        throw const FormatException('Response exceeds the download limit');
      }
      final BytesBuilder result = BytesBuilder(copy: false);
      await for (final List<int> chunk in response.stream.timeout(timeout)) {
        if (result.length + chunk.length > limit) {
          if (!prefixOnly) {
            throw const FormatException('Response exceeds the download limit');
          }
          result.add(chunk.take(limit - result.length).toList());
          break;
        }
        result.add(chunk);
      }
      tech.event(operation, stage: stage, source: Origin.internet, ms: watch.elapsedMilliseconds);
      return HttpPayload(
        result.takeBytes(),
        response.headers,
        response.statusCode,
      );
    } on Object catch (error, stack) {
      if (expired) {
        final timeout = TimeoutException('Deadline exceeded', deadline);
        tech.event(operation, stage: stage, source: Origin.internet, ms: watch.elapsedMilliseconds,
            error: timeout, stack: stack);
        Error.throwWithStackTrace(timeout, stack);
      }
      if (error is! http.RequestAbortedException) {
        tech.event(operation, stage: stage, source: Origin.internet, ms: watch.elapsedMilliseconds,
            status: error is HttpFailure ? error.status : 0, error: error, stack: stack);
      }
      rethrow;
    } finally {
      timer?.cancel();
    }
  }

  Future<String> text(Uri url, {Duration? deadline, int limit = 2 * 1024 * 1024, Future<void>? cancellation}) async =>
      utf8.decode(await bytes(url, limit: limit, cancellation: cancellation, deadline: deadline), allowMalformed: true);

  Future<Object?> json(Uri url, {Duration? deadline, int limit = 2 * 1024 * 1024, Future<void>? cancellation}) async =>
      jsonDecode(await text(url, limit: limit, cancellation: cancellation, deadline: deadline));
}
