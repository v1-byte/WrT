import '../models/identity_profile.dart';
import '../models/saved_location.dart';

/// JS yang disuntik sebelum halaman berjalan (port dari FingerprintScript.kt).
class FingerprintScript {
  /// [uaOverride]/[platformOverride] dipakai saat mode desktop: UA yang dibaca
  /// JavaScript harus sama dengan UA di header HTTP, bukan UA ponsel profil.
  static String build(
    IdentityProfile p, {
    String? uaOverride,
    String? platformOverride,
  }) {
    final safe = p.sanitized();
    final cfg = {
      'ua': uaOverride ?? safe.effectiveUserAgent,
      'platform': platformOverride ?? safe.platform,
      'lang': safe.language,
      'tz': safe.timezone,
      'tzOffset': _timezoneOffsetMinutes(safe.timezone),
      'w': safe.screenWidth,
      'h': safe.screenHeight,
      'cores': safe.cores,
      'mem': safe.memoryGb,
      'seed': safe.canvasSeed,
      'noRtc': safe.blockWebRtc,
    };

    // Escape untuk embed di JS string
    final cfgJson = cfg.entries.map((e) {
      final v = e.value;
      if (v is String) {
        return '"${e.key}":"${_escapeJs(v)}"';
      }
      if (v is bool) return '"${e.key}":$v';
      return '"${e.key}":$v';
    }).join(',');

    return _template.replaceAll('__CFG__', '{$cfgJson}');
  }

  /// JS geolocation: halaman web menerima lokasi custom sebagai posisi perangkat.
  /// Aman dijalankan berulang (guard window.__wrtGeo).
  static String buildGeo(ActiveLocation a) {
    final lat = a.lat.toStringAsFixed(7);
    final lng = a.lng.toStringAsFixed(7);
    final acc = a.accuracy.clamp(1, 5000).toStringAsFixed(1);
    return _geoTemplate
        .replaceAll('__LAT__', lat)
        .replaceAll('__LNG__', lng)
        .replaceAll('__ACC__', acc);
  }

  static int _timezoneOffsetMinutes(String tz) {
    // Hanya cadangan statis (tanpa DST). Skrip JS menghitung offset dari
    // zona IANA lewat Intl, jadi DST ikut benar bila Intl tersedia.
    // Asia/Jakarta = UTC+7 → offset -420
    const known = {
      'Asia/Jakarta': -420,
      'Asia/Makassar': -480,
      'Asia/Jayapura': -540,
      'Asia/Singapore': -480,
      'Asia/Kuala_Lumpur': -480,
      'Asia/Bangkok': -420,
      'Asia/Tokyo': -540,
      'Asia/Seoul': -540,
      'Asia/Kolkata': -330,
      'Asia/Dubai': -240,
      'Australia/Sydney': -600,
      'UTC': 0,
      'Europe/London': 0,
      'Europe/Paris': -60,
      'Europe/Berlin': -60,
      'America/New_York': 300,
      'America/Chicago': 360,
      'America/Los_Angeles': 480,
    };
    return known[tz] ?? -420;
  }

  static String _escapeJs(String s) => s
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll('"', r'\"')
      .replaceAll('\n', r'\n')
      .replaceAll('\r', r'\r');

  static const _template = r'''
(function(){
  var C = __CFG__;
  // Aman dipasang berulang (onPageStarted, onProgress, onPageFinished):
  // tanpa penjaga ini noise canvas terpasang dua kali dan saling menghapus.
  var K = JSON.stringify(C);
  if (window.__wrtFp === K) return;
  try { Object.defineProperty(window, '__wrtFp', {value: K, configurable: true}); }
  catch(e) { window.__wrtFp = K; }
  function def(o, k, v){ try { Object.defineProperty(o, k, {get: function(){ return v; }, configurable: true}); } catch(e){} }
  if (C.ua) {
    def(navigator, 'userAgent', C.ua);
    def(navigator, 'appVersion', C.ua.replace('Mozilla/', ''));
  }
  // Client Hints: situs modern membaca model perangkat dari userAgentData,
  // bukan dari string User-Agent.
  if (C.ua) {
    try {
      var cv = /Chrome\/([0-9]+)/.exec(C.ua);
      var major = cv ? cv[1] : '121';
      var am = /Android ([0-9.]+); ([^)]+)\)/.exec(C.ua);
      var isWin = /Windows NT/.test(C.ua);
      if (am || isWin) {
        var brands = [
          {brand: 'Chromium', version: major},
          {brand: 'Google Chrome', version: major},
          {brand: 'Not A(Brand', version: '99'}
        ];
        var plat = am ? 'Android' : 'Windows';
        var mobile = !!am;
        var uad = {
          brands: brands, mobile: mobile, platform: plat,
          getHighEntropyValues: function(){
            return Promise.resolve({
              brands: brands, mobile: mobile, platform: plat,
              platformVersion: am ? am[1] : '10.0.0',
              model: am ? am[2] : '',
              architecture: am ? '' : 'x86', bitness: am ? '' : '64',
              uaFullVersion: major + '.0.0.0',
              fullVersionList: brands.map(function(b){
                return {brand: b.brand, version: b.version + '.0.0.0'}; })
            });
          },
          toJSON: function(){ return {brands: brands, mobile: mobile, platform: plat}; }
        };
        def(navigator, 'userAgentData', uad);
      }
    } catch(e){}
  }
  def(navigator, 'platform', C.platform);
  def(navigator, 'language', C.lang);
  def(navigator, 'languages', [C.lang, C.lang.split('-')[0]]);
  def(navigator, 'hardwareConcurrency', C.cores);
  def(navigator, 'deviceMemory', C.mem);
  def(screen, 'width', C.w); def(screen, 'height', C.h);
  def(screen, 'availWidth', C.w); def(screen, 'availHeight', C.h);
  // Zona waktu: offset dihitung dari zona IANA (DST ikut benar), bukan angka tetap.
  var DTF = Intl.DateTimeFormat;
  function tzOff(ms){
    try {
      var f = new DTF('en-US', {timeZone: C.tz, hourCycle: 'h23', year: 'numeric', month: '2-digit',
        day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit'});
      var o = {};
      f.formatToParts(new Date(ms)).forEach(function(p){ o[p.type] = p.value; });
      var asUtc = Date.UTC(+o.year, +o.month - 1, +o.day, (+o.hour) % 24, +o.minute, +o.second);
      return Math.round((Math.floor(ms / 1000) * 1000 - asUtc) / 60000);
    } catch(e) { return C.tzOffset; }
  }
  try {
    Date.prototype.getTimezoneOffset = function(){
      var t = this.getTime(); return isNaN(t) ? NaN : tzOff(t); };
    [['getHours','getUTCHours'],['getMinutes','getUTCMinutes'],['getSeconds','getUTCSeconds'],
     ['getDate','getUTCDate'],['getDay','getUTCDay'],['getMonth','getUTCMonth'],
     ['getFullYear','getUTCFullYear']].forEach(function(pair){
      Date.prototype[pair[0]] = function(){
        var t = this.getTime(); if (isNaN(t)) return NaN;
        return new Date(t - tzOff(t) * 60000)[pair[1]](); };
    });
    var DN = ['Sun','Mon','Tue','Wed','Thu','Fri','Sat'];
    var MN = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    function pad(n, l){ n = String(n); while (n.length < (l || 2)) n = '0' + n; return n; }
    Date.prototype.toString = function(){
      var t = this.getTime(); if (isNaN(t)) return 'Invalid Date';
      var off = tzOff(t), l = new Date(t - off * 60000), a = Math.abs(off), nm = '';
      try {
        nm = new DTF('en-US', {timeZone: C.tz, timeZoneName: 'long'}).formatToParts(new Date(t))
          .filter(function(p){ return p.type === 'timeZoneName'; })[0].value;
      } catch(e){}
      return DN[l.getUTCDay()] + ' ' + MN[l.getUTCMonth()] + ' ' + pad(l.getUTCDate()) + ' ' +
        pad(l.getUTCFullYear(), 4) + ' ' + pad(l.getUTCHours()) + ':' + pad(l.getUTCMinutes()) + ':' +
        pad(l.getUTCSeconds()) + ' GMT' + (off <= 0 ? '+' : '-') + pad(Math.floor(a / 60)) + pad(a % 60) +
        (nm ? ' (' + nm + ')' : '');
    };
    ['toLocaleString','toLocaleDateString','toLocaleTimeString'].forEach(function(n){
      var orig = Date.prototype[n];
      Date.prototype[n] = function(l, o){
        o = Object.assign({}, o || {}); if (!o.timeZone) o.timeZone = C.tz;
        return orig.call(this, l, o); };
    });
  } catch(e){}
  try {
    var W = function DateTimeFormat(l, o){
      o = Object.assign({}, o || {}); if (!o.timeZone) o.timeZone = C.tz; return new DTF(l, o); };
    W.prototype = DTF.prototype; W.supportedLocalesOf = DTF.supportedLocalesOf;
    Intl.DateTimeFormat = W;
    var ro = DTF.prototype.resolvedOptions;
    DTF.prototype.resolvedOptions = function(){
      var r = ro.call(this); r.timeZone = C.tz; r.locale = C.lang; return r; };
  } catch(e){}
  function noise(i){ var x = Math.sin(C.seed + i) * 10000; return (x - Math.floor(x)) > 0.5 ? 1 : 0; }
  try {
    var gid = CanvasRenderingContext2D.prototype.getImageData;
    CanvasRenderingContext2D.prototype.getImageData = function(){
      var d = gid.apply(this, arguments);
      for (var i = 0; i < d.data.length; i += 4) { d.data[i] = d.data[i] ^ noise(i); }
      return d; };
    var tdu = HTMLCanvasElement.prototype.toDataURL;
    HTMLCanvasElement.prototype.toDataURL = function(){
      try { var ctx = this.getContext('2d'); if (ctx && this.width && this.height) {
        var im = gid.call(ctx, 0, 0, 1, 1); im.data[0] = im.data[0] ^ noise(1); ctx.putImageData(im, 0, 0); } } catch(e){}
      return tdu.apply(this, arguments); };
  } catch(e){}
  if (C.noRtc) {
    ['RTCPeerConnection','webkitRTCPeerConnection','RTCDataChannel'].forEach(function(n){
      try { Object.defineProperty(window, n, {value: undefined, writable: false, configurable: false}); }
      catch(e) { try { window[n] = undefined; } catch(ignore){} }
    });
    try {
      var md = navigator.mediaDevices;
      if (md) ['getUserMedia','getDisplayMedia'].forEach(function(n){
        if (typeof md[n] === 'function') Object.defineProperty(md, n, {
          value: function(){ return Promise.reject(new DOMException('Blocked by privacy settings', 'NotAllowedError')); },
          writable: false, configurable: false
        });
      });
    } catch(e){}
  }
})();
''';

  static const _geoTemplate = r'''
(function(){
  var K = {lat: __LAT__, lng: __LNG__, acc: __ACC__};
  var KS = K.lat + ',' + K.lng + ',' + K.acc;
  // Aman dipasang berulang: pasang ulang akan mengosongkan pemantau yang aktif.
  if (window.__wrtGeo === KS) return;
  try { Object.defineProperty(window, '__wrtGeo', {value: KS, configurable: true}); }
  catch(e) { window.__wrtGeo = KS; }

  // GPS asli tidak pernah memberi koordinat identik tiap pembacaan: posisi
  // bergeser beberapa meter (jalan acak yang kembali ke titik) dan akurasi
  // berubah sedikit.
  var dx = 0, dy = 0;
  function gauss(){
    var u = 0, v = 0;
    while (u === 0) u = Math.random();
    while (v === 0) v = Math.random();
    return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * v);
  }
  function step(){
    var s = Math.max(0.6, K.acc * 0.10), R = Math.max(2, K.acc * 0.6);
    dx = Math.max(-R, Math.min(R, dx * 0.85 + gauss() * s));
    dy = Math.max(-R, Math.min(R, dy * 0.85 + gauss() * s));
  }
  function def(o, props){
    Object.keys(props).forEach(function(k){
      Object.defineProperty(o, k, {value: props[k], configurable: true}); });
    return o;
  }
  var GP = (typeof GeolocationPosition !== 'undefined' && GeolocationPosition.prototype) || Object.prototype;
  var GC = (typeof GeolocationCoordinates !== 'undefined' && GeolocationCoordinates.prototype) || Object.prototype;
  function pos(){
    step();
    var lat = Math.max(-90, Math.min(90, K.lat + dy / 111320));
    var lng = K.lng + dx / (111320 * Math.max(0.01, Math.cos(K.lat * Math.PI / 180)));
    var acc = Number(Math.max(1, K.acc * (0.85 + Math.random() * 0.3)).toFixed(1));
    var c = {latitude: lat, longitude: lng, accuracy: acc, altitude: null,
             altitudeAccuracy: null, heading: null, speed: null};
    var coords = def(Object.create(GC), c);
    def(coords, {toJSON: function(){ return c; }});
    var p = def(Object.create(GP), {coords: coords, timestamp: Date.now()});
    def(p, {toJSON: function(){ return {coords: c, timestamp: p.timestamp}; }});
    return p;
  }
  function later(fn, min, max){
    return setTimeout(fn, min + Math.random() * (max - min));
  }
  var watchers = {}, nextId = 1;
  var geo = Object.create((typeof Geolocation !== 'undefined' && Geolocation.prototype) || Object.prototype);
  def(geo, {
    getCurrentPosition: function(ok, err, opts){
      if (typeof ok !== 'function') throw new TypeError(
        "Failed to execute 'getCurrentPosition' on 'Geolocation': The callback provided as parameter 1 is not a function.");
      later(function(){ try { ok(pos()); } catch(e){} }, 40, 300);
    },
    watchPosition: function(ok, err, opts){
      if (typeof ok !== 'function') throw new TypeError(
        "Failed to execute 'watchPosition' on 'Geolocation': The callback provided as parameter 1 is not a function.");
      var id = nextId++;
      function tick(){
        try { ok(pos()); } catch(e){}
        if (watchers[id] !== undefined) watchers[id] = later(tick, 1500, 4000);
      }
      watchers[id] = later(tick, 40, 300);
      return id;
    },
    clearWatch: function(id){
      if (watchers[id] !== undefined) { clearTimeout(watchers[id]); delete watchers[id]; }
    }
  });
  try { Object.defineProperty(navigator, 'geolocation', {get: function(){ return geo; }, configurable: true}); } catch(e){}
  try {
    if (navigator.permissions && navigator.permissions.query) {
      var q = navigator.permissions.query.bind(navigator.permissions);
      navigator.permissions.query = function(d){
        if (d && d.name === 'geolocation') {
          return Promise.resolve({ state: 'granted', onchange: null,
            addEventListener: function(){}, removeEventListener: function(){} });
        }
        return q(d);
      };
    }
  } catch(e){}
})();
''';
}
