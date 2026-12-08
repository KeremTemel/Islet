import Foundation

/// The page the iPhone opens: it shows the Mac's screen and sends touches back.
///
/// "Fare" (default): the finger moves the Mac's pointer like a trackpad — tap = click, two taps = double
/// click, tap then hold and move = drag, two-finger tap = right click, two-finger slide = scroll.
/// "Dokunma": touch the spot itself — tap = click there, hold = right click, slide = drag (or move the
/// picture when zoomed in; hold first to drag). Pinch zooms the picture in both.
/// The bar at the bottom has the keyboard, ⌘ ⌥ ⌃ ⇧ (pressed with the next key or click), shortcuts,
/// the screen, the picture quality and the curtain. "Add to Home Screen" makes it full screen.
enum PhoneDisplayPage {
    static func page(token: String) -> String {
        """
        <!doctype html>
        <html lang="tr">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
        <meta name="apple-mobile-web-app-capable" content="yes">
        <meta name="mobile-web-app-capable" content="yes">
        <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
        <meta name="apple-mobile-web-app-title" content="Mac">
        <meta name="theme-color" content="#000000">
        <link rel="apple-touch-icon" href="/icon.png">
        <link rel="manifest" href="/manifest.json?k=\(token)">
        <title>Mac</title>
        <style>
        html,body{margin:0;height:100%;background:#000;overflow:hidden;touch-action:none;-webkit-user-select:none;user-select:none;-webkit-touch-callout:none;-webkit-tap-highlight-color:transparent;font-family:-apple-system,system-ui}
        canvas{position:fixed;left:0;top:0;width:100vw;height:100vh;display:block}
        #status{position:fixed;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:10px;color:#fff;font-weight:600;font-size:17px;text-align:center;padding:28px;background:#000;z-index:5}
        #status small{font-weight:400;font-size:14px;color:#9a9a9a;max-width:340px;line-height:1.45}
        #status .spin{width:26px;height:26px;border-radius:50%;border:3px solid #333;border-top-color:#fff;animation:s 1s linear infinite}
        @keyframes s{to{transform:rotate(360deg)}}
        #bar{position:fixed;left:50%;transform:translateX(-50%);bottom:max(8px,env(safe-area-inset-bottom));display:flex;gap:2px;align-items:center;max-width:calc(100vw - 16px - env(safe-area-inset-left) - env(safe-area-inset-right));overflow-x:auto;-webkit-overflow-scrolling:touch;scrollbar-width:none;padding:4px;border-radius:24px;background:rgba(28,28,30,.78);-webkit-backdrop-filter:blur(18px);backdrop-filter:blur(18px);z-index:3;box-shadow:0 4px 20px rgba(0,0,0,.4);touch-action:pan-x}
        #bar::-webkit-scrollbar{display:none}
        #bar button{flex:none;min-width:40px;height:38px;padding:0 9px;border:0;border-radius:19px;background:transparent;color:#fff;font:600 15px -apple-system,system-ui;white-space:nowrap}
        #bar button.on{background:rgba(10,132,255,.9)}
        #bar button.dim{opacity:.35}
        #bar .sep{flex:none;width:1px;height:22px;background:rgba(255,255,255,.18);margin:0 3px}
        #bar button small{font-size:11px;font-weight:600;opacity:.8}
        #handle{position:fixed;left:50%;transform:translateX(-50%);bottom:max(6px,env(safe-area-inset-bottom));width:64px;height:26px;border:0;border-radius:13px;background:rgba(28,28,30,.55);color:#fff;font-size:14px;letter-spacing:2px;display:none;z-index:3;-webkit-backdrop-filter:blur(12px);backdrop-filter:blur(12px)}
        #t{position:fixed;left:-2000px;top:40%;width:10px;opacity:0;font-size:16px}
        #toast{position:fixed;left:50%;top:max(12px,env(safe-area-inset-top));transform:translateX(-50%);background:rgba(28,28,30,.88);color:#fff;font-weight:500;font-size:13px;padding:8px 14px;border-radius:16px;-webkit-backdrop-filter:blur(12px);display:none;z-index:6;max-width:84vw;text-align:center;line-height:1.35}
        #lock{position:fixed;left:50%;top:max(12px,env(safe-area-inset-top));transform:translateX(-50%);background:rgba(255,159,10,.92);color:#000;font-weight:600;font-size:12.5px;padding:7px 12px;border-radius:14px;display:none;z-index:4;max-width:84vw;text-align:center}
        #help{position:fixed;inset:0;background:rgba(0,0,0,.82);display:none;align-items:center;justify-content:center;z-index:7;padding:20px}
        #help .card{background:#1c1c1e;color:#fff;border-radius:18px;padding:18px 18px 14px;max-width:380px;width:100%;max-height:86vh;overflow:auto;font-size:14px;line-height:1.45}
        #help h3{margin:0 0 8px;font-size:16px}
        #help b{color:#64d2ff;font-weight:600}
        #help ul{margin:4px 0 10px;padding-left:18px}
        #help button{width:100%;height:42px;border:0;border-radius:12px;background:#0a84ff;color:#fff;font:600 16px -apple-system,system-ui;margin-top:6px}
        </style>
        </head>
        <body>
        <canvas id="c"></canvas>
        <div id="status"><div class="spin"></div>Mac'e bağlanıyor…<small>iPhone'u yan çevirirsen daha büyük görürsün.</small></div>
        <div id="bar">
          <button id="bMode"></button>
          <button id="bKb" aria-label="Klavye">⌨︎</button>
          <span class="sep"></span>
          <button data-m="cmd">⌘</button><button data-m="alt">⌥</button><button data-m="ctrl">⌃</button><button data-m="shift">⇧</button>
          <span class="sep"></span>
          <button data-k="esc"><small>esc</small></button>
          <button data-k="tab">⇥</button>
          <button data-combo="cmd+tab" aria-label="Uygulama değiştir">⌘⇥</button>
          <button data-combo="cmd+space" aria-label="Spotlight">⌕</button>
          <button data-combo="ctrl+up" aria-label="Mission Control">▦</button>
          <button data-k="left">←</button><button data-k="right">→</button><button data-k="up">↑</button><button data-k="down">↓</button>
          <span class="sep"></span>
          <button id="bZoom" class="dim"><small>1×</small></button>
          <button id="bScreen" aria-label="Ekran">▭</button>
          <button id="bQ"><small>HD</small></button>
          <button id="bCur"><small>Perde</small></button>
          <button id="bHelp">?</button>
          <button id="bHide" aria-label="Gizle">⌄</button>
        </div>
        <button id="handle" aria-label="Araçlar">•••</button>
        <input id="t" autocapitalize="off" autocomplete="off" autocorrect="off" spellcheck="false" value=" ">
        <div id="toast"></div>
        <div id="lock">Mac kilitli. Islet kilidi açamaz; Mac'in başındaysan aç ya da macOS Ekran Paylaşımı'nı kullan.</div>
        <div id="help"><div class="card">
          <h3>Mac'i iPhone'dan kullan</h3>
          <b>Fare modu</b> (önerilen)
          <ul><li>Parmağını kaydır: imleç hareket eder</li><li>Dokun: tıkla · iki kez dokun: çift tıkla</li><li>Dokun, sonra basılı tutup kaydır: sürükle</li><li>İki parmakla dokun ya da basılı tut: sağ tık</li><li>İki parmakla kaydır: sayfayı kaydır</li></ul>
          <b>Dokunma modu</b>
          <ul><li>Neresine dokunursan oraya tıklar</li><li>Basılı tut: sağ tık · kaydır: sürükle</li><li>Yakınlaştırınca kaydırmak resmi gezdirir; sürüklemek için önce basılı tut</li></ul>
          <b>İki parmakla aç/kapat</b>: yakınlaştır. <b>⌘ ⌥ ⌃ ⇧</b>: bir kez dokun, sonraki tuşla ya da tıklamayla birlikte basılır. <b>Perde</b>: Mac'in ekranını karartır, sen görmeye devam edersin.
          <button id="helpOk">Tamam</button>
        </div></div>
        <script>
        (function(){
        const params = new URLSearchParams(location.search);
        let K = params.get('k') || '';
        try { if (K) localStorage.setItem('isletDisplayKey', K); else K = localStorage.getItem('isletDisplayKey') || ''; } catch(_) {}
        const $ = id => document.getElementById(id);
        const c = $('c'), g = c.getContext('2d', {alpha:false});
        const st = $('status'), toastEl = $('toast'), bar = $('bar'), handle = $('handle'), ti = $('t');
        const store = (k, v) => { try { if (v === undefined) return localStorage.getItem(k); localStorage.setItem(k, v); } catch(_) { return null; } };
        let ws = null, retry = 0, mac = {w:0, h:0}, landscape = innerWidth > innerHeight;
        let bmp = null, z = 1, ox = 0, oy = 0, cur = null;
        let mode = store('isletMode') || 'pad';
        const mods = new Set();
        let screens = [], screen = '', curtain = false, canCurtain = false, quality = 'balanced';
        const qualities = ['smooth', 'balanced', 'sharp'], qTitle = {smooth:'Akıcı', balanced:'Dengeli', sharp:'Keskin'}, qLabel = {smooth:'SD', balanced:'HD', sharp:'4K'};

        // ---------- Drawing ----------
        function dpr(){ return window.devicePixelRatio || 2; }
        function base(){
          const iw = bmp ? bmp.width : (mac.w || 16), ih = bmp ? bmp.height : (mac.h || 10);
          const k = Math.min(innerWidth / iw, innerHeight / ih);
          return {w: iw * k, h: ih * k};
        }
        function rect(){ const b = base(); return {x: ox, y: oy, w: b.w * z, h: b.h * z}; }
        function clampView(){
          const b = base(), w = b.w * z, h = b.h * z;
          ox = w <= innerWidth ? (innerWidth - w) / 2 : Math.min(0, Math.max(innerWidth - w, ox));
          oy = h <= innerHeight ? (innerHeight - h) / 2 : Math.min(0, Math.max(innerHeight - h, oy));
        }
        function draw(){
          const d = dpr();
          g.fillStyle = '#000'; g.fillRect(0, 0, c.width, c.height);
          if (!bmp) return;
          const r = rect();
          g.imageSmoothingEnabled = true; g.imageSmoothingQuality = 'high';
          g.drawImage(bmp, r.x * d, r.y * d, r.w * d, r.h * d);
        }
        let queued = false;
        function paint(){ if (queued) return; queued = true; requestAnimationFrame(() => { queued = false; draw(); }); }
        function fit(){ c.width = Math.round(innerWidth * dpr()); c.height = Math.round(innerHeight * dpr()); clampView(); draw(); }
        function zoomAt(px, py, nz){
          nz = Math.min(6, Math.max(1, nz));
          const r = rect(), fx = (px - r.x) / r.w, fy = (py - r.y) / r.h, b = base();
          z = nz; ox = px - fx * b.w * z; oy = py - fy * b.h * z;
          clampView(); paint(); zoomButton();
        }
        function pan(dx, dy){ ox += dx; oy += dy; clampView(); paint(); }
        // In mouse mode the zoomed picture follows the pointer.
        function follow(){
          if (z <= 1 || !cur) return;
          const r = rect(), x = r.x + cur.x * r.w, y = r.y + cur.y * r.h, mx = innerWidth * .2, my = innerHeight * .2;
          let dx = 0, dy = 0;
          if (x < mx) dx = mx - x; else if (x > innerWidth - mx) dx = innerWidth - mx - x;
          if (y < my) dy = my - y; else if (y > innerHeight - my) dy = innerHeight - my - y;
          if (dx || dy) pan(dx, dy);
        }

        // ---------- Messages ----------
        function status(text, detail, spinning){
          if (!text) { st.style.display = 'none'; return; }
          st.style.display = 'flex';
          st.innerHTML = (spinning ? '<div class="spin"></div>' : '') + text + (detail ? '<small>' + detail + '</small>' : '');
        }
        let toastTimer = null;
        function toast(text, ms){
          toastEl.textContent = text; toastEl.style.display = 'block';
          clearTimeout(toastTimer); toastTimer = setTimeout(() => toastEl.style.display = 'none', ms || 2600);
        }
        function send(o){ if (ws && ws.readyState === 1) ws.send(JSON.stringify(o)); }
        function withMods(o){ if (mods.size) { o.mods = Array.from(mods); mods.clear(); modButtons(); } return o; }
        function size(){ return {w: innerWidth, h: innerHeight, dpr: dpr()}; }

        function connect(){
          if (!K) { status('Bağlantı anahtarı yok', "Mac'te Islet › Ayarlar › iPhone'dan Mac'e'deki karekodu okut."); return; }
          ws = new WebSocket((location.protocol === 'https:' ? 'wss://' : 'ws://') + location.host + '/ws?k=' + encodeURIComponent(K));
          ws.binaryType = 'arraybuffer';
          ws.onopen = () => { retry = 0; send(Object.assign({t:'hello'}, size())); };
          ws.onmessage = (e) => {
            if (typeof e.data === 'string') {
              let m; try { m = JSON.parse(e.data); } catch(_) { return; }
              if (m.t === 'status') status(m.text, m.detail, m.spinning);
              else if (m.t === 'toast') toast(m.text, 4000);
              else if (m.t === 'info') { mac = {w: m.w, h: m.h}; if (m.cx !== undefined) cur = {x: m.cx, y: m.cy}; clampView(); paint(); }
              else if (m.t === 'cur') { cur = {x: m.x, y: m.y}; if (mode === 'pad') follow(); }
              else if (m.t === 'screens') { screens = m.list || []; screen = m.cur || ''; $('bScreen').classList.toggle('dim', screens.length < 2); }
              else if (m.t === 'quality') { quality = m.q; $('bQ').innerHTML = '<small>' + (qLabel[quality] || 'HD') + '</small>'; }
              else if (m.t === 'curtain') { curtain = !!m.v; canCurtain = !!m.can; $('bCur').classList.toggle('on', curtain); $('bCur').classList.toggle('dim', !canCurtain); }
              else if (m.t === 'locked') { $('lock').style.display = m.v ? 'block' : 'none'; }
              return;
            }
            const blob = new Blob([e.data], {type: 'image/jpeg'});
            createImageBitmap(blob).then(b => {
              const resized = !bmp || bmp.width !== b.width || bmp.height !== b.height;
              if (bmp && bmp.close) bmp.close();
              bmp = b;
              if (st.style.display !== 'none') status('');
              if (resized) clampView();
              draw(); send({t:'a'});
            }).catch(() => send({t:'a'}));
          };
          ws.onclose = () => {
            ws = null;
            status('Bağlantı koptu', "Yeniden bağlanılıyor… Evdeysen aynı Wi‑Fi'da, dışarıdaysan Tailscale açık olmalı.", true);
            setTimeout(connect, Math.min(6000, 600 * (++retry)));
          };
        }

        // ---------- Touch ----------
        function norm(p){
          const r = rect();
          return {x: Math.min(1, Math.max(0, (p.x - r.x) / r.w)), y: Math.min(1, Math.max(0, (p.y - r.y) / r.h))};
        }
        function pt(t){ return {x: t.clientX, y: t.clientY}; }
        function mid(ts){ return {x: (ts[0].clientX + ts[1].clientX) / 2, y: (ts[0].clientY + ts[1].clientY) / 2}; }
        function dist(ts){ return Math.hypot(ts[0].clientX - ts[1].clientX, ts[0].clientY - ts[1].clientY); }
        function macPerPx(){ const r = rect(); return mac.w && r.w ? mac.w / r.w : 1.5; }

        // Pointer moves are gathered and sent once per frame.
        let acc = {x:0, y:0}, accQueued = false;
        function flushRel(){ if (acc.x || acc.y) send({t:'rel', dx: acc.x, dy: acc.y}); acc = {x:0, y:0}; }
        function rel(dx, dy){ acc.x += dx; acc.y += dy; if (!accQueued) { accQueued = true; requestAnimationFrame(() => { accQueued = false; flushRel(); }); } }

        let one = null, two = null, ignore = false, lastTap = {t:0, x:0, y:0};
        let holdTimer = null, rightTimer = null;
        function clearTimers(){ clearTimeout(holdTimer); clearTimeout(rightTimer); holdTimer = rightTimer = null; }
        function buzz(){ if (navigator.vibrate) navigator.vibrate(10); }

        c.addEventListener('touchstart', e => {
          e.preventDefault();
          if (e.touches.length >= 2) {
            clearTimers();
            if (one) { if (one.drag === 'mouse') { flushRel(); send(mode === 'pad' ? {t:'tu'} : Object.assign({t:'u'}, norm(one.last))); } one = null; }
            if (!two) two = {d0: dist(e.touches), m0: mid(e.touches), last: mid(e.touches), z0: z, t: Date.now(), kind: null};
            return;
          }
          if (ignore) return;
          const p = pt(e.touches[0]), now = Date.now();
          const second = now - lastTap.t < 320 && Math.hypot(p.x - lastTap.x, p.y - lastTap.y) < 45;
          one = {start: p, last: p, t: now, moved: false, held: false, long: false, second: second, drag: null};
          if (mode === 'touch') {
            send(Object.assign({t:'h'}, norm(p)));
            holdTimer = setTimeout(() => { if (one && !one.moved) { one.held = true; buzz(); } }, 380);
          }
          rightTimer = setTimeout(() => {
            if (!one || one.moved || one.second) return;
            one.long = true; buzz();
            send(withMods(mode === 'pad' ? {t:'tc', b:'r'} : Object.assign({t:'r'}, norm(one.last))));
          }, 650);
        }, {passive:false});

        c.addEventListener('touchmove', e => {
          e.preventDefault();
          if (two && e.touches.length >= 2) {
            const m = mid(e.touches), d = dist(e.touches);
            if (!two.kind) {
              if (Math.abs(d / two.d0 - 1) > 0.12) two.kind = 'pinch';
              else if (Math.hypot(m.x - two.m0.x, m.y - two.m0.y) > 10) two.kind = 'scroll';
            }
            if (two.kind === 'pinch') { pan(m.x - two.last.x, m.y - two.last.y); zoomAt(m.x, m.y, two.z0 * d / two.d0); }
            else if (two.kind === 'scroll') {
              const k = macPerPx();
              send(Object.assign({t:'s', dx: (m.x - two.last.x) * k, dy: (m.y - two.last.y) * k, rel: mode === 'pad' ? 1 : 0}, norm(m)));
            }
            two.last = m; return;
          }
          if (!one || e.touches.length !== 1) return;
          const p = pt(e.touches[0]), dx = p.x - one.last.x, dy = p.y - one.last.y;
          if (!one.moved && Math.hypot(p.x - one.start.x, p.y - one.start.y) > 7) {
            one.moved = true; clearTimers();
            if (one.long) one.drag = 'none';
            else if (mode === 'pad') {
              one.drag = one.second ? 'mouse' : 'pointer';
              if (one.drag === 'mouse') send(withMods({t:'td'}));
            } else {
              one.drag = (one.held || z <= 1) ? 'mouse' : 'pan';
              if (one.drag === 'mouse') send(withMods(Object.assign({t:'d'}, norm(one.start))));
            }
          }
          if (one.moved) {
            if (mode === 'pad' && one.drag !== 'none') {
              const speed = Math.hypot(dx, dy), accel = 1 + Math.min(1.4, speed / 22);
              rel(dx * macPerPx() * accel, dy * macPerPx() * accel);
            } else if (one.drag === 'mouse') send(Object.assign({t:'m'}, norm(p)));
            else if (one.drag === 'pan') pan(dx, dy);
          }
          one.last = p;
        }, {passive:false});

        function end(e, cancelled){
          e.preventDefault();
          if (two) {
            if (e.touches.length < 2) {
              if (!two.kind && !cancelled && Date.now() - two.t < 300) {
                send(withMods(mode === 'pad' ? {t:'tc', b:'r'} : Object.assign({t:'r'}, norm(two.m0))));
                buzz();
              }
              two = null; ignore = e.touches.length > 0;
            }
            return;
          }
          if (e.touches.length === 0) ignore = false;
          clearTimers();
          if (!one) return;
          const now = Date.now();
          if (one.drag === 'mouse') { flushRel(); send(mode === 'pad' ? {t:'tu'} : Object.assign({t:'u'}, norm(one.last))); }
          else if (!one.moved && !one.long && !cancelled && now - one.t < 450) {
            const n = one.second ? 2 : 1;
            send(withMods(mode === 'pad' ? {t:'tc', n: n} : Object.assign({t:'c', n: n}, norm(one.last))));
            lastTap = n === 2 ? {t:0, x:0, y:0} : {t: now, x: one.last.x, y: one.last.y};
          }
          one = null;
        }
        c.addEventListener('touchend', e => end(e, false), {passive:false});
        c.addEventListener('touchcancel', e => end(e, true), {passive:false});

        // A mouse, for trying it in a desktop browser: clicks where it's clicked, wheel scrolls.
        let mouseDown = false;
        c.addEventListener('mousedown', e => { mouseDown = true; send(withMods(Object.assign({t: e.button === 2 ? 'r' : 'd'}, norm(pt(e))))); });
        c.addEventListener('mousemove', e => { if (mouseDown) send(Object.assign({t:'m'}, norm(pt(e)))); });
        c.addEventListener('mouseup', e => { if (mouseDown && e.button !== 2) send(Object.assign({t:'u'}, norm(pt(e)))); mouseDown = false; });
        c.addEventListener('wheel', e => { e.preventDefault(); if (e.ctrlKey) zoomAt(e.clientX, e.clientY, z * (1 - e.deltaY / 100)); else send(Object.assign({t:'s', dx: -e.deltaX, dy: -e.deltaY}, norm(pt(e)))); }, {passive:false});
        c.addEventListener('contextmenu', e => e.preventDefault());

        // ---------- Bar ----------
        // Buttons act on touchend so the keyboard (if open) keeps its focus.
        function tap(el, fn){
          let touched = 0;
          el.addEventListener('touchend', e => { e.preventDefault(); touched = Date.now(); fn(e); });
          el.addEventListener('click', e => { if (Date.now() - touched > 600) fn(e); });
        }
        function modeButton(){ $('bMode').innerHTML = mode === 'pad' ? '<small>Fare</small>' : '<small>Dokunma</small>'; }
        function modButtons(){ document.querySelectorAll('[data-m]').forEach(b => b.classList.toggle('on', mods.has(b.dataset.m))); }
        function zoomButton(){ const b = $('bZoom'); b.innerHTML = '<small>' + (z > 1.05 ? z.toFixed(1) + '×' : '1×') + '</small>'; b.classList.toggle('dim', z <= 1.05); }
        tap($('bMode'), () => {
          mode = mode === 'pad' ? 'touch' : 'pad'; store('isletMode', mode); modeButton();
          toast(mode === 'pad' ? 'Fare: parmağınla imleci gezdir, dokununca tıklar' : 'Dokunma: neresine dokunursan oraya tıklar');
        });
        tap($('bKb'), () => { if (document.activeElement === ti) ti.blur(); else { ti.value = ' '; ti.focus(); } });
        document.querySelectorAll('[data-m]').forEach(b => tap(b, () => { const m = b.dataset.m; if (mods.has(m)) mods.delete(m); else mods.add(m); modButtons(); }));
        document.querySelectorAll('[data-k]').forEach(b => tap(b, () => send(withMods({t:'key', c: b.dataset.k}))));
        document.querySelectorAll('[data-combo]').forEach(b => tap(b, () => {
          const parts = b.dataset.combo.split('+'), key = parts.pop();
          mods.clear(); modButtons();
          send({t:'key', c: key, mods: parts});
        }));
        tap($('bZoom'), () => { z = 1; clampView(); paint(); zoomButton(); });
        tap($('bScreen'), () => {
          if (screens.length < 2) { toast('Gösterilecek başka ekran yok'); return; }
          const i = screens.findIndex(s => s.id === screen), next = screens[(i + 1) % screens.length];
          send({t:'screen', id: next.id}); toast(next.name);
          z = 1; zoomButton();
        });
        tap($('bQ'), () => {
          const next = qualities[(qualities.indexOf(quality) + 1) % qualities.length];
          send({t:'quality', q: next}); toast('Görüntü: ' + qTitle[next] + (next === 'smooth' ? ' (dışarıdayken iyi)' : ''));
        });
        tap($('bCur'), () => {
          if (!canCurtain) { toast("Perde yalnızca Mac'in kendi ekranında açılır"); return; }
          send({t:'curtain', v: !curtain}); toast(curtain ? 'Perde kalkıyor' : "Mac'in ekranı kararıyor; sen görmeye devam edersin");
        });
        function help(show){ $('help').style.display = show ? 'flex' : 'none'; if (!show) store('isletHelpSeen', '1'); }
        tap($('bHelp'), () => help(true));
        tap($('helpOk'), () => help(false));
        tap($('bHide'), () => { bar.style.display = 'none'; handle.style.display = 'block'; });
        tap(handle, () => { bar.style.display = 'flex'; handle.style.display = 'none'; });

        // ---------- Keyboard ----------
        ti.addEventListener('focus', () => $('bKb').classList.add('on'));
        ti.addEventListener('blur', () => $('bKb').classList.remove('on'));
        ti.addEventListener('input', e => {
          if (e.inputType === 'deleteContentBackward') send(withMods({t:'key', c:'backspace'}));
          else {
            const text = e.data || ti.value.replace(/^ /, '');
            if (text) {
              if (mods.size && text.length === 1) send(withMods({t:'key', c: text}));
              else send({t:'k', s: text});
            }
          }
          ti.value = ' ';
        });
        ti.addEventListener('keydown', e => {
          const map = {Enter:'enter', Tab:'tab', Escape:'esc', ArrowLeft:'left', ArrowRight:'right', ArrowUp:'up', ArrowDown:'down'};
          if (map[e.key]) { e.preventDefault(); send(withMods({t:'key', c: map[e.key]})); }
        });

        // Only a turn of the phone matters to the Mac; the on-screen keyboard doesn't.
        addEventListener('resize', () => {
          fit();
          const now = innerWidth > innerHeight;
          if (now !== landscape) { landscape = now; setTimeout(() => send(Object.assign({t:'size'}, size())), 350); }
        });

        // Keep the iPhone awake while it's in use; wake the Mac when coming back.
        async function wake(){ try { if (navigator.wakeLock) await navigator.wakeLock.request('screen'); } catch(_) {} }
        document.addEventListener('visibilitychange', () => {
          if (document.visibilityState === 'visible') { wake(); if (!ws) connect(); else send({t:'wake'}); }
        });
        modeButton(); zoomButton(); wake(); fit(); connect();
        if (!store('isletHelpSeen')) help(true);
        })();
        </script>
        </body>
        </html>
        """
    }

    static func manifest(token: String) -> String {
        """
        {"name":"Mac","short_name":"Mac","start_url":"/?k=\(token)","display":"fullscreen","orientation":"any",\
        "background_color":"#000000","theme_color":"#000000","icons":[{"src":"/icon.png","sizes":"512x512","type":"image/png"}]}
        """
    }

    static let forbidden = """
    <!doctype html><html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Mac Ekranı</title></head><body style="background:#000;color:#fff;font:16px -apple-system,system-ui;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;text-align:center;padding:24px">
    <div><b>Bağlantı anahtarı geçersiz</b><p style="color:#999">Mac'te Islet › Ayarlar › iPhone'dan Mac'e bölümündeki karekodu yeniden okut.</p></div></body></html>
    """
}
