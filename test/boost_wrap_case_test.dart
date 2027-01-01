import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/models/shell_template.dart';
import 'package:shell_video_app/services/composer.dart';

/// 正反并排模板（wrapCase）导出回归：
/// 真我 GT8 Pro 导出 1080p 视频时 videoTemplate → boostTemplate 会把 1800 壳图缩到 824，
/// 旧的 boostTemplate 手工 new ShellTemplate 漏传 wrapCase，导致导出变成屏幕孔居中、正反被裁掉。
/// 修复：boostTemplate 改用 copyWith，自动保留 wrapCase 等全部字段。
void main() {
  const wrapTpl = ShellTemplate(
    id: 'tpl_wrap',
    name: 'X10pm背',
    casePath: '/tmp/case.png',
    caseWidth: 1800,
    caseHeight: 1800,
    screenX: 853,
    screenY: 112,
    screenW: 725,
    screenH: 1576,
    cornerR: 101,
    isTransparent: true,
    wrapCase: true,
  );

  test('copyWith 缩放几何后仍保留 wrapCase 与其它字段', () {
    final b = wrapTpl.copyWith(
      casePath: '/tmp/boost.png',
      caseWidth: 824,
      caseHeight: 824,
      screenX: 391,
      screenY: 51,
      screenW: 332,
      screenH: 722,
      cornerR: 46,
    );
    expect(b.wrapCase, isTrue);
    expect(b.id, wrapTpl.id);
    expect(b.name, wrapTpl.name);
    expect(b.isTransparent, isTrue);
    expect(b.rotatedCcw, isFalse);
    expect(b.caseWidth, 824);
  });

  test('wrapCase 模板序列化往返不丢 wrapCase', () {
    final back = ShellTemplate.fromJson(wrapTpl.toJson());
    expect(back.wrapCase, isTrue);
  });

  test('qFor 对 wrapCase 模板按整张壳图算画布（与预览一致）', () {
    // 1800+88=1888 → 2360 短边 → 1080p q≈0.458（与真机日志一致）
    final q = Composer.qFor(wrapTpl, Quality.p1080, 0.88, 1.0);
    expect(q, closeTo(1080 / 2360, 0.01));
  });

  test('源码约束：boostTemplate 通过 copyWith 构造，不再手工 new 丢字段', () {
    final src = File('lib/services/composer.dart').readAsStringSync();
    final i = src.indexOf('static Future<ShellTemplate> boostTemplate(');
    expect(i, greaterThan(0));
    final j = src.indexOf('static double qFor(', i);
    expect(j, greaterThan(i));
    final body = src.substring(i, j);
    expect(body.contains('return t.copyWith('), isTrue,
        reason: 'boostTemplate 必须用 copyWith，否则 wrapCase/rotatedCcw 等字段会被丢掉');
    expect(body.contains('ShellTemplate('), isFalse,
        reason: 'boostTemplate 不应手工构造 ShellTemplate');
  });
}