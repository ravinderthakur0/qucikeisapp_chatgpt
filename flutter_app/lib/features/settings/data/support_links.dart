import 'dart:convert';

import '../../../core/data/bounded_http.dart';

const website = 'https://quickies.online/';
String allocationLabel(double amount, int percent) {
  final cents = (amount * 100).round();
  final quickies = (cents * percent / 100).round();
  return 'Plan CAD ${(quickies / 100).toStringAsFixed(2)} for Quickies and '
      'CAD ${((cents - quickies) / 100).toStringAsFixed(2)} for the charity.';
}

const causes = [
  ('education', 'Children and Education', 'UNICEF Canada', 'https://www.unicef.ca/en/donate'),
  ('hunger', 'Hunger and Poverty', 'Food Banks Canada', 'https://foodbankscanada.ca/give/'),
  ('health', 'Health and Medical Research', 'Canadian Cancer Society', 'https://cancer.ca/en/ways-to-give'),
  ('environment', 'Environment', 'WWF Canada', 'https://wwf.ca/donate/'),
  ('animals', 'Animal Welfare', 'BC SPCA', 'https://spca.bc.ca/donate/'),
  ('relief', 'Humanitarian Relief', 'Canadian Red Cross', 'https://www.redcross.ca/donate'),
];

const regionalCauses = {
  'US': ('American Red Cross', 'https://www.redcross.org/donate/donation.html'),
  'GB': ('British Red Cross', 'https://www.redcross.org.uk/get-involved/donate'),
  'AU': ('Australian Red Cross', 'https://www.redcross.org.au/global-emergency/'),
  'NZ': ('New Zealand Red Cross', 'https://www.redcross.org.nz/support-us/about-donating/how-to-donate'),
  'IN': ('The Akshaya Patra Foundation', 'https://www.akshayapatra.org/international-donations'),
};

class SupportLinks {
  SupportLinks(this.values);
  final Map<String, Object?> values;

  static Future<SupportLinks> load(BoundedHttp http) async {
    try {
      final response = await http.get(Uri.parse('${website}quickies-support.json'),
        limit: 8192, deadline: const Duration(seconds: 2));
      final data = jsonDecode(utf8.decode(response.bytes));
      if (data is Map<String, Object?>) return SupportLinks(data);
    } on Exception {
      // Bundled destinations work without remote configuration.
    }
    return SupportLinks(const {});
  }

  Uri? charity(int index) {
    final cause = causes[index];
    final fallback = Uri.parse(cause.$4);
    final entry = values[cause.$1];
    if (entry == false) return null;
    if (entry is! String) return fallback;
    final url = Uri.tryParse(entry);
    if (url == null || url.scheme != 'https' || url.host != fallback.host ||
        url.userInfo.isNotEmpty || url.hasPort || url.hasQuery || url.hasFragment) {
      return fallback;
    }
    return url;
  }

  String shareUrl(bool ios) {
    final raw = values[ios ? 'ios' : 'android'];
    if (raw is! String) return website;
    final url = Uri.tryParse(raw);
    if (url == null || url.scheme != 'https' || url.hasPort || url.userInfo.isNotEmpty ||
        url.hasFragment) {
      return website;
    }
    if (ios && url.host == 'apps.apple.com' && !url.hasQuery &&
        RegExp(r'^/(?:[a-z]{2}/)?app/(?:[^/]+/)?id[0-9]+$').hasMatch(url.path)) {
      return raw;
    }
    if (!ios && url.host == 'play.google.com' && url.path == '/store/apps/details' &&
        url.query == 'id=com.aistudio.quickiesnews.krxvpz') {
      return raw;
    }
    return website;
  }
}
