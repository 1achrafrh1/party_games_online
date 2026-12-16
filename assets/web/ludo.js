(function () {
  var COLORS = ['#e53935', '#43a047', '#fdd835', '#1e88e5'];
  var LIGHT = ['#ffcdd2', '#c8e6c9', '#fff59d', '#bbdefb'];
  var CNAME = ['الأحمر', 'الأخضر', 'الأصفر', 'الأزرق'];
  var START = [0, 13, 26, 39];
  var STARS = [8, 21, 34, 47];
  var HOME = [
    [[1, 7], [2, 7], [3, 7], [4, 7], [5, 7]],
    [[7, 1], [7, 2], [7, 3], [7, 4], [7, 5]],
    [[13, 7], [12, 7], [11, 7], [10, 7], [9, 7]],
    [[7, 13], [7, 12], [7, 11], [7, 10], [7, 9]]
  ];
  var HOMEEND = [[6, 7], [7, 6], [8, 7], [7, 8]];
  var ORIG = [[0, 0], [9, 0], [9, 9], [0, 9]];
  var SPOT = [[1, 1], [4, 1], [1, 4], [4, 4]];
  var PIPS = { 0: [], 1: [4], 2: [0, 8], 3: [0, 4, 8], 4: [0, 2, 6, 8], 5: [0, 2, 4, 6, 8], 6: [0, 2, 3, 5, 6, 8] };
  var MEDALS = ['🥇', '🥈', '🥉'];

  function buildTrack() {
    var t = [], i;
    for (i = 1; i <= 5; i++) t.push([i, 6]);
    for (i = 5; i >= 0; i--) t.push([6, i]);
    t.push([7, 0]); t.push([8, 0]);
    for (i = 1; i <= 5; i++) t.push([8, i]);
    for (i = 9; i <= 14; i++) t.push([i, 6]);
    t.push([14, 7]); t.push([14, 8]);
    for (i = 13; i >= 9; i--) t.push([i, 8]);
    for (i = 9; i <= 14; i++) t.push([8, i]);
    t.push([7, 14]); t.push([6, 14]);
    for (i = 13; i >= 9; i--) t.push([6, i]);
    for (i = 5; i >= 0; i--) t.push([i, 8]);
    t.push([0, 7]); t.push([0, 6]);
    return t;
  }
  var TRACK = buildTrack();
  var L = { disp: {}, tgt: {}, seq: -1, tmr: null, cap: {}, st: null };

  function arr(a) { return a || []; }
  function has(a, v) { for (var i = 0; i < a.length; i++) if (a[i] === v) return true; return false; }

  function cell(col, r, tok) {
    var c;
    if (r < 0) c = [ORIG[col][0] + SPOT[tok][0], ORIG[col][1] + SPOT[tok][1]];
    else if (r <= 50) c = TRACK[(START[col] + r) % 52];
    else if (r <= 55) c = HOME[col][r - 51];
    else c = HOMEEND[col];
    return c;
  }

  function boardSvg() {
    var s = '<svg viewBox="0 0 15 15" class="lsvg"><rect x="0" y="0" width="15" height="15" fill="#fff"/>', i, c, t;
    for (c = 0; c < 4; c++) {
      var o = ORIG[c];
      s += '<rect x="' + o[0] + '" y="' + o[1] + '" width="6" height="6" fill="' + COLORS[c] + '"/>' +
        '<rect x="' + (o[0] + 0.8) + '" y="' + (o[1] + 0.8) + '" width="4.4" height="4.4" rx=".6" fill="#fff"/>';
      for (i = 0; i < 4; i++) s += '<circle cx="' + (o[0] + SPOT[i][0] + 0.5) + '" cy="' + (o[1] + SPOT[i][1] + 0.5) + '" r=".62" fill="' + LIGHT[c] + '" stroke="' + COLORS[c] + '" stroke-width=".08"/>';
    }
    for (i = 0; i < 52; i++) {
      t = TRACK[i];
      var fill = '#fff', k;
      for (k = 0; k < 4; k++) if (START[k] === i) fill = COLORS[k];
      s += '<rect x="' + t[0] + '" y="' + t[1] + '" width="1" height="1" fill="' + fill + '" stroke="#9aa5b8" stroke-width=".05"/>';
      if (has(STARS, i)) s += '<text x="' + (t[0] + 0.5) + '" y="' + (t[1] + 0.78) + '" font-size=".8" text-anchor="middle" fill="#7a869f">★</text>';
    }
    for (c = 0; c < 4; c++) {
      for (i = 0; i < 5; i++) {
        t = HOME[c][i];
        s += '<rect x="' + t[0] + '" y="' + t[1] + '" width="1" height="1" fill="' + COLORS[c] + '" stroke="#fff" stroke-width=".05"/>';
      }
    }
    s += '<polygon points="6,6 9,6 7.5,7.5" fill="' + COLORS[1] + '"/><polygon points="9,6 9,9 7.5,7.5" fill="' + COLORS[2] + '"/>' +
      '<polygon points="9,9 6,9 7.5,7.5" fill="' + COLORS[3] + '"/><polygon points="6,9 6,6 7.5,7.5" fill="' + COLORS[0] + '"/>';
    return s + '</svg>';
  }

  function keyOf(pid, tok) { return pid + '_' + tok; }
  function tokensHtml(g) {
    var h = '';
    for (var i = 0; i < g.order.length; i++) {
      var pid = g.order[i], col = g.colors[pid];
      for (var t = 0; t < 4; t++) h += '<div class="lt c' + col + '" id="tk-' + pid + '-' + t + '"></div>';
    }
    return h;
  }

  function place() {
    var g = L.st && L.st.g;
    if (!g) return;
    var groups = {}, pid, t, key, c, i;
    for (i = 0; i < g.order.length; i++) {
      pid = g.order[i];
      for (t = 0; t < 4; t++) {
        c = cell(g.colors[pid], L.disp[keyOf(pid, t)], t);
        var gk = c[0] + ',' + c[1];
        (groups[gk] = groups[gk] || []).push([pid, t, c]);
      }
    }
    var OFF = [[-0.2, -0.2], [0.2, -0.2], [-0.2, 0.2], [0.2, 0.2]];
    for (var k in groups) {
      var list = groups[k];
      for (i = 0; i < list.length; i++) {
        var el = $('#tk-' + list[i][0] + '-' + list[i][1]);
        if (!el) continue;
        var ox = 0, oy = 0;
        if (list.length > 1) { ox = OFF[i % 4][0]; oy = OFF[i % 4][1]; }
        el.style.left = ((list[i][2][0] + 0.5 + ox) / 15 * 100) + '%';
        el.style.top = ((list[i][2][1] + 0.5 + oy) / 15 * 100) + '%';
      }
    }
  }

  function stepAnim() {
    var g = L.st && L.st.g;
    if (!g || g.phase !== 'play') return;
    var changed = false;
    for (var i = 0; i < g.order.length; i++) {
      for (var t = 0; t < 4; t++) {
        (function (key) {
          var d = L.disp[key], a = L.tgt[key];
          if (d === a || d === undefined) return;
          if (a < 0) {
            if (!L.cap[key]) {
              L.cap[key] = setTimeout(function () { L.disp[key] = L.tgt[key]; L.cap[key] = null; place(); }, 450);
            }
          } else if (d < 0) { L.disp[key] = 0; changed = true; }
          else if (d < a) { L.disp[key] = d + 1; changed = true; }
          else { L.disp[key] = a; changed = true; }
        })(keyOf(g.order[i], t));
      }
    }
    if (changed) place();
  }

  function setTargets(g, jump) {
    for (var i = 0; i < g.order.length; i++) {
      var pid = g.order[i];
      for (var t = 0; t < 4; t++) {
        var key = keyOf(pid, t), r = g.pos[pid][t];
        L.tgt[key] = r;
        if (jump || L.disp[key] === undefined) L.disp[key] = r;
      }
    }
  }

  function playersHtml(st) {
    var g = st.g, h = '';
    for (var i = 0; i < g.order.length; i++) {
      var pid = g.order[i], fin = has(g.finished, pid), done = 0;
      for (var t = 0; t < 4; t++) if (g.pos[pid][t] === 56) done++;
      h += '<div class="lp' + (g.cur === pid && g.phase === 'play' ? ' cur' : '') + (fin ? ' fin' : '') + '"><i style="background:' + COLORS[g.colors[pid]] + '"></i>' +
        esc(App.name(pid)) + (fin ? ' <span class="n">#' + (g.finished.indexOf(pid) + 1) + '</span>' : ' <span class="n">🏠 ' + done + '/4</span>') + '</div>';
    }
    return h;
  }
  function diceHtml(v) {
    var on = PIPS[v] || [], h = '';
    for (var i = 0; i < 9; i++) h += '<span class="pip' + (has(on, i) ? ' on' : '') + '"></span>';
    return h;
  }
  function statusText(st) {
    var g = st.g, me = st.room.you.id;
    if (g.phase !== 'play') return '';
    if (g.myTurn && g.canRoll) return 'دورك! اضغط على النرد 🎲';
    if (g.myTurn && arr(g.legal).length > 1) return 'اختر القطعة التي تريد تحريكها';
    return g.last ? esc(g.last) : ('الدور على ' + esc(App.name(g.cur)));
  }

  function top(st) {
    return '<div class="top"><span>🎲</span><b class="nm">' + esc(st.room.you.name) + '</b><span class="chip">' +
      (st.g.colors && st.g.colors[st.room.you.id] != null ? CNAME[st.g.colors[st.room.you.id]] : '') + '</span></div>';
  }

  function playHtml(st) {
    var g = st.g;
    return top(st) + '<div class="lpl" id="lpl">' + playersHtml(st) + '</div>' +
      '<div class="lbw"><div class="lboard">' + boardSvg() + tokensHtml(g) + '</div></div>' +
      '<div class="ldb"><div class="dice" id="dice">' + diceHtml(g.rolled != null ? g.rolled : g.lastRoll) + '</div>' +
      '<div class="lstat" id="lstat">' + statusText(st) + '</div></div>';
  }

  function sync(st) {
    var g = st.g, me = st.room.you.id;
    L.st = st;
    setTargets(g, false);
    var el = $('#lpl'); if (el) el.innerHTML = playersHtml(st);
    var d = $('#dice');
    if (d) {
      d.innerHTML = diceHtml(g.rolled != null ? g.rolled : g.lastRoll);
      var cls = 'dice' + (g.canRoll ? ' can' : '');
      if (L.seq !== g.seq && g.rolled != null) cls += ' roll';
      d.className = cls;
      if (g.canRoll) d.setAttribute && d.setAttribute('data-a', 'lroll');
      else if (d.removeAttribute) d.removeAttribute('data-a');
    }
    var s = $('#lstat');
    if (s) { s.innerHTML = statusText(st); s.className = 'lstat' + (g.myTurn ? ' me' : ''); }
    var legal = arr(g.legal);
    for (var i = 0; i < g.order.length; i++) {
      var pid = g.order[i];
      for (var t = 0; t < 4; t++) {
        var tk = $('#tk-' + pid + '-' + t);
        if (!tk) continue;
        var can = pid === me && has(legal, t);
        tk.className = 'lt c' + g.colors[pid] + (can ? ' can' : '');
        if (can) { if (tk.setAttribute) { tk.setAttribute('data-a', 'lmove'); tk.setAttribute('data-t', String(t)); } }
        else if (tk.removeAttribute) { tk.removeAttribute('data-a'); }
      }
    }
    L.seq = g.seq;
    place();
  }

  function render(st) {
    var g = st.g;
    if (g.phase === 'ready') {
      var names = [];
      for (var i = 0; i < g.order.length; i++) names.push('<span style="color:' + COLORS[g.colors[g.order[i]]] + '">' + esc(App.name(g.order[i])) + '</span>');
      return {
        key: 'ludo-ready',
        html: top(st) + '<div class="center"><div class="icon">🎲</div><h1 class="gold">لودو</h1>' +
          '<p class="muted">ارمِ النرد وحرّك قطعك الأربع حول اللوحة إلى البيت.<br>تحتاج <b class="gold">6</b> لإخراج قطعة من القاعدة.<br>' +
          'اركب على قطعة الخصم لتأكلها (إلا في الخانات الآمنة ⭐). الستة والأكل والوصول للبيت يعطونك رمية إضافية.<br>' +
          'أول من يُدخل قطعه الأربع يأخذ أعلى نقاط.</p>' +
          '<p class="muted"><span class="gold">الألوان:</span><br>' + names.join(' • ') + '</p><p class="muted">في انتظار المسير ليبدأ...</p></div>'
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
        key: 'ludo-over',
        html: top(st) + '<div class="center" style="flex:0 0 auto"><div class="icon">🏆</div><h1>' + esc(w) + ' فاز!</h1></div><div style="margin-top:12px">' + h +
          '</div><p class="muted" style="text-align:center">في انتظار المسير لبدء لعبة جديدة...</p>'
      };
    }
    return { key: 'ludo-play', html: playHtml(st) };
  }

  function after(st) {
    if (st.g.phase !== 'play') return;
    L.disp = {}; L.tgt = {}; L.cap = {}; L.seq = -1; L.st = st;
    setTargets(st.g, true);
    sync(st);
    if (!L.tmr) L.tmr = setInterval(stepAnim, 140);
  }
  function update(st) { if (st.g.phase === 'play') sync(st); }

  H.lroll = function () { var g = App.st.g; if (g.canRoll) App.act({ a: 'roll' }); };
  H.lmove = function (d) { App.act({ a: 'move', tok: Number(d.t) }); };

  Games.ludo = { render: render, after: after, update: update, reset: function () { }, _track: TRACK };
})();
