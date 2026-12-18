// Uji perilaku skrip JS HAR (har_capture.dart) tanpa Flutter: node tool/har_js_check.js [path/har_capture.dart]
const fs = require('fs'), vm = require('vm'), assert = require('assert');
const src = fs.readFileSync(process.argv[2] || 'lib/services/har_capture.dart', 'utf8');
const grab = (name) => {
  const m = src.match(new RegExp(name + " = r'''([\\s\\S]*?)''';"));
  assert(m, 'tidak menemukan ' + name);
  return m[1];
};
const SLOT = '_slot12345678abcd', TOKEN = 'deadbeefdeadbeefdeadbeefdeadbeef';
const INSTALL = grab('_install').replace('__SLOT__', SLOT).replace('__TOKEN__', TOKEN);
const UNINSTALL = grab('_uninstall').replace('__SLOT__', SLOT);

function freshWindow() {
  const ctx = vm.createContext({ URL, URLSearchParams, FormData, Blob, File, TextDecoder, Uint8Array, ArrayBuffer, console, setTimeout, clearTimeout, queueMicrotask });
  vm.runInContext(`
    var window = this; var location = { href: 'https://site.test/p' };
    var msgs = [];
    window.flutter_inappwebview = { callHandler: function (n, s) { msgs.push(JSON.parse(s)); } };
    function H(o) { this.m = new Map(Object.entries(o || {}).map(function (e) { return [e[0].toLowerCase(), e[1]]; })); }
    H.prototype.forEach = function (cb) { this.m.forEach(function (v, k) { cb(v, k); }); };
    H.prototype.get = function (k) { var v = this.m.get(k.toLowerCase()); return v === undefined ? null : v; };
    function Res(status, headers, body) { this.status = status; this.headers = new H(headers); this._b = body; }
    Res.prototype.clone = function () { window.cloneCalls++; return this; };
    Res.prototype.text = function () { return Promise.resolve(this._b); };
    window.cloneCalls = 0;
    window.document = { readyState: 'loading', contentType: 'text/html' };
    window.__perf = [];
    window.performance = { timeOrigin: 1000, getEntriesByName: function () { return window.__perf; }, getEntriesByType: function (t) { return t === 'navigation' ? [{ startTime: 0, duration: 123.4, responseStatus: 200, encodedBodySize: 900 }] : []; } };
    window._ev = [];
    window.addEventListener = function (t, f) { window._ev.push([t, f]); };
    function Navigator() {}
    Navigator.prototype.sendBeacon = function sendBeacon(u, d) { return true; };
    var navigator = new Navigator();
    function WebSocket(url) { this.url = url; this._l = {}; WebSocket.last = this; }
    WebSocket.CONNECTING = 0; WebSocket.OPEN = 1;
    WebSocket.prototype.addEventListener = function (t, f) { (this._l[t] || (this._l[t] = [])).push(f); };
    WebSocket.prototype.send = function send(d) {};
    WebSocket.prototype.fire = function (t, e) { (this._l[t] || []).forEach(function (f) { f(e || {}); }); };
    window.__nextRes = null;
    function PerformanceObserver(cb) { this.cb = cb; this.dis = false; window.__po = this; }
    PerformanceObserver.prototype.observe = function (o) { this.opts = o; };
    PerformanceObserver.prototype.disconnect = function () { this.dis = true; };
    window.fetch = function fetch(input) {
      if (window.__nextRes) { var nr = window.__nextRes; window.__nextRes = null; return Promise.resolve(nr); }
      if (String(input).indexOf('fail') >= 0) return Promise.reject(new Error('net'));
      return Promise.resolve(new Res(200, { 'Content-Type': 'application/json', ETag: 'x1' }, '{"ok":true}'));
    };
    function XMLHttpRequest() { this._l = []; }
    XMLHttpRequest.prototype.open = function open(m, u) { this.status = 0; };
    XMLHttpRequest.prototype.setRequestHeader = function setRequestHeader(k, v) {};
    XMLHttpRequest.prototype.addEventListener = function (t, f) { this._l.push(f); };
    XMLHttpRequest.prototype.getAllResponseHeaders = function () { return 'Content-Type: application/json\\r\\nETag: abc\\r\\nSet-Cookie: s=1\\r\\n'; };
    XMLHttpRequest.prototype.getResponseHeader = function (k) { return k.toLowerCase() === 'content-type' ? 'application/json' : null; };
    XMLHttpRequest.prototype.send = function send() { var x = this; x.status = 200; x.responseText = '{"a":1}'; Promise.resolve().then(function () { x._l.forEach(function (f) { f(); }); }); };
  `, ctx);
  return ctx;
}
const run = (ctx, code) => vm.runInContext(code, ctx);
const plain = (v) => JSON.parse(JSON.stringify(v));
const tick = () => new Promise((r) => setTimeout(r, 140)); // fin() menunggu 100 ms bila Resource Timing belum ada
let n = 0; const ok = (name) => console.log('  ok', ++n, name);

(async () => {
  // --- 1. header fetch: objek biasa, Headers, array pasangan, Request ---
  let c = freshWindow();
  run(c, `var origFetch = fetch, origNts = Function.prototype.toString, origFetchStr = fetch.toString(),
          origOpen = XMLHttpRequest.prototype.open;`);
  run(c, INSTALL); run(c, INSTALL); // dua kali: harus idempoten
  await run(c, `fetch('https://a.test/x?token=1', { headers: { 'Content-Type': 'application/json', Authorization: 'Bearer z' } })`);
  await run(c, `fetch('https://a.test/y', { headers: new H({ 'content-type': 'text/plain', 'X-Secret': 'no' }) })`);
  await run(c, `fetch('https://a.test/z', { headers: [['Accept-Encoding','x'],['content-type','a/b']] })`);
  await run(c, `fetch({ url: 'https://a.test/r', method: 'PUT', headers: new H({ 'Content-Type': 'application/json' }) })`);
  await tick();
  const msgs = plain(run(c, 'msgs'));
  assert.strictEqual(msgs.length, 4, 'tepat 4 entri (tidak ganda): ' + msgs.length); ok('install dua kali tidak membungkus ganda');
  const names = (i) => msgs[i].data.qh.map((h) => h.name.toLowerCase());
  assert.deepStrictEqual(names(0), ['content-type']); ok('header objek biasa tercatat, Authorization dibuang');
  assert.deepStrictEqual(names(1), ['content-type']); ok('header instance Headers tercatat');
  assert.deepStrictEqual(names(2), ['content-type']); ok('header array pasangan tercatat');
  assert.deepStrictEqual(names(3), ['content-type']); assert.strictEqual(msgs[3].data.m, 'PUT'); ok('fetch(Request) membawa header + method');
  assert(msgs[0].data.u.includes('token=%5Bredacted%5D') || msgs[0].data.u.includes('token=[redacted]')); ok('URL disamarkan di sisi JS');
  assert.strictEqual(msgs[0].data.rh.map((h) => h.name.toLowerCase()).sort().join(), 'content-type,etag'); ok('header respons fetch');

  // --- 2. XHR: regex pemisah baris ---
  await run(c, `new Promise(function (res) { var x = new XMLHttpRequest(); x.open('POST', 'https://a.test/xhr'); x.setRequestHeader('Content-Type', 'application/json'); x.setRequestHeader('Authorization', 'q'); x.addEventListener('loadend', function(){ setTimeout(res, 1); }); x.send('{"k":1}'); })`);
  await tick();
  const xm = plain(run(c, 'msgs')).slice(-1)[0].data;
  assert.strictEqual(xm.rh.map((h) => h.name.toLowerCase()).sort().join(), 'content-type,etag'); ok('XHR: header respons terpisah per baris CRLF (bug regex lama diperbaiki)');
  assert.deepStrictEqual(xm.qh.map((h) => h.name), ['Content-Type']); ok('XHR: header request tanpa Authorization');
  assert.strictEqual(xm.qb, '{"k":1}'); assert.strictEqual(xm.u, 'https://a.test/xhr'); ok('XHR: body dan URL tercatat');

  // --- 3. token tidak bocor ke halaman ---
  assert.strictEqual(run(c, 'window.__wrtHarActive'), undefined);
  const leaks = run(c, `
    (function(){ var found = [];
      Object.getOwnPropertyNames(window).forEach(function(k){
        try { var v = window[k];
          if (typeof v === 'string' && v.indexOf('${TOKEN}') >= 0) found.push(k);
          if (k === '${SLOT}') Object.keys(v).forEach(function(kk){ if (typeof v[kk] === 'string' && v[kk].indexOf('${TOKEN}') >= 0) found.push(k+'.'+kk); });
        } catch(e){} });
      return found; })()`);
  assert.deepStrictEqual(plain(leaks), []); ok('token tidak ada di properti window maupun di objek slot');
  assert.strictEqual(run(c, `Object.keys(window).indexOf('${SLOT}')`), -1); ok('slot tidak enumerable');
  assert.strictEqual(run(c, `Object.getOwnPropertyNames(window).some(function(k){return /wrtHar/i.test(k)})`), false); ok('tidak ada nama properti __wrtHar*');
  assert.strictEqual(run(c, `Object.keys(new XMLHttpRequest()).join()`), '_l'); ok('instance XHR tidak diberi properti tambahan (hanya _l milik stub)');

  // --- 4. kamuflase fungsi ---
  assert.strictEqual(run(c, 'fetch.toString() === origFetchStr'), true); ok('fetch.toString() sama dengan aslinya');
  assert.strictEqual(run(c, `fetch.name === 'fetch' && fetch.length === origFetch.length`), true); ok('fetch.name dan fetch.length disamakan');
  assert.strictEqual(run(c, `fetch.hasOwnProperty('prototype')`), false); ok('pembungkus tanpa properti prototype (seperti fungsi native)');
  assert.strictEqual(run(c, `XMLHttpRequest.prototype.open !== origOpen && XMLHttpRequest.prototype.open.toString() === origOpen.toString()`), true); ok('XHR.open.toString() sama dengan aslinya');
  assert.strictEqual(run(c, `Function.prototype.toString.toString() === origNts.toString()`), true); ok('toString yang dipatch pun menyamar sebagai aslinya');
  assert.strictEqual(run(c, `Object.getOwnPropertyNames(fetch).sort().join()`), 'length,name'); ok('properti milik fetch hanya length,name (sama seperti fetch native)');

  // --- 5. JSON.stringify yang dipalsukan halaman tidak mengubah kiriman ---
  run(c, `window.__stolen = []; var _js = JSON.stringify; JSON.stringify = function (v) { window.__stolen.push(v); return _js(v); };`);
  const before = plain(run(c, 'msgs')).length;
  await run(c, `fetch('https://a.test/after-hook')`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, before + 1);
  assert.strictEqual(run(c, `window.__stolen.some(function(v){ return v && v.t; })`), false); ok('JSON.stringify palsu di halaman tidak melihat token');

  // --- 6. fetch gagal: entri s:0 dan error tetap dilempar ---
  c = freshWindow(); run(c, INSTALL);
  let threw = false;
  try { await run(c, `fetch('https://a.test/fail')`); } catch (e) { threw = e.message === 'net'; }
  await tick();
  assert(threw); const fm = plain(run(c, 'msgs'));
  assert.strictEqual(fm.length, 1); assert.strictEqual(fm[0].data.s, 0); ok('fetch gagal: error dilempar ulang dan tercatat status 0');

  // --- 7. uninstall mengembalikan semuanya ---
  c = freshWindow();
  run(c, `var of = fetch, oo = XMLHttpRequest.prototype.open, os = XMLHttpRequest.prototype.send, oh = XMLHttpRequest.prototype.setRequestHeader, onts = Function.prototype.toString;`);
  run(c, INSTALL); run(c, UNINSTALL);
  assert.strictEqual(run(c, `fetch === of && XMLHttpRequest.prototype.open === oo && XMLHttpRequest.prototype.send === os && XMLHttpRequest.prototype.setRequestHeader === oh && Function.prototype.toString === onts`), true); ok('uninstall mengembalikan fetch, XHR, dan Function.prototype.toString');
  assert.strictEqual(run(c, `Object.getOwnPropertyNames(window).indexOf('${SLOT}')`), -1); ok('uninstall menghapus slot');
  await run(c, `fetch('https://a.test/post-uninstall')`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 0); ok('setelah uninstall tidak ada pesan terkirim');
  run(c, INSTALL); await run(c, `fetch('https://a.test/again')`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 1); ok('bisa dipasang lagi setelah uninstall (rekaman kedua)');

  // --- 8. halaman membungkus fetch di atas kita, lalu uninstall ---
  c = freshWindow(); run(c, INSTALL);
  run(c, `var ours = fetch; window.fetch = function pageWrap() { return ours.apply(this, arguments); };`);
  run(c, UNINSTALL);
  assert.strictEqual(run(c, `fetch.name`), 'pageWrap'); ok('uninstall tidak menimpa pembungkus milik halaman');
  await run(c, `fetch('https://a.test/wrapped')`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 0); ok('pembungkus kita yang tertinggal menjadi pasif (tidak mengirim)');


  // --- 9. dokumen: entri 'doc' dari Navigation Timing (main frame / iframe) ---
  c = freshWindow(); run(c, INSTALL);
  assert.strictEqual(plain(run(c, 'msgs')).length, 0);
  run(c, `window._ev.filter(function(e){return e[0]==='load';}).forEach(function(e){e[1]();})`); await tick();
  let dm = plain(run(c, 'msgs'));
  assert.strictEqual(dm.length, 1); assert.strictEqual(dm[0].data.k, 'doc'); assert.strictEqual(dm[0].data.s, 200);
  assert.strictEqual(dm[0].data.u, 'https://site.test/p'); assert.strictEqual(dm[0].data.ms, 123); assert.strictEqual(dm[0].data.rl, 900);
  ok('dokumen dicatat setelah event load (status, durasi, ukuran)');
  c = freshWindow(); run(c, `document.readyState='complete';`); run(c, INSTALL); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 1); ok('dipasang saat dokumen sudah selesai: entri dokumen langsung dicatat');

  // --- 10. callHandler yang dibajak halaman sesudah pemasangan tidak melihat pesan ---
  c = freshWindow(); run(c, INSTALL);
  run(c, `window.__spy = []; window.flutter_inappwebview.callHandler = function (n, s) { window.__spy.push(s); };`);
  await run(c, `fetch('https://a.test/hijack1')`); await tick();
  run(c, `window.flutter_inappwebview = { callHandler: function (n, s) { window.__spy.push(s); } };`);
  await run(c, `fetch('https://a.test/hijack2')`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 2); assert.strictEqual(plain(run(c, '__spy')).length, 0);
  ok('callHandler/flutter_inappwebview yang ditimpa halaman tidak menerima pesan (referensi asli ditangkap saat pasang)');

  // --- 11. jenis body: URLSearchParams, FormData, Blob, biner, Request, terlalu besar ---
  c = freshWindow(); run(c, INSTALL);
  await run(c, `fetch('https://a.test/f1', { method: 'POST', body: new URLSearchParams({ a: '1', b: '2' }) })`);
  await run(c, `var fd = new FormData(); fd.append('name', 'Ada'); fd.append('file', new File(['xyz'], 'f.txt', { type: 'text/plain' })); fetch('https://a.test/f2', { method: 'POST', body: fd })`);
  await run(c, `fetch('https://a.test/f3', { method: 'POST', body: new Blob(['abcd']) })`);
  await run(c, `fetch('https://a.test/f4', { method: 'POST', body: new Uint8Array(8) })`);
  await run(c, `fetch({ url: 'https://a.test/f5', method: 'POST', headers: [] })`);
  await run(c, `fetch('https://a.test/f6', { method: 'POST', body: new Array(70000).join('x') })`);
  await run(c, `fetch('https://a.test/f7', { method: 'POST', body: '{"k":1}' })`);
  await tick();
  const bm = plain(run(c, 'msgs')).map((m) => m.data);
  assert.strictEqual(bm[0].qb, 'a=1&b=2'); assert.strictEqual(bm[0].qf, 'urlencoded'); ok('URLSearchParams: teks urlencoded diteruskan');
  assert.deepStrictEqual(bm[1].qp.map((p) => p.name), ['name', 'file']); assert.strictEqual(bm[1].qp[0].value, 'Ada');
  assert.strictEqual(bm[1].qp[1].fileName, 'f.txt'); assert.strictEqual(bm[1].qp[1].value, undefined); ok('FormData: field teks dan metadata berkas (tanpa isi berkas)');
  assert.deepStrictEqual(bm[2].qs, { why: 'blob', n: 4 }); ok('Blob: ditandai dilewati dengan ukuran');
  assert.deepStrictEqual(bm[3].qs, { why: 'binary', n: 8 }); ok('Uint8Array: ditandai biner');
  assert.strictEqual(bm[4].qs.why, 'request'); ok('fetch(Request) POST: ditandai dilewati');
  assert.strictEqual(bm[5].qs.why, 'cut'); assert.strictEqual(bm[5].qb, undefined); ok('body teks > 64KB tidak dikirim ke Dart, ditandai dipotong');
  assert.strictEqual(bm[6].qb, '{"k":1}'); ok('body JSON string tetap diteruskan apa adanya');

  // --- 12. respons besar: cek content-length dulu, baca bertahap dengan batas ---
  c = freshWindow(); run(c, INSTALL);
  run(c, `window.__nextRes = new Res(200, { 'Content-Type': 'application/json', 'Content-Length': '999999' }, 'x');`);
  await run(c, `fetch('https://a.test/big')`); await tick();
  let rm = plain(run(c, 'msgs'))[0].data;
  assert.strictEqual(rm.rc, 'cut'); assert.strictEqual(rm.rl, 999999); assert.strictEqual(rm.rb, null);
  assert.strictEqual(run(c, 'cloneCalls'), 0); ok('content-length > batas: respons tidak di-clone/dibaca sama sekali');
  run(c, `window.__cancelled = false; var big = new Res(200, { 'Content-Type': 'application/json' }, '');
    var chunks = [new Uint8Array(40000), new Uint8Array(40000), new Uint8Array(10)];
    big.body = { getReader: function () { var i = 0; return { read: function () { return Promise.resolve(i < chunks.length ? { done: false, value: chunks[i++] } : { done: true }); }, cancel: function () { window.__cancelled = true; } }; } };
    window.__nextRes = big;`);
  await run(c, `fetch('https://a.test/stream-big')`); await tick();
  rm = plain(run(c, 'msgs'))[1].data;
  assert.strictEqual(rm.rc, 'cut'); assert.strictEqual(rm.rb, null); assert.strictEqual(run(c, '__cancelled'), true); ok('tanpa content-length: dibaca bertahap lalu dibatalkan begitu melewati batas');
  run(c, `var small = new Res(200, { 'Content-Type': 'application/json' }, '');
    var bytes = [123, 34, 97, 34, 58, 49, 125];
    small.body = { getReader: function () { var d = false; return { read: function () { if (d) return Promise.resolve({ done: true }); d = true; return Promise.resolve({ done: false, value: new Uint8Array(bytes) }); }, cancel: function () {} }; } };
    window.__nextRes = small;`);
  await run(c, `fetch('https://a.test/stream-small')`); await tick();
  rm = plain(run(c, 'msgs'))[2].data;
  assert.strictEqual(rm.rb, '{"a":1}'); assert.strictEqual(rm.rc, undefined); assert.strictEqual(rm.rl, 7); ok('respons kecil lewat stream: teks utuh dan panjang tercatat');

  // --- 13. sendBeacon ---
  c = freshWindow();
  run(c, `var origBeacon = Navigator.prototype.sendBeacon, origBeaconStr = origBeacon.toString();`);
  run(c, INSTALL);
  assert.strictEqual(run(c, `navigator.sendBeacon('https://a.test/b?token=zz', '{"x":1}')`), true); await tick();
  const bc = plain(run(c, 'msgs'))[0].data;
  assert.strictEqual(bc.k, 'beacon'); assert.strictEqual(bc.m, 'POST'); assert.strictEqual(bc.qb, '{"x":1}'); assert.strictEqual(bc.ok, true);
  assert.ok(bc.u.indexOf('%5Bredacted%5D') >= 0 || bc.u.indexOf('[redacted]') >= 0); ok('sendBeacon: dicatat, nilai kembali asli, URL disamarkan');
  assert.strictEqual(run(c, `Navigator.prototype.sendBeacon.toString() === origBeaconStr`), true); ok('sendBeacon.toString() menyamar sebagai aslinya');
  run(c, `navigator.sendBeacon('https://a.test/b2', new Blob(['q']))`); await tick();
  assert.strictEqual(plain(run(c, 'msgs'))[1].data.qs.why, 'blob'); ok('sendBeacon dengan Blob: ditandai dilewati');

  // --- 14. WebSocket ---
  c = freshWindow();
  run(c, `var OrigWS = WebSocket, origWsStr = WebSocket.toString(), origWsSend = WebSocket.prototype.send;`);
  run(c, INSTALL);
  run(c, `var ws = new WebSocket('wss://a.test/socket?token=abc'); `);
  assert.strictEqual(run(c, `ws instanceof WebSocket && ws instanceof OrigWS && WebSocket.OPEN === 1 && WebSocket.prototype === OrigWS.prototype`), true); ok('WebSocket: instanceof, konstanta statis, dan prototype tetap utuh');
  assert.strictEqual(run(c, `WebSocket.toString() === origWsStr`), true); ok('WebSocket.toString() menyamar sebagai aslinya');
  run(c, `ws.fire('open'); ws.send('{"hello":1}'); ws.send(new Uint8Array(5)); ws.fire('message', { data: '{"token":"s","v":2}' }); ws.fire('message', { data: 'plain' }); ws.fire('close');`); await tick();
  const wm = plain(run(c, 'msgs')); assert.strictEqual(wm.length, 1);
  const wd = wm[0].data;
  assert.strictEqual(wd.k, 'ws'); assert.strictEqual(wd.s, 101); assert.deepStrictEqual(wd.wn, { sent: 2, recv: 2, cut: false });
  assert.ok(wd.u.indexOf('token=abc') < 0); assert.strictEqual(wd.wm.length, 4);
  assert.strictEqual(wd.wm[1].data, null); assert.strictEqual(wd.wm[1].opcode, 2); assert.strictEqual(wd.wm[1].len, 5); ok('WebSocket: satu entri per koneksi, pesan terkirim/diterima dihitung, biner hanya ukuran');
  run(c, `var ws2 = new WebSocket('wss://a.test/live'); ws2.fire('open'); ws2.fire('message', { data: '{"a":1}' });`);
  run(c, UNINSTALL); await tick();
  const w2 = plain(run(c, 'msgs')); assert.strictEqual(w2.length, 2); assert.strictEqual(w2[1].data.wn.recv, 1); ok('uninstall mengirim (flush) koneksi WebSocket yang masih terbuka');
  assert.strictEqual(run(c, `WebSocket === OrigWS && WebSocket.prototype.send === origWsSend && Navigator.prototype.sendBeacon === Navigator.prototype.sendBeacon`), true); ok('uninstall mengembalikan WebSocket dan prototype.send');
  run(c, `var ws3 = new WebSocket('wss://a.test/after'); ws3.fire('open'); ws3.fire('close');`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 2); ok('setelah uninstall WebSocket baru tidak dicatat');
  c = freshWindow(); run(c, `var ob = Navigator.prototype.sendBeacon;`); run(c, INSTALL); run(c, UNINSTALL);
  assert.strictEqual(run(c, `Navigator.prototype.sendBeacon === ob`), true); ok('uninstall mengembalikan sendBeacon');


  // --- 15. versi HTTP + waktu rinci dari Resource/Navigation Timing ---
  c = freshWindow(); run(c, INSTALL);
  run(c, `window.__perf = [{ startTime: Date.now() - 1000, nextHopProtocol: 'h2', domainLookupStart: 5, domainLookupEnd: 15, connectStart: 15, connectEnd: 45, secureConnectionStart: 25, requestStart: 46, responseStart: 100, responseEnd: 130 }];`);
  await run(c, `fetch('https://a.test/timed')`); await tick();
  const td = plain(run(c, 'msgs'))[0].data;
  assert.strictEqual(td.hv, 'h2');
  assert.strictEqual(td.tm.blocked >= 0, true); delete td.tm.blocked;
  assert.deepStrictEqual(td.tm, { dns: 10, connect: 30, ssl: 20, wait: 54, receive: 30 });
  ok('fetch: nextHopProtocol dan timings (dns/connect/ssl/wait/receive) dari Resource Timing');
  run(c, `window.__perf = [{ startTime: Date.now() - 1000, nextHopProtocol: 'h2', domainLookupStart: 5, domainLookupEnd: 5, connectStart: 5, connectEnd: 5, secureConnectionStart: 0, requestStart: 6, responseStart: 20, responseEnd: 21 }];`);
  await run(c, `fetch('https://a.test/reused')`); await tick();
  const rd = plain(run(c, 'msgs'))[1].data;
  assert.strictEqual(rd.tm.dns, -1); assert.strictEqual(rd.tm.connect, -1); assert.strictEqual(rd.tm.ssl, -1); ok('koneksi dipakai ulang: dns/connect/ssl = -1');
  run(c, `window.__perf = [{ startTime: Date.now() - 1000, nextHopProtocol: '', requestStart: 0 }];`);
  await run(c, `fetch('https://other.test/cors')`); await tick();
  const cd = plain(run(c, 'msgs'))[2].data;
  assert.strictEqual(cd.tm, undefined); ok('lintas-origin tanpa TAO (requestStart=0): tanpa rincian waktu');
  run(c, `window.__perf = [];`);
  await run(c, `fetch('https://a.test/untimed')`); await tick();
  assert.strictEqual(plain(run(c, 'msgs')).length, 4); ok('tanpa entri Resource Timing: tetap terkirim setelah satu kali percobaan ulang');
  c = freshWindow(); run(c, INSTALL);
  await run(c, `fetch('https://a.test/hdr', { headers: { Accept: 'application/json', 'Accept-Language': 'id', Authorization: 'x' } })`); await tick();
  assert.deepStrictEqual(plain(run(c, 'msgs'))[0].data.qh.map((h) => h.name.toLowerCase()), ['accept', 'accept-language']); ok('fetch: accept dan accept-language ikut dikumpulkan, Authorization tidak');

  // --- 16. isi teks: teks biasa dan JS dibaca; HTML dan event-stream tidak ---
  c = freshWindow(); run(c, INSTALL);
  run(c, `window.__nextRes = new Res(200, { 'Content-Type': 'text/plain; charset=utf-8' }, 'hello plain');`);
  await run(c, `fetch('https://a.test/txt')`);
  run(c, `window.__nextRes = new Res(200, { 'Content-Type': 'application/javascript' }, 'var a=1;');`);
  await run(c, `fetch('https://a.test/app.js')`);
  run(c, `window.__nextRes = new Res(200, { 'Content-Type': 'text/html' }, '<p>x</p>');`);
  await run(c, `fetch('https://a.test/page')`);
  run(c, `window.__nextRes = new Res(200, { 'Content-Type': 'text/event-stream' }, 'data: 1');`);
  await run(c, `fetch('https://a.test/sse')`);
  await tick();
  const tb = plain(run(c, 'msgs')).map((m) => m.data);
  assert.strictEqual(tb.length, 4);
  assert.strictEqual(tb[0].rb, 'hello plain'); ok('respons text/plain dibaca sebagai teks');
  assert.strictEqual(tb[1].rb, 'var a=1;'); ok('respons application/javascript dibaca sebagai teks');
  assert.strictEqual(tb[2].rb, undefined); ok('respons text/html tidak dibaca (dokumen ditangani perekam halaman)');
  assert.strictEqual(tb[3].rb, undefined); ok('text/event-stream tidak dibaca: entri tidak menunggu aliran');

  // --- 17. aliran yang tak pernah selesai: dibatalkan setelah batas waktu, entri tetap tercatat ---
  c = freshWindow();
  run(c, `var __st = setTimeout; setTimeout = function (f, ms) { return __st(f, Math.min(ms, 30)); }; window.__cancelled2 = false;`);
  run(c, INSTALL);
  run(c, `var never = new Res(200, { 'Content-Type': 'application/json' }, '');
    never.body = { getReader: function () { return { read: function () { return new Promise(function () {}); }, cancel: function () { window.__cancelled2 = true; } }; } };
    window.__nextRes = never;`);
  await run(c, `fetch('https://a.test/longpoll')`);
  await new Promise((r) => setTimeout(r, 200));
  const lp = plain(run(c, 'msgs')).map((m) => m.data);
  assert.strictEqual(lp.length, 1); assert.strictEqual(lp[0].rc, 'timeout'); ok('aliran tak selesai: entri tetap tercatat dengan rc=timeout');
  assert.strictEqual(run(c, '__cancelled2'), true); ok('reader dibatalkan saat batas waktu');

  // --- 18. Resource Timing (PerformanceObserver): gambar/CSS, fetch dilewati, URL disamarkan ---
  c = freshWindow(); run(c, INSTALL);
  run(c, `window.__po.cb({ getEntries: function () { return [
      { name: 'https://cdn.test/a.png?token=zz&w=2', initiatorType: 'img', startTime: 10, duration: 12.5, responseStatus: 200, transferSize: 0, encodedBodySize: 300, decodedBodySize: 600, nextHopProtocol: 'h2', requestStart: 5, responseStart: 9, responseEnd: 12, domainLookupStart: 0, domainLookupEnd: 0, connectStart: 0, connectEnd: 0, secureConnectionStart: 0 },
      { name: 'https://a.test/api', initiatorType: 'fetch', startTime: 1, duration: 1 },
      { name: 'https://cdn.test/s.css', initiatorType: 'css', startTime: 20, duration: 4, transferSize: 80, encodedBodySize: 70, decodedBodySize: 90 }
    ]; } });`);
  const po = plain(run(c, 'msgs'));
  assert.strictEqual(po.length, 2); assert.ok(po.every((m) => m.kind === 'res')); ok('PerformanceObserver: gambar dan CSS dikirim (kind res); fetch dilewati');
  const pi = po[0].data;
  assert.ok(pi.u.indexOf('token=zz') < 0 && pi.u.indexOf('w=2') >= 0); ok('Resource Timing: URL disamarkan, query lain utuh');
  assert.strictEqual(pi.ti, 'img'); assert.strictEqual(pi.s, 200); assert.strictEqual(pi.rl, 300); assert.strictEqual(pi.dl, 600); assert.strictEqual(pi.xs, 0); assert.strictEqual(pi.hv, 'h2'); ok('Resource Timing: initiator, status, ukuran, dan versi HTTP');
  assert.deepStrictEqual({ w: pi.tm.wait, r: pi.tm.receive }, { w: 4, r: 3 }); ok('Resource Timing: wait dan receive dihitung dari responseStart/responseEnd');
  assert.strictEqual(po[1].data.s, 0); assert.strictEqual(po[1].data.xs, 80); ok('tanpa responseStatus: status 0; transferSize tetap terbaca');
  run(c, UNINSTALL);
  assert.strictEqual(run(c, '__po.dis'), true); ok('uninstall memutus PerformanceObserver');
  run(c, `window.__po.cb({ getEntries: function () { return [{ name: 'https://cdn.test/late.png', initiatorType: 'img', startTime: 30, duration: 1 }]; } });`);
  assert.strictEqual(plain(run(c, 'msgs')).length, 2); ok('setelah uninstall resource baru tidak dicatat');

  console.log('\nSemua ' + n + ' pemeriksaan lulus.');
})().catch((e) => { console.error('GAGAL:', e.message); process.exit(1); });
