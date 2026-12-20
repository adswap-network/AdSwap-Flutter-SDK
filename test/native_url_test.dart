import 'package:adswap_network/adswap_network.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Native template stays in the URL fragment and keeps special characters', () {
    const layout = '<p>50% & # / ? 🚀</p>';
    final url = buildAdUrl(
      publisherId: 'publisher & id', format: 'native_v1',
      category: 'any', platform: 'android', nativeLayout: layout,
    );
    expect(url.queryParameters['pubId'], 'publisher & id');
    expect(url.queryParameters['format'], 'native_v1');
    expect(Uri.decodeComponent(url.fragment), layout);
    expect(isAdFrameUrl(url.toString()), isTrue);
    const widget = AdSwapNative(layout: layout);
    expect(widget.nativeLayout, layout);
  });
}
