import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shell_video_app/models/shell_template.dart';
import 'package:shell_video_app/services/case_rotator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rotateCasePng 逆时针旋转 90° 且像素方向正确', () async {
    // 2×3 测试图：像素值 = y*10+x
    final src = img.Image(width: 2, height: 3);
    for (var y = 0; y < 3; y++) {
      for (var x = 0; x < 2; x++) {
        src.setPixelRgb(x, y, y * 10 + x, 0, 0);
      }
    }
    final out = await rotateCasePng(img.encodePng(src));
    expect(out, isNotEmpty);
    final rot = img.decodePng(out);
    expect(rot, isNotNull);
    expect(rot!.width, 3);
    expect(rot.height, 2);
    // 与 package:image copyRotate(angle: -90) 方向一致
    expect([for (var x = 0; x < 3; x++) rot.getPixel(x, 0).r.toInt()], [1, 11, 21]);
    expect([for (var x = 0; x < 3; x++) rot.getPixel(x, 1).r.toInt()], [0, 10, 20]);
  });

  test('rotateCasePng 对超长边先缩小到 4096 以内', () async {
    final src = img.Image(width: 300, height: 500);
    img.fill(src, color: img.ColorRgba8(10, 20, 30, 255));
    final out = await rotateCasePng(img.encodePng(src), maxSide: 200);
    expect(out, isNotEmpty);
    final rot = img.decodePng(out);
    expect(rot, isNotNull);
    // 竖图 300×500 → 长边缩到 200：120×200 → 旋转后 200×120
    expect(rot!.width, 200);
    expect(rot.height, 120);
  });

  test('rotateCasePng 非法数据返回空字节而不抛异常', () async {
    final out = await rotateCasePng(Uint8List.fromList([1, 2, 3, 4]));
    expect(out, isEmpty);
  });

  test('高清模板旋转降采样后几何同步缩放，屏幕框仍在外壳内', () {
    const t = ShellTemplate(
      id: 'builtin_xiaomi_18fold_c1',
      name: '小米 18 Fold',
      casePath: 'a.png',
      caseWidth: 4394,
      caseHeight: 5850,
      screenX: 441,
      screenY: 277,
      screenW: 3566,
      screenH: 5294,
      cornerR: 78,
      cornerR2: 463,
      isTransparent: true,
    );
    final s = t.rotatedCounterClockwise('rot.png').scaledToCaseSize(4096, 3077);
    expect(s.caseWidth, 4096);
    expect(s.caseHeight, 3077);
    expect(s.screenW, 3707);
    expect(s.screenH, 2497);
    expect(s.screenX, 194);
    expect(s.screenY, 271);
    expect(s.cornerR2, 324);
    expect(s.screenX + s.screenW <= s.caseWidth, isTrue);
    expect(s.screenY + s.screenH <= s.caseHeight, isTrue);
  });
}