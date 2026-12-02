package com.frostbyte.identityshield.browser

import com.frostbyte.identityshield.profiles.Profile
import org.json.JSONObject

/** JS yang disuntik sebelum halaman berjalan, supaya fingerprint WebView mengikuti profil. */
object FingerprintScript {
    fun build(p: Profile): String {
        val cfg = JSONObject().apply {
            put("ua", p.userAgent); put("platform", p.platform); put("lang", p.language)
            put("tz", p.timezone); put("tzOffset", p.timezoneOffsetMinutes())
            put("w", p.screenWidth); put("h", p.screenHeight)
            put("cores", p.cores); put("mem", p.memoryGb)
            put("seed", p.canvasSeed); put("noRtc", p.blockWebRtc)
        }
        return TEMPLATE.replace("__CFG__", cfg.toString())
    }

    private const val TEMPLATE = """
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
  // Noise kecil & stabil pada canvas (seed dari profil)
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
"""
}
