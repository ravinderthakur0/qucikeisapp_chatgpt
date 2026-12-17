import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/audio/domain/spoken_search.dart';
import 'package:quickies/features/audio/domain/spoken_show.dart';

void main() {
  test('podcast search prioritizes exact phrases and finds aliases and transposed names', () {
    final SpokenShow exact = SpokenShow(
      feed: Uri.parse('https://example.com/figuring-out.xml'),
      title: 'Figuring Out with Raj Shamani', keywords: 'Raj Shamani',
    );
    final SpokenShow topical = SpokenShow(
      feed: Uri.parse('https://example.com/interview.xml'),
      title: 'A business interview', description: 'An episode with Raj Shamani',
    );
    final SpokenShow alias = SpokenShow(
      feed: Uri.parse('https://example.com/ranveer.xml'),
      title: 'The Ranveer Show', keywords: 'BeerBiceps Ranveer Allahbadia',
    );
    expect(SpokenSearch('Raj Shamani').relevance(exact), greaterThan(SpokenSearch('Raj Shamani').relevance(topical)));
    expect(SpokenSearch('Raj Shamnai').relevance(exact), greaterThan(0));
    expect(SpokenSearch('Beer Biceps').relevance(alias), greaterThan(0));
    expect(SpokenSearch('Ranveer').relevance(exact), 0);
  });
}
