import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart' show Color;
import 'package:image/image.dart' as img;

/// 参考 AuraPlayer 的封面取色（coverMonetSeed）思路：
/// 1. 缩到 64×64 采样（最多 4096 像素），跳过 alpha < 128 的透明点；
/// 2. 颜色量化成少量桶（每通道 5bit，相当于粗粒度 Celebi 量化）；
/// 3. 按「像素占比 + 彩度」评分，优先选有彩度、明暗适中的主色（Score 思路）；
///    全灰/黑白图则回退到占比最高的颜色。
class DominantColor {
  static const int fallbackArgb = 0xFF6750A4;

  /// 从图片文件提取主色；失败返回 null
  static Future<Color?> fromFile(String path) async {
    try {
      final bytes = await File(path).readAsBytes();
      final argb = await compute(dominantArgbFromBytes, bytes);
      if (argb == null) return null;
      return Color(argb);
    } catch (_) {
      return null;
    }
  }

  /// 纯解码逻辑（可在 isolate 中运行），返回 0xFFRRGGBB；失败返回 null
  static int? dominantArgbFromBytes(Uint8List bytes) {
    try {
      final im = img.decodeImage(bytes);
      if (im == null) return null;
      return dominantArgbFromImage(im);
    } catch (_) {
      return null;
    }
  }

  /// 从已解码图片提取主色（64×64 采样 + 量化分桶 + 彩度评分）
  static int? dominantArgbFromImage(img.Image im) {
    try {
      if (im.width == 0 || im.height == 0) return null;
      final small = img.copyResize(
        im,
        width: 64,
        height: 64,
        interpolation: img.Interpolation.average,
      );

      const bins = 1 << 15; // 32 * 32 * 32
      final count = List<int>.filled(bins, 0);
      final sumR = List<int>.filled(bins, 0);
      final sumG = List<int>.filled(bins, 0);
      final sumB = List<int>.filled(bins, 0);

      for (var y = 0; y < small.height; y++) {
        for (var x = 0; x < small.width; x++) {
          final p = small.getPixel(x, y);
          if (p.a < 128) continue;
          final r = p.r.toInt().clamp(0, 255);
          final g = p.g.toInt().clamp(0, 255);
          final b = p.b.toInt().clamp(0, 255);
          final key = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3);
          count[key]++;
          sumR[key] += r;
          sumG[key] += g;
          sumB[key] += b;
        }
      }

      // 先判断是否存在「有彩度且明暗适中」的候选
      var hasChromatic = false;
      for (var k = 0; k < bins; k++) {
        final c = count[k];
        if (c == 0) continue;
        final r = sumR[k] / c;
        final g = sumG[k] / c;
        final b = sumB[k] / c;
        final chroma = (_max3(r, g, b) - _min3(r, g, b)) / 255.0;
        final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
        if (chroma >= 0.10 && lum >= 0.08 && lum <= 0.92) {
          hasChromatic = true;
          break;
        }
      }

      var bestScore = -1.0;
      var bestArgb = fallbackArgb;
      for (var k = 0; k < bins; k++) {
        final c = count[k];
        if (c == 0) continue;
        final r = sumR[k] / c;
        final g = sumG[k] / c;
        final b = sumB[k] / c;
        final chroma = (_max3(r, g, b) - _min3(r, g, b)) / 255.0;
        final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
        final chromatic = chroma >= 0.10 && lum >= 0.08 && lum <= 0.92;
        if (hasChromatic && !chromatic) continue;
        final score = c * (0.15 + math.pow(chroma, 1.5)) *
            (1.0 - (lum - 0.5).abs() * 0.35);
        if (score > bestScore) {
          bestScore = score;
          bestArgb = 0xFF000000 |
              (r.round().clamp(0, 255) << 16) |
              (g.round().clamp(0, 255) << 8) |
              b.round().clamp(0, 255);
        }
      }
      return bestScore < 0 ? null : bestArgb;
    } catch (_) {
      return null;
    }
  }

  static double _max3(double a, double b, double c) =>
      math.max(a, math.max(b, c));

  static double _min3(double a, double b, double c) =>
      math.min(a, math.min(b, c));
}