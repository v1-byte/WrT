/// Format koordinat dan waktu setempat (murni, tanpa jaringan).

String _dms(double v, String pos, String neg) {
  final hemi = v >= 0 ? pos : neg;
  var a = v.abs();
  var d = a.floor();
  a = (a - d) * 60;
  var m = a.floor();
  var s = (a - m) * 60;
  // Hindari tampilan 60.0" akibat pembulatan.
  if (double.parse(s.toStringAsFixed(1)) >= 60) {
    s = 0;
    m += 1;
  }
  if (m >= 60) {
    m = 0;
    d += 1;
  }
  return '$d°$m\'${s.toStringAsFixed(1)}"$hemi';
}

/// -6.2088, 106.8456 -> 6°12'31.7"S 106°50'44.2"E
String formatDms(double lat, double lng) =>
    '${_dms(lat, 'N', 'S')} ${_dms(lng, 'E', 'W')}';

/// 25200 -> "UTC+7", 19800 -> "UTC+5:30", 0 -> "UTC±0", -18000 -> "UTC−5"
String formatUtcOffset(int seconds) {
  if (seconds == 0) return 'UTC±0';
  final sign = seconds > 0 ? '+' : '\u2212';
  final a = seconds.abs();
  final h = a ~/ 3600;
  final m = (a % 3600) ~/ 60;
  return 'UTC$sign$h${m == 0 ? '' : ':${m.toString().padLeft(2, '0')}'}';
}

/// Waktu dinding di zona dengan offset [offsetSeconds]. Hasilnya DateTime UTC
/// yang komponennya sudah menjadi jam setempat; pakai hanya untuk ditampilkan.
DateTime localTimeAt(int offsetSeconds, DateTime nowUtc) =>
    nowUtc.toUtc().add(Duration(seconds: offsetSeconds));

String formatClock(DateTime wall) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(wall.hour)}:${two(wall.minute)}:${two(wall.second)}';
}

const _days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
  'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
];

/// "Jum, 4 Des 2026"
String formatDateId(DateTime wall) =>
    '${_days[wall.weekday - 1]}, ${wall.day} ${_months[wall.month - 1]} ${wall.year}';

/// Pilihan akurasi yang wajar untuk keadaan berbeda (meter).
const accuracyPresets = <(String, double)>[
  ('GPS bagus', 5),
  ('Di luar ruangan', 10),
  ('Di dalam ruangan', 25),
  ('Jaringan seluler', 60),
];
