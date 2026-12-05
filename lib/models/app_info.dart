import 'dart:typed_data';

class AppInfoModel {
  final String name;
  final String packageName;
  final String? versionName;
  final int? versionCode;
  final Uint8List? icon;
  final bool isSystemApp;

  const AppInfoModel({
    required this.name,
    required this.packageName,
    this.versionName,
    this.versionCode,
    this.icon,
    this.isSystemApp = false,
  });

  @override
  String toString() => '$name ($packageName)';
}
