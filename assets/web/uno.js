(function () {
  var CN = ['R', 'Y', 'G', 'B', 'W'];
  var COLN = ['الأحمر', 'الأصفر', 'الأخضر', 'الأزرق'];
  var MEDALS = ['🥇', '🥈', '🥉'];
  var U = { sel: null, pick: null, prevHand: null, prevSeq: -1, wasMine: false };

  function info(id) {
    if (id >= 100) return { c: 4, t: id >= 104 ? 14 : 13 };
    var k = id % 25, t;
    if (k === 0) t = 0;
    else if (k <= 18) t = Math.floor((k + 1) / 2);
    else if (k <= 20) t = 10;
    else if (k <= 22) t = 11;
    else t = 12;
    return { c: Math.floor(id / 25), t: t };
  }
  function sym(t) { return t <= 9 ? String(t) : (t === 10 ? '⊘' : (t === 11 ? '⇄' : (t === 12 ? '+2' : (t === 13 ? '' : '+4')))); }
  function logo() { return '<span class="uno"><i>U</i>NO</span>'; }

  function card(id, cls) {
    var ci = info(id), s = sym(ci.t), h = '<div class="cu c' + CN[ci.c] + ' ' + (cls || '') + '" data-i="' + id + '">';
    if (ci.c === 4) h += '<div class="wq"></div><div class="cc wc">' + (ci.t === 14 ? '+4' : '') + '</div>';
    else h += '<div class="ov"></div><div class="cc">' + s + '</div><div class="ki tl">' + s + '</div><div class="ki br">' + s + '</div>';
    return h + '</div>';
  }
  function back(cls) { return '<div class="cu back ' + (cls || '') + '"><div class="bo">' + logo() + '</div></div>'; }

  function arr(a) { return a || []; }
  function has(a, v) { for (var i = 0; i < a.length; i++) if (a[i] === v) return true; return false; }

  // ---------------------------------------------------------- sections
  function oppsHtml(st) {
    var g = st.g, me = st.room.you.id, ord = g.order, at = ord.indexOf(me), h = '';
    for (var k = 1; k < ord.length; k++) {
      var id = ord[(at + k) % ord.length];
      var fin = has(g.finished, id), n = g.counts[id];
      h += '<div class="opp' + (g.cur === id && g.phase === 'play' ? ' cur' : '') + (fin ? ' fin' : '') + (n === 1 && !fin ? ' one' : '') + '">' +
        esc(App.name(id)) + (fin ? ' <span class="n">#' + (g.finished.indexOf(id) + 1) + '</span>' : ' <span class="n">🃏 ' + n + '</span>') + '</div>';
    }
    return h;
  }
  function tableHtml(st) {
    var g = st.g, can = g.myTurn && g.canDraw;
    return '<div class="pile' + (can ? ' can' : '') + '" ' + (can ? 'data-a="udraw"' : '') + '>' + back('') + '<span class="cnt">' + g.drawLen + '</span></div>' +
      '<div class="ring c' + CN[g.color] + '" id="ring">' + (g.top != null ? card(g.top, 'big' + (U.prevSeq !== g.seq && U.prevSeq >= 0 ? ' pop' : '')) : '') + '</div>';
  }
  function infoHtml(st) {
    var g = st.g;
    return (g.dir === 1 ? '↻' : '↺') + ' ' + (g.last ? esc(g.last) : '');
  }
  function turnHtml(st) {
    var g = st.g;
    if (g.phase !== 'play') return '';
    if (g.myTurn) {
      if (g.needColor) return 'دورك! اختر اللون الذي تبدأ به';
      if (g.pending) return 'قرر: تحدّي أم قبول؟';
      if (g.canPass) return 'العب الورقة التي سحبتها أو مرّر';
      if (g.canDraw && !arr(g.playable).length) return 'ما عندك ورقة مناسبة — اسحب من الكومة';
      if (g.canDraw) return 'دورك! العب ورقة (اضغط عليها مرتين) أو اسحب من الكومة';
      return 'دورك! اضغط على ورقة ثم اضغط عليها مرة ثانية للعب';
    }
    return 'الدور على ' + esc(App.name(g.cur));
  }
  function handHtml(st) {
    var g = st.g, hand = arr(g.hand), h = '', play = arr(g.playable), prev = U.prevHand;
    for (var i = 0; i < hand.length; i++) {
      var id = hand[i], cls = '';
      if (g.myTurn && !g.pending && !g.needColor) cls += has(play, id) ? ' ok' : ' no';
      if (U.sel === id) cls += ' sel';
      if (prev && !has(prev, id)) cls += ' deal';
      h += card(id, cls);
    }
    return h || '<p class="muted" style="width:100%;text-align:center">لا توجد أوراق</p>';
  }
  function handCls(st) { return arr(st.g.hand).length > 10 ? ' class="wrap"' : ''; }
  function actsHtml(st) {
    var g = st.g, me = st.room.you.id, h = '', hand = arr(g.hand);
    if (g.pending && g.pending.victim === me) {
      h += '<div class="chal" style="flex:1 1 100%"><b>' + esc(App.name(g.pending.by)) + '</b> لعب <b class="gold">+4</b>!<br>' +
        '<span class="muted">إذا كان يخدع (عنده لون الطاولة) يسحب 4، وإلا تسحب 6.</span>' +
        '<button class="btn" data-a="uchal">⚔️ تحدّي</button><button class="btn ghost" data-a="uacc">قبول (أسحب 4)</button></div>';
    }
    if (g.canDraw) h += '<button class="btn ghost" data-a="udraw">🂠 اسحب ورقة</button>';
    if (g.canPass) h += '<button class="btn ghost" data-a="upass">⏭ مرّر</button>';
    if (g.vuln && g.vuln !== me) h += '<button class="btn catch" data-a="ucatch">🚨 امسك ' + esc(App.name(g.vuln)) + '!</button>';
    var hot = (g.vuln === me) || (g.myTurn && hand.length === 2 && !g.called);
    h += '<button class="unob' + (hot ? ' hot' : '') + '" data-a="uuno">' + logo() + '</button>';
    return h;
  }
  function overlayHtml(st) {
    var g = st.g;
    if (!(g.needColor || U.pick != null)) return '';
    return '<div class="over"><h2>🎨 اختر اللون</h2><div class="cpick">' +
      '<button class="cR" data-a="ucolor" data-c="0">أحمر</button><button class="cY" data-a="ucolor" data-c="1">أصفر</button>' +
      '<button class="cG" data-a="ucolor" data-c="2">أخضر</button><button class="cB" data-a="ucolor" data-c="3">أزرق</button></div>' +
      (U.pick != null ? '<button class="btn ghost" style="max-width:300px" data-a="ucancel">إلغاء</button>' : '') + '</div>';
  }

  function top(st) {
    return '<div class="top"><span>🃏</span><b class="nm">' + esc(st.room.you.name) + '</b>' + logo() + '</div>';
  }

  function playHtml(st) {
    return top(st) + '<div class="opps" id="opps">' + oppsHtml(st) + '</div>' +
      '<div class="utab" id="utab">' + tableHtml(st) + '</div>' +
      '<div class="uinfo" id="uinfo">' + infoHtml(st) + '</div>' +
      '<div class="turn" id="turn">' + turnHtml(st) + '</div>' +
      '<div id="hand"' + handCls(st) + '>' + handHtml(st) + '</div>' +
      '<div class="acts" id="acts">' + actsHtml(st) + '</div>' +
      '<div id="uov">' + overlayHtml(st) + '</div>';
  }

  function buzz(st) {
    var mine = !!(st.g.myTurn && st.g.phase === 'play');
    if (mine && !U.wasMine) { try { if (navigator.vibrate) navigator.vibrate(120); } catch (e) { } }
    U.wasMine = mine;
  }

  function sync(st) {
    var g = st.g, hand = arr(g.hand);
    if (U.sel != null && !has(hand, U.sel)) U.sel = null;
    if (!g.myTurn || g.pending) U.sel = null;
    if (!g.myTurn) U.pick = null;
    var set = function (id, html) { var el = $(id); if (el) el.innerHTML = html; };
    var seqChanged = U.prevSeq !== g.seq;
    set('#opps', oppsHtml(st));
    set('#utab', tableHtml(st));
    set('#uinfo', infoHtml(st));
    var t = $('#turn');
    if (t) { t.innerHTML = turnHtml(st); t.className = 'turn' + (g.myTurn ? ' me' : ''); }
    set('#hand', handHtml(st));
    var hd = $('#hand');
    if (hd) hd.className = arr(g.hand).length > 10 ? 'wrap' : '';
    set('#acts', actsHtml(st));
    set('#uov', overlayHtml(st));
    U.prevHand = hand.slice();
    U.prevSeq = g.seq;
    buzz(st);
    return seqChanged;
  }

  // ---------------------------------------------------------- screens
  function render(st) {
    var g = st.g;
    if (g.phase === 'ready') {
      var names = [];
      for (var i = 0; i < g.order.length; i++) names.push(esc(App.name(g.order[i])));
      return {
        key: 'uno-ready',
        html: top(st) + '<div class="center"><div class="icon">🃏</div><h1 class="gold">' + logo() + '</h1>' +
          '<p class="muted">7 أوراق لكل لاعب. العب ورقة بنفس اللون أو الرقم أو الرمز.<br>لا تنس أن تضغط زر ∩NO قبل أن تلعب ورقتك قبل الأخيرة!<br>' +
          'أول من يخلص أوراقه يأخذ أعلى نقاط، وآخر واحد بدون نقاط.</p>' +
          '<p class="muted"><span class="gold">ترتيب الجلوس:</span><br>' + names.join(' ← ') + '</p><p class="muted">في انتظار المسير ليبدأ...</p></div>'
      };
    }
    if (g.phase === 'over') {
      var r = arr(g.results), h = '';
      for (var j = 0; j < r.length; j++) {
        h += '<div class="row"><span class="medal">' + (j < 3 ? MEDALS[j] : r[j].place) + '</span><span class="nm">' + esc(App.name(r[j].id)) +
          '</span><span class="tag gold">+' + r[j].pts + '</span></div>';
      }
      var w = r.length ? App.name(r[0].id) : '';
      return {
        key: 'uno-over',
        html: top(st) + '<div class="center" style="flex:0 0 auto"><div class="icon">🏆</div><h1>' + esc(w) + ' فاز!</h1></div><div style="margin-top:12px">' + h +
          '</div><p class="muted" style="text-align:center">في انتظار المسير لبدء لعبة جديدة...</p>'
      };
    }
    if (App.lastKey !== 'uno-play') { U.prevHand = null; U.prevSeq = -1; U.sel = null; U.pick = null; U.wasMine = false; }
    return { key: 'uno-play', html: playHtml(st) };
  }

  function after(st) {
    if (st.g.phase !== 'play') return;
    var t = $('#turn');
    if (t) t.className = 'turn' + (st.g.myTurn ? ' me' : '');
    U.prevHand = arr(st.g.hand).slice();
    U.prevSeq = st.g.seq;
    buzz(st);
  }

  function update(st) {
    if (st.g.phase !== 'play') return;
    sync(st);
  }

  // ---------------------------------------------------------- actions
  function redraw() { if (App.st) { if (App.st.g.phase === 'play') sync(App.st); } }

  H.ucard = function (d) {
    var st = App.st, g = st.g, id = Number(d.i);
    if (!g.myTurn) { App.toast('ماشي دورك'); return; }
    if (g.pending || g.needColor) return;
    if (!has(arr(g.playable), id)) { App.toast('لا يمكنك لعب هذه الورقة'); return; }
    if (U.sel === id) {
      var ci = info(id);
      if (ci.c === 4) { U.pick = id; redraw(); return; }
      U.sel = null;
      App.act({ a: 'play', card: id });
      return;
    }
    U.sel = id;
    redraw();
  };
  H.ucolor = function (d) {
    var c = Number(d.c), g = App.st.g;
    if (g.needColor) { App.act({ a: 'color', c: c }); return; }
    if (U.pick != null) {
      var id = U.pick;
      U.pick = null; U.sel = null;
      App.act({ a: 'play', card: id, color: c });
    }
  };
  H.ucancel = function () { U.pick = null; redraw(); };
  H.udraw = function () { App.act({ a: 'draw' }); };
  H.upass = function () { App.act({ a: 'pass' }); };
  H.uuno = function () { App.act({ a: 'uno' }); };
  H.ucatch = function () { App.act({ a: 'catch' }); };
  H.uchal = function () { App.act({ a: 'challenge' }); };
  H.uacc = function () { App.act({ a: 'accept' }); };

  // a card inside the hand is tapped
  document.addEventListener('click', function (e) {
    var el = e.target.closest ? e.target.closest('#hand .cu') : null;
    if (el) H.ucard({ i: el.getAttribute('data-i') });
  });

  Games.uno = { render: render, after: after, update: update, reset: function () { } };
})();
