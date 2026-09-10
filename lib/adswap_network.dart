import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:io' show Platform;

class AdSwap {
  static String? _pubId;
  static const String _baseUrl = "https://adswap.netlify.app/ad.html";

  // 1. Inizializzazione
  static Future<void> initialize({required String publisherId}) async {
    _pubId = publisherId;
  }

  // 2. Interstitial (Full Screen)
  static void showInterstitial(BuildContext context, {String category = "any", String? geo, String platform = "flutter"}) {
    if (_pubId == null) {
      debugPrint("AdSwap Error: Call AdSwap.initialize() first.");
      return;
    }

    final String geoStr = geo ?? Platform.localeName.split('_').last.toLowerCase();
    final String url = "$_baseUrl?pubId=$_pubId&format=interstitial&category=$category&platform=$platform&geo=$geoStr";

    showGeneralDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.8), // Sfondo semi-trasparente
      barrierDismissible: false,
      pageBuilder: (context, animation, secondaryAnimation) {
        return SafeArea(
          child: _AdSwapWebView(url: url, isModal: true),
        );
      },
    );
  }
}

// 3. Native Banner Widget
class AdSwapBanner extends StatelessWidget {
  final String category;
  final String? geo;
  final String platform;
  final String? bgColor;
  final String? titleColor;
  final String? descColor;

  const AdSwapBanner({
    Key? key,
    this.category = "any",
    this.geo,
    this.platform = "flutter",
    this.bgColor,
    this.titleColor,
    this.descColor,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (AdSwap._pubId == null) return const SizedBox.shrink();

    final String geoStr = geo ?? Platform.localeName.split('_').last.toLowerCase();
    String url = "${AdSwap._baseUrl}?pubId=${AdSwap._pubId}&format=banner&category=$category&platform=$platform&geo=$geoStr";
    
    if (bgColor != null) url += "&bg=${bgColor!.replaceAll('#', '')}";
    if (titleColor != null) url += "&title=${titleColor!.replaceAll('#', '')}";
    if (descColor != null) url += "&desc=${descColor!.replaceAll('#', '')}";

    return SizedBox(
      height: 90, // Altezza standard banner
      width: double.infinity,
      child: _AdSwapWebView(url: url, isModal: false),
    );
  }
}

// 4. Motore WebView Nascosto (Core)
class _AdSwapWebView extends StatefulWidget {
  final String url;
  final bool isModal;

  const _AdSwapWebView({Key? key, required this.url, required this.isModal}) : super(key: key);

  @override
  State<_AdSwapWebView> createState() => _AdSwapWebViewState();
}

class _AdSwapWebViewState extends State<_AdSwapWebView> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) async {
            // SICUREZZA CLICK: Se il link non è la pagina AdSwap, apri il browser nativo
            if (!request.url.startsWith("https://adswap.netlify.app")) {
              final uri = Uri.parse(request.url);
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              return NavigationDecision.prevent; // Blocca navigazione interna
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (String url) {
            // JS INJECTION: Mappa i comandi JS backend su Flutter nativo
            _controller.runJavaScript("""
              window.AdSwapAndroid = {
                closeAd: function() { AdSwapFlutter.postMessage('close'); },
                reportAd: function(id) { AdSwapFlutter.postMessage('report:' + id); }
              };
              // Dirotta gli alert JS sui dialog nativi di iOS/Android
              window.alert = function(msg) { AdSwapFlutter.postMessage('alert:' + msg); };
              // Assicura che window.open passi da Flutter
              window.open = function(url) { AdSwapFlutter.postMessage('open:' + url); };
            """);
          },
        ),
      )
      ..addJavaScriptChannel(
        'AdSwapFlutter',
        onMessageReceived: (JavaScriptMessage message) async {
          if (message.message == 'close' && widget.isModal) {
            Navigator.of(context).pop();
          } else if (message.message.startsWith('open:')) {
            final uri = Uri.parse(message.message.substring(5));
            if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
          } else if (message.message.startsWith('alert:')) {
            // Mostra popup DSA
            showDialog(
              context: context,
              builder: (_) => AlertDialog(
                title: const Text("Info"),
                content: Text(message.message.substring(6)),
                actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text("OK"))],
              ),
            );
          }
        },
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: _controller);
  }
}
