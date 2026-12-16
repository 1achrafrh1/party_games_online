import 'dart:convert';

import 'package:webview_flutter/webview_flutter.dart';

import 'models.dart';
import 'room.dart';

/// WebView running the bundled game client, talking through the PGBridge channel.
WebViewController bridgeController(void Function(Map<String, dynamic>) onMessage) => WebViewController()
  ..setJavaScriptMode(JavaScriptMode.unrestricted)
  ..setBackgroundColor(navy0)
  ..addJavaScriptChannel('PGBridge', onMessageReceived: (msg) {
    try {
      onMessage(jsonDecode(msg.message) as Map<String, dynamic>);
    } catch (_) {}
  });

Future<void> toWeb(WebViewController c, String json) async {
  try {
    await c.runJavaScript('App.onMsg($json)');
  } catch (_) {}
}

/// The host's own seat in an online room.
class LocalConn extends Conn {
  LocalConn(this._uid, this.web);
  final String _uid;
  final WebViewController web;
  @override
  String get uid => _uid;
  @override
  void send(Map<String, dynamic> m) => toWeb(web, jsonEncode(m));
  @override
  void close() {}
}
