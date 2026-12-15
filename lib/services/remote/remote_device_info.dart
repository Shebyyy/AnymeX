import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

class RemoteDeviceInfo {
  RemoteDeviceInfo._();

  static Map<String, String>? _cached;

  static Future<Map<String, String>> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final plugin = DeviceInfoPlugin();
    var name = Platform.localHostname;
    var platform = Platform.operatingSystem;
    try {
      if (Platform.isAndroid) {
        final info = await plugin.androidInfo;
        name = '${info.manufacturer} ${info.model}'.trim();
        platform = 'Android ${info.version.release}';
      } else if (Platform.isIOS) {
        final info = await plugin.iosInfo;
        name = info.name;
        platform = 'iOS ${info.systemVersion}';
      } else if (Platform.isMacOS) {
        final info = await plugin.macOsInfo;
        name = info.model;
        platform = 'macOS ${info.osRelease}';
      } else if (Platform.isWindows) {
        final info = await plugin.windowsInfo;
        name = info.computerName;
        platform = 'Windows ${info.productName}';
      } else if (Platform.isLinux) {
        final info = await plugin.linuxInfo;
        name = info.prettyName;
        platform = 'Linux ${info.versionId ?? ''}'.trim();
      }
    } catch (_) {}
    if (name.trim().isEmpty) name = 'AnymeX';
    final result = <String, String>{
      'name': name.trim(),
      'platform': platform.trim(),
    };
    _cached = result;
    return result;
  }
}
