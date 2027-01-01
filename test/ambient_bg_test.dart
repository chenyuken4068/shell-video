import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shell_video_app/services/ambient_bg.dart';

void main() {
  group('AuraPlayer AURORA_BLUR 模糊取色背景', () {
    test('3:4 画布：输出 480×640，分区原色光斑保留饱和度', () {
      final src = img.Image(width: 120, height: 240, numChannels: 3);
      for (var y = 0; y < src.height; y++) {
        for (var x = 0; x < src.width; x++) {
          // 左上红、右下绿，模拟封面双色
          if (x < src.width / 2) {
            src.setPixelRgb(x, y, 220, 40, 40);
          } else {
            src.setPixelRgb(x, y, 40, 180, 80);
          }
        }
      }
      final png = AmbientBackground.buildAmbientBytesForTest(
          img.encodePng(src), 3000, 4000, 18);
      expect(png, isNotNull);
      final out = img.decodePng(png!)!;
      expect(out.width, 480);
      expect(out.height, 640);
      // 取中心区域：不再被浅色 veil 冲淡，亮度正常且仍保有明显饱和度
      var sum = 0.0;
      var satSum = 0.0;
      var n = 0;
      for (var y = 200; y < 440; y += 8) {
        for (var x = 100; x < 380; x += 8) {
          final p = out.getPixel(x, y);
          final mx = [p.r, p.g, p.b].reduce((a, b) => a > b ? a : b);
          final mn = [p.r, p.g, p.b].reduce((a, b) => a < b ? a : b);
          sum += (p.r + p.g + p.b) / 3;
          if (mx > 0) satSum += (mx - mn) / mx;
          n++;
        }
      }
      expect(sum / n, greaterThan(100));
      expect(satSum / n, greaterThan(0.25));
      // 不是纯白 / 纯单色：光斑让像素之间有明显差异
      final a = out.getPixel(40, 40);
      final b = out.getPixel(440, 600);
      final diff = (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
      expect(diff, greaterThan(6));
    });

    test('9:16 画布：按比例输出 360×640', () {
      final src = img.Image(width: 90, height: 160, numChannels: 3);
      for (var y = 0; y < src.height; y++) {
        for (var x = 0; x < src.width; x++) {
          src.setPixelRgb(x, y, 30, 80, 200);
        }
      }
      final png = AmbientBackground.buildAmbientBytesForTest(
          img.encodePng(src), 1080, 1920, 18);
      expect(png, isNotNull);
      final out = img.decodePng(png!)!;
      expect(out.width, 360);
      expect(out.height, 640);
    });

    test('自动取色与导入背景图开启高斯模糊都走环境背景管线', () {
      var d = Directory.current;
      while (!File('${d.path}/pubspec.yaml').existsSync() &&
          d.parent.path != d.path) {
        d = d.parent;
      }
      final part = File('${d.path}/lib/screens/compose_transparent_part.dart')
          .readAsStringSync();
      final screen =
          File('${d.path}/lib/screens/compose_screen.dart').readAsStringSync();
      expect(part.contains('if (bgBlurOn && (bgImagePath ?? \'\').isNotEmpty) return bgImagePath;'),
          isTrue);
      expect(part.contains('AmbientBackground.buildFile('), isTrue);
      expect(part.contains("'已生成模糊取色背景'"), isTrue);
      expect(screen.contains('syncAmbientBackground('), isTrue);
      expect(screen.contains('await ensureAmbientBackground();'), isTrue);
      expect(screen.contains('if (_ambientReady) return ambientBgPath;'), isTrue);
      final ambient = File('${d.path}/lib/services/ambient_bg.dart')
          .readAsStringSync();
      expect(ambient.contains('r = r * 0.65 + px.r * 0.35;'), isTrue);
      expect(ambient.contains('_paletteOrbsFromCover('), isTrue);
      expect(ambient.contains('veilAlpha'), isFalse);
      expect(ambient.contains('lowW * 48 / 360.0 * 1.5'), isTrue);
      // 不再提供模糊度滑杆（背景图缩放/偏移的 Slider 仍保留）
      final blurRow = RegExp(r'Widget buildBgBlurRow\(\) \{[\s\S]*?\n  \}')
          .firstMatch(part)!
          .group(0)!;
      expect(blurRow.contains('Slider('), isFalse);
      expect(blurRow.contains("'模糊度'"), isFalse);
    });

    test('设计壳移动/缩放只改画布像素尺寸、比例不变 → 复用已生成背景，不重算', () {
      // 9:16 画布：壳放大/缩小导致画布像素尺寸从 1080×1920 变成 860×1530（取整误差内）
      expect(
        AmbientBackground.isSameScene(
          prevSource: '/tmp/a.png',
          prevW: 1080,
          prevH: 1920,
          prevBlur: 18,
          sourcePath: '/tmp/a.png',
          canvasW: 860,
          canvasH: 1530,
          blurValue: 18,
        ),
        isTrue,
      );
      // 横竖屏/画布比例真正变化 → 重算
      expect(
        AmbientBackground.isSameScene(
          prevSource: '/tmp/a.png',
          prevW: 1080,
          prevH: 1920,
          prevBlur: 18,
          sourcePath: '/tmp/a.png',
          canvasW: 1920,
          canvasH: 1080,
          blurValue: 18,
        ),
        isFalse,
      );
      // 换素材 → 重算
      expect(
        AmbientBackground.isSameScene(
          prevSource: '/tmp/a.png',
          prevW: 1080,
          prevH: 1920,
          prevBlur: 18,
          sourcePath: '/tmp/b.png',
          canvasW: 1080,
          canvasH: 1920,
          blurValue: 18,
        ),
        isFalse,
      );
      // 模糊度变化 → 重算
      expect(
        AmbientBackground.isSameScene(
          prevSource: '/tmp/a.png',
          prevW: 1080,
          prevH: 1920,
          prevBlur: 18,
          sourcePath: '/tmp/a.png',
          canvasW: 1080,
          canvasH: 1920,
          blurValue: 12,
        ),
        isFalse,
      );
    });
  });
}