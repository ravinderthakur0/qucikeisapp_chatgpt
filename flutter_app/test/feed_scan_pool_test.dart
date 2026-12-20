import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/news/data/feed_scan_pool.dart';

void main() {
  test('healthy work ramps toward capacity, while congestion reduces to one', () {
    final pool = FeedScanPool(maximum: 28);
    expect(pool.capacity, 6);
    for (var i = 0; i < 100; i++) {
      pool.observe(const Duration(milliseconds: 200), congested: false);
    }
    expect(pool.capacity, 28);
    for (var i = 0; i < 5; i++) {
      pool.pressure();
    }
    expect(pool.capacity, 1);
  });

  test('a slow publisher does not delay work from a different publisher', () async {
    final pool = FeedScanPool(maximum: 6);
    final first = Completer<void>();
    final independent = Completer<void>();
    final started = <String>[];
    final scan = pool.run(
      ['a/1', 'a/2', 'b/1'],
      hostOf: (value) => value.split('/').first,
      work: (value) async {
        started.add(value);
        if (value == 'a/1') await first.future;
        if (value == 'b/1') independent.complete();
      },
      isCurrent: () => true,
    );
    await independent.future.timeout(const Duration(seconds: 3));
    expect(started, ['a/1', 'b/1']);
    first.complete();
    await scan;
    expect(started, ['a/1', 'b/1', 'a/2']);
  });

  test('concurrent setup scopes share publisher pacing and worker capacity', () async {
    final pool = FeedScanPool(maximum: 1);
    final release = Completer<void>();
    final started = <String>[];
    Future<void> scan(List<String> urls) => pool.run(
      urls,
      hostOf: (url) => url.split('/').first,
      work: (url) async {
        started.add(url);
        if (url == 'a/1') await release.future;
      },
      isCurrent: () => true,
    );
    final country = scan(['a/1']);
    final province = scan(['a/2', 'b/1']);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(started, ['a/1']);
    release.complete();
    await Future.wait([country, province]);
    expect(started, ['a/1', 'b/1', 'a/2']);
  });
}
