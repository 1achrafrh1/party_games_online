import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'bridge.dart';
import 'cloud.dart';
import 'draw.dart';
import 'mafia.dart';
import 'models.dart';
import 'uno.dart';
import 'ludo.dart';
import 'room.dart';
import 'voice.dart';
import 'widgets.dart';

class HostPage extends StatefulWidget {
  const HostPage({super.key, this.online = false});
  final bool online;
  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> with SingleTickerProviderStateMixin {
  late final Room room = Room(online: widget.online);
  CloudHost? _cloud;
  final Voice _voice = Voice();
  late final TabController _tc = TabController(length: 3, vsync: this);
  bool _locked = false;

  @override
  void initState() {
    super.initState();
    room.start();
    _wake(true);
    if (widget.online) {
      final cloud = _cloud = CloudHost(room);
      cloud.addListener(_onCloud);
      cloud.start();
    }
  }

  bool _voiceStarted = false;
  void _onCloud() {
    final code = _cloud?.code;
    if (code != null && !_voiceStarted) {
      _voiceStarted = true;
      _voice.connect(code, 'المسير');
    }
  }

  List<Person> _people() => [
        if (!room.hostPlays) Person(room.hostUid, 'المسير', _cloud?.connected ?? false),
        for (final s in room.slots)
          if (s.joined) Person(s.isHost ? room.hostUid : s.key, s.name.isEmpty ? 'لاعب بلا اسم' : s.name, s.online),
      ];

  Future<void> _wake(bool on) async {
    try {
      if (on) {
        await WakelockPlus.enable();
      } else {
        await WakelockPlus.disable();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _wake(false);
    _tc.dispose();
    _voice.dispose();
    _cloud?.dispose();
    room.stop();
    room.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('إيقاف الغرفة؟'),
            content: const Text('ستنقطع اتصالات كل اللاعبين.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لا')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('نعم، أوقف')),
            ],
          ),
        );
        if (ok == true && mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: navy1,
          title: Text(_locked ? '🎙 المسير 🔒' : '🎙 المسير'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(kTextTabBarHeight),
            child: IgnorePointer(
              ignoring: _locked,
              child: TabBar(
                controller: _tc,
                indicatorColor: _locked ? Colors.white24 : gold,
                labelColor: _locked ? Colors.white38 : gold,
                tabs: const [Tab(text: 'الغرفة'), Tab(text: 'لعبي'), Tab(text: 'النتائج')],
              ),
            ),
          ),
        ),
        body: Column(children: [
          if (_cloud != null) VoiceBar(voice: _voice, people: _people, source: Listenable.merge([room, _cloud]), code: () => _cloud?.code),
          Expanded(
            child: TabBarView(
              controller: _tc,
              physics: _locked ? const NeverScrollableScrollPhysics() : null,
              children: [
                _RoomTab(room: room, cloud: _cloud),
                _HostPlayer(room: room, locked: _locked, onLock: () => setState(() => _locked = !_locked)),
                _ScoreTab(room: room),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

// ============================================================ host as a player

class _HostPlayer extends StatefulWidget {
  const _HostPlayer({required this.room, required this.locked, required this.onLock});
  final Room room;
  final bool locked;
  final VoidCallback onLock;
  @override
  State<_HostPlayer> createState() => _HostPlayerState();
}

class _HostPlayerState extends State<_HostPlayer> with AutomaticKeepAliveClientMixin {
  WebViewController? _c;
  LocalConn? _conn;
  String? _url;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: widget.room,
      builder: (_, __) {
        final room = widget.room;
        if (!room.hostPlays) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(30),
              child: Text('فعّل خيار «أشارك كلاعب» في تبويب الغرفة ليظهر هنا مقعدك.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 16, height: 1.6, color: Colors.white70)),
            ),
          );
        }
        if (room.online) {
          if (room.hostUid == null) return const Center(child: CircularProgressIndicator());
          final token = room.slots[0].token;
          if (_c == null) {
            _c = bridgeController((m) {
              final conn = _conn;
              if (conn == null) return;
              if (m['t'] == 'join') {
                room.joinHostSeat(conn);
              } else {
                room.receive(conn, m);
              }
            });
          }
          if (_url != token) {
            _url = token;
            _conn = LocalConn(room.hostUid!, _c!);
            _c!.loadFlutterAsset('assets/web/index.html');
          }
        } else {
          if (!room.running) return const Center(child: CircularProgressIndicator());
          final url = room.hostSeatUrl;
          if (_c == null) {
            _c = WebViewController()
              ..setJavaScriptMode(JavaScriptMode.unrestricted)
              ..setBackgroundColor(navy0)
              ..loadRequest(Uri.parse(url));
            _url = url;
          } else if (_url != url) {
            _url = url;
            _c!.loadRequest(Uri.parse(url));
          }
        }
        return Column(children: [
          Material(
            color: widget.locked ? const Color(0xFF5A3A00) : navy1,
            child: InkWell(
              onTap: widget.onLock,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(children: [
                  Icon(widget.locked ? Icons.lock_rounded : Icons.lock_open_rounded, color: gold, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.locked ? 'التبويب مقفل — اضغط لإلغاء القفل' : 'اضغط لقفل هذا التبويب وتفادي التنقل بالغلط',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Switch(value: widget.locked, activeColor: gold, onChanged: (_) => widget.onLock()),
                ]),
              ),
            ),
          ),
          Expanded(child: WebViewWidget(controller: _c!)),
        ]);
      },
    );
  }
}

// ============================================================ room tab

class _RoomTab extends StatelessWidget {
  const _RoomTab({required this.room, this.cloud});
  final Room room;
  final CloudHost? cloud;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([room, cloud]),
      builder: (ctx, _) {
        final g = room.game;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: g == null
              ? _lobby(ctx)
              : (g is MafiaGame
                  ? _MafiaConsole(room: room, game: g).build(ctx)
                  : (g is DrawGame
                      ? _DrawConsole(room: room, game: g).build(ctx)
                      : (g is UnoGame ? _UnoConsole(room: room, game: g).build(ctx)
                          : (g is LudoGame ? _LudoConsole(room: room, game: g).build(ctx) : [const Text('...')])))),
        );
      },
    );
  }

  List<Widget> _lobby(BuildContext ctx) {
    return [
      if (cloud != null) _codeCard(ctx, cloud!) else
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('📡 عنوان الغرفة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const Spacer(),
          IconButton(onPressed: room.refreshIps, icon: const Icon(Icons.refresh_rounded, color: gold)),
        ]),
        SelectableText('${room.ip ?? 'غير متوفر'} : ${room.port}',
            textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: gold)),
        if (room.error != null) Text(room.error!, style: const TextStyle(color: Colors.redAccent)),
        if (room.ips.length > 1)
          Wrap(spacing: 8, children: [
            for (final a in room.ips)
              ChoiceChip(
                label: Text(a, textDirection: TextDirection.ltr),
                selected: a == room.ip,
                onSelected: (_) => room.selectIp(a),
              ),
          ]),
        const SizedBox(height: 6),
        const Text('شغّل نقطة الاتصال (Hotspot) من إعدادات هاتفك. جميع اللاعبين يمسحون نفس QR للدخول، سواء من كاميرا الهاتف أو من داخل التطبيق.',
            style: TextStyle(color: Colors.white60, fontSize: 12.5, height: 1.5)),
        const SizedBox(height: 12),
        if (room.running && room.ip != null)
          Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            QrImageView(data: room.roomUrl, size: 178, backgroundColor: Colors.white, padding: const EdgeInsets.all(9)),
            const SizedBox(height: 5),
            const Text('QR موحّد لجميع اللاعبين', style: TextStyle(color: gold, fontWeight: FontWeight.w900)),
          ])),
      ])),
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('🎮 اختر اللعبة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _gameTile('🎭', const Text('المافيا', style: TextStyle(fontWeight: FontWeight.w900)), 'mafia', true)),
          const SizedBox(width: 8),
          Expanded(child: _gameTile('🎨', const Text('ارسم وخمّن', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)), 'draw', true)),
          const SizedBox(width: 8),
          Expanded(child: _gameTile('🃏', const UnoLogo(size: 18), 'uno', true)),
        ]),
        const SizedBox(height: 8),
        Row(children: [Expanded(child: _gameTile('🎲', const Text('Ludo · 2-4', style: TextStyle(fontWeight: FontWeight.w900)), 'ludo', true)), const Spacer(), const Spacer()]),
      ])),
      goldCard(Column(children: [
        _stepper('👥 عدد اللاعبين', room.playerCount, () => room.setPlayerCount(room.playerCount - 1), () => room.setPlayerCount(room.playerCount + 1)),
        if (room.gameId == 'mafia')
          _stepper('🔪 عدد المافيا (الأقصى ${room.maxMafia(room.playerCount)})', room.mafiaCount,
              () => room.setMafia(room.mafiaCount - 1), () => room.setMafia(room.mafiaCount + 1),
              color: const Color(0xFFFF5252)),
        if (room.gameId == 'mafia')
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeColor: gold,
            title: const Text('كشف دور اللاعب لما يموت'),
            value: room.revealDead,
            onChanged: room.setRevealDead,
          ),
        if (room.gameId == 'draw')
          _stepper('🔁 كم مرة يرسم كل لاعب', room.drawCycles, () => room.setCycles(room.drawCycles - 1),
              () => room.setCycles(room.drawCycles + 1)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          activeColor: gold,
          title: const Text('أشارك كلاعب'),
          subtitle: const Text('تُخفى عنك الأسرار، ويظهر مقعدك في تبويب «لعبي»', style: TextStyle(fontSize: 12)),
          value: room.hostPlays,
          onChanged: room.setHostPlays,
        ),
      ])),
      for (var i = 0; i < room.slots.length; i++) _seat(ctx, room.slots[i], i),
      const SizedBox(height: 4),
      FilledButton.icon(
        style: goldButton(),
        onPressed: room.allReady
            ? () {
                final e = room.startGame();
                if (e != null) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(e)));
              }
            : null,
        icon: const Icon(Icons.play_arrow_rounded),
        label: Text(
            room.allReady ? 'ابدأ اللعبة' : 'في انتظار اللاعبين (${room.slots.where((s) => s.ready).length}/${room.slots.length})',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
      ),
      const SizedBox(height: 20),
    ];
  }

  Widget _codeCard(BuildContext ctx, CloudHost c) {
    final code = c.code;
    return goldCard(Column(children: [
      const Text('🌐 غرفة أونلاين', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 10),
      if (c.error != null) ...[
        Text(c.error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent, height: 1.5)),
        TextButton(onPressed: c.start, child: const Text('إعادة المحاولة')),
      ] else if (code == null) ...[
        const CircularProgressIndicator(color: gold),
        const SizedBox(height: 8),
        const Text('جاري إنشاء الغرفة...'),
      ] else ...[
        FittedBox(
          child: SelectableText(code.toUpperCase(),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 40, letterSpacing: 8, fontWeight: FontWeight.w900, color: gold)),
        ),
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code.toUpperCase()));
            ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('تم نسخ الرمز')));
          },
          icon: const Icon(Icons.copy_rounded),
          label: const Text('نسخ الرمز السري'),
        ),
        Text(c.connected ? '🟢 الغرفة متصلة — أرسل الرمز لأصدقائك فقط' : '🟠 لا يوجد اتصال بالإنترنت، جاري إعادة المحاولة',
            textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
      ],
    ]));
  }

  Widget _gameTile(String emoji, Widget title, String id, bool enabled) {
    final sel = room.gameId == id;
    return GestureDetector(
      onTap: enabled ? () => room.selectGame(id) : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: sel ? gold.withAlpha(40) : navy2.withAlpha(120),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: sel ? gold : Colors.white12, width: sel ? 2 : 1),
          ),
          child: Column(children: [
            Text(emoji, style: const TextStyle(fontSize: 30)),
            const SizedBox(height: 4),
            title,
            Text(enabled ? '' : 'قريبًا 🔒', style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ]),
        ),
      ),
    );
  }

  Widget _stepper(String label, int v, VoidCallback minus, VoidCallback plus, {Color color = gold}) {
    return Row(children: [
      Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
      IconButton(onPressed: minus, icon: const Icon(Icons.remove_circle_outline)),
      Text('$v', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color)),
      IconButton(onPressed: plus, icon: const Icon(Icons.add_circle_outline)),
    ]);
  }

  void _bigQr(BuildContext ctx, Slot s, int i) {
    showDialog<void>(
      context: ctx,
      builder: (c) => Dialog(
        backgroundColor: navy1,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('اللاعب ${i + 1}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: gold)),
            const SizedBox(height: 12),
            QrImageView(data: room.joinUrl(s), size: 270, backgroundColor: Colors.white, padding: const EdgeInsets.all(10)),
            const SizedBox(height: 10),
            const Text('يمسحه اللاعب من التطبيق (زر «لاعب») أو بكاميرا الهاتف',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.white60, fontSize: 12.5)),
            const SizedBox(height: 8),
            FilledButton(onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
          ]),
        ),
      ),
    );
  }

  Widget _seat(BuildContext ctx, Slot s, int i) {
    if (s.isHost) {
      return goldCard(Row(children: [
        const CircleAvatar(backgroundColor: gold, child: Text('👑')),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.name.isEmpty ? 'مقعد المسير' : s.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            Text(s.ready ? '🟢 جاهز' : 'افتح تبويب «لعبي» واكتب اسمك', style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
          ]),
        ),
      ]));
    }
    return goldCard(Row(children: [
      CircleAvatar(
        backgroundColor: s.ready ? const Color(0xFF2E7D32) : (s.joined ? const Color(0xFFF9A825) : Colors.white24),
        child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.white)),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.name.isEmpty ? (s.joined ? 'ينتظر كتابة الاسم...' : 'لم يتصل بعد') : s.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          Text(s.joined ? (s.online ? '🟢 متصل' : '🟠 انقطع الاتصال') : (room.online ? 'شارك معه رمز الغرفة' : 'اطلب منه مسح الـ QR'),
              style: const TextStyle(color: Colors.white60, fontSize: 12.5)),
          if (s.joined)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 30), alignment: Alignment.centerRight),
              onPressed: () => room.rebind(s),
              child: const Text('إعادة فتح الرمز / طرد', style: TextStyle(fontSize: 12.5, color: Color(0xFFFF8A80))),
            ),
        ]),
      ),

    ]));
  }
}

// ============================================================ mafia console

class _MafiaConsole {
  _MafiaConsole({required this.room, required this.game});
  final Room room;
  final MafiaGame game;

  bool get hide => room.hostPlays && !game.isOver;

  String _pick(Slot s) {
    final p = game.m(s).pick;
    if (p == null) return '… لم يختر بعد';
    return hide ? '✓ اختار' : '← ${room.nameOf(p)}';
  }

  Widget _btn(String t, VoidCallback f, {Color? c}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton(style: goldButton(bg: c), onPressed: f, child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
      );

  List<Widget> build(BuildContext ctx) {
    final out = <Widget>[];
    var title = '', sub = '';
    final body = <Widget>[];
    final btns = <Widget>[];
    final n = game.night ?? <String, dynamic>{};
    switch (game.phase) {
      case 'roles':
        title = '🎭 تم توزيع الأدوار';
        sub = 'كل لاعب يشوف دوره على هاتفه (بالضغط المطوّل). ملي يكونو جاهزين ابدأ الليل.';
        btns.add(_btn('🌙 ابدأ الليل', game.startNight, c: const Color(0xFF3949AB)));
      case 'night':
        title = '🌙 الليل — الجولة ${game.round}';
        sub = hide
            ? 'الليل كيسالي وحدو ملي يكملو الاختيارات.'
            : 'المافيا والطبيب والمحقق كيختارو. الليل كيسالي وحدو ملي يكملو، ولا تقدر تنهيه بيدك.';
        for (final s in room.slots) {
          final x = game.m(s);
          if (!x.alive || x.role == Role.citizen) continue;
          if (hide) {
            body.add(Text('${s.name}: ${x.pick == null ? '… لم يختر' : '✓ اختار'}',
                style: TextStyle(color: x.pick == null ? Colors.white60 : const Color(0xFF69F0AE))));
          } else {
            body.add(Text('${x.role.emoji} ${s.name} (${x.role.ar}) ${_pick(s)}',
                style: TextStyle(color: x.pick == null ? Colors.white60 : x.role.color, fontWeight: FontWeight.w700)));
          }
        }
        btns.add(_btn('⏭ إنهاء الليل الآن', game.endNight, c: const Color(0xFF455A64)));
      case 'morning':
        title = '☀️ الصباح — الجولة ${game.round}';
        final killed = n['killed'] as String?;
        sub = killed != null ? '💀 مات: ${room.nameOf(killed)}' : '✅ لا أحد مات هذه الليلة';
        if (!hide) {
          body.addAll([
            Text('🔪 المافيا استهدفت: ${n['tried'] == null ? 'لا أحد' : room.nameOf(n['tried'] as String?)}'),
            Text('🩺 الطبيب حمى: ${n['protected'] == null ? 'لا أحد' : room.nameOf(n['protected'] as String?)}'),
            Text('🔎 المحقق سأل عن: ${n['probeTarget'] == null ? 'لا أحد' : '${room.nameOf(n['probeTarget'] as String?)} → ${n['probeMafia'] == true ? 'نعم مافيا' : 'لا'}'}'),
          ]);
        }
        if (n['saved'] == true) {
          body.add(const Text('🛡 تم إنقاذ الضحية!', style: TextStyle(color: Color(0xFF69F0AE), fontWeight: FontWeight.w800)));
        }
        btns.add(_btn(game.winner != null ? '🏁 عرض النتيجة' : '🗣 ابدأ النهار والنقاش', game.afterMorning, c: goldDark));
      case 'day':
        title = game.voteOpen ? '🗳 التصويت جارٍ — الجولة ${game.round}' : '🗣 النقاش — الجولة ${game.round}';
        sub = game.voteOpen ? 'اللاعبون يصوتون من هواتفهم. كيسالي وحدو ملي يصوتو الجميع.' : 'ناقشو، ملي تكونو جاهزين افتح التصويت.';
        if (game.voteOpen) {
          if (hide) {
            body.add(Text('صوّت ${game.votedCount} من ${game.aliveCount}'));
          } else {
            final t = game.tally();
            for (final s in room.slots) {
              final x = game.m(s);
              if (!x.alive) continue;
              body.add(Text('${s.name}: ${x.vote == null ? '… لم يصوّت' : '← ${room.nameOf(x.vote)}'}   (${t[s.id] ?? 0} صوت)',
                  style: TextStyle(color: x.vote == null ? Colors.white60 : Colors.white)));
            }
          }
          btns.add(_btn('🔒 إغلاق التصويت الآن', game.endVote, c: const Color(0xFF455A64)));
        } else {
          btns.add(_btn('🗳 افتح التصويت', game.openVote, c: const Color(0xFF00897B)));
        }
      case 'voteResult':
        title = '📊 نتيجة التصويت';
        final r = game.dayRes ?? <String, dynamic>{};
        final o = r['out'] as String?;
        sub = o != null ? '🚪 خرج: ${room.nameOf(o)}' : '🤝 تعادل — لم يخرج أحد';
        final t = (r['tally'] as Map<String, int>?) ?? <String, int>{};
        for (final e in t.entries) {
          body.add(Text('${room.nameOf(e.key)}: ${e.value} صوت'));
        }
        btns.add(_btn(game.winner != null ? '🏁 عرض النتيجة' : '🌙 الليل التالي', game.afterVote, c: const Color(0xFF3949AB)));
      case 'over':
        title = game.winner == 'mafia' ? '🔪 فازت المافيا!' : '🏆 فاز المواطنون!';
        sub = 'انتهت اللعبة بعد ${game.round} جولات.';
        btns.add(_btn('🔁 لعبة جديدة (نفس اللاعبين)', game.redeal, c: const Color(0xFF2E7D32)));
        btns.add(_btn('🏠 رجوع لغرفة الانتظار', room.endGame, c: const Color(0xFF455A64)));
    }
    out.add(goldCard(
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: gold)),
        const SizedBox(height: 6),
        Text(sub, style: const TextStyle(color: Colors.white70, height: 1.5)),
        if (body.isNotEmpty) const SizedBox(height: 10),
        ...body.map((w) => Padding(padding: const EdgeInsets.only(bottom: 4), child: w)),
        ...btns,
      ]),
      color: game.phase == 'night' ? const Color(0xFF1A1F4A) : navy1,
    ));
    out.add(goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('👥 اللاعبون', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
      const SizedBox(height: 8),
      for (final s in room.slots) _playerRow(s),
    ])));
    return out;
  }

  Widget _playerRow(Slot s) {
    final x = game.m(s);
    final secret = hide && x.alive;
    final showRole = !secret;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Text(x.alive ? '❤️' : '💀'),
        const SizedBox(width: 8),
        Expanded(
          child: Text(s.name,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  decoration: x.alive ? null : TextDecoration.lineThrough,
                  color: x.alive ? Colors.white : Colors.white38)),
        ),
        if (showRole)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: x.role.color.withAlpha(50), borderRadius: BorderRadius.circular(12)),
            child: Text('${x.role.emoji} ${x.role.ar}', style: TextStyle(color: x.role.color, fontWeight: FontWeight.w800, fontSize: 13)),
          )
        else
          const Text('🎭 ؟', style: TextStyle(color: Colors.white38)),
        const SizedBox(width: 8),
        Text(s.online ? '🟢' : '🔴', style: const TextStyle(fontSize: 11)),
      ]),
    );
  }
}

// ============================================================ draw console

class _DrawConsole {
  _DrawConsole({required this.room, required this.game});
  final Room room;
  final DrawGame game;

  bool get hide => room.hostPlays && (game.phase == 'choose' || game.phase == 'draw');

  Widget _btn(String t, VoidCallback f, {Color? c}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton(style: goldButton(bg: c), onPressed: f, child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
      );

  List<Widget> build(BuildContext ctx) {
    var title = '', sub = '';
    final body = <Widget>[];
    final btns = <Widget>[];
    final ranked = [...room.slots]..sort((a, b) => (game.pts[b.id] ?? 0).compareTo(game.pts[a.id] ?? 0));
    switch (game.phase) {
      case 'ready':
        title = '🎨 ارسم وخمّن';
        sub = '${game.totalTurns} أدوار — كل لاعب يرسم ${room.drawCycles} مرة. الدور الأول على ${game.drawerName}.';
        btns.add(_btn('▶ ابدأ الجولة الأولى', game.begin));
      case 'choose':
        title = '✏️ الدور ${game.turn + 1} من ${game.totalTurns}';
        sub = '${game.drawerName} يختار كلمة (${game.left} ث)';
        if (!hide) body.add(Text('الاختيارات: ${game.choices.join('، ')}'));
        btns.add(_btn('⏭ تخطي (اختيار تلقائي)', game.endTurnNow, c: const Color(0xFF455A64)));
      case 'draw':
        title = '🎨 ${game.drawerName} يرسم — ${game.left} ث';
        sub = hide ? 'الكلمة مخفية عنك لأنك تشارك كلاعب.' : 'الكلمة: ${game.word}';
        body.add(Text('خمّنوا: ${game.guessed.length} من ${game.slots.length - 1}'));
        btns.add(_btn('⏭ إنهاء الدور الآن', game.endTurnNow, c: const Color(0xFF455A64)));
      case 'reveal':
        title = '✅ انتهى الدور';
        sub = 'الكلمة: ${game.word}';
        for (final e in game.guessed.entries) {
          body.add(Text('${room.nameOf(e.key)}: +${e.value}'));
        }
        if (game.guessed.isEmpty) body.add(const Text('لم يخمّن أحد.', style: TextStyle(color: Colors.white60)));
        btns.add(_btn('التالي ▶', game.nextTurn, c: goldDark));
      case 'over':
        title = '🏁 انتهت اللعبة';
        sub = 'الفائز: ${room.nameOf(ranked.first.id)} بـ ${game.pts[ranked.first.id] ?? 0} نقطة';
        btns.add(_btn('🔁 لعبة جديدة (نفس اللاعبين)', game.redeal, c: const Color(0xFF2E7D32)));
        btns.add(_btn('🏠 رجوع لغرفة الانتظار', room.endGame, c: const Color(0xFF455A64)));
    }
    return [
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: gold)),
        const SizedBox(height: 6),
        Text(sub, style: const TextStyle(color: Colors.white70, height: 1.5)),
        if (body.isNotEmpty) const SizedBox(height: 10),
        ...body.map((w) => Padding(padding: const EdgeInsets.only(bottom: 4), child: w)),
        ...btns,
      ])),
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('🏅 النقاط', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        for (final s in ranked)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Text(s.id == game.drawerId && game.phase != 'over' ? '🎨' : (s.online ? '🟢' : '🔴')),
              const SizedBox(width: 8),
              Expanded(child: Text(s.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Text('${game.pts[s.id] ?? 0}', style: const TextStyle(fontWeight: FontWeight.w900, color: gold, fontSize: 16)),
            ]),
          ),
      ])),
    ];
  }
}

// ============================================================ uno console

class _UnoConsole {
  _UnoConsole({required this.room, required this.game});
  final Room room;
  final UnoGame game;

  static const _cn = ['الأحمر', 'الأصفر', 'الأخضر', 'الأزرق'];

  Widget _btn(String t, VoidCallback f, {Color? c}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton(style: goldButton(bg: c), onPressed: f, child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
      );

  List<Widget> build(BuildContext ctx) {
    var title = '', sub = '';
    final btns = <Widget>[];
    switch (game.phase) {
      case 'ready':
        title = '🃏 ∩NO';
        sub = '${room.slots.length} لاعبين — 7 أوراق لكل لاعب. الدور الأول على ${game.curName}.';
        btns.add(_btn('▶ ابدأ اللعبة', game.begin));
      case 'play':
        title = '🃏 الدور على ${game.curName}';
        sub = 'الورقة: ${unoCardName(game.discard.last)} — اللون: ${_cn[game.color]}\nآخر حدث: ${game.lastText}';
        btns.add(_btn('⏭ تخطي دور اللاعب (يسحب ورقة)', game.skipTurn, c: const Color(0xFF455A64)));
        btns.add(_btn('🏁 إنهاء اللعبة الآن', game.endNow, c: const Color(0xFF6D4C41)));
      case 'over':
        title = '🏁 انتهت اللعبة';
        sub = 'الفائز: ${room.nameOf(game.finished.first)}';
        btns.add(_btn('🔁 لعبة جديدة (نفس اللاعبين)', game.redeal, c: const Color(0xFF2E7D32)));
        btns.add(_btn('🏠 رجوع لغرفة الانتظار', room.endGame, c: const Color(0xFF455A64)));
    }
    return [
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: gold)),
        const SizedBox(height: 6),
        Text(sub, style: const TextStyle(color: Colors.white70, height: 1.6)),
        ...btns,
      ])),
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('👥 اللاعبون', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        for (final id in game.order)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Text(game.finished.contains(id) ? '🏅' : (game.phase == 'play' && game.curId == id ? '👉' : '🃏')),
              const SizedBox(width: 8),
              Expanded(child: Text(room.nameOf(id), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Text(game.finished.contains(id)
                  ? 'المركز ${game.finished.indexOf(id) + 1}'
                  : '${game.hands[id]?.length ?? 0} ورقة',
                  style: const TextStyle(color: gold, fontWeight: FontWeight.w900)),
            ]),
          ),
      ])),
    ];
  }
}

// ============================================================ ludo console

class _LudoConsole {
  _LudoConsole({required this.room, required this.game});
  final Room room;
  final LudoGame game;

  static const _cn = ['🔴', '🟢', '🟡', '🔵'];

  Widget _btn(String t, VoidCallback f, {Color? c}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: FilledButton(style: goldButton(bg: c), onPressed: f, child: Text(t, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900))),
      );

  List<Widget> build(BuildContext ctx) {
    var title = '', sub = '';
    final btns = <Widget>[];
    switch (game.phase) {
      case 'ready':
        title = '🎲 لودو';
        sub = '${room.slots.length} لاعبين — كل لاعب 4 قطع. تحتاج 6 لإخراج القطعة. الدور الأول على ${game.curName}.';
        btns.add(_btn('▶ ابدأ اللعبة', game.begin));
      case 'play':
        title = '🎲 الدور على ${game.curName}';
        sub = game.rolled == null ? 'ينتظر رمي النرد' : 'رمى ${game.rolled}\nآخر حدث: ${game.lastText}';
        btns.add(_btn('⏭ تخطي دور اللاعب', game.skipTurn, c: const Color(0xFF455A64)));
        btns.add(_btn('🏁 إنهاء اللعبة الآن', game.endNow, c: const Color(0xFF6D4C41)));
      case 'over':
        title = '🏁 انتهت اللعبة';
        sub = 'الفائز: ${room.nameOf(game.finished.first)}';
        btns.add(_btn('🔁 لعبة جديدة (نفس اللاعبين)', game.redeal, c: const Color(0xFF2E7D32)));
        btns.add(_btn('🏠 رجوع لغرفة الانتظار', room.endGame, c: const Color(0xFF455A64)));
    }
    return [
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: gold)),
        const SizedBox(height: 6),
        Text(sub, style: const TextStyle(color: Colors.white70, height: 1.6)),
        ...btns,
      ])),
      goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('👥 اللاعبون', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        const SizedBox(height: 8),
        for (final id in game.order)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Text(_cn[game.color[id] ?? 0]),
              const SizedBox(width: 8),
              Expanded(child: Text(room.nameOf(id), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Text(
                  game.finished.contains(id)
                      ? 'المركز ${game.finished.indexOf(id) + 1}'
                      : '🏠 ${(game.pos[id] ?? const <int>[]).where((r) => r == 56).length}/4',
                  style: const TextStyle(color: gold, fontWeight: FontWeight.w900)),
            ]),
          ),
      ])),
    ];
  }
}

// ============================================================ scores

class _ScoreTab extends StatelessWidget {
  const _ScoreTab({required this.room});
  final Room room;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: room,
      builder: (ctx, _) {
        final ranked = [...room.slots]..sort((a, b) {
            final c = b.wins.compareTo(a.wins);
            return c != 0 ? c : b.points.compareTo(a.points);
          });
        final g = room.game;
        final showLog = g is MafiaGame && !(room.hostPlays && !g.isOver);
        return ListView(padding: const EdgeInsets.all(12), children: [
          goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('🏅 ترتيب اللاعبين', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 8),
            const Row(children: [
              Expanded(child: Text('اللاعب', style: TextStyle(color: Colors.white54))),
              SizedBox(width: 62, child: Text('انتصارات', style: TextStyle(color: Colors.white54, fontSize: 12))),
              SizedBox(width: 50, child: Text('ألعاب', style: TextStyle(color: Colors.white54, fontSize: 12))),
            ]),
            for (final s in ranked)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(child: Text(s.name.isEmpty ? '—' : s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  SizedBox(width: 62, child: Text('${s.wins}', style: const TextStyle(fontWeight: FontWeight.w900, color: gold))),
                  SizedBox(width: 50, child: Text('${s.games}')),
                ]),
              ),
          ])),
          if (g is MafiaGame)
            goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('📜 سجل اللعبة الحالية', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 8),
              if (!showLog) const Text('السجل يظهر بعد نهاية اللعبة (لأنك تشارك كلاعب).', style: TextStyle(color: Colors.white54)),
              if (showLog)
                for (final l in g.log)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(l,
                        style: TextStyle(
                            height: 1.45,
                            fontWeight: l.startsWith('—') ? FontWeight.w900 : FontWeight.w500,
                            color: l.startsWith('—') ? gold : Colors.white)),
                  ),
            ])),
          if (room.history.isNotEmpty)
            goldCard(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('🗂 الألعاب السابقة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              for (var i = room.history.length - 1; i >= 0; i--)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text('${room.history[i]['game']} — ${room.history[i]['title']}'),
                  subtitle: Text(room.history[i]['game'] == '∩NO'
                      ? '${room.history[i]['rounds']} حركة'
                      : '${room.history[i]['rounds']} جولات'),
                  children: [
                    for (final l in (room.history[i]['log'] as List<String>))
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(l, style: const TextStyle(fontSize: 13))),
                      ),
                  ],
                ),
            ])),
        ]);
      },
    );
  }
}
