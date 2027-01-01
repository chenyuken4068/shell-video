import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

/// 透明模板视频导出滤镜性能回归（用 video1.mp4 实测后固化）：
/// 1) 1080p/720p 只能按长边封顶、绝不向上放大；旧 '-2:1920' 会把方形/横屏/4:3 画布放大到 1920 长边。
/// 2) 视频背景层走 yuv420p（与 RGBA 中转逐像素一致但更省），静态图仍走 rgba 保留透明通道。
void main() {
  final src = File('lib/services/composer.dart').readAsStringSync();
  final i = src.indexOf('static Future<void> composeTransparent(');
  final j = src.indexOf('static final _timeRe', i);
  final body = (i >= 0 && j > i) ? src.substring(i, j) : '';

  test('composeTransparent 存在且可定位', () {
    expect(i, greaterThan(0));
    expect(body.length, greaterThan(1000));
  });

  test('composeTransparent 1080p/720p 只封顶不放大', () {
    expect(body.contains("'-2:1920'"), isFalse,
        reason: '旧写法 -2:1920 会把非 9:16 画布强行拉大到 1920 长边');
    expect(body.contains("'-2:1280'"), isFalse);
    expect(body.contains(r"'min(iw\\,1920):-2'"), isTrue);
    expect(body.contains(r"'-2:min(ih\\,1920)'"), isTrue);
    expect(body.contains(r"'min(iw\\,1280):-2'"), isTrue);
    expect(body.contains(r"'-2:min(ih\\,1280)'"), isTrue);
  });

  test('composeTransparent 视频背景层走 yuv420p、静态图保留 rgba', () {
    expect(body.contains("format=\${asVideo ? 'yuv420p' : 'rgba'}[bgv]"), isTrue);
  });
}