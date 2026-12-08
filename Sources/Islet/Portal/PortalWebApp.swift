import Foundation

/// The iPhone side of the Portal: a single page served by Islet on the local network.
/// Open it from the QR code, then "Add to Home Screen" to use it like an app.
enum PortalWebApp {
    static func page(token: String, macName: String) -> String {
        html
            .replacingOccurrences(of: "__TOKEN__", with: token)
            .replacingOccurrences(of: "__MAC__", with: escape(macName))
    }

    static func manifest(token: String) -> String {
        """
        {"name":"Islet Portal","short_name":"Portal","start_url":"/?k=\(token)","display":"standalone",\
        "background_color":"#05060a","theme_color":"#05060a","icons":[{"src":"/icon.png","sizes":"180x180","type":"image/png"}]}
        """
    }

    static let forbidden = """
    <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <body style="background:#05060a;color:#fff;font:17px -apple-system;display:grid;place-items:center;height:90vh;text-align:center">
    <div><div style="font-size:54px">🔒</div><p>Bu bağlantı geçersiz.<br>Mac'teki Islet'ten QR kodunu yeniden okut.</p></div>
    """

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let html = #"""
<!doctype html>
<html lang="tr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover,user-scalable=no">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="Portal">
<meta name="theme-color" content="#05060a">
<link rel="apple-touch-icon" href="/icon.png">
<link rel="manifest" href="/manifest.json?k=__TOKEN__">
<title>Islet Portal</title>
<style>
:root{--p:0;--accent:#7dd3fc}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent;-webkit-user-select:none;user-select:none}
html,body{margin:0;height:100%;background:#05060a;color:#fff;font-family:-apple-system,BlinkMacSystemFont,sans-serif;overflow:hidden;overscroll-behavior:none}
body{background:radial-gradient(120% 70% at 50% 0%,#141a33 0%,#05060a 60%)}
#stars{position:fixed;inset:0;pointer-events:none;opacity:.55;background-image:
 radial-gradient(1px 1px at 12% 22%,#fff8,transparent),radial-gradient(1px 1px at 78% 12%,#fff6,transparent),
 radial-gradient(1.5px 1.5px at 33% 64%,#fff5,transparent),radial-gradient(1px 1px at 88% 48%,#fff7,transparent),
 radial-gradient(1px 1px at 55% 35%,#fff5,transparent),radial-gradient(1px 1px at 20% 85%,#fff4,transparent)}
#top{position:absolute;top:calc(env(safe-area-inset-top) + 18px);left:0;right:0;display:flex;flex-direction:column;align-items:center}
#portal{position:relative;width:190px;height:190px}
#portal .glow{position:absolute;inset:-30px;border-radius:50%;background:conic-gradient(from 0deg,#38bdf8,#a78bfa,#f472b6,#fb923c,#38bdf8);filter:blur(34px);opacity:.55;animation:spin 7s linear infinite}
#portal .ring{position:absolute;inset:0;border-radius:50%;background:conic-gradient(from 0deg,#38bdf8,#a78bfa,#f472b6,#fb923c,#38bdf8);animation:spin 4s linear infinite;
 -webkit-mask:radial-gradient(circle,transparent 60%,#000 61%,#000 70%,transparent 71%);mask:radial-gradient(circle,transparent 60%,#000 61%,#000 70%,transparent 71%)}
#portal .swirl{position:absolute;inset:22%;border-radius:50%;background:radial-gradient(circle at 50% 50%,#0b1024 0%,#05060a 70%);box-shadow:inset 0 0 40px #7c3aed66,inset 0 0 12px #38bdf866;overflow:hidden}
#portal .swirl::after{content:"";position:absolute;inset:-40%;background:conic-gradient(from 0deg,transparent,#38bdf833,transparent 30%,#a78bfa33,transparent 60%,#f472b633,transparent);animation:spin 2.6s linear infinite reverse}
#portal .prog{position:absolute;inset:-8px;border-radius:50%;background:conic-gradient(#fff calc(var(--p)*1turn),transparent 0);opacity:0;transition:opacity .3s;
 -webkit-mask:radial-gradient(circle,transparent 66%,#000 67%,#000 69%,transparent 70%);mask:radial-gradient(circle,transparent 66%,#000 67%,#000 69%,transparent 70%)}
#portal.busy .prog{opacity:.95}
#portal .icon{position:absolute;inset:0;display:grid;place-items:center;z-index:2}
#portal .icon svg{width:46px;height:46px;opacity:.9;filter:drop-shadow(0 0 8px #38bdf8aa)}
#portal.gulp{animation:gulp .5s ease}
#portal.done .glow{opacity:.95;filter:blur(40px)}
@keyframes spin{to{transform:rotate(1turn)}}
@keyframes gulp{0%{transform:scale(1)}35%{transform:scale(1.14)}70%{transform:scale(.96)}100%{transform:scale(1)}}
#mac{margin-top:14px;font-size:15px;font-weight:600;letter-spacing:.2px;opacity:.92}
#status{margin-top:3px;font-size:12.5px;color:#9aa3b8;min-height:16px;text-align:center;padding:0 24px}
#stage{position:absolute;left:0;right:0;top:calc(env(safe-area-inset-top) + 300px);bottom:calc(env(safe-area-inset-bottom) + 190px);display:grid;place-items:center}
.card{position:absolute;width:min(62vw,250px);aspect-ratio:3/4;border-radius:26px;background:#141826;overflow:hidden;touch-action:none;
 box-shadow:0 18px 50px #000a,0 0 0 1px #ffffff14;transition:transform .35s cubic-bezier(.2,.8,.2,1),opacity .35s;will-change:transform}
.card img,.card video{width:100%;height:100%;object-fit:cover;pointer-events:none}
.card .meta{position:absolute;left:0;right:0;bottom:0;padding:26px 14px 12px;background:linear-gradient(transparent,#000c);font-size:13px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.card .doc{display:flex;flex-direction:column;align-items:center;justify-content:center;height:100%;gap:10px;padding:16px;text-align:center}
.card .doc .big{font-size:58px}
.card .doc .txt{font-size:15px;line-height:1.35;color:#dde3f0;display:-webkit-box;-webkit-line-clamp:8;-webkit-box-orient:vertical;overflow:hidden;word-break:break-word}
.card .x{position:absolute;top:10px;right:10px;width:30px;height:30px;border-radius:15px;background:#0009;display:grid;place-items:center;font-size:15px;z-index:3}
#empty{color:#7f889e;text-align:center;font-size:15px;line-height:1.5;padding:0 40px}
#empty b{color:#fff}
#hint{position:absolute;left:0;right:0;bottom:calc(env(safe-area-inset-bottom) + 160px);text-align:center;font-size:13px;color:#9aa3b8;opacity:0;transition:opacity .3s}
#hint.on{opacity:1}
#inbox{position:absolute;left:0;right:0;bottom:calc(env(safe-area-inset-bottom) + 96px);display:flex;gap:10px;overflow-x:auto;padding:0 16px;scrollbar-width:none}
#inbox::-webkit-scrollbar{display:none}
.chip{flex:0 0 auto;display:flex;align-items:center;gap:8px;max-width:220px;padding:9px 12px;border-radius:16px;background:#ffffff12;border:1px solid #ffffff1c;font-size:13px;animation:pop .5s cubic-bezier(.2,1.4,.4,1)}
.chip span{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.chip .new{width:7px;height:7px;border-radius:4px;background:var(--accent);flex:0 0 auto}
@keyframes pop{from{transform:translateY(-140px) scale(.3);opacity:0}to{transform:none;opacity:1}}
#bar{position:absolute;left:12px;right:12px;bottom:calc(env(safe-area-inset-bottom) + 16px);display:flex;gap:10px}
#bar button{flex:1;height:64px;border:0;border-radius:20px;background:#ffffff14;color:#fff;font:600 13px -apple-system,BlinkMacSystemFont,sans-serif;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:5px;
 backdrop-filter:blur(20px);-webkit-backdrop-filter:blur(20px);box-shadow:0 0 0 1px #ffffff1a inset}
#bar button:active{transform:scale(.96);background:#ffffff22}
#bar svg{width:22px;height:22px}
.sheet{position:fixed;inset:0;background:#000a;display:none;align-items:flex-end;z-index:20}
.sheet.on{display:flex}
.sheet .panel{width:100%;background:#12151f;border-radius:26px 26px 0 0;padding:18px 16px calc(env(safe-area-inset-bottom) + 16px);animation:up .3s ease}
@keyframes up{from{transform:translateY(100%)}to{transform:none}}
.sheet textarea{width:100%;height:150px;border-radius:14px;border:1px solid #ffffff22;background:#0a0c14;color:#fff;font:16px -apple-system,BlinkMacSystemFont,sans-serif;padding:12px;-webkit-user-select:text;user-select:text}
.sheet .row{display:flex;gap:10px;margin-top:12px}
.sheet .row button{flex:1;height:50px;border-radius:15px;border:0;font:600 16px -apple-system,BlinkMacSystemFont,sans-serif;background:#ffffff18;color:#fff}
.sheet .row button.primary{background:linear-gradient(135deg,#38bdf8,#a78bfa)}
.sheet h3{margin:4px 2px 12px;font-size:17px}
.sheet .view{max-height:60vh;overflow:auto;border-radius:14px;background:#0a0c14;padding:12px;font-size:15px;line-height:1.4;-webkit-user-select:text;user-select:text;word-break:break-word}
.sheet .view img,.sheet .view video{width:100%;border-radius:10px;-webkit-user-select:auto;-webkit-touch-callout:default}
.small{font-size:12.5px;color:#9aa3b8;margin-top:8px;text-align:center}
#toast{position:fixed;left:50%;top:calc(env(safe-area-inset-top) + 8px);transform:translate(-50%,-80px);background:#1c2133ee;padding:10px 16px;border-radius:14px;font-size:14px;font-weight:600;transition:transform .35s cubic-bezier(.2,1.2,.4,1);z-index:30;white-space:nowrap}
#toast.on{transform:translate(-50%,0)}
#a2hs{position:fixed;left:14px;right:14px;top:calc(env(safe-area-inset-top) + 300px);z-index:5;display:none;padding:10px 14px;border-radius:14px;background:#ffffff10;border:1px solid #ffffff1a;font-size:12.5px;color:#c5cbe0;text-align:center}
</style>
</head>
<body>
<div id="stars"></div>
<div id="top">
  <div id="portal">
    <div class="glow"></div><div class="ring"></div><div class="swirl"></div><div class="prog"></div>
    <div class="icon"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="5" width="16" height="11" rx="1.6"/><path d="M2 19h20"/></svg></div>
  </div>
  <div id="mac">__MAC__</div>
  <div id="status">Bağlanıyor…</div>
</div>
<div id="a2hs">Uygulama gibi kullanmak için: <b>Paylaş</b> › <b>Ana Ekrana Ekle</b></div>
<div id="stage"><div id="empty">Bir şey seç, kartı <b>tut ve yukarı fırlat</b> —<br>portaldan Mac'ine geçsin.</div></div>
<div id="hint">Yukarı fırlat ↑</div>
<div id="inbox"></div>
<div id="bar">
  <button id="bMedia"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="16" rx="3"/><circle cx="9" cy="10" r="2"/><path d="M21 16l-5-5-9 9"/></svg>Fotoğraf & Video</button>
  <button id="bFile"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/></svg>Dosya</button>
  <button id="bText"><svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M10 14a4 4 0 0 0 5.66 0l3-3a4 4 0 0 0-5.66-5.66l-1 1"/><path d="M14 10a4 4 0 0 0-5.66 0l-3 3a4 4 0 0 0 5.66 5.66l1-1"/></svg>Metin & Bağlantı</button>
</div>
<input type="file" id="pickMedia" accept="image/*,video/*" multiple hidden>
<input type="file" id="pickFile" multiple hidden>
<div class="sheet" id="textSheet"><div class="panel">
  <h3>Metin veya bağlantı</h3>
  <textarea id="textIn" placeholder="Buraya yapıştır (uzun bas › Yapıştır)"></textarea>
  <div class="row"><button id="tCancel">Vazgeç</button><button class="primary" id="tAdd">Karta ekle</button></div>
</div></div>
<div class="sheet" id="viewSheet"><div class="panel">
  <h3 id="vTitle"></h3><div class="view" id="vBody"></div>
  <div class="small" id="vHint"></div>
  <div class="row"><button id="vClose">Kapat</button><button class="primary" id="vAct">Kopyala</button></div>
</div></div>
<div id="toast"></div>
<script>
(function(){
var K=new URLSearchParams(location.search).get('k')||localStorage.getItem('isletKey')||'';
if(K)localStorage.setItem('isletKey',K);
var $=function(id){return document.getElementById(id)};
var portal=$('portal'),stage=$('stage'),statusEl=$('status'),hint=$('hint'),inboxEl=$('inbox');
var queue=[],sending=false,seen=JSON.parse(localStorage.getItem('isletSeen')||'[]');
if(!navigator.standalone){$('a2hs').style.display='block';setTimeout(function(){$('a2hs').style.display='none'},9000)}

function api(path){return path+(path.indexOf('?')<0?'?':'&')+'k='+encodeURIComponent(K)}
function toast(t){var el=$('toast');el.textContent=t;el.classList.add('on');clearTimeout(toast.t);toast.t=setTimeout(function(){el.classList.remove('on')},2200)}
function setStatus(t){statusEl.textContent=t}
function fmtSize(n){if(n<1024)return n+' B';if(n<1048576)return (n/1024).toFixed(0)+' KB';if(n<1073741824)return (n/1048576).toFixed(1)+' MB';return (n/1073741824).toFixed(2)+' GB'}

// ---- Cards ----
function addItems(items){items.forEach(function(it){queue.push(it)});render()}
function render(){
  if(queue.length)$('a2hs').style.display='none';
  stage.querySelectorAll('.card').forEach(function(c){c.remove()});
  $('empty').style.display=queue.length?'none':'block';
  hint.classList.toggle('on',queue.length>0);
  var shown=queue.slice(0,3);
  for(var i=shown.length-1;i>=0;i--){stage.appendChild(makeCard(shown[i],i))}
}
function makeCard(it,depth){
  var c=document.createElement('div');c.className='card';
  c.style.transform='translateY('+(depth*-14)+'px) scale('+(1-depth*0.06)+')';
  c.style.opacity=depth>1?.5:1;c.style.zIndex=10-depth;
  if(it.kind==='image'){var im=document.createElement('img');im.src=it.preview;c.appendChild(im)}
  else if(it.kind==='video'){var v=document.createElement('video');v.src=it.preview+'#t=0.1';v.muted=true;v.playsInline=true;v.preload='metadata';c.appendChild(v)}
  else{var d=document.createElement('div');d.className='doc';d.innerHTML='<div class="big">'+(it.kind==='text'?(isLink(it.text)?'🔗':'📝'):'📄')+'</div>';
    var t=document.createElement('div');t.className='txt';t.textContent=it.kind==='text'?it.text:it.name;d.appendChild(t);c.appendChild(d)}
  if(it.kind!=='text'){var m=document.createElement('div');m.className='meta';m.textContent=it.name+' · '+fmtSize(it.size);c.appendChild(m)}
  if(depth===0){
    var x=document.createElement('div');x.className='x';x.textContent='✕';
    x.addEventListener('pointerdown',function(e){e.stopPropagation()});
    x.addEventListener('click',function(e){e.stopPropagation();queue.shift();render()});c.appendChild(x);
    attachGesture(c,it)
  }
  return c
}
function isLink(t){return /^(https?:\/\/|www\.)\S+$/i.test((t||'').trim())}
function attachGesture(c,it){
  var start=null,pts=[];
  c.addEventListener('pointerdown',function(e){start={x:e.clientX,y:e.clientY};pts=[{y:e.clientY,t:performance.now()}];c.setPointerCapture(e.pointerId);c.style.transition='none'});
  c.addEventListener('pointermove',function(e){if(!start)return;var dx=e.clientX-start.x,dy=e.clientY-start.y;
    pts.push({y:e.clientY,t:performance.now()});if(pts.length>8)pts.shift();
    var s=1-Math.max(0,-dy)/1600;c.style.transform='translate('+dx+'px,'+dy+'px) rotate('+(dx/18)+'deg) scale('+s+')';
    portal.style.transform='scale('+(1+Math.min(0.12,Math.max(0,-dy)/1800))+')'});
  function end(e){if(!start)return;var dy=e.clientY-start.y,dx=e.clientX-start.x;var now=performance.now();
    var recent=pts.filter(function(p){return now-p.t<120});var vy=recent.length>1?(recent[recent.length-1].y-recent[0].y)/Math.max(1,recent[recent.length-1].t-recent[0].t):0;
    start=null;portal.style.transform='';
    if(vy<-0.55||dy<-window.innerHeight*0.26){throwCard(c,it,dx)}else{c.style.transition='';c.style.transform='none'}}
  c.addEventListener('pointerup',end);c.addEventListener('pointercancel',end);
}
function throwCard(c,it,dx){
  var pr=portal.getBoundingClientRect(),cr=c.getBoundingClientRect();
  var tx=(pr.left+pr.width/2)-(cr.left+cr.width/2),ty=(pr.top+pr.height/2)-(cr.top+cr.height/2);
  var cur=new DOMMatrix(getComputedStyle(c).transform);
  c.style.transition='transform .5s cubic-bezier(.55,0,.8,.3),opacity .5s ease-in';
  c.style.transform='translate('+(cur.m41+tx)+'px,'+(cur.m42+ty)+'px) rotate('+(dx>0?540:-540)+'deg) scale(.05)';
  c.style.opacity='0';
  setTimeout(function(){portal.classList.remove('gulp');void portal.offsetWidth;portal.classList.add('gulp')},380);
  queue.shift();
  setTimeout(render,520);
  send(it);
}

// ---- Sending ----
var outbox=[];
function send(it){outbox.push(it);pump()}
function pump(){
  if(sending||!outbox.length)return;sending=true;var it=outbox.shift();
  portal.classList.add('busy');portal.style.setProperty('--p',0);
  var done=function(ok){sending=false;portal.classList.remove('busy');
    if(ok){portal.classList.add('done');setTimeout(function(){portal.classList.remove('done')},700);toast('Mac\'e geçti ✓');setStatus('Hazır')}
    else{toast('Gönderilemedi — aynı Wi-Fi\'da mısın?');setStatus('Mac\'e ulaşılamıyor')}
    pump()};
  if(it.kind==='text'){
    fetch(api('/api/text'),{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({text:it.text})})
      .then(function(r){done(r.ok)}).catch(function(){done(false)});return}
  var x=new XMLHttpRequest();x.open('POST',api('/api/upload'));
  x.setRequestHeader('X-Filename',encodeURIComponent(it.name));
  x.setRequestHeader('Content-Type',it.file.type||'application/octet-stream');
  x.upload.onprogress=function(e){if(e.lengthComputable){portal.style.setProperty('--p',e.loaded/e.total);setStatus('Gönderiliyor… %'+Math.round(e.loaded/e.total*100))}};
  x.onload=function(){done(x.status===200)};x.onerror=function(){done(false)};
  x.send(it.file);
}

// ---- Pickers ----
function fromFiles(list){var out=[];for(var i=0;i<list.length;i++){var f=list[i];
  var kind=f.type.indexOf('image/')===0?'image':(f.type.indexOf('video/')===0?'video':'file');
  out.push({kind:kind,file:f,name:f.name||('dosya-'+Date.now()),size:f.size,preview:(kind==='file'?'':URL.createObjectURL(f))})}
  addItems(out)}
$('bMedia').onclick=function(){$('pickMedia').click()};
$('bFile').onclick=function(){$('pickFile').click()};
$('pickMedia').onchange=function(e){fromFiles(e.target.files);e.target.value=''};
$('pickFile').onchange=function(e){fromFiles(e.target.files);e.target.value=''};
$('bText').onclick=function(){$('textSheet').classList.add('on');setTimeout(function(){$('textIn').focus()},100)};
$('tCancel').onclick=function(){$('textSheet').classList.remove('on')};
$('tAdd').onclick=function(){var t=$('textIn').value.trim();if(t){addItems([{kind:'text',text:t,name:'Metin',size:t.length}])}$('textIn').value='';$('textSheet').classList.remove('on')};

// ---- From the Mac ----
function poll(){
  if(document.visibilityState!=='visible')return;
  fetch(api('/api/outbox')).then(function(r){if(r.status===403){setStatus('Bağlantı geçersiz — QR kodunu yeniden okut');return null}return r.json()})
  .then(function(d){if(!d)return;setStatus(d.items.length?'Hazır · Mac\'ten '+d.items.length+' öğe':'Hazır');
    inboxEl.innerHTML='';d.items.slice().reverse().forEach(function(it){var isNew=seen.indexOf(it.id)<0;
      var chip=document.createElement('div');chip.className='chip';
      chip.innerHTML=(isNew?'<i class="new"></i>':'')+'<b>'+(it.kind==='text'?'📝':it.kind==='image'?'🖼️':it.kind==='video'?'🎬':'📄')+'</b>';
      var sp=document.createElement('span');sp.textContent=it.kind==='text'?it.text:it.name;chip.appendChild(sp);
      if(!isNew)chip.style.animation='none';
      chip.onclick=function(){openItem(it)};inboxEl.appendChild(chip);
      if(isNew){seen.push(it.id);portal.classList.remove('gulp');void portal.offsetWidth;portal.classList.add('gulp');toast('Mac\'ten geldi: '+(it.kind==='text'?'metin':it.name))}});
    localStorage.setItem('isletSeen',JSON.stringify(seen.slice(-200)))})
  .catch(function(){setStatus('Mac\'e ulaşılamıyor — aynı Wi-Fi\'da mısın?')})
}
function openItem(it){
  var body=$('vBody'),act=$('vAct');body.innerHTML='';$('vHint').textContent='';
  var url=api('/api/outbox/file?id='+it.id);
  if(it.kind==='text'){$('vTitle').textContent='Mac\'ten metin';body.textContent=it.text;act.textContent='Kopyala';
    act.onclick=function(){var ta=document.createElement('textarea');ta.value=it.text;document.body.appendChild(ta);ta.select();document.execCommand('copy');ta.remove();toast('Kopyalandı')}}
  else if(it.kind==='image'){$('vTitle').textContent=it.name;var im=document.createElement('img');im.src=url;body.appendChild(im);
    $('vHint').textContent='Fotoğraflara kaydetmek için görsele uzun bas';act.textContent='Aç';act.onclick=function(){window.open(url,'_blank')}}
  else if(it.kind==='video'){$('vTitle').textContent=it.name;var v=document.createElement('video');v.src=url;v.controls=true;v.playsInline=true;body.appendChild(v);
    $('vHint').textContent='Kaydetmek için Aç › Paylaş › Videoyu Kaydet';act.textContent='Aç';act.onclick=function(){window.open(url,'_blank')}}
  else{window.open(url,'_blank');return}
  $('viewSheet').classList.add('on')
}
$('vClose').onclick=function(){$('viewSheet').classList.remove('on');$('vBody').innerHTML=''};

fetch(api('/api/hello'),{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({name:/iPad/.test(navigator.userAgent)?'iPad':'iPhone'})})
  .then(function(r){setStatus(r.ok?'Hazır':(r.status===403?'Bağlantı geçersiz — QR kodunu yeniden okut':'Hata'))}).catch(function(){setStatus('Mac\'e ulaşılamıyor — aynı Wi-Fi\'da mısın?')});
poll();setInterval(poll,2500);
document.addEventListener('visibilitychange',poll);
})();
</script>
</body>
</html>
"""#
}
