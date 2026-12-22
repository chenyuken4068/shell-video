import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 壳图旋转后的长边上限：与导出画布 4096 安全上限保持一致。
/// 高清模板（如小米 18 Fold 4394×5850 ≈ 25.7MP）若按原尺寸在 Dart
/// `image` 包里 decode → copyRotate → encodePng，内存峰值可达 700MB+，
/// 手机上会直接卡死并被系统杀掉（表现为闪退、无 Dart 日志）。
const int kCaseRotateMaxSide = 4096;

/// 用 Flutter 原生图像编解码（Skia）旋转壳图 90° 并输出 PNG。
///
/// 解码前先按长边 [maxSide] 预缩放，避免整张 25MP 位图进入 Dart 堆；
/// 原生 `toByteData(png)` 编码后立即释放中间纹理。失败返回空字节。
/// [clockwise] = true 顺时针 90°（原生横版壳图 → 竖版基准用），默认逆时针。
Future<Uint8List> rotateCasePng(
  Uint8List bytes, {
  int maxSide = kCaseRotateMaxSide,
  bool clockwise = false,
}) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? src;
  ui.Picture? picture;
  ui.Image? rotated;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w0 = descriptor.width;
    final h0 = descriptor.height;
    if (w0 <= 0 || h0 <= 0) return Uint8List(0);

    var targetW = w0;
    var targetH = h0;
    final longest = math.max(w0, h0);
    if (maxSide > 0 && longest > maxSide) {
      final scale = maxSide / longest;
      targetW = math.max(1, (w0 * scale).round());
      targetH = math.max(1, (h0 * scale).round());
    }

    codec = await descriptor.instantiateCodec(
      targetWidth: targetW,
      targetHeight: targetH,
    );
    final frame = await codec.getNextFrame();
    src = frame.image;

    // 逆时针 90°：新宽 = 原高，新高 = 原宽
    // 顺时针 90°：先平移到 (原高, 0) 再转 +90°，映射同样是 (h, w)
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final w = src.width.toDouble();
    final h = src.height.toDouble();
    if (clockwise) {
      canvas.translate(h, 0);
      canvas.rotate(math.pi / 2);
    } else {
      canvas.translate(0, w);
      canvas.rotate(-math.pi / 2);
    }
    canvas.drawImage(
      src,
      ui.Offset.zero,
      ui.Paint()..filterQuality = ui.FilterQuality.none,
    );
    picture = recorder.endRecording();
    rotated = await picture.toImage(src.height, src.width);
    final data = await rotated.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List() ?? Uint8List(0);
  } catch (_) {
    return Uint8List(0);
  } finally {
    rotated?.dispose();
    picture?.dispose();
    src?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

/// 读取 PNG 文件头里的宽高；不是 PNG 或数据不完整时返回 (0, 0)。
(int, int) pngSizeOf(Uint8List bytes) {
  if (bytes.length < 24 ||
      bytes[0] != 0x89 ||
      bytes[1] != 0x50 ||
      bytes[2] != 0x4E ||
      bytes[3] != 0x47) {
    return (0, 0);
  }
  final w = (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
  final h = (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
  return (w, h);
}