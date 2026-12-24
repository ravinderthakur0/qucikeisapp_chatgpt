import 'package:flutter_test/flutter_test.dart';
import 'package:quickies/features/settings/data/support_links.dart';
import 'package:quickies/features/settings/data/support_store.dart';

void main() {
  test('only reviewed hosts can update donation links and missing listings use the website', () {
    final links = SupportLinks({
      'education': 'https://www.unicef.ca/new-path',
      'hunger': 'https://foodbankscanada.ca.evil.invalid/',
      'health': false,
      'ios': 'https://apps.apple.com.evil.invalid/app/id123',
      'android': 'https://play.google.com/store/apps/details?id=other',
    });
    expect(links.charity(0)?.path, '/new-path');
    expect(links.charity(1)?.host, 'foodbankscanada.ca');
    expect(links.charity(2), isNull);
    expect(links.shareUrl(true), website);
    expect(links.shareUrl(false), website);
    expect(tipAmounts.map(tipId).toSet(), hasLength(6));
  });

  test('allocation uses complementary cents, including both endpoints', () {
    expect(allocationLabel(9.99, 50), 'Plan CAD 5.00 for Quickies and CAD 4.99 for the charity.');
    expect(allocationLabel(10, 100), contains('10.00 for Quickies'));
    expect(allocationLabel(10, 0), contains('10.00 for the charity'));
  });
}
