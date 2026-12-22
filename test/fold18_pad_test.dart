import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:shell_video_app/services/case_rotator.dart';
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
    // 导出按钮是正圆（Ø46），与控件胶囊同宽，不再是竖椭圆
    expect(compose.contains('width: kFoldOuterDockBtn,'), isTrue);
    expect(compose.contains('height: kFoldOuterDockBtn,'), isTrue);
    // 控件按钮的选中态也是正圆（点按区仍是 46×52，但填充是 Ø46 circle）
    expect(compose.contains('borderRadius: BorderRadius.circular(26)'), isFalse);
    // 合成台顶栏 45（返回钮/标题在 45 内垂直居中，标题水平居中）：已统一为 GlassTopBar
    expect(compose.contains('appBar: GlassTopBar('), isTrue);
    expect(compose.contains('appBar: AppBar('), isFalse);
    expect(compose.contains('shape: BoxShape.circle,'), isTrue);
    expect(compose.contains('height: 82,'), isFalse);
    expect(compose.contains("'保存'"), isTrue);
    expect(compose.contains("'分享'"), isTrue);
    expect(compose.contains("'图库'"), isTrue);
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

  test('18 Fold 内屏（原生横版壳图）：顺时针基准 + 默认横屏 + 横屏照片不再被转竖', () {
    // 内屏标定：壳 900×640，屏 67,48 769×544 r42（宽 > 高 = 原生横版）
    const inner = ShellTemplate(
      id: 'builtin_xiaomi_18fold_inner_c1',
      name: '西野红内屏',
      casePath: 'inner.png',
      caseWidth: 900,
      caseHeight: 640,
      screenX: 67,
      screenY: 48,
      screenW: 769,
      screenH: 544,
      cornerR: 42,
      cornerR2: 42,
    );
    expect(inner.isWideNative, isTrue);
    // 普通竖版机身不是原生横版
    const phone = ShellTemplate(
      id: 'p',
      name: 'p',
      casePath: 'p.png',
      caseWidth: 4394,
      caseHeight: 5850,
      screenX: 441,
      screenY: 277,
      screenW: 3566,
      screenH: 5294,
      cornerR: 78,
      cornerR2: 463,
    );
    expect(phone.isWideNative, isFalse);

    // 逆时针 90°：竖版基准 640×900，屏 x=48（=旧 y）、y=64（=900−67−769）、544×769
    // 为什么是逆时针：横→竖时用户要求壳图逆时针转 90°
    final base = inner.rotatedCounterClockwise('base.png');
    expect(base.caseWidth, 640);
    expect(base.caseHeight, 900);
    expect(base.screenX, 48);
    expect(base.screenY, 64);
    expect(base.screenW, 544);
    expect(base.screenH, 769);
    expect(base.isWideNative, isFalse);

    // 两段旋转互为逆变换（基准再顺时针转回 = 原内屏标定）
    final back = base.rotatedClockwise('back.png');
    expect(back.caseWidth, 900);
    expect(back.caseHeight, 640);
    expect(back.screenX, 67);
    expect(back.screenY, 48);
    expect(back.screenW, 769);
    expect(back.screenH, 544);

    // 源码层面：内屏走单独方向逻辑，不再让横屏照片被转成竖的
    final compose = _read('lib/screens/compose_screen.dart');
    expect(compose.contains('bool _wideNative = false;'), isTrue);
    expect(compose.contains('if (_wideNative) _initWideBase();'), isTrue);
    // 竖版基准 = 壳图逆时针 90°（_rotateCase 就是逆时针）+ 清掉 rotatedCcw
    expect(compose.contains('Future<ShellTemplate> _wideBaseOf('), isTrue);
    expect(compose.contains('return rotated.copyWith(rotatedCcw: false);'), isTrue);
    expect(compose.contains('_wideNative = widget.template.isWideNative;'), isTrue);
    // 进内屏默认横屏（_landscape = true，方向动画值同步为 1）
    expect(compose.contains('value: _landscape ? 1 : 0'), isTrue);
    // 导出不二次旋转：横屏直接用壳图原图
    expect(compose.contains('_landscape ? (_wideLandscape ?? widget.template) : _portraitTemplate'),
        isTrue);
    // 预览 p=1 用竖版基准转 90°（= 原图），不能再用原始横版图
    expect(compose.contains('? t0.casePath'), isTrue);
    // 横→竖逆时针：内屏角度符号相反、quarterTurns 用 1（普通模板是 3）
    expect(compose.contains('(_wideNative ? math.pi / 2 : -math.pi / 2) * p'), isTrue);
    expect(compose.contains('quarterTurns: _wideNative ? 1 : 3,'), isTrue);
    // 旋转器支持顺时针
    final rot = _read('lib/services/case_rotator.dart');
    expect(rot.contains('bool clockwise = false'), isTrue);
  });

  test('顺时针旋转器：4×2 → 2×4，方向必须与逆时针相反（内屏基准靠它）', () async {
    // 旧图：r = x*40、g = y*200 → 左下角 (0,1) 是绿色，右上角 (3,0) 偏红
    final src = img.Image(width: 4, height: 2);
    for (var y = 0; y < 2; y++) {
      for (var x = 0; x < 4; x++) {
        src.setPixelRgb(x, y, x * 40, y * 200, 0);
      }
    }
    final bytes = Uint8List.fromList(img.encodePng(src));
    final cw = img.decodePng(await rotateCasePng(bytes, clockwise: true));
    expect(cw, isNotNull);
    expect(cw!.width, 2);
    expect(cw.height, 4);
    // 顺时针：新(0,0) = 旧(0, 高−1) = 左下角 → 绿
    expect(cw.getPixel(0, 0).g, greaterThan(150));
    expect(cw.getPixel(0, 0).r, lessThan(40));
    // 逆时针（旧行为）：新(0,0) = 旧(宽−1, 0) = 右上角 → 偏红
    final ccw = img.decodePng(await rotateCasePng(bytes));
    expect(ccw!.width, 2);
    expect(ccw.height, 4);
    expect(ccw.getPixel(0, 0).r, greaterThan(80));
    expect(ccw.getPixel(0, 0).g, lessThan(40));
  });

  test('全局顶栏统一：GlassTopBar 高 45 + 标题居中，二级页全部接入', () async {
    final bar = _read('lib/widgets/glass_top_bar.dart');
    expect(bar.contains('implements PreferredSizeWidget'), isTrue);
    expect(bar.contains('static const double barHeight = 45;'), isTrue);
    expect(bar.contains('Size.fromHeight(barHeight)'), isTrue);
    expect(bar.contains('alignment: Alignment.center,'), isTrue);
    // 返回钮 Ø40、左右让位 60 保证标题整栏居中
    expect(bar.contains('width: 40,'), isTrue);
    expect(bar.contains('EdgeInsets.symmetric(horizontal: 60)'), isTrue);
    for (final rel in [
      'lib/screens/calibrate_screen.dart',
      'lib/screens/live_trim_screen.dart',
      'lib/screens/tpl_library_screen.dart',
      'lib/screens/bg_library_screen.dart',
      'lib/screens/me_screen.dart',
      'lib/screens/update_screen.dart',
    ]) {
      final src = _read(rel);
      expect(src.contains('GlassTopBar('), isTrue, reason: rel);
      expect(src.contains('appBar: AppBar('), isFalse, reason: rel);
    }
  });
}

String _read(String rel) {
  final f = File(rel);
  return f.existsSync() ? f.readAsStringSync() : '';
}