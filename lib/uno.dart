import 'dart:math';

import 'room.dart';

/// Card ids 0..107.
/// 0..99: colour*25 + k  (k=0: zero, 1..18: 1..9 twice, 19-20 skip, 21-22 reverse, 23-24 draw two)
/// 100..103: wild, 104..107: wild draw four.
int unoColor(int id) => id >= 100 ? 4 : id ~/ 25;

/// 0-9 numbers, 10 skip, 11 reverse, 12 draw two, 13 wild, 14 wild draw four.
int unoType(int id) {
  if (id >= 104) return 14;
  if (id >= 100) return 13;
  final k = id % 25;
  if (k == 0) return 0;
  if (k <= 18) return (k + 1) ~/ 2;
  if (k <= 20) return 10;
  if (k <= 22) return 11;
  return 12;
}

const _colorNames = ['أحمر', 'أصفر', 'أخضر', 'أزرق'];

String unoCardName(int id) {
  final t = unoType(id);
  if (t <= 9) return '${_colorNames[unoColor(id)]} $t';
  switch (t) {
    case 10:
      return 'تخطي ${_colorNames[unoColor(id)]}';
    case 11:
      return 'عكس ${_colorNames[unoColor(id)]}';
    case 12:
      return '+2 ${_colorNames[unoColor(id)]}';
    case 13:
      return 'تغيير اللون';
    default:
      return '+4 وتغيير اللون';
  }
}

class UnoGame extends Game {
  UnoGame(this.room);
  final Room room;
  final _rnd = Random.secure();

  List<String> order = [];
  final Map<String, List<int>> hands = {};
  List<int> draw = [];
  List<int> discard = [];
  int dir = 1, curIdx = 0, color = 0, seq = 0, plays = 0;
  String phase = 'ready'; // ready play over
  final List<String> finished = [];
  final Set<String> called = {};
  String? vulnerable;
  Map<String, dynamic>? pending;
  int? drawnCard;
  bool needColor = false;
  String lastText = '', lastBy = '';
  List<Map<String, dynamic>> results = [];

  @override
  String get id => 'uno';
  @override
  String get title => '∩NO';
  @override
  bool get isOver => phase == 'over';

  List<Slot> get slots => room.slots;
  String get curId => order[curIdx];
  String get curName => room.nameOf(curId);
  int get active => order.length - finished.length;

  @override
  void dispose() {}

  void _log(String text, [String by = '']) {
    lastText = text;
    lastBy = by;
    seq++;
  }

  void _err(String pid, String msg) {
    final s = room.slotById(pid);
    if (s != null) room.err(s, msg);
  }

  // ------------------------------------------------------------------ setup

  @override
  String? start() {
    if (slots.length < 2) return 'يلزم لاعبين على الأقل';
    order = [for (final s in slots) s.id]..shuffle(_rnd);
    hands.clear();
    finished.clear();
    called.clear();
    results = [];
    vulnerable = null;
    pending = null;
    drawnCard = null;
    needColor = false;
    plays = 0;
    seq = 0;
    draw = List<int>.generate(108, (i) => i)..shuffle(_rnd);
    discard = [];
    for (final id in order) {
      hands[id] = [for (var k = 0; k < 7; k++) draw.removeLast()];
    }
    var first = draw.removeLast();
    while (unoType(first) == 14) {
      draw.add(first);
      draw.shuffle(_rnd);
      first = draw.removeLast();
    }
    discard.add(first);
    dir = 1;
    curIdx = 0;
    color = unoColor(first);
    final t = unoType(first);
    lastText = 'الورقة الأولى: ${unoCardName(first)}';
    lastBy = '';
    if (t == 13) {
      color = 0;
      needColor = true;
    } else if (t == 10) {
      curIdx = _adv(0, 1);
    } else if (t == 11) {
      dir = -1;
      curIdx = order.length - 1;
    } else if (t == 12) {
      _drawN(order[0], 2);
      curIdx = _adv(0, 1);
    }
    phase = 'ready';
    return null;
  }

  void redeal() {
    if (phase != 'over') return;
    start();
    room.push();
  }

  void begin() {
    if (phase != 'ready') return;
    phase = 'play';
    _log('بدأت اللعبة! الدور على $curName');
    room.push();
  }

  // ------------------------------------------------------------------ helpers

  int _adv(int from, int steps) {
    final len = order.length;
    var i = from, n = 0, guard = 0;
    while (n < steps && guard < len * (steps + 1)) {
      i = (i + dir + len) % len;
      guard++;
      if (!finished.contains(order[i])) n++;
    }
    return i;
  }

  int? _take() {
    if (draw.isEmpty && discard.length > 1) {
      final top = discard.removeLast();
      draw = List<int>.from(discard)..shuffle(_rnd);
      discard = [top];
    }
    return draw.isEmpty ? null : draw.removeLast();
  }

  void _drawN(String pid, int n) {
    for (var k = 0; k < n; k++) {
      final c = _take();
      if (c == null) break;
      hands[pid]!.add(c);
    }
    called.remove(pid);
  }

  bool _hasColor(String pid, int col, {int? except}) {
    for (final c in hands[pid]!) {
      if (c != except && unoColor(c) == col) return true;
    }
    return false;
  }

  bool _legal(String pid, int card) {
    final t = unoType(card), c = unoColor(card);
    if (t == 13) return true;
    if (t == 14) return !_hasColor(pid, color, except: card);
    if (c == color) return true;
    final tt = unoType(discard.last);
    return tt < 13 && t == tt;
  }

  List<int> _legalCards(String pid) => [
        for (final c in hands[pid]!)
          if (_legal(pid, c)) c
      ];

  // ------------------------------------------------------------------ actions

  @override
  void action(Slot s, Map<String, dynamic> m) {
    if (phase != 'play') return;
    switch (m['a']) {
      case 'play':
        _play(s.id, ((m['card'] as num?) ?? -1).toInt(), ((m['color'] as num?) ?? -1).toInt());
      case 'draw':
        _drawAct(s.id);
      case 'pass':
        _passAct(s.id);
      case 'uno':
        _unoAct(s.id);
      case 'catch':
        _catchAct(s.id);
      case 'color':
        _colorAct(s.id, ((m['c'] as num?) ?? -1).toInt());
      case 'challenge':
        _resolve(s.id, true);
      case 'accept':
        _resolve(s.id, false);
    }
  }

  void _play(String pid, int card, int chosen) {
    if (pid != curId || pending != null || needColor) return;
    final hand = hands[pid]!;
    if (!hand.contains(card)) return;
    if (drawnCard != null && card != drawnCard) return _err(pid, 'يمكنك فقط لعب الورقة التي سحبتها أو التمرير');
    final t = unoType(card);
    if (t >= 13 && (chosen < 0 || chosen > 3)) return _err(pid, 'اختر لونًا');
    if (t != 14 && !_legal(pid, card)) return _err(pid, 'لا يمكنك لعب هذه الورقة');
    vulnerable = null;
    final prevColor = color;
    hand.remove(card);
    final bluff = t == 14 && hand.any((c) => unoColor(c) == prevColor);
    discard.add(card);
    color = t >= 13 ? chosen : unoColor(card);
    drawnCard = null;
    plays++;
    final name = room.nameOf(pid);
    var done = false;
    if (hand.isEmpty) {
      done = true;
      finished.add(pid);
      called.remove(pid);
    } else if (hand.length == 1) {
      if (!called.contains(pid)) vulnerable = pid;
    } else {
      called.remove(pid);
    }
    _log('$name لعب ${unoCardName(card)}${t >= 13 ? ' ← ${_colorNames[chosen]}' : ''}', pid);
    switch (t) {
      case 10:
        curIdx = _adv(curIdx, 2);
      case 11:
        if (active == 2) {
          curIdx = _adv(curIdx, 2);
        } else {
          dir = -dir;
          curIdx = _adv(curIdx, 1);
        }
      case 12:
        _drawN(order[_adv(curIdx, 1)], 2);
        curIdx = _adv(curIdx, 2);
      case 13:
        curIdx = _adv(curIdx, 1);
      case 14:
        final vIdx = _adv(curIdx, 1);
        if (done || active <= 1) {
          _drawN(order[vIdx], 4);
          curIdx = _adv(curIdx, 2);
        } else {
          pending = {'victim': order[vIdx], 'by': pid, 'bluff': bluff};
          curIdx = vIdx;
        }
      default:
        curIdx = _adv(curIdx, 1);
    }
    if (done) {
      _log('$name أنهى أوراقه 🎉 (المركز ${finished.length})', pid);
    }
    if (active <= 1) _end();
    room.push();
  }

  void _drawAct(String pid) {
    if (pid != curId || pending != null || needColor || drawnCard != null) return;
    vulnerable = null;
    plays++;
    final c = _take();
    final name = room.nameOf(pid);
    if (c == null) {
      _log('$name لم يجد ورقة للسحب', pid);
      curIdx = _adv(curIdx, 1);
    } else {
      hands[pid]!.add(c);
      called.remove(pid);
      if (_legal(pid, c)) {
        drawnCard = c;
        _log('$name سحب ورقة', pid);
      } else {
        _log('$name سحب ورقة وتخطى', pid);
        curIdx = _adv(curIdx, 1);
      }
    }
    room.push();
  }

  void _passAct(String pid) {
    if (pid != curId || drawnCard == null || pending != null) return;
    drawnCard = null;
    _log('${room.nameOf(pid)} احتفظ بالورقة وتخطى', pid);
    curIdx = _adv(curIdx, 1);
    room.push();
  }

  void _unoAct(String pid) {
    final hand = hands[pid]!;
    if (vulnerable == pid) {
      vulnerable = null;
      called.add(pid);
      _log('${room.nameOf(pid)} قال ∩NO!', pid);
      room.push();
    } else if (hand.length == 2 && pid == curId && pending == null) {
      called.add(pid);
      room.push();
    } else {
      _err(pid, 'لا يمكنك قول ∩NO الآن');
    }
  }

  void _catchAct(String pid) {
    final v = vulnerable;
    if (v == null || v == pid) return _err(pid, 'لا يوجد من تمسكه الآن');
    vulnerable = null;
    _drawN(v, 2);
    _log('${room.nameOf(pid)} أمسك ${room.nameOf(v)} ونسي ∩NO! (+2)', pid);
    room.push();
  }

  void _colorAct(String pid, int c) {
    if (!needColor || pid != curId || c < 0 || c > 3) return;
    color = c;
    needColor = false;
    _log('${room.nameOf(pid)} اختار اللون ${_colorNames[c]}', pid);
    room.push();
  }

  void _resolve(String pid, bool challenge) {
    final p = pending;
    if (p == null || p['victim'] != pid) return;
    final by = p['by'] as String;
    final name = room.nameOf(pid);
    pending = null;
    if (challenge) {
      if (p['bluff'] == true) {
        _drawN(by, 4);
        _log('تحدي ناجح! ${room.nameOf(by)} كان يخدع ويسحب 4', pid);
      } else {
        _drawN(pid, 6);
        _log('تحدي فاشل! $name يسحب 6', pid);
        curIdx = _adv(curIdx, 1);
      }
    } else {
      _drawN(pid, 4);
      _log('$name قبل وسحب 4', pid);
      curIdx = _adv(curIdx, 1);
    }
    room.push();
  }

  // ------------------------------------------------------------------ host controls

  /// Current player is stuck (offline...): they draw one card and lose the turn.
  void skipTurn() {
    if (phase != 'play') return;
    final pid = curId;
    if (pending != null) {
      _resolve(pid, false);
      return;
    }
    if (needColor) {
      _colorAct(pid, _rnd.nextInt(4));
      return;
    }
    vulnerable = null;
    drawnCard = null;
    _drawN(pid, 1);
    _log('${room.nameOf(pid)} تخطّاه المسير (+1)', pid);
    curIdx = _adv(curIdx, 1);
    room.push();
  }

  void endNow() {
    if (phase != 'play') return;
    _end();
    room.push();
  }

  void _end() {
    if (phase == 'over') return;
    final rest = [
      for (final id in order)
        if (!finished.contains(id)) id
    ]..sort((a, b) => hands[a]!.length.compareTo(hands[b]!.length));
    finished.addAll(rest);
    phase = 'over';
    pending = null;
    needColor = false;
    vulnerable = null;
    drawnCard = null;
    final n = order.length;
    results = [];
    for (var i = 0; i < finished.length; i++) {
      final s = room.slotById(finished[i])!;
      final pts = (n - 1 - i) * 10;
      results.add({'id': s.id, 'place': i + 1, 'pts': pts});
      room.recordResult(s, win: i == 0, points: pts);
    }
    room.history.add({
      'game': '∩NO',
      'title': 'الفائز: ${room.nameOf(finished.first)}',
      'rounds': plays,
      'log': [
        for (final r in results) '${r['place']}. ${room.nameOf(r['id'] as String)} — ${r['pts']} نقطة',
      ],
    });
  }

  // ------------------------------------------------------------------ view

  @override
  Map<String, dynamic> view(Slot s) {
    final me = s.id;
    final myTurn = phase == 'play' && curId == me;
    final g = <String, dynamic>{
      'phase': phase,
      'order': order,
      'cur': curId,
      'dir': dir,
      'top': discard.isEmpty ? null : discard.last,
      'color': color,
      'drawLen': draw.length,
      'counts': {for (final id in order) id: hands[id]!.length},
      'finished': finished,
      'vuln': vulnerable,
      'hand': hands[me],
      'called': called.contains(me),
      'last': lastText,
      'lastBy': lastBy,
      'seq': seq,
      'myTurn': myTurn,
      'needColor': needColor && myTurn,
      'pending': pending == null ? null : {'victim': pending!['victim'], 'by': pending!['by']},
    };
    if (myTurn && pending == null && !needColor) {
      final hand = hands[me]!;
      if (drawnCard != null) {
        g['playable'] = [drawnCard];
        g['canPass'] = true;
        g['canDraw'] = false;
      } else {
        g['playable'] = [
          for (final c in hand)
            if (unoType(c) == 14 || _legal(me, c)) c
        ];
        g['canPass'] = false;
        g['canDraw'] = true;
      }
    }
    if (phase == 'over') g['results'] = results;
    return g;
  }
}
