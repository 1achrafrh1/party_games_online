import 'dart:async';
import 'dart:math';

import 'room.dart';

/// Absolute index (0..51) of each colour's first square on the shared loop.
const List<int> kLudoStart = [0, 13, 26, 39];

/// Start squares + star squares: tokens standing there cannot be captured.
const Set<int> kLudoSafe = {0, 13, 26, 39, 8, 21, 34, 47};

/// Token position r: -1 = in the yard, 0..50 = shared loop (relative to own start),
/// 51..55 = own home column, 56 = home.
class LudoGame extends Game {
  LudoGame(this.room);
  final Room room;
  final _rnd = Random.secure();

  List<String> order = [];
  final Map<String, int> color = {};
  final Map<String, List<int>> pos = {};
  int curIdx = 0, sixes = 0, seq = 0, lastRoll = 0;
  int? rolled;
  List<int> legal = [];
  String phase = 'ready'; // ready play over
  final List<String> finished = [];
  String lastText = '', lastBy = '';
  bool _wait = false, _dead = false;
  Timer? _timer;
  List<Map<String, dynamic>> results = [];

  @override
  String get id => 'ludo';
  @override
  String get title => 'لودو';
  @override
  bool get isOver => phase == 'over';

  List<Slot> get slots => room.slots;
  String get curId => order[curIdx];
  String get curName => room.nameOf(curId);
  int get active => order.length - finished.length;

  @override
  void dispose() {
    _dead = true;
    _timer?.cancel();
  }

  void _log(String t, [String by = '']) {
    lastText = t;
    lastBy = by;
    seq++;
  }

  void _later(int ms, void Function() f) {
    _wait = true;
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: ms), () {
      _wait = false;
      if (!_dead) f();
    });
  }

  // ------------------------------------------------------------------ setup

  @override
  String? start() {
    final n = slots.length;
    if (n < 2 || n > 4) return 'لودو تدعم من 2 إلى 4 لاعبين';
    const seats = {
      2: [0, 2],
      3: [0, 1, 2],
      4: [0, 1, 2, 3],
    };
    _timer?.cancel();
    _wait = false;
    order = [for (final s in slots) s.id]..shuffle(_rnd);
    color.clear();
    pos.clear();
    for (var i = 0; i < n; i++) {
      color[order[i]] = seats[n]![i];
      pos[order[i]] = [-1, -1, -1, -1];
    }
    finished.clear();
    results = [];
    curIdx = 0;
    sixes = 0;
    seq = 0;
    lastRoll = 0;
    rolled = null;
    legal = [];
    lastText = '';
    lastBy = '';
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

  // ------------------------------------------------------------------ rules

  int _next(int from) {
    var i = from;
    for (var k = 0; k < order.length; k++) {
      i = (i + 1) % order.length;
      if (!finished.contains(order[i])) return i;
    }
    return from;
  }

  List<int> _legalMoves(String pid, int v) {
    final p = pos[pid]!;
    final out = <int>[];
    var yardAdded = false;
    for (var t = 0; t < 4; t++) {
      final r = p[t];
      if (r == -1) {
        if (v == 6 && !yardAdded) {
          out.add(t);
          yardAdded = true; // yard tokens are interchangeable
        }
      } else if (r < 56 && r + v <= 56) {
        out.add(t);
      }
    }
    return out;
  }

  @override
  void action(Slot s, Map<String, dynamic> m) {
    switch (m['a']) {
      case 'roll':
        _rollAct(s.id);
      case 'move':
        final t = ((m['tok'] as num?) ?? -1).toInt();
        if (s.id == curId && !_wait) _move(s.id, t);
    }
  }

  void _rollAct(String pid) {
    if (phase != 'play' || pid != curId || rolled != null || _wait) return;
    final v = _rnd.nextInt(6) + 1;
    rolled = v;
    lastRoll = v;
    sixes = v == 6 ? sixes + 1 : 0;
    final name = room.nameOf(pid);
    if (sixes >= 3) {
      legal = [];
      _log('$name رمى 6 ثلاث مرات متتالية ويخسر دوره', pid);
      _later(1500, _passTurn);
    } else {
      legal = _legalMoves(pid, v);
      if (legal.isEmpty) {
        _log('$name رمى $v ولا توجد حركة', pid);
        _later(1400, _passTurn);
      } else if (legal.length == 1) {
        _log('$name رمى $v', pid);
        final t = legal.first;
        _later(900, () => _move(pid, t));
      } else {
        _log('$name رمى $v — اختر قطعة', pid);
      }
    }
    room.push();
  }

  void _passTurn() {
    if (phase != 'play') return;
    rolled = null;
    legal = [];
    sixes = 0;
    curIdx = _next(curIdx);
    room.push();
  }

  void _move(String pid, int t) {
    if (phase != 'play' || pid != curId || rolled == null || !legal.contains(t)) return;
    final v = rolled!;
    final p = pos[pid]!;
    final c = color[pid]!;
    final from = p[t];
    final to = from == -1 ? 0 : from + v;
    p[t] = to;
    var bonus = v == 6;
    var captured = 0;
    if (to <= 50) {
      final abs = (kLudoStart[c] + to) % 52;
      if (!kLudoSafe.contains(abs)) {
        for (final o in order) {
          if (o == pid) continue;
          final q = pos[o]!;
          for (var k = 0; k < 4; k++) {
            if (q[k] >= 0 && q[k] <= 50 && (kLudoStart[color[o]!] + q[k]) % 52 == abs) {
              q[k] = -1;
              captured++;
            }
          }
        }
      }
    }
    if (captured > 0) bonus = true;
    final name = room.nameOf(pid);
    var text = '$name حرّك قطعة';
    if (from == -1) text = '$name أخرج قطعة من القاعدة';
    if (captured > 0) text = '$name أكل $captured ${captured == 1 ? 'قطعة' : 'قطع'}! 💥';
    if (to == 56) {
      bonus = true;
      text = '$name أوصل قطعة إلى البيت 🏠';
    }
    rolled = null;
    legal = [];
    if (p.every((x) => x == 56)) {
      finished.add(pid);
      bonus = false;
      text = '$name أنهى كل قطعه 🎉 (المركز ${finished.length})';
    }
    _log(text, pid);
    if (active <= 1) {
      _end();
    } else if (!bonus || finished.contains(pid)) {
      sixes = 0;
      curIdx = _next(curIdx);
    }
    room.push();
  }

  // ------------------------------------------------------------------ host controls

  void skipTurn() {
    if (phase != 'play') return;
    _timer?.cancel();
    _wait = false;
    _log('${room.nameOf(curId)} تخطّاه المسير', curId);
    _passTurn();
  }

  void endNow() {
    if (phase != 'play') return;
    _end();
    room.push();
  }

  int _progress(String pid) {
    var sum = 0;
    for (final r in pos[pid]!) {
      sum += r + 1;
    }
    return sum;
  }

  void _end() {
    if (phase == 'over') return;
    _timer?.cancel();
    _wait = false;
    final rest = [
      for (final id in order)
        if (!finished.contains(id)) id
    ]..sort((a, b) => _progress(b).compareTo(_progress(a)));
    finished.addAll(rest);
    phase = 'over';
    rolled = null;
    legal = [];
    final n = order.length;
    results = [];
    for (var i = 0; i < finished.length; i++) {
      final s = room.slotById(finished[i])!;
      final pts = (n - 1 - i) * 10;
      results.add({'id': s.id, 'place': i + 1, 'pts': pts});
      room.recordResult(s, win: i == 0, points: pts);
    }
    room.history.add({
      'game': 'لودو',
      'title': 'الفائز: ${room.nameOf(finished.first)}',
      'rounds': seq,
      'log': [
        for (final r in results) '${r['place']}. ${room.nameOf(r['id'] as String)} — ${r['pts']} نقطة',
      ],
    });
  }

  // ------------------------------------------------------------------ view

  @override
  Map<String, dynamic> view(Slot s) {
    final myTurn = phase == 'play' && curId == s.id;
    final g = <String, dynamic>{
      'phase': phase,
      'order': order,
      'colors': color,
      'pos': pos,
      'cur': curId,
      'rolled': rolled,
      'lastRoll': lastRoll,
      'last': lastText,
      'lastBy': lastBy,
      'seq': seq,
      'finished': finished,
      'myTurn': myTurn,
      'canRoll': myTurn && rolled == null && !_wait,
      'legal': myTurn && rolled != null && !_wait ? legal : <int>[],
    };
    if (phase == 'over') g['results'] = results;
    return g;
  }
}
