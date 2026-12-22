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
  Future<void> loadRequest(LoadRequestParams params) async {
    _scripts.add('request:' + params.uri.toString());
  }
  @override
  Future<void> loadHtmlString(String html, {String? baseUrl}) async {
    _scripts.add('document:' + html);
  }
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
    _scripts.clear();
    WebViewPlatform.instance = _FakePlatform();
    await AdSwap.initialize(publisherId: 'PUB-TEST');
  });

  testWidgets('Native standard: one dialog, cancel or confirm, one load', (t) async {
    final fade = ValueNotifier<double?>(null);
    await _pumpHost(t, AdSwapNative(headerFade: fade, brightness: Brightness.light));
    _channel!(const JavaScriptMessage(message: 'loaded'));
    await t.pumpAndSettle();
    expect(_scripts.where((x) => x.startsWith('request:')).single, contains('native_v1'));
    expect(_scripts.any((x) => x.contains("dataset.theme = 'light'")), isTrue);
    fade.value = 6;
    expect(_scripts.last, contains('setAdHeaderFade?.(6.00)'));
    fade.value = null;
    expect(_scripts.last, contains('setAdHeaderFade?.(null)'));
    _channel!(const JavaScriptMessage(message: 'info:Demo sponsor'));
    _channel!(const JavaScriptMessage(message: 'info:Duplicate'));
    await t.pumpAndSettle();
    expect(find.text('Demo sponsor'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    await t.tap(find.text('Got it'));
    await t.pumpAndSettle();
    for (final choice in ['Cancel','Report']) {
      _channel!(const JavaScriptMessage(message: 'report:sample'));
      await t.pumpAndSettle();
      expect(find.textContaining('inappropriate content'), findsOneWidget);
      await t.tap(find.text(choice));
      await t.pumpAndSettle();
      expect(_scripts.where((x) => x.contains('executeReport')), hasLength(choice == 'Report' ? 1 : 0));
    }
    expect(_scripts.where((x) => x.startsWith('request:')), hasLength(1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 4));
    final count = _scripts.length;
    fade.value = 9;
    expect(_scripts.length, count);
    fade.dispose();
  });

  testWidgets('Native custom: theme change preserves document', (t) async {
    for (final mode in [Brightness.dark, Brightness.light]) {
      await _pumpHost(t, AdSwapNative(documentBuilder: (_) => '<html></html>', brightness: mode));
      if (mode == Brightness.dark) _channel!(const JavaScriptMessage(message: 'loaded'));
      await t.pumpAndSettle();
      expect(_scripts.lastWhere((s) => s.contains('dataset.theme')), contains(mode.name));
    }
    expect(_scripts.where((s) => s.startsWith('document:')), hasLength(1));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 4));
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
