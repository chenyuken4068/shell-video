import 'package:flutter/services.dart';

import 'app_log.dart';

/// 设备信息（来自 Android 原生）：机型市场名 / Build.MODEL / brand / device / 最小宽度 dp
/// 用于平板判定（参考 AuraPlayer 的 DeviceProfile：ro.product.marketname 含 pad / tablet / 平板）
/// 以及折叠机识别（小米 18 Fold：识别命中即按展开/合盖切换 pad 布局）。
class DeviceProfile {
  DeviceProfile._();

  static const MethodChannel _ch =
      MethodChannel('com.daike.shell_video_app/device_profile');

  static String marketName = '';
  static String model = '';
  static String brand = '';
  static String device = '';
  static double smallestWidthDp = 0;
  static bool loaded = false;

  /// 机型名是否像平板（pad / tablet / 平板）
  static bool get looksLikeTablet {
    final k = '$marketName $model'.toLowerCase();
    return k.contains('pad') || k.contains('tablet') || k.contains('平板');
  }

  /// 小米 18 Fold 识别（直接写死命中，测试版用）：
  ///   · marketName / model 含 "18 fold"（去空格小写后为 18fold）
  ///   · 或 Build.DEVICE == lhasa
  ///   · 或 Build.MODEL == 2608BPX34C
  static bool get isXiaomi18Fold {
    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[\s_\-]+'), '');
    final name = '${norm(marketName)}|${norm(model)}';
    if (name.contains('18fold')) return true;
    if (device.toLowerCase() == 'lhasa') return true;
    if (model.toUpperCase() == '2608BPX34C') return true;
    return false;
  }

  static Future<void> load() async {
    try {
      final r = await _ch.invokeMethod<dynamic>('profile');
      if (r is Map) {
        marketName = (r['marketName'] ?? '').toString();
        model = (r['model'] ?? '').toString();
        brand = (r['brand'] ?? '').toString();
        device = (r['device'] ?? '').toString();
        final sw = r['smallestWidthDp'];
        smallestWidthDp = sw is num ? sw.toDouble() : 0;
      }
    } catch (_) {}
    loaded = true;
    AppLog.i('[DeviceProfile] marketName=$marketName model=$model brand=$brand '
        'device=$device swdp=$smallestWidthDp fold18=$isXiaomi18Fold');
  }
}