import 'package:adswap_network/adswap_network.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

// WebView finta: nessuna richiesta di rete. I messaggi della pagina si
// simulano con _channel.
void Function(JavaScriptMessage)? _channel;
final List<String> _scripts = <String>[];

class _FakePlatform extends WebViewPlatform {
  @override
  PlatformWebViewController createPlatformWebViewController(
          PlatformWebViewControllerCreationParams params) =>
      _FakeController(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
          PlatformNavigationDelegateCreationParams params) =>
      _FakeDelegate(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
          PlatformWebViewWidgetCreationParams params) =>
      _FakeWidget(params);
}

class _FakeController extends PlatformWebViewController {
  _FakeController(super.params) : super.implementation();

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}
  @override
  Future<void> setBackgroundColor(Color color) async {}
  @override
  Future<void> setPlatformNavigationDelegate(
      PlatformNavigationDelegate handler) async {}
  @override
  Future<void> addJavaScriptChannel(JavaScriptChannelParams params) async {
    _channel = params.onMessageReceived;
  }

  @override
  Future<void> loadRequest(LoadRequestParams params) async {}
  @override
  Future<void> runJavaScript(String javaScript) async =>
      _scripts.add(javaScript);
}

class _FakeDelegate extends PlatformNavigationDelegate {
  _FakeDelegate(super.params) : super.implementation();

  @override
  Future<void> setOnNavigationRequest(NavigationRequestCallback cb) async {}
  @override
  Future<void> setOnPageFinished(PageEventCallback cb) async {}
  @override
  Future<void> setOnWebResourceError(WebResourceErrorCallback cb) async {}
}

class _FakeWidget extends PlatformWebViewWidget {
  _FakeWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

Future<BuildContext> _pumpHost(WidgetTester tester, [Widget? child]) async {
  late BuildContext context;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Column(children: <Widget>[
        Builder(builder: (BuildContext c) {
          context = c;
          return const SizedBox.shrink();
        }),
        if (child != null) child,
      ]),
    ),
  ));
  return context;
}

void main() {
  setUp(() async {
    WebViewPlatform.instance = _FakePlatform();
    await AdSwap.initialize(publisherId: 'PUB-TEST');
  });

  testWidgets('interstitial senza annuncio: si chiude da solo', (tester) async {
    final BuildContext context = await _pumpHost(tester);
    int closed = 0;
    AdSwap.showInterstitial(context, onAdClosed: () => closed++);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(closed, 0);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(closed, 1);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('interstitial caricato: resta finche\' non arriva close',
      (tester) async {
    final BuildContext context = await _pumpHost(tester);
    int closed = 0;
    AdSwap.showInterstitial(context, onAdClosed: () => closed++);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    _channel!(const JavaScriptMessage(message: 'loaded'));
    await tester.pump(const Duration(seconds: 30));
    await tester.binding.handlePopRoute(); // tasto indietro ignorato
    await tester.pumpAndSettle();
    expect(closed, 0);
    _channel!(const JavaScriptMessage(message: 'close'));
    await tester.pumpAndSettle();
    expect(closed, 1);
    await tester.pump(const Duration(seconds: 4)); // timer del flush
  });

  testWidgets('interstitial in caricamento: il tasto indietro annulla',
      (tester) async {
    final BuildContext context = await _pumpHost(tester);
    int closed = 0;
    AdSwap.showInterstitial(context, onAdClosed: () => closed++);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  testWidgets('banner: alto 0 finche\' non e\' disegnato', (tester) async {
    int loaded = 0;
    await _pumpHost(
        tester, AdSwapBanner(height: 80, onLoaded: () => loaded++));
    expect(tester.getSize(find.byType(AdSwapBanner)).height, 0);
    _channel!(const JavaScriptMessage(message: 'loaded'));
    await tester.pumpAndSettle();
    expect(loaded, 1);
    expect(tester.getSize(find.byType(AdSwapBanner)).height, 80);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('banner senza annuncio: avvisa e resta alto 0', (tester) async {
    int failed = 0;
    await _pumpHost(tester, AdSwapBanner(onFailed: () => failed++));
    await tester.pump(const Duration(seconds: 9));
    expect(failed, 1);
    expect(tester.getSize(find.byType(AdSwapBanner)).height, 0);
  });

  testWidgets('annuncio rotto dopo il disegno: l\'interstitial si chiude',
      (tester) async {
    final BuildContext context = await _pumpHost(tester);
    int closed = 0;
    AdSwap.showInterstitial(context, onAdClosed: () => closed++);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    _channel!(const JavaScriptMessage(message: 'loaded'));
    await tester.pump(const Duration(seconds: 1));
    _channel!(const JavaScriptMessage(message: 'failed:media_stalled'));
    await tester.pumpAndSettle();
    expect(closed, 1);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('no-fill segnalato dalla pagina: non aspetta il timeout',
      (tester) async {
    int failed = 0;
    await _pumpHost(tester, AdSwapBanner(onFailed: () => failed++));
    _channel!(const JavaScriptMessage(message: 'failed:no_fill'));
    await tester.pump();
    expect(failed, 1);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('il banner comunica la visibilita\' finche\' la pagina conta',
      (tester) async {
    double fraction = 1;
    _scripts.clear();
    await _pumpHost(
        tester, AdSwapBanner(visibleFraction: () => fraction, height: 80));
    List<String> reports() => _scripts
        .where((String s) => s.contains('setHostVisibility('))
        .map((String s) => RegExp(r'setHostVisibility\(([0-9.]+)\)')
            .firstMatch(s)!
            .group(1)!)
        .toList();
    Future<void> ticks(int n) async {
      for (int i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 250));
      }
    }

    await ticks(3);
    expect(reports(), isEmpty, reason: 'niente prima del disegno');
    _channel!(const JavaScriptMessage(message: 'loaded'));
    await ticks(3);
    expect(reports(), <String>['1.00', '1.00', '1.00']);
    fraction = 0;
    await ticks(4);
    expect(reports().skip(3), <String>['0.00'], reason: 'un solo avviso');
    fraction = 0.4;
    await ticks(1);
    expect(reports().last, '0.40', reason: 'la soglia la applica la pagina');
    _channel!(const JavaScriptMessage(message: 'counted'));
    final int sent = reports().length;
    await ticks(4);
    expect(reports(), hasLength(sent));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 4));
  });
}
