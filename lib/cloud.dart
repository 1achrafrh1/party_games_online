import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

import 'models.dart';
import 'room.dart';

// Public client identifiers from google-services.json (access is enforced by database.rules.json).
const _options = FirebaseOptions(
  apiKey: 'AIzaSyB84nHIpazBxdpSj3bf7uIDtM6dgRz8Vy0',
  appId: '1:361871802158:android:b8c0eac34bc7d6f39ec4bf',
  messagingSenderId: '361871802158',
  projectId: 'myapp1-21dbe',
  databaseURL: 'https://myapp1-21dbe-default-rtdb.firebaseio.com',
);

const _wait = Duration(seconds: 15);

Future<User> signIn() async {
  if (Firebase.apps.isEmpty) await Firebase.initializeApp(options: _options);
  final auth = FirebaseAuth.instance;
  return auth.currentUser ?? (await auth.signInAnonymously().timeout(_wait)).user!;
}

DatabaseReference roomRef(String code) => FirebaseDatabase.instance.ref('rooms/$code');

/// Completes once the database socket is up, so offline users get an error instead of hanging.
Future<void> waitOnline() =>
    FirebaseDatabase.instance.ref('.info/connected').onValue.firstWhere((e) => e.snapshot.value == true).timeout(_wait);

String cloudError(Object e) {
  final s = e.toString();
  if (e is TimeoutException || s.contains('network')) return 'لا يوجد اتصال بالإنترنت، تأكد من الشبكة وأعد المحاولة';
  if (s.contains('operation-not-allowed') || s.contains('admin-restricted')) {
    return 'يجب تفعيل الدخول المجهول (Anonymous) في Firebase Authentication';
  }
  if (s.contains('permission')) return 'رفض Firebase الطلب: تأكد من نشر قواعد database.rules.json';
  return 'تعذر الاتصال: $s';
}

/// A remote player as seen by the host.
class CloudConn extends Conn {
  CloudConn(this.base, this._uid, this.onKick);
  final DatabaseReference base;
  final String _uid;
  final void Function(String uid) onKick;
  String? _state;

  @override
  String get uid => _uid;

  @override
  void send(Map<String, dynamic> m) {
    final json = jsonEncode(m);
    final out = base.child('out/$_uid');
    if (m['t'] == 'state') {
      if (json == _state) return;
      _state = json;
      out.child('state').set(json).ignore();
    } else {
      out.child('ev').push().set(json).ignore();
    }
  }

  @override
  void reset() => _state = null;

  @override
  void close() {}

  @override
  void kick(String msg) {
    send({'t': 'err', 'msg': msg, 'fatal': true});
    base.child('allowed/$_uid').remove().ignore();
    onKick(_uid);
  }
}

/// Publishes a host Room to Firebase and feeds remote players into it.
class CloudHost extends ChangeNotifier {
  CloudHost(this.room);
  final Room room;
  String? code;
  String? error;
  bool connected = false;
  bool _busy = false, _dead = false;
  DatabaseReference? _ref;
  final _subs = <StreamSubscription<dynamic>>[];
  final _conns = <String, CloudConn>{};
  final _inbox = <String, StreamSubscription<dynamic>>{};
  final _rejected = <String>{};

  void _notify() {
    if (!_dead) notifyListeners();
  }

  Future<void> start() async {
    if (_busy || code != null) return;
    _busy = true;
    error = null;
    _notify();
    try {
      final user = await signIn();
      await waitOnline();
      final rnd = Random.secure();
      for (var attempt = 0; code == null; attempt++) {
        final c = randStr(rnd, 6);
        try {
          await roomRef(c).child('meta').set({'host': user.uid, 'online': true, 'at': ServerValue.timestamp}).timeout(_wait);
          code = c;
        } catch (_) {
          if (attempt >= 2) rethrow; // code collision or missing rules
        }
      }
      if (_dead) {
        roomRef(code!).remove().ignore();
        return;
      }
      room.hostUid = user.uid;
      _ref = roomRef(code!);
      _listen();
      room.push();
    } catch (e) {
      error = cloudError(e);
    }
    _busy = false;
    _notify();
  }

  void _listen() {
    final ref = _ref!;
    _subs.add(FirebaseDatabase.instance.ref('.info/connected').onValue.listen((e) async {
      connected = e.snapshot.value == true;
      _notify();
      if (!connected) return;
      try {
        final online = ref.child('meta/online');
        await online.onDisconnect().set(false);
        await online.set(true);
      } catch (_) {}
    }));
    _subs.add(ref.child('members').onValue.listen((e) {
      final v = e.snapshot.value;
      final online = <String>{};
      final present = <String>{};
      if (v is Map) {
        for (final m in v.entries) {
          present.add('${m.key}');
          final d = m.value;
          if (d is Map && d['online'] == true) online.add('${m.key}');
        }
      }
      _rejected.removeWhere((u) => !online.contains(u));
      for (final uid in _conns.keys.toList()) {
        if (!online.contains(uid)) {
          final c = _conns[uid]!;
          _forget(uid);
          room.drop(c);
          if (!present.contains(uid)) ref.child('inbox/$uid').remove().ignore();
        }
      }
      for (final uid in online) {
        if (!_conns.containsKey(uid) && !_rejected.contains(uid)) _attach(uid);
      }
    }, onError: (Object e) {
      error = cloudError(e);
      _notify();
    }));
  }

  void _attach(String uid) {
    final ref = _ref!;
    final conn = CloudConn(ref, uid, (u) {
      _forget(u);
      _rejected.add(u);
    });
    ref.child('out/$uid').remove().ignore();
    if (room.attach(conn, uid) == null) {
      _rejected.add(uid);
      return;
    }
    _conns[uid] = conn;
    ref.child('allowed/$uid').set(true).ignore();
    _inbox[uid] = ref.child('inbox/$uid').onChildAdded.listen((e) {
      e.snapshot.ref.remove().ignore();
      try {
        room.receive(conn, jsonDecode(e.snapshot.value as String) as Map<String, dynamic>);
      } catch (_) {}
    }, onError: (_) {});
  }

  void _forget(String uid) {
    _conns.remove(uid);
    _inbox.remove(uid)?.cancel();
  }

  @override
  void dispose() {
    _dead = true;
    for (final s in [..._subs, ..._inbox.values]) {
      s.cancel();
    }
    final ref = _ref;
    if (ref != null) {
      ref.child('meta/online').onDisconnect().cancel().ignore();
      ref.remove().ignore();
    }
    super.dispose();
  }
}

/// A remote player's side of an online room.
class CloudPlayer extends ChangeNotifier {
  CloudPlayer._(this.code, this.uid);
  final String code;
  final String uid;
  DatabaseReference get _ref => roomRef(code);

  bool connected = true, hostOnline = true, allowed = false;
  String? fatal;

  /// Latest state JSON from the host, and its decoded form.
  String? stateJson;
  Map<String, dynamic>? state;
  void Function(String json)? onMessage;
  final _subs = <StreamSubscription<dynamic>>[];
  bool _dead = false;

  static Future<CloudPlayer> join(String code) async {
    final user = await signIn();
    await waitOnline();
    final meta = (await roomRef(code).child('meta').get().timeout(_wait)).value;
    if (meta is! Map) throw 'رمز الغرفة غير صحيح أو أن الغرفة أُغلقت';
    if (meta['host'] == user.uid) throw 'هذا الهاتف هو مسير الغرفة، ادخل من هاتف آخر';
    final p = CloudPlayer._(code, user.uid);
    await roomRef(code).child('out/${user.uid}').remove().timeout(_wait);
    // Register before the web client sends anything (the rules require membership).
    await roomRef(code).child('members/${user.uid}').set({'online': true}).timeout(_wait);
    p._listen();
    return p;
  }

  void _notify() {
    if (!_dead) notifyListeners();
  }

  void _listen() {
    final me = _ref.child('members/$uid');
    _subs.add(FirebaseDatabase.instance.ref('.info/connected').onValue.listen((e) async {
      connected = e.snapshot.value == true;
      _notify();
      if (!connected || fatal != null) return;
      try {
        await me.onDisconnect().update({'online': false});
        if (!_dead) await me.set({'online': true});
      } catch (_) {}
    }));
    _subs.add(_ref.child('meta').onValue.listen((e) {
      final v = e.snapshot.value;
      if (v is! Map) {
        _fail('أغلق المسير الغرفة');
      } else {
        hostOnline = v['online'] == true;
        _notify();
      }
    }, onError: (_) {}));
    _subs.add(_ref.child('allowed/$uid').onValue.listen((e) {
      allowed = e.snapshot.value == true;
      _notify();
    }, onError: (_) {}));
    _subs.add(_ref.child('out/$uid/state').onValue.listen((e) {
      final v = e.snapshot.value;
      if (v is! String) return;
      try {
        state = jsonDecode(v) as Map<String, dynamic>;
        stateJson = v;
        onMessage?.call(v);
        _notify();
      } catch (_) {}
    }, onError: (_) {}));
    _subs.add(_ref.child('out/$uid/ev').onChildAdded.listen((e) {
      final v = e.snapshot.value;
      e.snapshot.ref.remove().ignore();
      if (v is! String) return;
      try {
        final m = jsonDecode(v) as Map<String, dynamic>;
        if (m['fatal'] == true) {
          _fail(m['msg'] as String? ?? 'تعذر الدخول');
        } else {
          onMessage?.call(v);
        }
      } catch (_) {}
    }, onError: (_) {}));
  }

  /// A message from the web client to the host.
  void send(Map<String, dynamic> m) {
    if (m['t'] == 'ping' || fatal != null) return;
    _ref.child('inbox/$uid').push().set(jsonEncode(m)).ignore();
  }

  void _fail(String msg) {
    if (fatal != null) return;
    fatal = msg;
    allowed = false;
    _leave();
    _notify();
  }

  void _leave() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    final me = _ref.child('members/$uid');
    me.onDisconnect().cancel().ignore();
    me.remove().ignore();
  }

  @override
  void dispose() {
    _dead = true;
    if (fatal == null) _leave();
    super.dispose();
  }
}
