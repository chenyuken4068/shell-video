import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 生成屏幕区域的圆角遮罩（白色=屏幕内，黑色=圆角外）
class CornerMask {
  /// 生成并缓存圆角遮罩 PNG，返回路径
  /// 圆弧统一向外扩 5px（直边不动）：R 值算偏小时少裁一点，防白边；
  /// 溢出由外壳盖住（普通台外壳最后画，透明台也改为外壳最后画）
  /// r = 左侧圆角；r2 = 右侧圆角（D 型屏，缺省同 r）
  static Future<String> ensure(int w, int h, int r, [int? r2]) async {
    final rL = r.clamp(0, w ~/ 2);
    final rR = (r2 == null || r2 <= 0 ? r : r2).clamp(0, w ~/ 2);
    final cache = await getTemporaryDirectory();
    final dir = Directory(p.join(cache.path, 'masks'));
    await dir.create(recursive: true);
    const o = 0; // 严格按 r 裁切，不外扩（外扩会让右侧圆角漏到边框上）
    final path = p.join(dir.path, 'mask_${w}x${h}_r${rL}_r${rR}_o$o.png');
    if (await File(path).exists()) return path;

    final image = img.Image(width: w, height: h);
    image.clear(img.ColorRgb8(0, 0, 0));
    final white = img.ColorRgb8(255, 255, 255);

    // 直边：左右圆角不同 → 各自内缩
    img.fillRect(image, x1: rL, y1: 0, x2: w - rR - 1, y2: h - 1, color: white);
    // 左边竖带（上下各让 rL）与右边竖带（上下各让 rR）—— 不能取 max，否则小圆角一侧会留白条
    img.fillRect(image, x1: 0, y1: rL, x2: w - 1, y2: h - rL - 1, color: white);
    img.fillRect(image, x1: 0, y1: rR, x2: w - 1, y2: h - rR - 1, color: white);
    // 四角圆弧：左边 rL，右边 rR
    img.fillCircle(image, x: rL - o, y: rL - o, radius: rL, color: white);
    img.fillCircle(image, x: rL - o, y: h - rL - 1 + o, radius: rL, color: white);
    img.fillCircle(image, x: w - rR - 1 + o, y: rR - o, radius: rR, color: white);
    img.fillCircle(image, x: w - rR - 1 + o, y: h - rR - 1 + o, radius: rR, color: white);

    final png = img.encodePng(image);
    await File(path).writeAsBytes(png);
    return path;
  }

  /// D 型屏 / 异形屏：用壳图屏幕孔的真实 alpha 当遮罩
  /// 注意：屏幕矩形四个角外面也是透明的（机身外的透明背景）→
  /// 要从四条边把「外部透明」flood 掉，剩下的内部透明区才是屏幕孔。
  static Future<String> fromCaseImage(String casePath, int sx, int sy, int sw,
      int sh, int outW, int outH) async {
    try {
      final f = File(casePath);
      if (!await f.exists()) return '';
      final cache = await getTemporaryDirectory();
      final dir = Directory(p.join(cache.path, 'masks'));
      await dir.create(recursive: true);
      final key = '${casePath.hashCode}_${sx}_${sy}_${sw}_${sh}_${outW}x$outH';
      final path = p.join(dir.path, 'case_$key.png');
      if (await File(path).exists()) return path;
      final raw = img.decodeImage(await f.readAsBytes());
      if (raw == null) return '';
      var crop = img.copyCrop(raw, x: sx, y: sy, width: sw, height: sh);
      if (outW != sw || outH != sh) {
        crop = img.copyResize(crop, width: outW, height: outH);
      }
      final n = outW * outH;
      final transparent = Uint8List(n);
      for (var y = 0; y < outH; y++) {
        for (var x = 0; x < outW; x++) {
          transparent[y * outW + x] = crop.getPixel(x, y).a < 128 ? 1 : 0;
        }
      }
      // 从屏幕中心 flood 透明像素 → 得到「屏幕孔」连通域
      // （屏幕矩形四个角外面也是透明的，不能从四边 flood，否则会把孔也吃掉）
      final hole = Uint8List(n);
      final q = <int>[];
      final cidx = (outH ~/ 2) * outW + (outW ~/ 2);
      if (transparent[cidx] == 1) {
        hole[cidx] = 1;
        q.add(cidx);
      } else {
        // 中心不透明（有摄像头/壁纸）→ 从中间一行找第一个透明像素
        var found = false;
        for (var x = outW ~/ 2; x < outW && !found; x++) {
          final idx = (outH ~/ 2) * outW + x;
          if (transparent[idx] == 1) {
            hole[idx] = 1; q.add(idx); found = true; break;
          }
        }
        for (var x = outW ~/ 2; x >= 0 && !found; x--) {
          final idx = (outH ~/ 2) * outW + x;
          if (transparent[idx] == 1) {
            hole[idx] = 1; q.add(idx); found = true; break;
          }
        }
      }
      var head = 0;
      while (head < q.length) {
        final idx = q[head++];
        final x = idx % outW;
        final y = idx ~/ outW;
        void tryAdd(int ni) {
          if (hole[ni] == 1 || transparent[ni] == 0) return;
          hole[ni] = 1;
          q.add(ni);
        }
        if (x > 0) tryAdd(idx - 1);
        if (x < outW - 1) tryAdd(idx + 1);
        if (y > 0) tryAdd(idx - outW);
        if (y < outH - 1) tryAdd(idx + outW);
      }
      final outside = hole; // 复用：hole=1 表示屏幕内的透明像素
      final mask = img.Image(width: outW, height: outH);
      for (var y = 0; y < outH; y++) {
        for (var x = 0; x < outW; x++) {
          final idx = y * outW + x;
          final on = outside[idx] == 1;
          mask.setPixelRgb(x, y, on ? 255 : 0, on ? 255 : 0, on ? 255 : 0);
        }
      }
      await File(path).writeAsBytes(img.encodePng(mask));
      return path;
    } catch (_) {
      return '';
    }
  }


}
