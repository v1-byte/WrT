import '../models/identity_profile.dart';
import '../models/saved_location.dart';

/// JS yang disuntik sebelum halaman berjalan (port dari FingerprintScript.kt).
class FingerprintScript {
  static String build(IdentityProfile p) {
    final safe = p.sanitized();
    final cfg = {
      'ua': safe.userAgent,
      'platform': safe.platform,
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
    // Approximate; WebView will use the JS override mainly.
    // Asia/Jakarta = UTC+7 → offset -420
    const known = {
      'Asia/Jakarta': -420,
      'Asia/Makassar': -480,
      'Asia/Jayapura': -540,
      'UTC': 0,
      'America/New_York': 300,
      'Europe/London': 0,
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
  function def(o, k, v){ try { Object.defineProperty(o, k, {get: function(){ return v; }, configurable: true}); } catch(e){} }
  if (C.ua) {
    def(navigator, 'userAgent', C.ua);
    def(navigator, 'appVersion', C.ua.replace('Mozilla/', ''));
  }
  def(navigator, 'platform', C.platform);
  def(navigator, 'language', C.lang);
  def(navigator, 'languages', [C.lang, C.lang.split('-')[0]]);
  def(navigator, 'hardwareConcurrency', C.cores);
  def(navigator, 'deviceMemory', C.mem);
  def(screen, 'width', C.w); def(screen, 'height', C.h);
  def(screen, 'availWidth', C.w); def(screen, 'availHeight', C.h);
  try { Date.prototype.getTimezoneOffset = function(){ return C.tzOffset; }; } catch(e){}
  try {
    var ro = Intl.DateTimeFormat.prototype.resolvedOptions;
    Intl.DateTimeFormat.prototype.resolvedOptions = function(){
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
  if (window.__wrtGeo && window.__wrtGeo.lat === K.lat && window.__wrtGeo.lng === K.lng) return;
  window.__wrtGeo = K;
  function pos(){
    return {
      coords: { latitude: K.lat, longitude: K.lng, accuracy: K.acc, altitude: null,
                altitudeAccuracy: null, heading: null, speed: null },
      timestamp: Date.now()
    };
  }
  var watchers = {}, nextId = 1;
  var geo = {
    getCurrentPosition: function(ok, err, opts){
      setTimeout(function(){ try { if (ok) ok(pos()); } catch(e){} }, 30);
    },
    watchPosition: function(ok, err, opts){
      var id = nextId++;
      setTimeout(function(){ try { if (ok) ok(pos()); } catch(e){} }, 30);
      watchers[id] = setInterval(function(){ try { if (ok) ok(pos()); } catch(e){} }, 5000);
      return id;
    },
    clearWatch: function(id){ if (watchers[id]) { clearInterval(watchers[id]); delete watchers[id]; } }
  };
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
