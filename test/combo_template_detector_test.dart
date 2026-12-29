import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shell_video_app/services/combo_template_detector.dart';

/// 正反/多机并排透明模板识别测试
/// 1) 真实模板（若本机存在）：屏幕孔=(853,112)-(1576,1686)、cornerR≈156、wrapCase=true
/// 2) 合成「正反并排」模板：左侧不透明背面 + 右侧透明屏幕孔 → 识别孔且 wrapCase=true
/// 3) 合成单机居中模板：屏幕孔居中 → wrapCase=false
/// 4) 全不透明图（微信存图丢 alpha）→ 无内部透明孔
void main() {
  test('real back-front template detection (when file exists)', () {
    final f = File(
        r'E:\daike\带壳截图模板\OPPO\Find X系列\OPPO Find X10 Pro Max\浅钛.png');
    if (!f.existsSync()) return;
    final raw = img.decodeImage(f.readAsBytesSync())!;
    final hole = ComboTemplateDetector.innerTransparentHole(raw);
    expect(hole, isNotNull);
    final x1 = hole!.$1, y1 = hole.$2, x2 = hole.$3, y2 = hole.$4;
    final r = ComboTemplateDetector.cornerRFromHole(raw, x1, y1, x2, y2);
    final wrap = ComboTemplateDetector.detectWrapCase(raw, x1, y1, x2, y2);
    // ignore: avoid_print
    print('real: hole=($x1,$y1)-($x2,$y2) size=${x2 - x1 + 1}x${y2 - y1 + 1} R=$r wrap=$wrap');
    expect(x1, closeTo(853, 6));
    expect(x2, closeTo(1576, 6));
    expect(y1, closeTo(112, 10));
    expect(y2, closeTo(1686, 10));
    expect(r, inInclusiveRange(80, 220));
    expect(wrap, isTrue);
  });

  test('synthetic side-by-side template -> inner hole + wrapCase', () {
    // 800x700 透明画布：左半 0..300 不透明背面；右 330..730 屏幕孔
    // 孔外包 310..750 不透明边框
    final im = img.Image(width: 800, height: 700, numChannels: 4);
    img.fill(im, color: img.ColorRgba8(0, 0, 0, 0));
    for (var y = 30; y < 670; y++) {
      for (var x = 40; x < 750; x++) {
        final inHole = x >= 330 && x < 730 && y >= 60 && y < 640;
        if (inHole) continue;
        im.setPixelRgba(x, y, 180, 180, 180, 255);
      }
    }
    final hole = ComboTemplateDetector.innerTransparentHole(im);
    expect(hole, isNotNull);
    expect(hole!.$1, closeTo(330, 1));
    expect(hole.$3, closeTo(729, 1));
    // 屏幕中心 x≈530，内容中心 x≈395 → 偏移 135 > 0.2*400=80 → wrap
    expect(ComboTemplateDetector.detectWrapCase(im, hole.$1, hole.$2, hole.$3, hole.$4),
        isTrue);
  });

  test('synthetic single centered template -> no wrapCase', () {
    final im = img.Image(width: 600, height: 900, numChannels: 4);
    img.fill(im, color: img.ColorRgba8(0, 0, 0, 0));
    for (var y = 40; y < 860; y++) {
      for (var x = 40; x < 560; x++) {
        final inHole = x >= 80 && x <= 520 && y >= 90 && y <= 810;
        if (inHole) continue;
        im.setPixelRgba(x, y, 200, 200, 200, 255);
      }
    }
    final hole = ComboTemplateDetector.innerTransparentHole(im);
    expect(hole, isNotNull);
    expect(ComboTemplateDetector.detectWrapCase(im, hole!.$1, hole.$2, hole.$3, hole.$4),
        isFalse);
  });

  test('fully opaque image -> no inner transparent hole', () {
    final im = img.Image(width: 300, height: 600, numChannels: 4);
    img.fill(im, color: img.ColorRgba8(255, 255, 255, 255));
    expect(ComboTemplateDetector.innerTransparentHole(im), isNull);
  });
}