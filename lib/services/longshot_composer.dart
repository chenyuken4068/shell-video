import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../models/shell_template.dart';

/// 单块最大高度（像素）。
/// 手机 GPU 最大纹理常见为 16384：整张 3 万像素高的画布一次 `picture.toImage`
/// 会被静默截断成左上角一块（实测 OPPO 长图 3293×34131 被截成 1580×16384，
/// 小米 15U 1758×17811 被截成 1617×16384）。分块渲染时每块高度不超过该值，
/// 再把各块像素按行直接拼成一张完整 PNG（不缩放、无接缝）。
const double kLongshotTileMaxHeight = 6480;

/// 长截图合成器
///
/// 原理（与效果图一致）：
/// 1. 画布宽 = 壳宽 / shellRatio（默认 80%）
/// 2. 内容按屏幕孔宽等比缩放，加屏幕圆角遮罩
/// 3. 壳在「中段边框恒宽、靠下」的位置切开：
///    · 顶部壳 = 0 .. cut
///    · 缺口 = 内容高 - 屏幕高，用「cut 那一横」拉伸补满
///    · 底部壳 = cut .. 壳底（含底部圆角）
/// 4. 背景：纯色，或背景图按画布宽缩放后竖向平铺；
///    bgMirror = true 时交替上下翻转（镜像复制），接缝无痕
/// 5. 输出：整幅画面只录制一次 Picture，按 ≤ [kLongshotTileMaxHeight] 的条带
///    逐块栅格化，再把各块 RGBA 行流式压进 PNG（不受 GPU 纹理上限影响）
class LongshotComposer {
  /// 素材是否为「长截图」类超长竖图：竖图高宽比 > 屏幕孔高宽比 × [factor]（默认 1.3）。
  ///
  /// 图片模式（壳不变形、屏幕孔固定）下放长截图：
  ///   · 等比裁切：等比放大到铺满屏幕孔 → 只截到中段（约一半内容被裁掉，还从中间截断）
  ///   · 拉伸贴合：整张长图硬压进屏幕孔比例 → 纵向被压扁（1200×5464 压到 47.8%）
  /// 这类素材应直接走长截图模式（内容等比 + 壳纵向拉长），两种画面合成设置都得到同一好结果。
  ///
  /// 例（小米 17 Pro / OPPO Find X10 Pro Max，屏幕孔高宽比约 2.17）：
  ///   · 小米 14 长截图 1200×5464（4.55）→ true（阈值 2.83）
  ///   · 同机普通截图 / 9:16 照片（约 2.2 / 1.78）→ false
  static bool isLongShot(
    int contentW,
    int contentH, {
    required int screenW,
    required int screenH,
    double factor = 1.3,
  }) {
    if (contentW <= 0 || contentH <= 0 || screenW <= 0 || screenH <= 0) {
      return false;
    }
    if (contentH <= contentW) return false; // 只认竖版超长图
    final hole = math.max(screenW, screenH) / math.min(screenW, screenH);
    return contentH / contentW > hole * factor;
  }

  /// 加载图片为 ui.Image
  static Future<ui.Image> _load(String path) async {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }

  /// 计算布局参数（预览与导出共用）
  static LongshotLayout layout({
    required ShellTemplate template,
    required int contentWidth,
    required int contentHeight,
    double shellRatio = 0.8,
    double topMargin = 90,
    double bottomMargin = 90,
  }) {
    final W = template.caseWidth.toDouble();
    final H = template.caseHeight.toDouble();
    final canvasW = (W / shellRatio).roundToDouble();
    final s = canvasW / W; // 壳绘制缩放
    final screenW = template.screenW * s;
    final screenH = template.screenH * s;
    final contentH = contentHeight * screenW / contentWidth;
    // 切点：中段边框恒宽、靠下（0.84 处，已验证小米14 上下边框同宽）
    final cut = (template.screenY + template.screenH * 0.84) * s;
    final gap = math.max(0.0, contentH - screenH);
    final phoneH = H * s + gap;
    final canvasH = topMargin + phoneH + bottomMargin;
    return LongshotLayout(
      canvasW: canvasW,
      canvasH: canvasH,
      shellScale: s,
      topMargin: topMargin,
      cut: cut,
      gap: gap,
      screenX: template.screenX * s,
      screenY: template.screenY * s,
      screenW: screenW,
      screenH: screenH,
      contentH: contentH,
      cornerR: template.cornerR * s,
      cornerR2: template.rightCornerR * s,
      caseW: W,
      caseH: H,
    );
  }

  /// 合成并返回完整 PNG 字节。
  ///
  /// [onFirstTile]：第一块（顶部 ≤ [tileMaxHeight] 高）栅格化完成后立即回调其
  /// 独立 PNG，供预览先显示第一块、不用等整张合成结束。
  static Future<Uint8List> compose({
    required ShellTemplate template,
    required String contentPath,
    String? bgImagePath,
    int bgColor = 0xFFFFFFFF,
    bool bgMirror = true,
    /// 背景高斯模糊（与合成台一致的 0~100 强度）
    bool bgBlur = false,
    double bgBlurSigma = 18,
    double shellRatio = 0.8,
    double topMargin = 90,
    double bottomMargin = 90,
    double tileMaxHeight = kLongshotTileMaxHeight,
    void Function(Uint8List png)? onFirstTile,
  }) async {
    final shell = await _load(template.casePath);
    final content = await _load(contentPath);
    ui.Image? bgImg;
    if (bgImagePath != null && await File(bgImagePath).exists()) {
      bgImg = await _load(bgImagePath);
    }
    try {
      final L = layout(
        template: template,
        contentWidth: content.width,
        contentHeight: content.height,
        shellRatio: shellRatio,
        topMargin: topMargin,
        bottomMargin: bottomMargin,
      );

      final w = L.canvasW.ceil();
      final h = L.canvasH.ceil();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);

      // ── ① 背景 ──
      canvas.drawRect(
        ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        ui.Paint()..color = ui.Color(bgColor),
      );
      if (bgImg != null) {
        // 高斯模糊：整层背景加 ImageFilter（sigma 按画布宽度换算，与预览一致）
        final blurring = bgBlur && bgBlurSigma > 0;
        if (blurring) {
          final s = bgBlurSigma * w / 360.0;
          canvas.saveLayer(
            ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
            ui.Paint()
              ..imageFilter = ui.ImageFilter.blur(sigmaX: s, sigmaY: s),
          );
        }
        final bw = L.canvasW;
        final bh = bw * bgImg.height / bgImg.width;
        var y = 0.0;
        var i = 0;
        while (y < h) {
          canvas.save();
          if (bgMirror && i.isOdd) {
            // 上下翻转（镜像复制）
            canvas.translate(0, y + bh);
            canvas.scale(1, -1);
            canvas.drawImageRect(
              bgImg,
              ui.Rect.fromLTWH(
                  0, 0, bgImg.width.toDouble(), bgImg.height.toDouble()),
              ui.Rect.fromLTWH(0, 0, bw, bh),
              ui.Paint()..filterQuality = ui.FilterQuality.high,
            );
          } else {
            canvas.drawImageRect(
              bgImg,
              ui.Rect.fromLTWH(
                  0, 0, bgImg.width.toDouble(), bgImg.height.toDouble()),
              ui.Rect.fromLTWH(0, y, bw, bh),
              ui.Paint()..filterQuality = ui.FilterQuality.high,
            );
          }
          canvas.restore();
          y += bh;
          i++;
        }
        // 背景模糊层结束
        if (blurring) canvas.restore();
      }

      // ── ② 内容（屏幕孔 + 圆角遮罩）──
      final dst = ui.Rect.fromLTWH(
        L.screenX,
        L.topMargin + L.screenY,
        L.screenW,
        L.contentH,
      );
      canvas.save();
      // D 型屏：左圆角 = cornerR，右圆角 = cornerR2
      canvas.clipRRect(ui.RRect.fromRectAndCorners(
        dst,
        topLeft: ui.Radius.circular(L.cornerR),
        bottomLeft: ui.Radius.circular(L.cornerR),
        topRight: ui.Radius.circular(L.cornerR2),
        bottomRight: ui.Radius.circular(L.cornerR2),
      ));
      canvas.drawImageRect(
        content,
        ui.Rect.fromLTWH(
            0, 0, content.width.toDouble(), content.height.toDouble()),
        dst,
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      canvas.restore();

      // ── ③ 壳（顶部 / 缺口拉伸 / 底部）──
      final paint = ui.Paint()..filterQuality = ui.FilterQuality.high;
      // 顶部：0 .. cut
      canvas.drawImageRect(
        shell,
        ui.Rect.fromLTWH(0, 0, L.caseW, L.cut / L.shellScale),
        ui.Rect.fromLTWH(0, L.topMargin, L.canvasW, L.cut),
        paint,
      );
      // 缺口：cut 那一横竖向拉伸
      if (L.gap > 0) {
        final bandY = L.cut / L.shellScale;
        canvas.drawImageRect(
          shell,
          ui.Rect.fromLTWH(0, bandY, L.caseW, 1),
          ui.Rect.fromLTWH(0, L.topMargin + L.cut, L.canvasW, L.gap),
          paint,
        );
      }
      // 底部：cut .. 壳底
      canvas.drawImageRect(
        shell,
        ui.Rect.fromLTWH(0, L.cut / L.shellScale, L.caseW,
            L.caseH - L.cut / L.shellScale),
        ui.Rect.fromLTWH(0, L.topMargin + L.cut + L.gap, L.canvasW,
            L.caseH * L.shellScale - L.cut),
        paint,
      );

      final picture = recorder.endRecording();

      // ── ④ 分块栅格化 + 流式拼 PNG ──
      // 每块高度 ≤ tileMaxHeight（默认 6480），避免单张位图超过 GPU 最大纹理被截断。
      // 同一份 Picture 按条带平移后重放，输出像素与整张一次栅格化完全一致。
      final tileH = math.max(1, tileMaxHeight.round());
      final png = _PngStreamEncoder(w, h);
      for (var y0 = 0; y0 < h; y0 += tileH) {
        final bh = math.min(tileH, h - y0);
        final bandRec = ui.PictureRecorder();
        final bandCanvas = ui.Canvas(bandRec);
        bandCanvas.translate(0, -y0.toDouble());
        bandCanvas.drawPicture(picture);
        final bandPic = bandRec.endRecording();
        final bandImg = await bandPic.toImage(w, bh);
        bandPic.dispose();
        // 首块：顺手出一张 PNG 给预览秒出画面
        if (y0 == 0 && onFirstTile != null) {
          try {
            final pb = await bandImg.toByteData(format: ui.ImageByteFormat.png);
            if (pb != null) {
              onFirstTile(
                  pb.buffer.asUint8List(pb.offsetInBytes, pb.lengthInBytes));
            }
          } catch (_) {/* 首块回调失败不影响导出 */}
        }
        final raw = await bandImg.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
        bandImg.dispose();
        if (raw == null) {
          throw StateError('长截图分块栅格化读取像素失败');
        }
        png.addRows(
            raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes), bh);
      }
      picture.dispose();
      return png.finish();
    } finally {
      shell.dispose();
      content.dispose();
      bgImg?.dispose();
    }
  }
}

/// 流式 PNG 编码器：按行追加 RGBA 数据，zlib 压缩后直接按 PNG 块格式写出。
/// 不需要把整张位图放进内存（3 万像素高的画布整张 RGBA 会超 400MB）。
class _PngStreamEncoder {
  _PngStreamEncoder(this.width, this.height) {
    _png.add(const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final ihdr = ByteData(13);
    ihdr.setUint32(0, width);
    ihdr.setUint32(4, height);
    ihdr.setUint8(8, 8); // 位深 8
    ihdr.setUint8(9, 6); // 颜色类型 RGBA（直通 alpha）
    // 压缩方式 / 滤波方式 / 隔行 = 0
    _writeChunk('IHDR', ihdr.buffer.asUint8List());
    _zlib = ZLibEncoder(level: 6)
        .startChunkedConversion(_BytesSink(_compressed));
  }

  final int width;
  final int height;
  final BytesBuilder _png = BytesBuilder(copy: false);
  final BytesBuilder _compressed = BytesBuilder(copy: false);
  late final ByteConversionSink _zlib;
  bool _closed = false;

  /// 追加 [rows] 行：rawStraightRgba 行序，每行 width*4 字节
  void addRows(Uint8List raw, int rows) {
    const chunkRows = 512;
    final stride = width * 4;
    var off = 0;
    var left = rows;
    while (left > 0) {
      final n = math.min(chunkRows, left);
      final buf = Uint8List(n * (stride + 1));
      var bo = 0;
      for (var r = 0; r < n; r++) {
        buf[bo] = 0; // 滤波类型 None
        buf.setRange(bo + 1, bo + 1 + stride, raw, off);
        bo += stride + 1;
        off += stride;
      }
      _zlib.add(buf);
      left -= n;
    }
  }

  Uint8List finish() {
    if (!_closed) {
      _closed = true;
      _zlib.close();
      _writeChunk('IDAT', _compressed.takeBytes());
      _writeChunk('IEND', const <int>[]);
    }
    return _png.takeBytes();
  }

  void _writeChunk(String type, List<int> data) {
    final len = ByteData(4)..setUint32(0, data.length);
    _png.add(len.buffer.asUint8List());
    final t = type.codeUnits;
    _png.add(t);
    _png.add(data);
    var crc = 0xFFFFFFFF;
    crc = _crcUpdate(crc, t);
    crc = _crcUpdate(crc, data);
    final c = ByteData(4)..setUint32(0, (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF);
    _png.add(c.buffer.asUint8List());
  }
}

class _BytesSink implements Sink<List<int>> {
  _BytesSink(this._b);
  final BytesBuilder _b;
  @override
  void add(List<int> data) => _b.add(data);
  @override
  void close() {}
}

final Uint32List _crcTable = _buildCrcTable();

Uint32List _buildCrcTable() {
  final t = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
    }
    t[n] = c & 0xFFFFFFFF;
  }
  return t;
}

int _crcUpdate(int crc, List<int> data) {
  var c = crc;
  for (var i = 0; i < data.length; i++) {
    c = _crcTable[(c ^ data[i]) & 0xFF] ^ (c >> 8);
  }
  return c & 0xFFFFFFFF;
}

/// 长截图布局参数
class LongshotLayout {
  final double canvasW;
  final double canvasH;
  final double shellScale;
  final double topMargin;
  final double cut;
  final double gap;
  final double screenX;
  final double screenY;
  final double screenW;
  final double screenH;
  final double contentH;
  final double cornerR;
  final double cornerR2;
  final double caseW;
  final double caseH;

  const LongshotLayout({
    required this.canvasW,
    required this.canvasH,
    required this.shellScale,
    required this.topMargin,
    required this.cut,
    required this.gap,
    required this.screenX,
    required this.screenY,
    required this.screenW,
    required this.screenH,
    required this.contentH,
    required this.cornerR,
    required this.cornerR2,
    required this.caseW,
    required this.caseH,
  });
}