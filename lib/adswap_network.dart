import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class AdSwap {
  static String? _pubId;
  static const String _baseUrl = "https://adswap.netlify.app/ad.html";

  // 1. Inizializzazione
  static Future<void> initialize({required String publisherId}) async {
    _pubId = publisherId;
  }

  // 2. Interstitial (Full Screen) con CALLBACK
  static void showInterstitial(BuildContext context, {
    String category = "any",
    String platform = "flutter",
    String? geo, // ✅ REINSERITO PER COMBACIARE CON L'SDK BUILDER
    VoidCallback? onAdClosed, 
  }) {
    if (_pubId == null) {
      debugPrint("AdSwap Error: Call AdSwap.initialize() first.");
      if (onAdClosed != null) onAdClosed();
      return;
    }

    String url = "$_baseUrl?pubId=$_pubId&format=interstitial&category=$category&platform=$platform";
    if (geo != null) url += "&geo=$geo";

    // ✅ FIX Z-Index: Usiamo PageRouteBuilder a schermo intero con opaque:false
    // Scavalca Dialogs, BottomSheet e Navigators.
    Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder(
        opaque: false,
        barrierColor: Colors.transparent, // L'ad HTML disegna già il suo sfondo scuro
        pageBuilder: (context, animation, secondaryAnimation) {
          return PopScope(
            canPop: false, // Blocca il tasto back fisico: l'utente deve premere la X
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: _AdSwapWebView(url: url, isModal: true),
            ),
          );
        },
      ),
    ).then((_) {
      // Quando il Navigator fa pop (cioè l'ad si chiude), lanciamo il callback
      if (onAdClosed != null) onAdClosed();
    });
  }
}

// 3. Native Banner Widget
class AdSwapBanner extends StatelessWidget {
  final String category;
  final String platform;
  final String? geo; // ✅ REINSERITO PER COMBACIARE CON L'SDK BUILDER
  final String? bgColor;
  final String? titleColor;
  final String? descColor;

  const AdSwapBanner({
    Key? key,
    this.category = "any",
    this.platform = "flutter",
    this.geo,
    this.bgColor,
    this.titleColor,
    this.descColor,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (AdSwap._pubId == null) return const SizedBox.shrink();

    String url = "${AdSwap._baseUrl}?pubId=${AdSwap._pubId}&format=banner&category=$category&platform=$platform";
    
    if (geo != null) url += "&geo=$geo";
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
  // Gestiamo un alpha per la dissolvenza anti-sfarfallio bianco
  double _opacity = 0.0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) async {
            // SICUREZZA CLICK: Se il link esce da AdSwap, lancia il browser di sistema
            if (!request.url.startsWith("https://adswap.netlify.app")) {
              final uri = Uri.parse(request.url);
              if (await canLaunchUrl(uri)) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              return NavigationDecision.prevent; 
            }
            return NavigationDecision.navigate;
          },
          onPageFinished: (String url) {
            // ✅ JS INJECTION: Simuliamo le chiamate Bridge di Android/iOS nel JS puro
            _controller.runJavaScript("""
              // Simuliamo l'interfaccia nativa di Android aggiornata
              window.AdSwapAndroid = {
                closeAd: function() { AdSwapFlutter.postMessage('close'); },
                adLoaded: function() { AdSwapFlutter.postMessage('loaded'); },
                reportAd: function(id) { AdSwapFlutter.postMessage('report:' + id); },
                showInfoDialog: function(msg) { AdSwapFlutter.postMessage('info:' + msg); }
              };
              // Dirottiamo l'open standard su Dart
              window.open = function(url) { AdSwapFlutter.postMessage('open:' + url); };
            """);
          },
        ),
      )
      ..addJavaScriptChannel(
        'AdSwapFlutter',
        onMessageReceived: (JavaScriptMessage message) async {
          final msg = message.message;
          
          if (msg == 'close' && widget.isModal) {
            Navigator.of(context, rootNavigator: true).pop();
            
          } else if (msg == 'loaded') {
            // Appare dolcemente una volta caricato
            if (mounted) setState(() => _opacity = 1.0);
            
          } else if (msg.startsWith('open:')) {
            final uri = Uri.parse(msg.substring(5));
            if (await canLaunchUrl(uri)) await launchUrl(uri, mode: LaunchMode.externalApplication);
            
          } else if (msg.startsWith('info:')) {
            // ✅ Dialog "About this Ad" in stile AdSwap Dark
            _showAdSwapDialog(
              context: context,
              title: "About this Ad",
              content: msg.substring(5),
              confirmText: "Got it",
            );
            
          } else if (msg.startsWith('report:')) {
            // ✅ Dialog "Report Ad" interattivo
            final adId = msg.substring(7);
            _showAdSwapDialog(
              context: context,
              title: "Report this Ad?",
              content: "Do you want to report this ad for inappropriate content?",
              confirmText: "Report",
              isDestructive: true,
              onConfirm: () {
                // Invia il trigger JS alla WebView per far partire l'API di Cloudflare
                _controller.runJavaScript("window.AdSwapSDK.executeReport('$adId');");
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Report submitted. Thank you.'), backgroundColor: Colors.green),
                );
              },
            );
          }
        },
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  // Costruttore estetico per Dialog Dark Theme coordinati all'ecosistema
  void _showAdSwapDialog({
    required BuildContext context,
    required String title,
    required String content,
    required String confirmText,
    bool isDestructive = false,
    VoidCallback? onConfirm,
  }) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.6),
      builder: (BuildContext ctx) {
        return Dialog(
          backgroundColor: const Color(0xFF0F172A), // Slate 900
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.all(28.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Text(
                  content,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 14, height: 1.4), // Slate 400
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (onConfirm != null) ...[
                      Expanded(
                        child: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: const Color(0xFF1E293B), // Slate 800
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text("Cancel", style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: isDestructive ? const Color(0xFFEF4444) : const Color(0xFF6366F1), // Red o Indigo
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          if (onConfirm != null) onConfirm();
                        },
                        child: Text(confirmText, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedOpacity(
      opacity: widget.isModal ? _opacity : 1.0, // Solo gli interstitial hanno la dissolvenza
      duration: const Duration(milliseconds: 300),
      child: WebViewWidget(controller: _controller),
    );
  }
}
