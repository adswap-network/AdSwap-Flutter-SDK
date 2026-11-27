import 'package:adswap_network/adswap_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la pagina annuncio e i suoi redirect restano nella WebView', () {
    for (final String url in <String>[
      'https://adswap.netlify.app/ad.html?format=banner',
      'https://adswap.dev/ad.html?format=banner',
      'https://adswap.dev/ad?format=banner',
      'about:blank',
    ]) {
      expect(isAdFrameUrl(url), isTrue, reason: url);
    }
  });

  test('le destinazioni degli annunci vanno nel browser', () {
    for (final String url in <String>[
      'https://adswap.dev/',
      'https://adswap.dev/pricing.html',
      'https://adswap.dev.example.com/ad',
      'https://example.com/ad',
      'http://adswap.dev/ad',
      'market://details?id=x',
    ]) {
      expect(isAdFrameUrl(url), isFalse, reason: url);
    }
  });

  test('URL annuncio senza redirect e con colori senza #', () {
    final Uri url = buildAdUrl(
      publisherId: 'PUB-TEST',
      format: 'banner',
      category: 'any',
      platform: 'android',
      titleColor: '#ffffff',
    );
    expect(url.toString(), startsWith('https://adswap.dev/ad?'));
    expect(url.queryParameters['title'], 'ffffff');
    expect(url.queryParameters['viewability'], 'host');
    final Uri full = buildAdUrl(
        publisherId: 'PUB-TEST',
        format: 'interstitial',
        category: 'any',
        platform: 'ios');
    expect(full.queryParameters.containsKey('viewability'), isFalse);
    expect(url.queryParameters['platform'], 'android');
    expect(url.queryParameters.containsKey('geo'), isFalse);
    expect(isAdFrameUrl(url.toString()), isTrue);
  });
}
