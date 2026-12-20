import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:shell_video_app/services/corner_mask.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/models/shell_template.dart';
import 'package:shell_video_app/services/device_profile.dart';
import 'package:shell_video_app/widgets/pad_util.dart';

void _setWindow(WidgetTester tester, Size logical, {double dpr = 3.0}) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(logical.width * dpr, logical.height * dpr);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<bool> _padAt(WidgetTester tester) async {
  bool? v;
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (c) {
      v = isPadLandscape(c);
      return const SizedBox();
    }),
  ));
  return v!;
}

Future<bool> _outerAt(WidgetTester tester) async {
  bool? v;
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (c) {
      v = isFoldOuter(c);
      return const SizedBox();
    }),
  ));
  return v!;
}

Future<double> _dockInsetAt(WidgetTester tester) async {
  double? v;
  await tester.pumpWidget(MaterialApp(
    home: Builder(builder: (c) {
      v = dockInset(c);
      return const SizedBox();
    }),
  ));
  return v!;
}

void main() {
  tearDown(() {
    DeviceProfile.marketName = '';
    DeviceProfile.model = '';
    DeviceProfile.brand = '';
    DeviceProfile.device = '';
    DeviceProfile.smallestWidthDp = 0;
  });

  test('小米 18 Fold 机型识别：marketName / device / model 任一命中', () {
    // 官网市场名
    DeviceProfile.marketName = 'Xiaomi 18 Fold';
    expect(DeviceProfile.isXiaomi18Fold, isTrue);
    // 只有 device 命中（lhasa）
    DeviceProfile.marketName = '';
    DeviceProfile.device = 'lhasa';
    expect(DeviceProfile.isXiaomi18Fold, isTrue);
    // 只有 model 命中（2608BPX34C）
    DeviceProfile.device = '';
    DeviceProfile.model = '2608BPX34C';
    expect(DeviceProfile.isXiaomi18Fold, isTrue);
    // 带空格 / 大小写写法
    DeviceProfile.model = '';
    DeviceProfile.marketName = 'XIAOMI 18FOLD';
    expect(DeviceProfile.isXiaomi18Fold, isTrue);
    // 其他机型不命中
    DeviceProfile.marketName = 'Xiaomi 14';
    DeviceProfile.model = '23127PN0CC';
    DeviceProfile.device = 'houji';
    expect(DeviceProfile.isXiaomi18Fold, isFalse);
    // 平板不误判为折叠机
    DeviceProfile.marketName = 'Xiaomi Pad 6 Pro';
    DeviceProfile.model = '';
    DeviceProfile.device = '';
    expect(DeviceProfile.isXiaomi18Fold, isFalse);
  });

  testWidgets('小米 18 Fold：展开 900×637 走 pad 布局，合盖 445×652 走外屏布局', (tester) async {
    DeviceProfile.marketName = 'Xiaomi 18 Fold';
    DeviceProfile.device = 'lhasa';
    DeviceProfile.model = '2608BPX34C';

    _setWindow(tester, const Size(900, 637));
    expect(await _padAt(tester), isTrue, reason: '展开内屏 900×637 应走 pad 布局');
    expect(await _outerAt(tester), isFalse, reason: '展开内屏不是外屏');

    // 同一个 tester 里切到合盖外屏
    tester.view.physicalSize = const Size(445 * 3.0, 652 * 3.0);
    expect(await _padAt(tester), isFalse, reason: '合盖外屏 445×652 不进 pad 双栏');
    expect(await _outerAt(tester), isTrue, reason: '合盖外屏 445×652 应触发外屏布局');
    expect(await _dockInsetAt(tester), kFoldOuterDockInset,
        reason: '外屏内容右让 72');

    // 合盖横屏 652×445 同样是外屏
    tester.view.physicalSize = const Size(652 * 3.0, 445 * 3.0);
    expect(await _padAt(tester), isFalse);
    expect(await _outerAt(tester), isTrue, reason: '合盖横屏 652×445 也是外屏');

    // 内屏竖持 637×900：短边 637 > 560，不算外屏（仍手机单列）
    tester.view.physicalSize = const Size(637 * 3.0, 900 * 3.0);
    expect(await _outerAt(tester), isFalse,
        reason: '内屏竖持短边 637 不该被当成外屏');

    // 展开但横屏宽 < 840（小窗）也不触发 pad
    tester.view.physicalSize = const Size(800 * 3.0, 500 * 3.0);
    expect(await _padAt(tester), isFalse, reason: '宽 800 < 840 不触发 pad');
  });

  testWidgets('非折叠机：原规则不变（手机横屏不触发 pad；平板横屏 >=900 触发）', (tester) async {
    DeviceProfile.marketName = 'Xiaomi 14';
    DeviceProfile.model = '23127PN0CC';
    _setWindow(tester, const Size(780, 360));
    expect(await _padAt(tester), isFalse, reason: '手机横屏 780 宽不触发 pad');

    DeviceProfile.marketName = 'Xiaomi Pad 6 Pro';
    tester.view.physicalSize = const Size(1024 * 3.0, 768 * 3.0);
    expect(await _padAt(tester), isTrue, reason: '平板横屏 1024×768 仍触发 pad');
  });

  test('横屏圆角映射：逆时针转 90° 后原右边大圆角→上边、原左边小圆角→下边', () {
    const t = ShellTemplate(
      id: 'f18',
      name: '18fold',
      casePath: 'x.png',
      caseWidth: 4394,
      caseHeight: 5850,
      screenX: 441,
      screenY: 277,
      screenW: 3566,
      screenH: 5294,
      cornerR: 78,
      cornerR2: 463,
    );
    // 竖屏预览：左 78、右 463
    final p = t.cornerBR(1.0);
    expect(p.topLeft.x, 78);
    expect(p.bottomLeft.x, 78);
    expect(p.topRight.x, 463);
    expect(p.bottomRight.x, 463);
    // 旋转后：上边 463、下边 78
    final r = t.rotatedCounterClockwise('r.png');
    expect(r.rotatedCcw, isTrue);
    final q = r.cornerBR(1.0);
    expect(q.topLeft.x, 463);
    expect(q.topRight.x, 463);
    expect(q.bottomLeft.x, 78);
    expect(q.bottomRight.x, 78);
    // 降采样缩放后标记仍保留；往返换壳路径也保留
    expect(r.scaledToCaseSize(4096, 3077).rotatedCcw, isTrue);
    expect(r.scaledToCaseSize(4096, 3077).cornerBR(1.0).topLeft.x, greaterThan(300));
    expect(r.withCasePath('y.png').rotatedCcw, isTrue);
    // 导出遮罩源码：横屏按上/下分（ensureTopBottom），不能再按左/右
    final comp = _read('lib/services/composer.dart');
    expect(comp.contains('CornerMask.ensureTopBottom(outW, outH, rr, rl)'), isTrue);
    expect(_read('lib/screens/compose_screen.dart').contains('rotT.cornerBR(pvR)'), isTrue);
  });

  test('横屏预览错位根因：旋转模板的屏幕坐标是逆时针映射，旧预览用顺时针公式', () {
    const t = ShellTemplate(
      id: 'x',
      name: 'asym',
      casePath: 'x.png',
      caseWidth: 1000,
      caseHeight: 1900,
      screenX: 50,
      screenY: 100,
      screenW: 800,
      screenH: 1600,
      cornerR: 60,
      builtIn: false,
    );
    final r = t.rotatedCounterClockwise('r.png');
    // 逆时针：screenX' = 旧 screenY；screenY' = 旧宽 - screenX - screenW
    expect(r.screenX, 100);
    expect(r.screenY, 150);
    // 旧预览的顺时针换算（偏 100 / 100）
    expect(t.caseHeight - (t.screenY + t.screenH), 200);
    expect(t.screenX, 50);
  });

  test('横屏圆角遮罩：上边大圆角、下边小圆角（ensureTopBottom 逐像素验证）', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const ch = MethodChannel('plugins.flutter.io/path_provider');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, (call) async => Directory.systemTemp.path);
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ch, null));
    // 横屏屏幕 200×100：上边 r=40（原右边大圆角），下边 r=10（原左边小圆角）
    final path = await CornerMask.ensureTopBottom(200, 100, 40, 10);
    final im = img.decodeImage(await File(path).readAsBytes())!;
    int lum(int x, int y) => im.getPixel(x, y).r.toInt();
    // 上边大圆角：左上角附近（20,5）在圆外=黑；（35,5）在圆内=白
    expect(lum(1, 1), 0);
    expect(lum(20, 5), 0);
    expect(lum(35, 5), greaterThan(200));
    // 下边小圆角：左下角 (3,97) 在圆外=黑，底部 1/4 处 (3,92) 在圆内=白
    expect(lum(3, 98), 0);
    expect(lum(3, 88), greaterThan(200));
    // 中心与右半对称
    expect(lum(100, 50), 255);
    expect(lum(198, 1), 0);
    expect(lum(165, 5), greaterThan(200));
  });

  test('横屏画布不等于竖屏画布宽高互换：shellPad 按 screenW/screenH 分别取整', () {
    // 竖屏屏幕 700×1500
    int pad(int v) => (v * 0.06).round();
    final shellW = 700 + pad(700) * 2; // 784
    final shellH = 1500 + pad(700) * 2; // 1584
    const ratio = 0.7;
    // 竖屏画布 9:16
    var bw = shellW / ratio * 1.1, bh = shellH / ratio * 1.1;
    if (bw / bh > 9 / 16) {
      bh = bw / (9 / 16);
    } else {
      bw = bh * (9 / 16);
    }
    final cw0 = bw.round() + (bw.round().isOdd ? 1 : 0);
    final ch0 = bh.round() + (bh.round().isOdd ? 1 : 0);
    // 横屏模板：屏幕 1500×700，pad 用 1500 算 = 90
    final rShellW = 1500 + pad(1500) * 2; // 1680
    final rShellH = 700 + pad(1500) * 2; // 880
    bw = rShellW / ratio * 1.1;
    bh = rShellH / ratio * 1.1;
    if (bw / bh > 16 / 9) {
      bh = bw / (16 / 9);
    } else {
      bw = bh * (16 / 9);
    }
    final cwR = bw.round() + (bw.round().isOdd ? 1 : 0);
    final chR = bh.round() + (bh.round().isOdd ? 1 : 0);
    // 导出横屏画布 cwR×chR 与「竖屏画布互换」ch0×cw0 并不相等
    expect(cwR == ch0 && chR == cw0, isFalse);
    expect(cwR, 2640);
    expect(chR, 1486);
    expect(cw0, 1400);
    expect(ch0, 2490);
  });

  test('pad 竖向 Tab 胶囊：右侧垂直排布，已移除左侧 96 导航栏', () {
    final src = _read('lib/widgets/main_shell.dart');
    expect(src.contains('_padRail'), isFalse);
    expect(src.contains('Widget _sideDock(BuildContext context'), isTrue);
    expect(src.contains('flexDirection'), isFalse); // 非 Web 写法，确认是 Flutter Column
    expect(src.contains('kFoldOuterDockWidth : 68.0'), isTrue);
    expect(src.contains('right: outer ? kFoldOuterDockRight : 4,'), isTrue);
    expect(src.contains('mainAxisSize: MainAxisSize.min'), isTrue);
    // 创作页按 0–48 / 48–52 / 52–90 / 90–92 / 92–100 比例分栏
    final home = _read('lib/screens/home_screen.dart');
    expect(home.contains('w * 0.48'), isTrue);
    expect(home.contains('w * 0.04'), isTrue);
    expect(home.contains('w * 0.38'), isTrue);
    expect(home.contains('w * 0.02'), isTrue);
    expect(home.contains('w * 0.08'), isTrue);
    // 其余页仍让出右侧胶囊宽度
    expect(_read('lib/screens/library_screen.dart').contains('kPadDockInset'), isTrue);
    expect(_read('lib/screens/me_screen.dart').contains('kPadDockInset'), isTrue);
    // main 启动时读取机型
    expect(_read('lib/main.dart').contains('DeviceProfile.load()'), isTrue);
    // 合成台预览：横屏几何用旋转模板跑同一套 _canvasFor（与导出一致）
    final compose = _read('lib/screens/compose_screen.dart');
    expect(compose.contains('_canvasFor(rotT, canvasRatioOverride: crNow)'), isTrue);
    expect(compose.contains('_canvasFor(t0, canvasRatioOverride: crNow)'), isTrue);
    expect(compose.contains('ccxR0 + _shellDx'), isTrue);
    // 外屏：合成台导出按钮改为右下竖胶囊
    expect(compose.contains('_buildFoldOuterDock()'), isTrue);
    expect(compose.contains('kFoldOuterDockInset'), isTrue);
    expect(compose.contains('Widget _buildFoldOuterDock()'), isTrue);
  });

  test('18 Fold 外屏 v3.3.14：合成台两段胶囊 / 模板库分组竖胶囊 / 设置前 6', () {
    final compose = _read('lib/screens/compose_screen.dart');
    // 合成台：控件胶囊（比例 / 选图 / 背景 / 位置）放在导出胶囊上方
    expect(compose.contains('Widget _buildFoldOuterControlDock()'), isTrue);
    expect(compose.contains('Widget _buildFoldOuterBody('), isTrue);
    expect(compose.contains("label: '比例'"), isTrue);
    expect(compose.contains("label: '位置'"), isTrue);
    expect(compose.contains("label: '背景'"), isTrue);
    // 多配色模板（官方模板）：多一枚「颜色」按钮 + 独立颜色卡
    expect(compose.contains("label: '颜色'"), isTrue);
    expect(compose.contains('if (_colorVariants.length > 1) 3,'), isTrue);
    expect(compose.contains('} else if (tab == 3 && _colorVariants.length > 1) {'),
        isTrue);
    expect(compose.contains("img ? '选图' : '选视频'"), isTrue);
    // 选图是直接动作：不写 _outerTab
    expect(compose.contains('onTap: _composing ? null : (img ? _pickImage : _pickVideo)'),
        isTrue);
    // 导出胶囊保留（46×82 主块 + 完成态 存/享/库）
    expect(compose.contains("height: 82,"), isTrue);
    expect(compose.contains("'存'"), isTrue);
    expect(compose.contains("'享'"), isTrue);
    expect(compose.contains("'库'"), isTrue);
    // 模板库：外屏分组竖胶囊 6 项一屏（332），底栏 GroupBar 仅手机
    final tpl = _read('lib/screens/tpl_library_screen.dart');
    expect(tpl.contains('Widget _foldOuterGroupDock('), isTrue);
    expect(tpl.contains('const want = 332.0;'), isTrue);
    expect(tpl.contains('kFoldOuterDockInset'), isTrue);
    expect(tpl.contains('!isPadLandscape(context) && !isFoldOuter(context)'), isTrue);
    // 不画滚动条
    expect(tpl.contains('RawScrollbar'), isFalse);
    expect(tpl.contains('Scrollbar('), isFalse);
    // 模板库排序设置：仅 18 Fold 传 topCount = 6
    final me = _read('lib/screens/me_screen.dart');
    expect(me.contains('topCount: isFold ? 6 : null'), isTrue);
    expect(me.contains('DeviceProfile.isXiaomi18Fold'), isTrue);
    expect(me.contains('前 \$topCount 个'), isTrue);
  });
}

String _read(String rel) {
  final f = File(rel);
  return f.existsSync() ? f.readAsStringSync() : '';
}