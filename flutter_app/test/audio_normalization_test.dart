import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/audio/domain/audio_normalization.dart';

void main() {

  test('normalization handles regional language codes, multi-language stations, and categories', () {
    expect(normalizeLanguageCode('en-us'), 'en');
    expect(normalizeLanguageCode('zh-hant'), 'zh');
    expect(normalizeLanguageCode('Hindi'), 'hi');
    expect(splitLanguageCodes('de,en'), <String>['de', 'en']);
    expect(normalizePodcastCategory('society'), 'Culture');
    expect(normalizePodcastCategory('entrepreneurship'), 'Business');
    expect(normalizeNewsBriefCategory('news'), 'Headlines');
    expect(normalizeNewsBriefCategory('Weather'), 'Weather');
  });

}
