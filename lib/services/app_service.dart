import 'package:flutter/foundation.dart';
import 'package:installed_apps/installed_apps.dart';
import 'package:installed_apps/app_info.dart' as ia;
import '../models/app_info.dart';

class AppService {
  static Future<List<AppInfoModel>> getInstalledApps({
    bool includeSystem = false,
  }) async {
    try {
      final List<ia.AppInfo> raw = await InstalledApps.getInstalledApps(
        true, // withIcon
        true, // withPackageName
      );

      final list = <AppInfoModel>[];
      for (final a in raw) {
        final pkg = a.packageName ?? '';
        if (pkg.isEmpty) continue;

        final isSys = pkg.startsWith('com.android.') ||
            pkg.startsWith('com.google.android.') ||
            pkg.startsWith('com.samsung.') ||
            pkg.startsWith('com.miui.') ||
            pkg.startsWith('com.sec.') ||
            pkg.startsWith('com.qualcomm.');

        if (!includeSystem && isSys) continue;

        list.add(AppInfoModel(
          name: a.name ?? pkg,
          packageName: pkg,
          versionName: a.versionName,
          versionCode: a.versionCode,
          icon: a.icon,
          isSystemApp: isSys,
        ));
      }

      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return list;
    } catch (e, st) {
      debugPrint('AppService.getInstalledApps: $e\n$st');
      return [];
    }
  }

  static Future<bool> launchApp(String packageName) async {
    try {
      return await InstalledApps.startApp(packageName) ?? false;
    } catch (e) {
      debugPrint('AppService.launchApp: $e');
      return false;
    }
  }
}
