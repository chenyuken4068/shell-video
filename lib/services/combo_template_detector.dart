import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 正反 / 多机并排透明模板识别（纯算法，无 Flutter 依赖，可单测）。
///
/// 背景：带壳截图模板有「透明屏幕孔」类（OPPO Find X10 Pro Max 正反并排等），
/// 屏幕孔已被抠成 alpha=0，且整张图外部也透明。旧逻辑用「中心 50% 区域透明占比
/// ≥60%」判断，正反模板里屏幕孔整体偏右，中心区域被背面机身占掉 → 误判成非透明
/// 模板 → 走找种子+颜色抠图+黑边标定 → 标定框错位。
///
/// 新逻辑：屏幕孔 = 被不透明机身完全包围的最大「内部透明连通域」（与图片边界不连）。
class ComboTemplateDetector {
  /// 内部透明连通域检测：从四条边界 flood 掉外部透明后，剩余面积最大的透明块。
  /// 返回 (x1, y1, x2, y2, area)；无满足面积阈值的内部透明孔返回 null。
  static (int, int, int, int, int)? innerTransparentHole(img.Image raw) {
    final w = raw.width, h = raw.height;
    final n = w * h;
    // 0=未访问 1=边界外透明 2=已访问内部透明 3=不透明
    final state = Uint8List(n);
    final queue = Uint32List(n);
    int idx(int x, int y) => y * w + x;
    bool trIdx(int i) {
      final x = i % w, y = i ~/ w;
      return raw.getPixel(x, y).a < 128;
    }

    // ① 从四条边界把「与边界连通」的透明像素全部标记为外部透明
    var qh = 0, qt = 0;
    void pushBorder(int x, int y) {
      final i = idx(x, y);
      if (state[i] != 0) return;
      if (!trIdx(i)) {
        state[i] = 3;
        return;
      }
      state[i] = 1;
      queue[qt++] = i;
    }

    for (var x = 0; x < w; x++) {
      pushBorder(x, 0);
      pushBorder(x, h - 1);
    }
    for (var y = 1; y < h - 1; y++) {
      pushBorder(0, y);
      pushBorder(w - 1, y);
    }
    while (qh < qt) {
      final i = queue[qh++];
      final x = i % w, y = i ~/ w;
      void tryPush(int nx, int ny) {
        final j = ny * w + nx;
        if (state[j] != 0) return;
        if (!trIdx(j)) {
          state[j] = 3;
          return;
        }
        state[j] = 1;
        queue[qt++] = j;
      }

      if (x > 0) tryPush(x - 1, y);
      if (x < w - 1) tryPush(x + 1, y);
      if (y > 0) tryPush(x, y - 1);
      if (y < h - 1) tryPush(x, y + 1);
    }

    // ② 扫描剩余未访问透明像素，取面积最大的内部连通块
    var bestArea = 0, bestX1 = 0, bestY1 = 0, bestX2 = 0, bestY2 = 0;
    final minArea = (w * h * 0.015).round();
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = idx(x, y);
        if (state[i] != 0) continue;
        if (!trIdx(i)) {
          state[i] = 3;
          continue;
        }
        qh = 0;
        qt = 0;
        state[i] = 2;
        queue[qt++] = i;
        var area = 0, x1 = x, y1 = y, x2 = x, y2 = y;
        while (qh < qt) {
          final c = queue[qh++];
          final cx = c % w, cy = c ~/ w;
          area++;
          if (cx < x1) x1 = cx;
          if (cx > x2) x2 = cx;
          if (cy < y1) y1 = cy;
          if (cy > y2) y2 = cy;
          void tryPush(int nx, int ny) {
            final j = ny * w + nx;
            if (state[j] != 0) return;
            if (!trIdx(j)) {
              state[j] = 3;
              return;
            }
            state[j] = 2;
            queue[qt++] = j;
          }

          if (cx > 0) tryPush(cx - 1, cy);
          if (cx < w - 1) tryPush(cx + 1, cy);
          if (cy > 0) tryPush(cx, cy - 1);
          if (cy < h - 1) tryPush(cx, cy + 1);
        }
        if (area > bestArea && area >= minArea) {
          bestArea = area;
          bestX1 = x1;
          bestY1 = y1;
          bestX2 = x2;
          bestY2 = y2;
        }
      }
    }
    if (bestArea < minArea) return null;
    return (bestX1, bestY1, bestX2, bestY2, bestArea);
  }

  /// 不透明内容 bbox（alpha>=128），用于判断正反/多机并排模板
  static (int, int, int, int) opaqueBounds(img.Image raw) {
    final w = raw.width, h = raw.height;
    var x1 = w, y1 = h, x2 = -1, y2 = -1;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        if (raw.getPixel(x, y).a >= 128) {
          if (x < x1) x1 = x;
          if (x > x2) x2 = x;
          if (y < y1) y1 = y;
          if (y > y2) y2 = y;
        }
      }
    }
    if (x2 < 0) return (0, 0, w - 1, h - 1);
    return (x1, y1, x2, y2);
  }

  /// 透明屏幕孔轮廓拟合圆角 R：四角分别取边界采样点按圆方程
  /// r = (dx+dy)+sqrt(2 dx dy) 反解，四角各取中位数后再取中位数
  /// （对单角噪点 / 摄像头开孔稳健）。无有效样本返回 -1。
  static int cornerRFromHole(img.Image raw, int x1, int y1, int x2, int y2) {
    final w = raw.width, h = raw.height;
    bool tr(int x, int y) =>
        x >= 0 && x < w && y >= 0 && y < h && raw.getPixel(x, y).a < 128;
    final maxScanY = math.min(260, (y2 - y1) ~/ 3);
    final maxScanX = math.min(260, (x2 - x1) ~/ 3);
    final all = <double>[];
    void collect(int sx, int sy, int dirX, int dirY) {
      final rs = <double>[];
      for (var dy = 2; dy <= maxScanY; dy += 3) {
        for (var dx = 2; dx <= maxScanX; dx += 2) {
          final x = sx + dirX * dx, y = sy + dirY * dy;
          if (!tr(x, y)) continue;
          // 该行第一个透明点即边界
          rs.add((dx + dy) + math.sqrt(2.0 * dx * dy));
          break;
        }
      }
      if (rs.isEmpty) return;
      rs.sort();
      all.add(rs[rs.length ~/ 2]);
    }

    collect(x1, y1, 1, 1); // 左上
    collect(x2, y1, -1, 1); // 右上
    collect(x1, y2, 1, -1); // 左下
    collect(x2, y2, -1, -1); // 右下
    if (all.isEmpty) return -1;
    all.sort();
    return all[all.length ~/ 2].round();
  }

  /// 正反/多机并排模板判定：屏幕孔中心 ≠ 整张不透明内容中心（水平偏移 > 0.2*孔宽），
  /// 或内容宽度 > 1.25*孔宽 → 画布需按「整张壳图居中」（wrapCase）。
  static bool detectWrapCase(
      img.Image raw, int hx1, int hy1, int hx2, int hy2) {
    final ob = opaqueBounds(raw);
    final hCx = (hx1 + hx2) / 2;
    final oCx = (ob.$1 + ob.$3) / 2;
    final holeW = (hx2 - hx1 + 1).toDouble();
    final opaqueW = (ob.$3 - ob.$1 + 1).toDouble();
    return (hCx - oCx).abs() > holeW * 0.2 || opaqueW > holeW * 1.25;
  }
}