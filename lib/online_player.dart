import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'bridge.dart';
import 'cloud.dart';
import 'models.dart';
import 'voice.dart';
import 'widgets.dart';

class OnlinePlayerPage extends StatefulWidget {
  const OnlinePlayerPage({super.key});
  @override
  State<OnlinePlayerPage> createState() => _OnlinePlayerPageState();
}

class _OnlinePlayerPageState extends State<OnlinePlayerPage> {
  final _code = TextEditingController();
  final _voice = Voice();
  CloudPlayer? _p;
  WebViewController? _web;
  bool _busy = false, _ready = false, _voiceStarted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
  }

  @override
  void dispose() {
    WakelockPlus.disable().catchError((_) {});
    _voice.dispose();
    _p?.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final code = _code.text.trim().toLowerCase();
    if (code.length != 6) return setState(() => _error = 'رمز الغرفة يتكون من 6 خانات');
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final p = await CloudPlayer.join(code);
      if (!mounted) return p.dispose();
      final web = bridgeController((m) {
        if (m['t'] == 'join') {
          _ready = true;
          final s = p.stateJson;
          if (s != null) toWeb(_web!, s);
        }
        p.send(m);
      });
      p.onMessage = (json) {
        if (_ready) toWeb(web, json);
      };
      p.addListener(_changed);
      _p = p;
      _web = web;
      await web.loadFlutterAsset('assets/web/index.html');
    } catch (e) {
      _error = e is String ? e : cloudError(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  void _changed() {
    final p = _p;
    if (p == null || !mounted) return;
    if (p.fatal != null) {
      _voice.stop();
    } else if (p.allowed && !_voiceStarted) {
      _voiceStarted = true;
      _voice.connect(p.code, 'لاعب');
    }
    setState(() {});
  }

  List<Person> _people() {
    final room = _p?.state?['room'];
    if (room is! Map) return [];
    final host = room['hostUid'] as String?;
    final players = [
      for (final x in (room['players'] as List? ?? const []))
        if (x is Map && x['joined'] == true)
          Person(x['u'] as String?, (x['name'] as String?)?.isNotEmpty == true ? x['name'] as String : 'لاعب بلا اسم', x['online'] == true)
    ];
    return [
      if (!players.any((x) => x.uid == host)) Person(host, 'المسير', _p!.hostOnline),
      ...players,
    ];
  }

  Future<void> _confirmExit() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('الخروج من الغرفة؟'),
        content: const Text('يمكنك الرجوع بنفس رمز الغرفة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('خروج')),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.of(context).pop();
  }

  Widget _form() => Scaffold(
        appBar: AppBar(backgroundColor: navy1, title: const Text('🌐 دخول غرفة أونلاين')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('اكتب رمز الغرفة السري الذي أرسله لك المسير', textAlign: TextAlign.center),
                const SizedBox(height: 16),
                TextField(
                  controller: _code,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[a-zA-Z0-9]')), LengthLimitingTextInputFormatter(6)],
                  style: const TextStyle(fontSize: 30, letterSpacing: 8, fontWeight: FontWeight.w900, color: gold),
                  decoration: InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
                  onSubmitted: (_) => _join(),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, height: 1.5)),
                  ),
                const SizedBox(height: 16),
                FilledButton(
                  style: goldButton(),
                  onPressed: _busy ? null : _join,
                  child: _busy
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3))
                      : const Text('دخول', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _banner(String text) => Container(
        width: double.infinity,
        color: const Color(0xFF5A3A00),
        padding: const EdgeInsets.all(7),
        child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Color(0xFFFFD58A))),
      );

  @override
  Widget build(BuildContext context) {
    final p = _p, web = _web;
    if (p == null || web == null) return _form();
    if (p.fatal != null) {
      return Scaffold(
        appBar: AppBar(backgroundColor: navy1),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Text('⚠️\n\n${p.fatal}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, height: 1.5)),
          ),
        ),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmExit();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            VoiceBar(voice: _voice, people: _people, source: p, code: () => p.code),
            if (!p.connected)
              _banner('🟠 انقطع الإنترنت... جاري إعادة الاتصال')
            else if (!p.hostOnline)
              _banner('🟠 المسير غير متصل حاليًا'),
            Expanded(child: WebViewWidget(controller: web)),
          ]),
        ),
      ),
    );
  }
}
