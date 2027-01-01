import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'dominant_color.dart';

class _AmbientParams {
  final Uint8List bytes;
  final int canvasW;
  final int canvasH;
  final double blurValue;

  const _AmbientParams(
      this.bytes, this.canvasW, this.canvasH, this.blurValue);
}

/// AuraPlayer AURORA_BLUR 风格的模糊取色背景。
///
/// 流程：
/// 1. 按画布比例裁切，缩小到约 48×64（短边 48，比例跟随画布）；
/// 2. 在小图上做高斯模糊（固定强模糊）；
/// 3. 双三次放大到输出尺寸；
/// 4. 底层基色 #F6F7FA，叠加 3 个按上/中/下分区取色、保留原色饱和度的径向渐变光斑；
/// 5. 强模糊图片层以 35% 透明度叠在光斑上（只作颜色底，不再叠加浅色 veil）。
class AmbientBackground {
  static const String baseHex = 'F6F7FA';

  /// 环境背景复用判定：生成结果只取决于「素材来源 + 画布宽高比 + 模糊度」，
  /// 输出分辨率长边固定 640，与画布实际像素尺寸无关。
  /// 因此设计壳移动/缩放（画布宽高同时变大变小、比例不变）时可直接复用已生成背景，不重算。
  /// 宽高比比较留 1% 容差，避免画布尺寸取整抖动造成误判。
  static bool isSameScene({
    required String? prevSource,
    required int prevW,
    required int prevH,
    required double prevBlur,
    required String? sourcePath,
    required int canvasW,
    required int canvasH,
    required double blurValue,
  }) {
    if (prevSource != sourcePath) return false;
    if ((prevBlur - blurValue).abs() >= 0.01) return false;
    if (prevW <= 0 || prevH <= 0 || canvasW <= 0 || canvasH <= 0) return false;
    final a = prevW / prevH;
    final b = canvasW / canvasH;
    return ((a - b).abs() / a) <= 0.01;
  }

  /// 生成（或复用缓存的）环境背景 PNG 文件，返回文件路径；失败返回 null
  static Future<String?> buildFile({
    required String sourcePath,
    required int canvasW,
    required int canvasH,
    required double blurValue,
  }) async {
    try {
      final f = File(sourcePath);
      if (!await f.exists()) return null;
      final stat = await f.stat();
      final key =
          '${sourcePath.hashCode}_${stat.size}_${stat.modified.millisecondsSinceEpoch}_${canvasW}x${canvasH}_${blurValue.round()}';
      final tmp = await getTemporaryDirectory();
      final dir = Directory(p.join(tmp.path, 'ambient_bg'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final out = File(p.join(dir.path, 'amb_$key.png'));
      if (await out.exists()) return out.path;
      final bytes = await f.readAsBytes();
      final png = await compute(_buildAmbientPng,
          _AmbientParams(bytes, canvasW, canvasH, blurValue));
      if (png == null) return null;
      await out.writeAsBytes(png, flush: true);
      return out.path;
    } catch (_) {
      return null;
    }
  }

  /// 纯计算（isolate）：返回 PNG 字节；失败返回 null
  static Uint8List? buildAmbientBytesForTest(
          Uint8List bytes, int canvasW, int canvasH, double blurValue) =>
      _buildAmbientPng(_AmbientParams(bytes, canvasW, canvasH, blurValue));
}

Uint8List? _buildAmbientPng(_AmbientParams params) {
  try {
    final src = img.decodeImage(params.bytes);
    if (src == null || src.width == 0 || src.height == 0) return null;
    final aspect = params.canvasW / params.canvasH;
    final cropped = _cropCover(src, aspect);

    // 从封面取主色兜底；光斑按上/中/下三个区域分别取色，并保留原色饱和度
    final seed = DominantColor.dominantArgbFromImage(cropped) ??
        DominantColor.fallbackArgb;
    final orbs = _paletteOrbsFromCover(cropped, seed);

    // 输出分辨率：长边 640，保证放大到任意画布都足够柔和且生成快
    int outW, outH;
    if (aspect >= 1) {
      outW = 640;
      outH = math.max(1, (outW / aspect).round());
    } else {
      outH = 640;
      outW = math.max(1, (outH * aspect).round());
    }
    // 低分辨率：短边 48（3:4 → 48×64）
    int lowW, lowH;
    if (aspect >= 1) {
      lowW = 64;
      lowH = math.max(1, (lowW / aspect).round());
    } else {
      lowW = 48;
      lowH = math.max(1, (lowW / aspect).round());
    }
    var small = img.copyResize(
      cropped,
      width: lowW,
      height: lowH,
      interpolation: img.Interpolation.average,
    );
    // AuraPlayer 风格：图片层只作颜色底，使用固定的强模糊 + 30% 透明度叠加
    // 低清按画布宽度换算：48dp / 360dp ≈ 0.1333；image 包 radius = sigma * 1.5
    // 48 宽低清 → sigma≈6.4 → radius≈10（与 AuraPlayer 预览一致）
    final blurRadius = math.max(1, (lowW * 48 / 360.0 * 1.5).round());
    small = img.gaussianBlur(small, radius: blurRadius);
    final up = img.copyResize(
      small,
      width: outW,
      height: outH,
      interpolation: img.Interpolation.cubic,
    );

    // 基色 #F6F7FA
    const baseR = 246, baseG = 247, baseB = 250;
    final radius = math.max(outW * 0.85, outH * 0.55);
    final centers = [
      [outW * 0.22, outH * 0.25],
      [outW * 0.78, outH * 0.50],
      [outW * 0.38, outH * 0.85],
    ];
    final out = img.Image(width: outW, height: outH, numChannels: 3);
    for (var y = 0; y < outH; y++) {
      for (var x = 0; x < outW; x++) {
        // 1) 基色 #F6F7FA
        var r = baseR.toDouble();
        var g = baseG.toDouble();
        var b = baseB.toDouble();
        // 2) 叠加 3 个径向渐变光斑（stops: 0→.72, .35→.50, .70→.16, 1→0）
        for (var i = 0; i < 3; i++) {
          final dx = x - centers[i][0];
          final dy = y - centers[i][1];
          final d = (math.sqrt(dx * dx + dy * dy) / radius).clamp(0.0, 1.0);
          final a = _orbAlpha(d);
          if (a <= 0) continue;
          final o = orbs[i];
          r = r * (1 - a) + o[0] * a;
          g = g * (1 - a) + o[1] * a;
          b = b * (1 - a) + o[2] * a;
        }
        // 3) 强模糊图片层以 35% 透明度叠在光斑 / 基色上（只作颜色底）
        final px = up.getPixel(x, y);
        r = r * 0.65 + px.r * 0.35;
        g = g * 0.65 + px.g * 0.35;
        b = b * 0.65 + px.b * 0.35;
        out.setPixelRgb(x, y, r.round().clamp(0, 255),
            g.round().clamp(0, 255), b.round().clamp(0, 255));
      }
    }
    return img.encodePng(out);
  } catch (_) {
    return null;
  }
}

double _orbAlpha(double d) {
  if (d <= 0.35) {
    return 0.72 + (0.50 - 0.72) * (d / 0.35);
  }
  if (d <= 0.70) {
    return 0.50 + (0.16 - 0.50) * ((d - 0.35) / 0.35);
  }
  return 0.16 * (1 - (d - 0.70) / 0.30);
}

img.Image _cropCover(img.Image src, double aspect) {
  final sw = src.width.toDouble();
  final sh = src.height.toDouble();
  if (sw / sh > aspect) {
    final nw = (sh * aspect).round().clamp(1, src.width);
    final x0 = ((src.width - nw) / 2).round();
    return img.copyCrop(src, x: x0, y: 0, width: nw, height: src.height);
  } else {
    final nh = (sw / aspect).round().clamp(1, src.height);
    final y0 = ((src.height - nh) / 2).round();
    return img.copyCrop(src, x: 0, y: y0, width: src.width, height: nh);
  }
}

/// 按上/中/下三个区域分别取主色作为 3 个光斑色，保留原图饱和度，
/// 只做轻微提亮与亮度范围约束，避免高饱和封面被冲成浅粉/浅灰。
List<List<double>> _paletteOrbsFromCover(img.Image cropped, int seedArgb) {
  final h = cropped.height;
  final y1 = math.max(1, h ~/ 3);
  final y2 = math.max(y1 + 1, h * 2 ~/ 3);
  final seeds = <int>[];
  for (final band in [
    [0, y1],
    [y1, y2],
    [y2, h],
  ]) {
    final y0 = band[0].clamp(0, h - 1);
    final yEnd = band[1].clamp(y0 + 1, h);
    final part = img.copyCrop(cropped,
        x: 0, y: y0, width: cropped.width, height: yEnd - y0);
    seeds.add(DominantColor.dominantArgbFromImage(part) ?? seedArgb);
  }
  final seedHsl = _rgbToHsl(seedArgb);
  return seeds.map((argb) => _vividOrbFromArgb(argb, seedHsl[0])).toList();
}

List<double> _vividOrbFromArgb(int argb, double fallbackHue) {
  var r = ((argb >> 16) & 0xFF) / 255.0;
  var g = ((argb >> 8) & 0xFF) / 255.0;
  var b = (argb & 0xFF) / 255.0;
  final hsl = _rgbToHslList(r, g, b);
  var hue = hsl[0];
  var s = hsl[1];
  var l = hsl[2];
  if (s < 0.12) {
    // 灰色区域用主色色相补一点色彩，避免光斑发灰
    hue = fallbackHue;
    s = 0.55;
  } else {
    s = s.clamp(0.72, 0.96).toDouble();
  }
  l = (l * 0.85 + 0.55 * 0.15).clamp(0.42, 0.62).toDouble();
  return _hsl(hue, s, l);
}

List<double> _rgbToHsl(int argb) {
  final r = ((argb >> 16) & 0xFF) / 255.0;
  final g = ((argb >> 8) & 0xFF) / 255.0;
  final b = (argb & 0xFF) / 255.0;
  return _rgbToHslList(r, g, b);
}

List<double> _rgbToHslList(double r, double g, double b) {
  final maxC = math.max(r, math.max(g, b));
  final minC = math.min(r, math.min(g, b));
  var h = 0.0;
  var s = 0.0;
  final l = (maxC + minC) / 2;
  final d = maxC - minC;
  if (d > 1e-6) {
    s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC);
    if (maxC == r) {
      h = ((g - b) / d + (g < b ? 6 : 0));
    } else if (maxC == g) {
      h = (b - r) / d + 2;
    } else {
      h = (r - g) / d + 4;
    }
    h *= 60;
  }
  return [h, s, l];
}

List<double> _hsl(double h, double s, double l) {
  final c = (1 - (2 * l - 1).abs()) * s;
  final hp = (h % 360) / 60.0;
  final x = c * (1 - (hp % 2 - 1).abs());
  double r = 0, g = 0, b = 0;
  if (hp < 1) {
    r = c; g = x;
  } else if (hp < 2) {
    r = x; g = c;
  } else if (hp < 3) {
    g = c; b = x;
  } else if (hp < 4) {
    g = x; b = c;
  } else if (hp < 5) {
    r = x; b = c;
  } else {
    r = c; b = x;
  }
  final m = l - c / 2;
  return [(r + m) * 255, (g + m) * 255, (b + m) * 255];
}