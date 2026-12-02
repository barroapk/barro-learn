import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Une expérience du Laboratoire BARRO : une page 3D (three.js) ouverte dans l'app.
class EcranLabo extends StatefulWidget {
  const EcranLabo({super.key, required this.id, required this.asset});
  final String id;
  final String asset;

  @override
  State<EcranLabo> createState() => _EcranLaboState();
}

class _EcranLaboState extends State<EcranLabo> {
  late final WebViewController _web;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B2C22))
      ..addJavaScriptChannel('BarroLabo', onMessageReceived: (m) async {
        if (m.message == 'termine') {
          final p = await SharedPreferences.getInstance();
          await p.setBool('labo:${widget.id}:fini', true);
        }
      })
      ..loadFlutterAsset(widget.asset);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B2C22),
      body: SafeArea(
        child: Stack(children: [
          WebViewWidget(controller: _web),
          Positioned(
            top: 6,
            right: 6,
            child: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: const Color(0xCC0E3B2E)),
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded, color: Colors.white),
            ),
          ),
        ]),
      ),
    );
  }
}
