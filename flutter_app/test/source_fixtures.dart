import 'dart:typed_data';

import 'package:quickies/core/data/bounded_http.dart';

import 'dart:convert';

import 'package:http/http.dart' as http;

Map<String, Object?> feed(
  String url,
  String category, {
  String province = '',
  String city = '',
  String country = 'CA',
}) => {
  'publisher': 'Example',
  'url': url,
  'grade': 'A',
  'category': category,
  'country': country,
  'province': province,
  'city': city,
  'low': false,
};

const audioImports = [
  {
    'url': 'https://example.org/ca',
    'name': 'Toronto',
    'country': 'CA',
    'kind': 'radio',
    'community': true,
  },
  {
    'url': 'https://example.org/us',
    'name': 'Boston',
    'country': 'US',
    'kind': 'radio',
    'community': true,
  },
  {
    'url': 'https://example.org/ns',
    'name': 'Halifax',
    'country': 'CA',
    'kind': 'radio',
    'community': true,
  },
  {
    'url': 'https://example.org/p',
    'name': 'Show',
    'kind': 'podcast',
    'community': true,
  },
  {
    'url': 'https://example.org/b',
    'name': 'Brief',
    'kind': 'brief',
    'community': true,
  },
];

http.Response directoryResponse(Uri url, {bool world = false}) {
  final path = url.pathSegments.last;
  final data = switch (path) {
    'catalogue.json' when url.path.contains('/audio/') => {
      'sources': [
        for (final row in audioImports)
          {...row, 'rightsStatus': 'approved', 'appImportAllowed': true},
      ],
    },
    'catalogue.json' => {
      'countries': [
        {'code': 'CA', 'file': 'countries/CA/publishers.json'},
      ],
    },
    'publishers.json' => {
      'country': 'CA',
      'publishers': [
        {
          'id': 'example',
          'name': 'Example',
          'file': 'countries/CA/example.json',
          'coverage': [
            ['Nova Scotia', 'Halifax', true],
            if (world) ['', '', true],
          ],
        },
      ],
    },
    'example.json' => {
      'country': 'CA',
      'publisher': 'Example',
      'id': 'example',
      'feeds': [
        {
          'url': 'https://example.org/rss',
          'category': 'Local',
          'city': 'Halifax',
          'region': 'Nova Scotia',
          'rightsStatus': 'approved',
          'appImportAllowed': true,
        },
        if (world)
          {
            'url': 'https://example.org/world',
            'category': 'World',
            'rightsStatus': 'approved',
            'appImportAllowed': true,
          },
        if (world)
          {
            'url': 'https://example.org/national',
            'category': 'National',
            'rightsStatus': 'approved',
            'appImportAllowed': true,
          },
      ],
    },
    _ => null,
  };
  return data == null
      ? http.Response('', 404)
      : http.Response(jsonEncode({'schemaVersion': 1, ...data}), 200);
}

// Keep network response timing under the widget tester's virtual clock.
class DirectoryHttp extends BoundedHttp {
  DirectoryHttp(super.client, {this.index});
  final Future<http.Response>? index;
  @override
  Future<Uint8List> bytes(
    Uri url, {
    Duration? deadline,
    int limit = 2 * 1024 * 1024,
    Map<String, String> headers = const {},
    Future<void>? cancellation,
  }) async {
    if (url.host != 'raw.githubusercontent.com') {
      return super.bytes(
        url,
        deadline: deadline,
        limit: limit,
        headers: headers,
        cancellation: cancellation,
      );
    }
    final response = index != null && url.path.endsWith('publishers.json')
        ? await index!
        : directoryResponse(url, world: index != null);
    if (response.statusCode != 200) throw HttpFailure(response.statusCode);
    return response.bodyBytes;
  }
}
