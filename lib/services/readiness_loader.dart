import 'package:geolocator/geolocator.dart';
import 'native_bridge.dart';
import 'readiness.dart';

/// Membaca status kesiapan dari sistem (native + izin lokasi).
Future<List<ReadinessItem>> loadReadinessItems() async {
  final m = await NativeBridge.readinessStatus();
  var loc = false;
  try {
    final p = await Geolocator.checkPermission();
    loc = p == LocationPermission.always || p == LocationPermission.whileInUse;
  } catch (_) {}
  return buildReadiness(ReadinessInputs.fromNative(m, locationPermission: loc));
}
