import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import 'models.dart';

/// URL of the token server (server/api/token.js), injected at build time.
const tokenUrl = String.fromEnvironment('TOKEN_URL');

class Person {
  Person(this.uid, this.name, this.online);
  final String? uid;
  final String name;
  final bool online;
}

class Voice extends ChangeNotifier {
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _events;
  bool connecting = false, micOn = false, deaf = false;
  String? error;
  String _code = '', _name = '';
  bool _dead = false;

  bool get connected => _room != null && !connecting;

  void _notify() {
    if (!_dead) notifyListeners();
  }

  Future<Map<String, dynamic>> _token() async {
    final idToken = await FirebaseAuth.instance.currentUser!.getIdToken();
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final req = await http.postUrl(Uri.parse(tokenUrl));
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'idToken': idToken, 'code': _code, 'name': _name})));
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw 'خادم الصوت رفض الطلب (${res.statusCode})';
      return jsonDecode(body) as Map<String, dynamic>;
    } finally {
      http.close();
    }
  }

  Future<void> connect(String code, String name) async {
    if (connecting || _room != null || _dead) return;
    _code = code;
    _name = name;
    if (tokenUrl.isEmpty) {
      error = 'خادم الصوت غير مضبوط (TOKEN_URL)';
      return _notify();
    }
    connecting = true;
    error = null;
    _notify();
    final room = lk.Room(roomOptions: lk.RoomOptions(defaultAudioOutputOptions: const lk.AudioOutputOptions(speakerOn: true)));
    try {
      final t = await _token();
      _room = room;
      _events = room.createListener()
        ..on<lk.RoomEvent>((e) {
          if (e is lk.RoomDisconnectedEvent) {
            error = 'انقطع الصوت';
            _close();
          } else if (e is lk.TrackPublishedEvent || e is lk.TrackSubscribedEvent) {
            _applyDeaf();
          }
          _notify();
        });
      await room.connect(t['url'] as String, t['token'] as String);
      if (_dead || _room != room) {
        await room.disconnect();
      } else {
        await _applyDeaf();
      }
    } catch (e) {
      error = e is String ? e : 'تعذر الاتصال بالصوت، تحقق من الإنترنت';
      if (_room == room) _close();
    }
    connecting = false;
    _notify();
  }

  void retry() => connect(_code, _name);

  Future<void> toggleMic() async {
    final me = _room?.localParticipant;
    if (me == null) return;
    try {
      await me.setMicrophoneEnabled(!micOn);
      micOn = !micOn;
      error = null;
    } catch (_) {
      error = 'تعذر فتح المايك، تأكد من منح إذن الميكروفون';
    }
    _notify();
  }

  Future<void> toggleDeaf() async {
    deaf = !deaf;
    _notify();
    await _applyDeaf();
  }

  Future<void> _applyDeaf() async {
    final room = _room;
    if (room == null) return;
    try {
      for (final p in room.remoteParticipants.values) {
        for (final pub in p.audioTrackPublications) {
          if (deaf && pub.subscribed) await pub.unsubscribe();
          if (!deaf && !pub.subscribed) await pub.subscribe();
        }
      }
    } catch (_) {}
  }

  /// Voice status of a player, by Firebase uid.
  String statusOf(String? uid) {
    final room = _room;
    if (room == null || uid == null) return '—';
    lk.Participant? p = room.localParticipant;
    if (p?.identity != uid) {
      p = null;
      for (final r in room.remoteParticipants.values) {
        if (r.identity == uid) p = r;
      }
    }
    if (p == null) return 'خارج الصوت';
    if (p.isSpeaking) return '🗣 يتكلم';
    return p.isMicrophoneEnabled() ? '🎙 المايك مفتوح' : '🔇 المايك مغلق';
  }

  void _close() {
    final room = _room, events = _events;
    _room = null;
    _events = null;
    micOn = false;
    if (room != null) {
      () async {
        try {
          await events?.dispose();
          await room.disconnect();
          await room.dispose();
        } catch (_) {}
      }();
    }
  }

  void stop() {
    _close();
    _notify();
  }

  @override
  void dispose() {
    _dead = true;
    _close();
    super.dispose();
  }
}

class VoiceBar extends StatelessWidget {
  const VoiceBar({super.key, required this.voice, required this.people, required this.source, required this.code});
  final Voice voice;
  final List<Person> Function() people;
  final Listenable source;
  final String? Function() code;

  Widget _btn(IconData icon, String tip, bool active, Color color, VoidCallback? f) => Padding(
        padding: const EdgeInsetsDirectional.only(end: 6),
        child: IconButton.filled(
          tooltip: tip,
          onPressed: f,
          icon: Icon(icon),
          style: IconButton.styleFrom(backgroundColor: active ? color : navy2, foregroundColor: Colors.white),
        ),
      );

  void _showPeople(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: navy1,
      showDragHandle: true,
      builder: (_) => AnimatedBuilder(
        animation: Listenable.merge([voice, source]),
        builder: (_, __) => SafeArea(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: [
            for (final p in people())
              ListTile(
                leading: Text(p.online ? '🟢' : '🟠', style: const TextStyle(fontSize: 16)),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(p.online ? 'متصل' : 'انقطع الاتصال'),
                trailing: Text(voice.statusOf(p.uid)),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([voice, source]),
      builder: (context, _) {
        final on = voice.connected;
        final list = people();
        final c = code();
        final status = voice.error ??
            (voice.connecting ? 'جاري وصل الصوت...' : (on ? (voice.micOn ? 'المايك مفتوح' : 'المايك مغلق') : 'في انتظار الدخول...'));
        return Material(
          color: navy1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(children: [
              _btn(voice.micOn ? Icons.mic_rounded : Icons.mic_off_rounded, 'تشغيل / إيقاف المايك', voice.micOn,
                  const Color(0xFF2E7D32), on ? voice.toggleMic : null),
              _btn(voice.deaf ? Icons.volume_off_rounded : Icons.volume_up_rounded, 'كتم الصوت', voice.deaf,
                  const Color(0xFFC62828), on ? voice.toggleDeaf : null),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (c != null)
                    Text('الغرفة: ${c.toUpperCase()}', style: const TextStyle(fontSize: 12, color: gold, fontWeight: FontWeight.w900)),
                  Text(status, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                ]),
              ),
              if (voice.error != null && !on) IconButton(onPressed: voice.retry, tooltip: 'إعادة وصل الصوت', icon: const Icon(Icons.refresh_rounded)),
              TextButton.icon(
                onPressed: () => _showPeople(context),
                icon: const Icon(Icons.group_rounded),
                label: Text('${list.where((p) => p.online).length}/${list.length}'),
              ),
            ]),
          ),
        );
      },
    );
  }
}
