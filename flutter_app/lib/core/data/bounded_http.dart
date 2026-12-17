import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class HttpFailure implements Exception {
  const HttpFailure(this.status);

  final int status;
}

class BoundedHttp {
  BoundedHttp(this.client, {this.timeout = const Duration(seconds: 12)});

  final http.Client client;
  final Duration timeout;

  Future<Uint8List> bytes(
    Uri url, {
    int limit = 2 * 1024 * 1024,
    Map<String, String> headers = const <String, String>{},
  }) async {
    if (url.host.isEmpty || url.userInfo.isNotEmpty ||
        (url.scheme != 'https' && url.scheme != 'http')) {
      throw const FormatException('Only HTTP or HTTPS URLs are supported');
    }
    final http.Request request = http.Request('GET', url);
    request.headers.addAll(<String, String>{
      'User-Agent': 'Quickies/2.1 (+https://quickies.online)',
      ...headers,
    });
    final http.StreamedResponse response = await client.send(request).timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.stream.listen(null).cancel();
      throw HttpFailure(response.statusCode);
    }
    if ((response.contentLength ?? 0) > limit) {
      await response.stream.listen(null).cancel();
      throw const FormatException('Response exceeds the download limit');
    }
    final BytesBuilder result = BytesBuilder(copy: false);
    await for (final List<int> chunk in response.stream.timeout(timeout)) {
      if (result.length + chunk.length > limit) {
        throw const FormatException('Response exceeds the download limit');
      }
      result.add(chunk);
    }
    return result.takeBytes();
  }

  Future<String> text(Uri url, {int limit = 2 * 1024 * 1024}) async =>
      utf8.decode(await bytes(url, limit: limit), allowMalformed: true);

  Future<Object?> json(Uri url, {int limit = 2 * 1024 * 1024}) async =>
      jsonDecode(await text(url, limit: limit)) as Object?;
}
