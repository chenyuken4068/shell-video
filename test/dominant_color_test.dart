import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shell_video_app/services/dominant_color.dart';

int _rgb(int r, int g, int b) => 0xFF000000 | (r << 16) | (g << 8) | b;

void main() {
  group('AuraPlayer 式主色提取', () {
    test('纯红色图片 → 返回红色', () {
      final im = img.Image(width: 64, height: 64);
      img.fill(im, color: img.ColorRgb8(255, 0, 0));
      final argb = DominantColor.dominantArgbFromBytes(
          Uint8List.fromList(img.encodePng(im)));
      expect(argb, isNotNull);
      expect((argb! >> 16) & 0xFF, greaterThan(230));
      expect((argb >> 8) & 0xFF, lessThan(25));
      expect(argb & 0xFF, lessThan(25));
    });

    test('白底 + 蓝色主体 → 优先选有彩度的蓝色而不是白底', () {
      final im = img.Image(width: 64, height: 64);
      img.fill(im, color: img.ColorRgb8(250, 250, 250));
      for (var y = 0; y < 64; y++) {
        for (var x = 0; x < 20; x++) {
          im.setPixelRgb(x, y, 20, 90, 220);
        }
      }
      final argb = DominantColor.dominantArgbFromBytes(
          Uint8List.fromList(img.encodePng(im)));
      expect(argb, isNotNull);
      expect((argb! >> 16) & 0xFF, lessThan(60));
      expect((argb >> 8) & 0xFF, lessThan(130));
      expect(argb & 0xFF, greaterThan(180));
    });

    test('灰度图 → 回退到占比最高的灰色', () {
      final im = img.Image(width: 64, height: 64);
      img.fill(im, color: img.ColorRgb8(128, 128, 128));
      final argb = DominantColor.dominantArgbFromBytes(
          Uint8List.fromList(img.encodePng(im)));
      expect(argb, _rgb(128, 128, 128));
    });

    test('全透明图 → 返回 null（由调用方兜底颜色）', () {
      final im = img.Image(width: 8, height: 8, numChannels: 4);
      for (var y = 0; y < 8; y++) {
        for (var x = 0; x < 8; x++) {
          im.setPixelRgba(x, y, 0, 0, 0, 0);
        }
      }
      final argb = DominantColor.dominantArgbFromBytes(
          Uint8List.fromList(img.encodePng(im)));
      expect(argb, isNull);
    });
  });
}