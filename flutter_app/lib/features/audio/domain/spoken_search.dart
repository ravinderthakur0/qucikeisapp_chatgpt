import 'spoken_show.dart';

final RegExp _separators = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
const List<String> _accented = <String>['àáâãäåā', 'çćč', 'èéêëē', 'ìíîïī', 'ñń', 'òóôõöøō', 'ùúûüū', 'ýÿ'];
const List<String> _plain = <String>['a', 'c', 'e', 'i', 'n', 'o', 'u', 'y'];

List<String> _words(String input) {
  String text = input.toLowerCase();
  for (int index = 0; index < _plain.length; index++) {
    for (final int code in _accented[index].runes) {
      text = text.replaceAll(String.fromCharCode(code), _plain[index]);
    }
  }
  return text.split(_separators).where((String part) => part.isNotEmpty).toList();
}

class SpokenSearch {
  SpokenSearch(String input) : _terms = _words(input);

  final List<String> _terms;

  int relevance(SpokenShow show) => relevanceFor(
    show.title, '${show.publisher} ${show.keywords}', '${show.category} ${show.description}',
  );

  int relevanceFor(String name, String publisher, String metadata) {
    if (_terms.isEmpty) return 1;
    final String query = _terms.join();
    final List<String> title = _words(name);
    if (query == title.join()) return 200;
    if (title.join().startsWith(query)) return 150;
    final List<String> heading = <String>[...title, ..._words(publisher)];
    if (query.length > 2 && heading.join().contains(query)) return 100 + _terms.length;
    final List<String> secondary = _words(metadata).take(100).toList();
    int score = 0;
    for (final String term in _terms) {
      final int match = switch (term) {
        _ when heading.contains(term) => 18,
        _ when term.length >= 3 && heading.any((String item) => item.startsWith(term)) => 12,
        _ when secondary.contains(term) => 8,
        _ when term.length >= 3 && heading.any((item) => item.contains(term)) => 7,
        _ when term.length >= 4 && secondary.any((String item) => item.startsWith(term)) => 6,
        _ when term.length >= 4 && [...heading, ...secondary].any((item) => _oneEdit(term, item)) => 4,
        _ => 0,
      };
      if (match == 0) return 0;
      score += match;
    }
    return score;
  }

  bool _oneEdit(String first, String second) {
    final String shorter = first.length <= second.length ? first : second;
    final String longer = first.length <= second.length ? second : first;
    if (longer.length - shorter.length > 1) return false;
    for (int index = 0; index < shorter.length; index++) {
      if (shorter[index] == longer[index]) continue;
      if (shorter.length < longer.length) return shorter.substring(index) == longer.substring(index + 1);
      if (shorter.substring(index + 1) == longer.substring(index + 1)) return true;
      return index + 1 < shorter.length &&
          shorter[index] == longer[index + 1] && shorter[index + 1] == longer[index] &&
          shorter.substring(index + 2) == longer.substring(index + 2);
    }
    return true;
  }
}
