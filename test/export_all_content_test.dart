import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/models/shell_template.dart';
import 'package:shell_video_app/screens/compose_screen.dart';
import 'package:shell_video_app/screens/tpl_library_screen.dart';
import 'package:shell_video_app/services/app_settings.dart';
import 'package:shell_video_app/services/composer.dart';
import 'package:shell_video_app/services/template_store.dart';

/// 抠图模板（非透明）：合成台不显示背景选择，固定白底
const _cutoutTpl = ShellTemplate(
  id: 'cutout_tpl',
  name: '我的抠图壳',
  casePath: '/tmp/cutout_case.png',
  caseWidth: 1000,
  caseHeight: 2000,
  screenX: 50,
  screenY: 60,
  screenW: 900,
  screenH: 1800,
  cornerR: 90,
);

/// 透明模板：合成台显示背景选择，可叠加背景导出
const _transparentTpl = ShellTemplate(
  id: 'transparent_tpl',
  name: '我的透明壳',
  casePath: '/tmp/transparent_case.png',
  caseWidth: 1000,
  caseHeight: 2000,
  screenX: 50,
  screenY: 60,
  screenW: 900,
  screenH: 1800,
  cornerR: 90,
  isTransparent: true,
);

class _FakeStore extends TemplateStore {
  @override
  Future<List<ShellTemplate>> load() async => const [_cutoutTpl, _transparentTpl];
}

Future<void> _pumpCompose(
  WidgetTester tester, {
  required ShellTemplate template,
  required bool imageMode,
  required ComposeMode mode,
}) async {
  tester.view.physicalSize = const Size(800, 4200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(
    home: ComposeScreen(template: template, imageMode: imageMode, mode: mode),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
}

/// 当前预览背景容器颜色（Cutout 固定白底 / 透明默认白底）
Color? _previewBgColor(WidgetTester tester) {
  final box = tester.widget<Container>(find.byKey(const ValueKey('compose-bg')));
  return box.color;
}

void main() {
  group('我的页设置入口与更新弹窗', () {
    late Directory root;
    setUpAll(() {
      var d = Directory.current;
      while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.path) {
        d = d.parent;
      }
      root = d;
    });

    test('我的页不再有单独「通用设置」，设置页包含全部设置项', () {
      final me = File('${root.path}/lib/screens/me_screen.dart').readAsStringSync();
      expect(me.contains('通用设置'), isFalse);
      expect(me.contains('_GeneralSheet'), isFalse);
      expect(me.contains("title: '设置'"), isTrue);
      // 底栏玻璃效果设置项已删除（玻璃只保留柔光玻璃）
      expect(me.contains('底栏玻璃效果'), isFalse);
      expect(me.contains('自动取色'), isTrue);
      expect(me.contains('背景模式'), isTrue);
      expect(me.contains('版本更新'), isTrue);
    });

    test('启动不再弹版本更新弹窗，版本更新页仍有更新内容', () {
      final shell = File('${root.path}/lib/widgets/main_shell.dart').readAsStringSync();
      expect(shell.contains('_checkFirstLaunch'), isFalse);
      expect(shell.contains('新版本'), isFalse);
      expect(shell.contains('showDialog'), isFalse);
      final update = File('${root.path}/lib/screens/update_screen.dart').readAsStringSync();
      expect(update.contains('_changelog'), isTrue);
      expect(update.contains('本版本更新内容'), isTrue);
    });
  });

  group('抠图合成台（图片 / 视频 / 实况）：无背景选择，默认白底', () {
    testWidgets('图片模式', (tester) async {
      await _pumpCompose(tester,
          template: _cutoutTpl, imageMode: true, mode: ComposeMode.image);
      expect(find.text('背景'), findsNothing);
      expect(find.text('背景高斯模糊'), findsNothing);
      expect(find.text('选择背景图片'), findsNothing);
      expect(_previewBgColor(tester), Colors.white);
      expect(find.text('导出带壳图片'), findsOneWidget);
    });

    testWidgets('视频模式', (tester) async {
      await _pumpCompose(tester,
          template: _cutoutTpl, imageMode: false, mode: ComposeMode.video);
      expect(find.text('背景'), findsNothing);
      expect(find.text('背景高斯模糊'), findsNothing);
      expect(_previewBgColor(tester), Colors.white);
      expect(find.text('导出带壳视频'), findsOneWidget);
    });

    testWidgets('实况模式', (tester) async {
      await _pumpCompose(tester,
          template: _cutoutTpl, imageMode: false, mode: ComposeMode.live);
      expect(find.text('背景'), findsNothing);
      expect(find.text('背景高斯模糊'), findsNothing);
      expect(_previewBgColor(tester), Colors.white);
      expect(find.text('导出动态照片'), findsOneWidget);
    });
  });

  group('透明合成台（图片 / 视频 / 实况）：有背景选择', () {
    testWidgets('图片模式', (tester) async {
      await _pumpCompose(tester,
          template: _transparentTpl,
          imageMode: true,
          mode: ComposeMode.transparentImage);
      expect(find.text('背景'), findsOneWidget);
      expect(find.text('等待素材首帧…'), findsOneWidget);
      expect(find.text('选择背景图片'), findsNothing);
      expect(_previewBgColor(tester), Colors.white);
      // 关闭取色背景后恢复手动背景控件（背景图 / 高斯模糊）
      await tester.tap(find.byIcon(Icons.brush));
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('背景高斯模糊'), findsOneWidget);
      expect(find.text('选择背景图片'), findsOneWidget);
      expect(find.text('等待素材首帧…'), findsNothing);
    });

    testWidgets('视频模式', (tester) async {
      await _pumpCompose(tester,
          template: _transparentTpl,
          imageMode: false,
          mode: ComposeMode.transparentVideo);
      expect(find.text('背景'), findsOneWidget);
      expect(find.text('等待素材首帧…'), findsOneWidget);
      expect(_previewBgColor(tester), Colors.white);
    });

    testWidgets('实况模式（透明模板仍走实况）', (tester) async {
      await _pumpCompose(tester,
          template: _transparentTpl, imageMode: false, mode: ComposeMode.live);
      expect(find.text('背景'), findsOneWidget);
      expect(find.text('等待素材首帧…'), findsOneWidget);
      expect(find.text('导出动态照片'), findsOneWidget);
    });
  });

  group('我的模板：抠图 / 透明进入正确合成台', () {
    testWidgets('图片创作：抠图模板无背景项，透明模板有背景项', (tester) async {
      tester.view.physicalSize = const Size(800, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: TplLibraryScreen(store: _FakeStore(), imageMode: true),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的抠图壳'));
      await tester.pumpAndSettle();
      var cs = tester.widget<ComposeScreen>(find.byType(ComposeScreen));
      expect(cs.mode, ComposeMode.image);
      expect(find.text('背景'), findsNothing);
      expect(_previewBgColor(tester), Colors.white);

      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的透明壳'));
      await tester.pumpAndSettle();
      cs = tester.widget<ComposeScreen>(find.byType(ComposeScreen));
      expect(cs.mode, ComposeMode.transparentImage);
      expect(find.text('背景'), findsOneWidget);
    });

    testWidgets('视频创作：抠图 video，透明 transparentVideo', (tester) async {
      tester.view.physicalSize = const Size(800, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: TplLibraryScreen(store: _FakeStore()),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的抠图壳'));
      await tester.pumpAndSettle();
      expect(tester.widget<ComposeScreen>(find.byType(ComposeScreen)).mode,
          ComposeMode.video);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的透明壳'));
      await tester.pumpAndSettle();
      expect(tester.widget<ComposeScreen>(find.byType(ComposeScreen)).mode,
          ComposeMode.transparentVideo);
    });

    testWidgets('实况创作：抠图和透明模板均进入 live，由模板类型决定导出分支',
        (tester) async {
      tester.view.physicalSize = const Size(800, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: TplLibraryScreen(store: _FakeStore(), liveMode: true),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的抠图壳'));
      await tester.pumpAndSettle();
      expect(tester.widget<ComposeScreen>(find.byType(ComposeScreen)).mode,
          ComposeMode.live);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的透明壳'));
      await tester.pumpAndSettle();
      final cs = tester.widget<ComposeScreen>(find.byType(ComposeScreen));
      expect(cs.mode, ComposeMode.live);
      expect(cs.template.isTransparent, isTrue);
    });
  });

  group('导出默认设置：视频 / 图片 / 实况对应关系', () {
    late String compose;
    late String transparentPart;
    setUpAll(() {
      var d = Directory.current;
      while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.path) {
        d = d.parent;
      }
      compose =
          File('${d.path}/lib/screens/compose_screen.dart').readAsStringSync();
      transparentPart = File(
              '${d.path}/lib/screens/compose_transparent_part.dart')
          .readAsStringSync();
    });

    test('默认值：原画质 / 原帧率 / 硬件加速 / 等比裁切 / 白底', () {
      final s = AppSettings();
      expect(s.quality, Quality.original);
      expect(s.fps, 0);
      expect(s.hardware, isTrue);
      expect(s.contentFit, 'cover');
      expect(s.background, 'white');
      expect(s.autoPickBg, isTrue);
      expect(s.autoSaveBg, isTrue);
      expect(Composer.colorToFfmpeg(Colors.white.toARGB32()), '0xffffff');
    });

    test('合成台读取导出默认设置（画质 / 硬件加速 / 帧率）', () {
      final load = RegExp(r'Future<void> _loadDefaults\(\) async \{[\s\S]*?\n  \}')
          .firstMatch(compose)!
          .group(0)!;
      expect(load.contains('SettingsStore().load()'), isTrue);
      expect(load.contains('_quality = s.quality;'), isTrue);
      expect(load.contains('_hardware = s.hardware;'), isTrue);
      expect(load.contains('_fpsOverride = s.fps;'), isTrue);
      // 实况导出设置独立读取
      expect(load.contains('_liveQuality = s.liveQuality;'), isTrue);
      expect(load.contains('_liveHardware = s.liveHardware;'), isTrue);
      expect(load.contains('_liveFps = s.liveFps;'), isTrue);
    });

    test('合成台内进设置改画质返回后会重新读取（否则导出仍是旧画质）', () {
      final tap = RegExp(r'await openSettingsPage\(context\);[\s\S]{0,200}?setState')
          .firstMatch(compose)!
          .group(0)!;
      expect(tap.contains('await _loadDefaults();'), isTrue);
    });

    test('设置页拆分：视频 / 图片 / 实况三个导出设置；画面合成与自动留存在一级界面', () {
      var d = Directory.current;
      while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.parent) {
        d = d.parent;
      }
      final me = File('${d.path}/lib/screens/me_screen.dart').readAsStringSync();
      expect('视频导出设置'.allMatches(me).length, greaterThanOrEqualTo(2)); // 入口 + 子页标题
      expect('图片导出设置'.allMatches(me).length, greaterThanOrEqualTo(2));
      expect('实况导出设置'.allMatches(me).length, greaterThanOrEqualTo(2));
      expect(me.contains("'select-live-quality'"), isTrue);
      expect(me.contains("'select-live-fps'"), isTrue);
      expect(me.contains("'select-live-hardware'"), isTrue);
      // 画面合成、自动留存只在一级界面出现一次，不再出现在导出设置正文里
      expect(RegExp(r"Key\('select-content-fit'\)").allMatches(me).length, 1);
      expect(RegExp(r"Key\('switch-auto-save-bg'\)").allMatches(me).length, 1);
      final body = RegExp(r'class _ExportSettingsBodyState[\s\S]*?\n\}\n')
          .firstMatch(me)!
          .group(0)!;
      expect(body.contains('画面合成'), isFalse);
      expect(body.contains('自动留存'), isFalse);
      expect(body.contains('select-content-fit'), isFalse);
      expect(body.contains('switch-auto-save-bg'), isFalse);
    });

    test('实况导出设置独立存取（JSON 往返）', () {
      final s = AppSettings(
        liveImageQuality: '2k',
        liveQuality: Quality.p720,
        liveFps: 60,
        liveHardware: false,
      );
      final j = s.toJson();
      final r = AppSettings.fromJson(j);
      expect(r.liveImageQuality, '2k');
      expect(r.liveQuality, Quality.p720);
      expect(r.liveFps, 60);
      expect(r.liveHardware, isFalse);
      // 不影响视频/图片导出设置
      expect(r.quality, Quality.original);
      expect(r.fps, 0);
      expect(r.hardware, isTrue);
      expect(r.imageQuality, 'original');
      expect(r.longQuality, 'original');
      expect(AppSettings().liveQualityLabel, '原画质');
      expect(AppSettings().liveImageQualityLabel, '原画质');
      expect(s.liveQualityLabel, '720P');
      expect(s.liveImageQualityLabel, '2K');
      expect(s.liveFpsLabel, '60fps');
      expect(s.liveHardwareLabel, '软件编码');
    });

    test('实况导出设置子页：图片输出画质 + 视频输出画质 + 帧率 + 编码；封面帧按图片画质封顶', () {
      var d = Directory.current;
      while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.parent) {
        d = d.parent;
      }
      final me = File('${d.path}/lib/screens/me_screen.dart').readAsStringSync();
      expect(me.contains("Key('select-live-image-quality')"), isTrue);
      expect(me.contains("label: '图片输出画质'"), isTrue);
      expect(me.contains("label: '视频输出画质'"), isTrue);
      final load = RegExp(r'Future<void> _loadDefaults\(\) async \{[\s\S]*?\n  \}')
          .firstMatch(compose)!
          .group(0)!;
      expect(load.contains('_liveImageQuality = s.liveImageQuality;'), isTrue);
      // 实况封面帧抽帧带 maxEdge，值来自 _liveImageQuality
      final live = RegExp(r'Future<void> _exportLive\(\) async \{[\s\S]*?\n  \}')
          .firstMatch(compose)!
          .group(0)!;
      expect(live.contains('maxEdge: imageQualityMaxEdge(_liveImageQuality)'), isTrue);
    });

    test('普通视频 + 实况（抠图）：均传入画质 / 硬件加速 / 帧率 / 画面合成 / 白底', () {
      final calls = RegExp(r'Composer\.composeVideo\([\s\S]*?onProgress:')
          .allMatches(compose)
          .map((m) => m.group(0)!)
          .toList();
      expect(calls.length, 2); // 普通视频（视频导出设置）、实况（实况导出设置）
      for (final c in calls) {
        expect(c.contains('background: _backgroundFfmpegColor'), isTrue);
        expect(c.contains("contentStretch: gContentFit.value == 'stretch'"), isTrue);
        expect(c.contains('bgImagePath: _effectiveBgImagePath'), isTrue);
      }
      // 普通视频走视频导出设置；实况走独立的实况导出设置
      expect(calls.where((c) => c.contains('quality: _quality') && c.contains('hardware: _hardware') && c.contains('fpsOverride: _fpsOverride')).length, 1);
      expect(calls.where((c) => c.contains('quality: _liveQuality') && c.contains('hardware: _liveHardware') && c.contains('fpsOverride: _liveFps')).length, 1);
    });

    test('透明视频 / 透明图片 / 透明实况：均传入画质 / 硬件加速 / 帧率 / 画面合成', () {
      final calls = RegExp(r'Composer\.composeTransparent\([\s\S]*?onProgress:')
          .allMatches(compose)
          .map((m) => m.group(0)!)
          .toList();
      expect(calls.length, 2); // 透明图片+视频（视频导出设置）、透明实况（实况导出设置）
      for (final c in calls) {
        expect(c.contains("contentStretch: gContentFit.value == 'stretch'"), isTrue,
            reason: '透明导出漏传画面合成设置');
        expect(c.contains('bgColor: _effectiveBgColor.toARGB32()'), isTrue);
      }
      expect(calls.where((c) => c.contains('quality: _quality') && c.contains('hardware: _hardware') && c.contains('fpsOverride: _fpsOverride')).length, 1);
      expect(calls.where((c) => c.contains('quality: _liveQuality') && c.contains('hardware: _liveHardware') && c.contains('fpsOverride: _liveFps')).length, 1);
    });

    test('图片导出：使用画面合成与白底，不套用视频帧率 / 硬件编码', () {
      final call = RegExp(r'Composer\.composeImage\([\s\S]*?\);')
          .firstMatch(compose)!
          .group(0)!;
      expect(call.contains("contentStretch: gContentFit.value == 'stretch'"), isTrue);
      expect(call.contains('background: _effectiveBgColor.toARGB32()'), isTrue);
      expect(call.contains('fpsOverride'), isFalse);
      expect(call.contains('hardware'), isFalse);
    });

    test('抠图模板强制白底无背景图；透明模板才开放背景', () {
      expect(
          compose.contains(
              'bool get _supportsBackground => widget.template.isTransparent;'),
          isTrue);
      expect(
          compose.contains(
              'bool get _ambientActive => _supportsBackground && ambientSourcePath != null;'),
          isTrue);
      expect(
          compose.contains(
              'Color get _effectiveBgColor => _supportsBackground\n'
              '      ? (_ambientActive ? const Color(0xFFF6F7FA) : bgColor)\n'
              "      : Colors.white;"),
          isTrue);
      expect(
          compose.contains(
              'String? get _effectiveBgImagePath {\n'
              '    if (!_supportsBackground) return null;\n'
              '    if (_ambientReady) return ambientBgPath;\n'
              '    if (bgFromContent) return null;\n'
              '    return bgImagePath;\n'
              '  }'),
          isTrue);
      expect(compose.contains('if (_supportsBackground)\n'), isTrue);
      expect(transparentPart.contains('void markBgChanged();'), isTrue);
    });

    test('自动留存模板背景：透明模板退出时按设置保存 / 读回背景', () {
      expect(compose.contains('BgPresetStore.get(widget.template.id)'), isTrue);
      expect(compose.contains('BgPresetStore.put('), isTrue);
      expect(compose.contains('if (!s.autoSaveBg) return;'), isTrue);
      expect(transparentPart.contains('markBgChanged();'), isTrue);
    });
  });

  group('品牌分组官方模板：统一按透明模板（支持背景）', () {
    test('高清构建与品牌分组入口都强制 isTransparent=true', () {
      var d = Directory.current;
      while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.path) {
        d = d.parent;
      }
      final hd = File('${d.path}/lib/services/hd_templates.dart').readAsStringSync();
      expect(hd.contains('isTransparent: true'), isTrue);
      expect(hd.contains('isTransparent: false'), isFalse);
      final lib = File('${d.path}/lib/screens/tpl_library_screen.dart').readAsStringSync();
      final fn = RegExp(r'ShellTemplate\? _templateOf\(_Model m\) \{[\s\S]*?\n  \}')
          .firstMatch(lib)!
          .group(0)!;
      expect(fn.contains('hd.copyWith(isTransparent: true)'), isTrue);
      expect(fn.contains('stored.copyWith(isTransparent: true)'), isTrue);
      final idx = File('${d.path}/assets/templates/index.json').readAsStringSync();
      expect(idx.contains('"transparent": false'), isFalse);
      expect('"transparent": true'.allMatches(idx).length, 2);
    });

    testWidgets('品牌模板进入合成台后显示背景选项', (tester) async {
      tester.view.physicalSize = const Size(800, 4200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        home: ComposeScreen(
          template: _transparentTpl,
          imageMode: true,
          mode: ComposeMode.transparentImage,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('背景'), findsOneWidget);
      expect(find.text('等待素材首帧…'), findsOneWidget);
    });
  });
}