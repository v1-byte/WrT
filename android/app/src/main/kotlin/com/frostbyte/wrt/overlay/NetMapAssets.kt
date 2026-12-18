package com.frostbyte.wrt.overlay

import java.util.Locale

/**
 * Peta jaringan RF Atlas (build `dist/` dari RF-Atlas-3D-Source.zip) di dalam W-Enggine.
 *
 * Bagian ini murni (tanpa API Android) supaya aturannya bisa diuji lewat JVM:
 *  - bundle ada di `assets/rf_atlas/` dan dilayani dari domain semu [ORIGIN] (tidak pernah ke internet);
 *  - permintaan ke host lain (font Google, pelacak, dll) diblokir, karena WRT adalah alat privasi;
 *  - path yang mencoba keluar dari bundle ditolak;
 *  - nama berkas ekspor dibersihkan sebelum disimpan di cache dan dibagikan.
 */
internal object NetMapAssets {
    /** Domain semu untuk WebView. Tidak punya server; hanya dilayani dari assets APK. */
    const val ORIGIN = "appassets.androidplatform.net"

    /** Lokasi awal peta. */
    const val HOME_URL = "https://appassets.androidplatform.net/index.html"

    /** Folder bundle di dalam assets APK. */
    const val ROOT = "rf_atlas"

    /** Path permintaan (tanpa query/fragmen) menjadi path relatif di dalam bundle. Null = ditolak. */
    fun resolve(path: String?): String? {
        val p = (path ?: "").substringBefore('?').substringBefore('#').trimStart('/')
        if (p.isEmpty()) return "index.html"
        if (p.contains("..") || p.contains('\\') || p.contains("//")) return null
        return p
    }

    fun isBundleHost(host: String?): Boolean = host == ORIGIN

    /** MIME per ekstensi. Modul JavaScript WAJIB ber-MIME JavaScript, jika tidak Chromium menolaknya. */
    fun mimeFor(name: String): String =
        when (name.substringAfterLast('.', "").lowercase(Locale.ROOT)) {
            "html", "htm" -> "text/html"
            "js", "mjs" -> "text/javascript"
            "css" -> "text/css"
            "json" -> "application/json"
            "csv" -> "text/csv"
            "txt" -> "text/plain"
            "svg" -> "image/svg+xml"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "webp" -> "image/webp"
            "woff2" -> "font/woff2"
            "woff" -> "font/woff"
            "ico" -> "image/x-icon"
            else -> "application/octet-stream"
        }

    /** Encoding untuk jenis teks; null untuk biner (gambar, font). */
    fun encodingFor(mime: String): String? =
        if (mime.startsWith("text/") || mime == "application/json" || mime == "image/svg+xml") "utf-8" else null

    /** Nama berkas aman untuk disimpan dan dibagikan: huruf, angka, titik, garis bawah, dan strip saja. */
    fun sanitizeFileName(name: String?): String {
        val cleaned = (name ?: "").replace(Regex("[^A-Za-z0-9._-]"), "_").trimStart('.').take(80)
        return if (cleaned.isEmpty()) "rf-atlas.txt" else cleaned
    }

    /**
     * Skrip yang disuntikkan ke halaman RF Atlas setelah dimuat. Tanpa skrip ini, dua tombol
     * (Ekspor JSON/CSV dan Impor data) tidak berfungsi di WebView, karena WebView tidak punya
     * pengunduh blob dan pemilih berkas untuk jendela overlay.
     *
     * Catatan: skrip ini tidak memakai tanda dolar, supaya aman di string mentah Kotlin.
     */
    val SHIM_JS: String = """
(function () {
  if (window.__wrtNetMap) return;
  window.__wrtNetMap = true;

  // Ekspor: RF Atlas membuat blob lalu mencabutnya tepat setelah click(). Blob disimpan dulu agar bisa dibaca.
  var blobs = {};
  var createUrl = URL.createObjectURL;
  var revokeUrl = URL.revokeObjectURL;
  URL.createObjectURL = function (obj) {
    var u = createUrl.call(URL, obj);
    if (obj instanceof Blob) blobs[u] = obj;
    return u;
  };
  URL.revokeObjectURL = function (u) {
    delete blobs[u];
    return revokeUrl.call(URL, u);
  };
  var clickOrig = HTMLAnchorElement.prototype.click;
  HTMLAnchorElement.prototype.click = function () {
    if (!this.hasAttribute('download')) return clickOrig.call(this);
    var name = this.getAttribute('download') || 'rf-atlas.txt';
    var blob = blobs[this.href];
    var text = blob ? blob.text() : fetch(this.href).then(function (r) { return r.text(); });
    text.then(function (t) { window.WrtBridge.saveFile(name, t); },
              function () { window.WrtBridge.toast('Berkas tidak bisa diambil.'); });
  };

  // Impor: pemilih berkas tidak tersedia dari overlay. WRT membaca papan klip lalu mengirimkannya ke input.
  var inputClickOrig = HTMLInputElement.prototype.click;
  HTMLInputElement.prototype.click = function () {
    if (this.type === 'file') { window.WrtBridge.requestImport(); return; }
    return inputClickOrig.call(this);
  };
  window.__wrtDeliver = function (text) {
    var input = document.querySelector('input[type=file]');
    if (!input || !text) return;
    var asJson = /^\s*[\[{]/.test(text);
    var file = new File([text], asJson ? 'impor-rf-atlas.json' : 'impor-rf-atlas.csv',
      { type: asJson ? 'application/json' : 'text/csv' });
    var dt = new DataTransfer();
    dt.items.add(file);
    input.files = dt.files;
    input.dispatchEvent(new Event('change', { bubbles: true }));
  };

  // Dataset peta dari localStorage (kosong bila belum ada atau rusak). Null = rusak, jangan ditimpa.
  function readNodes() {
    try {
      var raw = localStorage.getItem('rf-atlas-nodes-v2') || localStorage.getItem('rf-atlas-nodes-v1');
      var cur = raw ? JSON.parse(raw) : [];
      return Array.isArray(cur) ? cur : null;
    } catch (e) { return null; }
  }
  function hasPrefix(n, p) { return !!n && typeof n.id === 'string' && n.id.indexOf(p) === 0; }

  // Titik ukur nyata dari WRT. Impor RF Atlas MENGGANTI seluruh dataset, jadi data yang ada dibaca dulu
  // dari localStorage lalu digabung: titik nyata baru di depan, titik nyata lama (maks 300), perkiraan site
  // (est-site-, bila diberikan; yang lama diganti), lalu data lain.
  // hideDemo = true membuang data bawaan (dataSource demo); "Dataset contoh dipulihkan" di peta mengembalikannya.
  window.__wrtLivePush = function (json, hideDemo, sitesJson) {
    var rows, sites = null;
    try { rows = JSON.parse(json); } catch (e) { return; }
    if (!Array.isArray(rows) || !rows.length) return;
    if (sitesJson) {
      try { sites = JSON.parse(sitesJson); } catch (e) { sites = null; }
      if (!Array.isArray(sites)) sites = null;
    }
    var cur = readNodes() || [];
    var old = [], other = [];
    cur.forEach(function (n) {
      if (!n || typeof n !== 'object') return;
      if (hideDemo && n.dataSource === 'demo') return;
      if (sites && hasPrefix(n, 'est-site-')) return;
      (hasPrefix(n, 'live-') ? old : other).push(n);
    });
    var merged = rows.concat(old).slice(0, 300).concat(sites || []).concat(other);
    window.__wrtDeliver(JSON.stringify(merged));
  };

  // Titik ukur nyata yang tersimpan, dan sel yang sudah punya site bukan perkiraan (dari impor database sel),
  // supaya WRT tidak memperkirakan ulang site yang posisinya sudah diketahui. Mengembalikan teks JSON.
  window.__wrtLiveRows = function () {
    var cur = readNodes() || [];
    var rows = [], known = [];
    cur.forEach(function (n) {
      if (!n || typeof n !== 'object') return;
      if (hasPrefix(n, 'live-')) rows.push(n);
      else if (n.kind === 'cell-site' && !hasPrefix(n, 'est-site-') && n.cellId && n.networkTechnology)
        known.push(n.networkTechnology + '|' + n.cellId);
    });
    return JSON.stringify({ rows: rows, known: known });
  };

  // Tambah node ke dataset tanpa menghapus yang lain (impor database sel). Node ber-id sama diganti.
  // Mengembalikan jumlah node yang ditambahkan, atau -1 bila gagal.
  window.__wrtAddNodes = function (json) {
    var rows;
    try { rows = JSON.parse(json); } catch (e) { return -1; }
    if (!Array.isArray(rows) || !rows.length) return 0;
    var cur = readNodes();
    if (cur === null) return -1;
    var ids = {};
    rows.forEach(function (n) { if (n && typeof n.id === 'string') ids[n.id] = true; });
    var keep = cur.filter(function (n) { return !(n && typeof n.id === 'string' && ids[n.id]); });
    window.__wrtDeliver(JSON.stringify(keep.concat(rows)));
    return rows.length;
  };

  // Hapus semua titik nyata (live-) dan perkiraan site (est-site-); data lain tetap. Mengembalikan jumlah yang
  // dihapus, atau -1 bila gagal.
  window.__wrtLiveClear = function () {
    var cur = readNodes();
    if (cur === null) return -1;
    var keep = cur.filter(function (n) { return !(hasPrefix(n, 'live-') || hasPrefix(n, 'est-site-')); });
    var removed = cur.length - keep.length;
    if (removed <= 0) return 0;
    if (!keep.length) {
      try { localStorage.removeItem('rf-atlas-nodes-v2'); localStorage.removeItem('rf-atlas-nodes-v1'); } catch (e) { return -1; }
      location.reload();
      return removed;
    }
    window.__wrtDeliver(JSON.stringify(keep));
    return removed;
  };
})();
""".trimIndent()
}
