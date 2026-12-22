import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

const String _adPageUrl = 'https://adswap.dev/ad';

/// True se [url] e' la pagina che ospita l'annuncio (da tenere nella WebView).
/// Tutto il resto, compresi altri percorsi di adswap.dev usati come
/// destinazione di un annuncio, va nel browser di sistema.
@visibleForTesting
bool isAdFrameUrl(String url) {
  if (url == 'about:blank') return true;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (uri.host != 'adswap.dev' && uri.host != 'adswap.netlify.app')
    return false;
  return uri.path == '/ad' || uri.path == '/ad.html';
}

@visibleForTesting
Uri buildAdUrl({
  required String publisherId,
  required String format,
  required String category,
  required String platform,
  String? geo,
  String? bgColor,
  String? titleColor,
  String? descColor,
  String? nativeLayout,
}) {
  String hex(String value) => value.replaceAll('#', '');
  return Uri.parse(_adPageUrl).replace(
    queryParameters: <String, String>{
      'pubId': publisherId,
      'format': format,
      'category': category,
      'platform': platform,
      'hostSdk': 'flutter-1.1.2',
      if (geo != null) 'geo': geo,
      // La pagina non puo' sapere se il banner e' sullo schermo: glielo dice l'app.
      if (format == 'banner') 'viewability': 'host',
      if (bgColor != null) 'bg': hex(bgColor),
      if (titleColor != null) 'title': hex(titleColor),
      if (descColor != null) 'desc': hex(descColor),
    },
    fragment: nativeLayout == null ? null : Uri.encodeComponent(nativeLayout),
  );
}

String get _defaultPlatform =>
    defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

/// Ogni quanto il banner comunica alla pagina quanta parte di se' e' visibile.
/// Soglie e durata (55% per 2 secondi continui) le applica la pagina.
const Duration _visibilityReportInterval = Duration(milliseconds: 250);

/// Parte di [context] (0..1) davvero visibile: dentro lo schermo e i ritagli
/// degli antenati (scroll compreso), sulla route in primo piano e in un
/// sottoalbero attivo. La pagina nella WebView non puo' saperlo: per lei un
/// banner fuori schermo e' visibile al 100%.
double adSwapVisibleFraction(BuildContext context) {
  if (!context.mounted) return 0;
  final RenderObject? box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) {
    return 0;
  }
  // ignore: deprecated_member_use (valuesOf manca nei Flutter meno recenti)
  if (!TickerMode.of(context)) return 0;
  if (!(ModalRoute.of(context)?.isCurrent ?? true)) return 0;

  Rect global(RenderObject object, Rect rect) =>
      MatrixUtils.transformRect(object.getTransformTo(null), rect);

  final Rect full = global(box, Offset.zero & box.size);
  Rect visible = full.intersect(Offset.zero & MediaQuery.sizeOf(context));
  RenderObject child = box;
  while (child.parent != null) {
    final RenderObject parent = child.parent!;
    final Rect? clip = parent.describeApproximatePaintClip(child);
    if (clip != null) visible = visible.intersect(global(parent, clip));
    child = parent;
  }
  if (visible.width <= 0 || visible.height <= 0 || full.isEmpty) return 0;
  return (visible.width * visible.height) / (full.width * full.height);
}

/// Ponte JS compatibile con quello Android. Il ponte viene iniettato a pagina
/// caricata, quindi il disegno si rileva anche dal DOM: copre un annuncio
/// arrivato prima dell'iniezione.
const String _bridgeScript = '''
(function () {
  if (window.__adSwapBridge) return;
  window.__adSwapBridge = true;
  var post = function (m) { AdSwapFlutter.postMessage(m); };
  window.AdSwapAndroid = {
    closeAd: function () { post('close'); },
    adLoaded: function () { post('loaded'); },
    adFailed: function (reason) { post('failed:' + reason); },
    impressionCounted: function () { post('counted'); },
    reportAd: function (id) { post('report:' + id); },
    showInfoDialog: function (msg) { post('info:' + msg); }
  };
  window.open = function (url) { post('open:' + url); };
  var rendered = function () {
    return document.querySelector('.adswap-banner-wrapper, [id^="adswap-fs-"]');
  };
  if (rendered()) { post('loaded'); return; }
  var observer = new MutationObserver(function () {
    if (rendered()) { observer.disconnect(); post('loaded'); }
  });
  observer.observe(document.documentElement, { childList: true, subtree: true });
})();
''';

class AdSwap {
  static String? _pubId;
  static bool _interstitialOpen = false;

  static Future<void> initialize({required String publisherId}) async {
    _pubId = publisherId;
  }

  /// Interstitial a schermo intero. [onAdClosed] viene chiamato SEMPRE, una
  /// volta sola: alla chiusura, oppure subito se l'annuncio non puo' essere
  /// mostrato o non arriva entro [loadTimeout].
  static void showInterstitial(
    BuildContext context, {
    String category = 'any',
    String? platform,
    String? geo,
    Duration loadTimeout = const Duration(seconds: 5),
    VoidCallback? onShown,
    VoidCallback? onAdClosed,
  }) {
    final String? pubId = _pubId;
    if (pubId == null || _interstitialOpen) {
      debugPrint('AdSwap: interstitial non disponibile.');
      onAdClosed?.call();
      return;
    }
    _interstitialOpen = true;

    final PageRouteBuilder<void> route = PageRouteBuilder<void>(
      opaque: false,
      pageBuilder: (_, _, _) => _AdSwapInterstitialPage(
        url: buildAdUrl(
          publisherId: pubId,
          format: 'interstitial',
          category: category,
          platform: platform ?? _defaultPlatform,
          geo: geo,
        ),
        loadTimeout: loadTimeout,
        onShown: onShown,
      ),
    );
    Navigator.of(context, rootNavigator: true).push(route);
    // `completed` scatta sia con pop sia con removeRoute.
    route.completed.whenComplete(() {
      _interstitialOpen = false;
      onAdClosed?.call();
    });
  }
}

class _AdSwapInterstitialPage extends StatefulWidget {
  final Uri url;
  final Duration loadTimeout;
  final VoidCallback? onShown;

  const _AdSwapInterstitialPage({
    required this.url,
    required this.loadTimeout,
    this.onShown,
  });

  @override
  State<_AdSwapInterstitialPage> createState() =>
      _AdSwapInterstitialPageState();
}

class _AdSwapInterstitialPageState extends State<_AdSwapInterstitialPage> {
  bool _loaded = false;
  bool _closed = false;

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route == null) return;
    final NavigatorState navigator = Navigator.of(context);
    // Se sopra c'e' un dialog (info/report) si rimuove proprio questa route.
    if (route.isCurrent) {
      navigator.pop();
    } else {
      navigator.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Ad visibile: si esce solo dalla X. In caricamento il back annulla.
      canPop: !_loaded,
      child: Material(
        color: const Color(0xFF020617), // Stesso sfondo dell'SDK Android.
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (!_loaded)
              const Center(
                child: CircularProgressIndicator(color: Colors.white54),
              ),
            _AdSwapWebView(
              url: widget.url,
              loadTimeout: widget.loadTimeout,
              onLoaded: () {
                if (!mounted || _closed) return;
                setState(() => _loaded = true);
                widget.onShown?.call();
              },
              onFailed: _close,
              onClose: _close,
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner nativo. Non occupa spazio finche' l'annuncio non e' disegnato.
class AdSwapBanner extends StatefulWidget {
  final String category;
  final String? platform;
  final String? geo;
  final String? bgColor;
  final String? titleColor;
  final String? descColor;
  final double height;
  final Duration loadTimeout;
  final VoidCallback? onLoaded;

  /// Nessun annuncio (offline, no-fill, timeout) o banner chiuso da una
  /// segnalazione: il chiamante puo' rimuovere il widget.
  final VoidCallback? onFailed;

  /// Parte (0..1) del banner visibile sullo schermo. NON serve impostarla: di
  /// default il banner si misura da solo con [adSwapVisibleFraction]. Va passata
  /// solo se il banner e' disegnato altrove rispetto al suo posto nel layout
  /// (es. in un overlay) o coperto da elementi che non lo ritagliano.
  final double Function()? visibleFraction;

  final String? nativeLayout;

  const AdSwapBanner({
    super.key,
    this.visibleFraction,
    this.nativeLayout,
    this.category = 'any',
    this.platform,
    this.geo,
    this.bgColor,
    this.titleColor,
    this.descColor,
    this.height = 90,
    this.loadTimeout = const Duration(seconds: 8),
    this.onLoaded,
    this.onFailed,
  });

  @override
  State<AdSwapBanner> createState() => _AdSwapBannerState();
}

/// Opt-in inline Native Assets slot. The template is rendered inside the WebView.
class AdSwapNative extends AdSwapBanner {
  /// Optional trusted, app-owned renderer for the Native Assets JS API.
  /// The callback is evaluated once per WebView. Theme changes keep the ad.
  final String Function(Uri request)? documentBuilder;
  final Brightness? brightness;
  /// Optional Y coordinate of a scroll viewport's top edge in slot-local
  /// logical pixels. Null clears the mask. Only for overlays above a list.
  final ValueListenable<double?>? headerFade;

  const AdSwapNative({
    this.documentBuilder,
    this.brightness,
    this.headerFade,
    super.key,
    super.category,
    super.geo,
    super.height = 240,
    super.loadTimeout,
    super.visibleFraction,
    super.onLoaded,
    super.onFailed,
    String layout = '',
  }) : super(nativeLayout: layout);
}

class _AdSwapBannerState extends State<AdSwapBanner> {
  bool _failed = false;

  @override
  Widget build(BuildContext context) {
    final String? pubId = AdSwap._pubId;
    if (pubId == null || _failed) return const SizedBox.shrink();
    void fail() {
      if (!mounted || _failed) return;
      setState(() => _failed = true);
      widget.onFailed?.call();
    }

    final native = widget is AdSwapNative ? widget as AdSwapNative : null;
    return _AdSwapWebView(
      documentBuilder: native?.documentBuilder,
      brightness: native?.brightness,
      headerFade: native?.headerFade,
      url: buildAdUrl(
        publisherId: pubId,
        format: widget.nativeLayout == null ? 'banner' : 'native_v1',
        nativeLayout: widget.nativeLayout,
        category: widget.category,
        platform: widget.platform ?? _defaultPlatform,
        geo: widget.geo,
        bgColor: widget.bgColor,
        titleColor: widget.titleColor,
        descColor: widget.descColor,
      ),
      loadTimeout: widget.loadTimeout,
      collapsedUntilLoaded: true,
      visibleFraction: widget.visibleFraction,
      height: widget.height,
      onLoaded: widget.onLoaded,
      onFailed: fail,
      onClose: fail,
    );
  }
}

class _AdSwapWebView extends StatefulWidget {
  final Uri url;
  final Duration loadTimeout;
  final bool collapsedUntilLoaded;
  final double? height;
  final VoidCallback? onLoaded;
  final VoidCallback onFailed;
  final VoidCallback onClose;
  final double Function()? visibleFraction;

  final String Function(Uri request)? documentBuilder;
  final Brightness? brightness;
  final ValueListenable<double?>? headerFade;

  const _AdSwapWebView({
    this.documentBuilder,
    this.brightness,
    this.headerFade,
    this.visibleFraction,
    required this.url,
    required this.loadTimeout,
    required this.onFailed,
    required this.onClose,
    this.onLoaded,
    this.collapsedUntilLoaded = false,
    this.height,
  });

  @override
  State<_AdSwapWebView> createState() => _AdSwapWebViewState();
}

class _AdSwapWebViewState extends State<_AdSwapWebView> {
  late final WebViewController _controller;
  Timer? _watchdog;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.headerFade?.addListener(_syncHeaderFade);
    final PlatformWebViewControllerCreationParams params =
        WebViewPlatform.instance is WebKitWebViewPlatform
        ? WebKitWebViewControllerCreationParams(
            allowsInlineMediaPlayback: true,
            mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
          )
        : const PlatformWebViewControllerCreationParams();
    _controller = WebViewController.fromPlatformCreationParams(params)
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            if (!request.isMainFrame || isAdFrameUrl(request.url)) {
              return NavigationDecision.navigate;
            }
            _openExternal(request.url);
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) => _injectBridge(),
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame == true && !_loaded) _fail();
          },
        ),
      )
      ..addJavaScriptChannel('AdSwapFlutter', onMessageReceived: _onMessage);
    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setMediaPlaybackRequiresUserGesture(false);
    }
    final builder = widget.documentBuilder;
    final load = builder == null
        ? _controller.loadRequest(widget.url)
        : _controller.loadHtmlString(builder(widget.url), baseUrl: _adPageUrl);
    load.catchError((Object _) => _fail());
    _watchdog = Timer(widget.loadTimeout, _fail);
  }

  void _fail() {
    if (!mounted || _loaded) return;
    _watchdog?.cancel();
    widget.onFailed();
  }

  @override
  void didUpdateWidget(_AdSwapWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.brightness != oldWidget.brightness) _syncTheme();
    if (widget.headerFade != oldWidget.headerFade) {
      oldWidget.headerFade?.removeListener(_syncHeaderFade);
      widget.headerFade?.addListener(_syncHeaderFade);
      _syncHeaderFade();
    }
  }

  void _syncHeaderFade() {
    if (!mounted || !_loaded) return;
    final offset = widget.headerFade?.value;
    final value = offset != null && offset.isFinite ? offset.toStringAsFixed(2) : 'null';
    _controller.runJavaScript(
      'window.setAdHeaderFade?.($value);',
    ).catchError((Object _) {});
  }

  void _syncTheme() {
    if (widget.brightness == null) return;
    _controller.runJavaScript(
      "document.documentElement.dataset.theme = '${widget.brightness!.name}';",
    ).catchError((Object _) {});
  }

  Future<void> _injectBridge() async {
    _syncTheme();
    try {
      await _controller.runJavaScript(_bridgeScript);
    } catch (e) {
      debugPrint('AdSwap: bridge non iniettato: $e');
    }
  }

  Timer? _visibilityTimer;
  double _reportedFraction = 0;

  void _startVisibilityReports() {
    _visibilityTimer = Timer.periodic(_visibilityReportInterval, (_) {
      if (!mounted) return;
      final AppLifecycleState? lifecycle =
          WidgetsBinding.instance.lifecycleState;
      final bool resumed =
          lifecycle == null || lifecycle == AppLifecycleState.resumed;
      final double fraction = resumed
          ? widget.visibleFraction?.call() ?? adSwapVisibleFraction(context)
          : 0;
      // Banner fuori schermo: basta avvisare una volta.
      if (fraction <= 0 && _reportedFraction <= 0) return;
      _reportedFraction = fraction;
      _controller
          .runJavaScript(
            'window.AdSwapSDK && window.AdSwapSDK.setHostVisibility '
            '&& window.AdSwapSDK.setHostVisibility(${fraction.toStringAsFixed(2)});',
          )
          .catchError((Object _) {});
    });
  }

  void _onMessage(JavaScriptMessage message) {
    if (!mounted) return;
    final String msg = message.message;
    if (msg == 'loaded') {
      if (_loaded) return;
      _watchdog?.cancel();
      setState(() => _loaded = true);
      _syncTheme();
      if (widget.headerFade != null) _syncHeaderFade();
      if (widget.collapsedUntilLoaded) _startVisibilityReports();
      widget.onLoaded?.call();
    } else if (msg == 'counted') {
      _visibilityTimer?.cancel();
    } else if (msg.startsWith('failed:')) {
      // No-fill, rete, immagine o video rotti: anche dopo il disegno.
      debugPrint('AdSwap: annuncio non mostrato (${msg.substring(7)}).');
      _watchdog?.cancel();
      widget.onClose();
    } else if (msg == 'close') {
      _flushEvents();
      widget.onClose();
    } else if (msg.startsWith('open:')) {
      _openExternal(msg.substring(5));
    } else if (msg.startsWith('info:')) {
      _showAdSwapDialog(
        title: 'About this Ad',
        content: msg.substring(5),
        confirmText: 'Got it',
      );
    } else if (msg == 'report-failed') {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Could not send report. Please try again.')),
      );
    } else if (msg.startsWith('report:')) {
      final String adId = msg.substring(7);
      _showAdSwapDialog(
        title: 'Report this Ad?',
        content: 'Do you want to report this ad for inappropriate content?',
        confirmText: 'Report',
        isDestructive: true,
        onConfirm: () {
          if (!mounted) return;
          _controller.runJavaScript(
            'void window.AdSwapSDK.executeReport(${jsonEncode(adId)})'
            '.then(ok => { if (ok === false) AdSwapFlutter.postMessage("report-failed"); });',
          ).catchError((Object _) {});
        },
      );
    }
  }

  Future<void> _openExternal(String url) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return;
    // La pagina ha appena accodato il click.
    _flushEvents();
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('AdSwap: impossibile aprire il link: $e');
    }
  }

  /// Invia subito impression e click in coda. Il riferimento al controller
  /// tiene viva la WebView il tempo di completare la richiesta.
  void _flushEvents() {
    final WebViewController controller = _controller;
    controller
        .runJavaScript('window.AdSwapSDK && window.AdSwapSDK._flushQueue();')
        .catchError((Object _) {});
    Timer(const Duration(seconds: 3), () => controller.hashCode);
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _visibilityTimer?.cancel();
    widget.headerFade?.removeListener(_syncHeaderFade);
    if (_loaded) _flushEvents();
    super.dispose();
  }

  bool _dialogOpen = false;

  void _showAdSwapDialog({
    required String title,
    required String content,
    required String confirmText,
    bool isDestructive = false,
    VoidCallback? onConfirm,
  }) {
    ButtonStyle style(Color color) => TextButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      padding: const EdgeInsets.symmetric(vertical: 14),
      textStyle: const TextStyle(fontWeight: FontWeight.bold),
    );
    if (_dialogOpen || !mounted) return;
    _dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (BuildContext ctx) => Dialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                content,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 28),
              Row(
                children: <Widget>[
                  if (onConfirm != null) ...<Widget>[
                    Expanded(
                      child: TextButton(
                        style: style(const Color(0xFF1E293B)),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: TextButton(
                      style: style(
                        isDestructive
                            ? const Color(0xFFEF4444)
                            : const Color(0xFF6366F1),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        onConfirm?.call();
                      },
                      child: Text(confirmText),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _dialogOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.collapsedUntilLoaded && !_loaded) {
      // La pagina carica anche senza widget montato.
      return const SizedBox(width: double.infinity, height: 0);
    }
    final Widget view = AnimatedOpacity(
      opacity: _loaded ? 1 : 0,
      duration: const Duration(milliseconds: 300),
      child: WebViewWidget(controller: _controller),
    );
    final double? height = widget.height;
    if (height == null) return view;
    return SizedBox(width: double.infinity, height: height, child: view);
  }
}
