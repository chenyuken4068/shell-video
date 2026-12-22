import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/widgets/glass_top_bar.dart';

void main() {
  test('源码：GlassTopBar 渐变模糊与「创作」主界面同款（单层 σ18 + ShaderMask 上实下虚），五个页面统一接入', () {
    final bar = File('lib/widgets/glass_top_bar.dart').readAsStringSync();
    expect(bar.contains('class GlassTopFade'), isTrue);
    expect(bar.contains('ShaderMask('), isTrue);
    expect(bar.contains('BlendMode.dstIn'), isTrue);
    expect(bar.contains('sigmaX: 18, sigmaY: 18'), isTrue);
    // 蒙版与底色 stops 与 home_screen 创作顶栏一致
    expect(bar.contains('stops: [0.0, 0.70, 0.88, 1.0]'), isTrue);
    expect(bar.contains('Color(0x8C000000)'), isTrue);
    expect(bar.contains('stops: const [0.0, 0.62, 0.84, 1.0]'), isTrue);
    // 不再用多段切片（之前过渡不平滑）
    expect(bar.contains('RampBands'), isFalse);
    expect(bar.contains('kGlassTopBarMaxSigma'), isFalse);
    // 创作主界面也是同款参数
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home.contains('sigmaX: 18, sigmaY: 18'), isTrue);
    expect(home.contains('stops: [0.0, 0.70, 0.88, 1.0]'), isTrue);

    // 合成台也换成 GlassTopBar（高 45、标题居中、返回钮一致）
    final compose = File('lib/screens/compose_screen.dart').readAsStringSync();
    expect(compose.contains('appBar: GlassTopBar('), isTrue);
    expect(compose.contains('appBar: AppBar('), isFalse);

    // 背景库标签改回「背景库」
    final bg = File('lib/screens/bg_library_screen.dart').readAsStringSync();
    expect(bg.contains("title: '背景库'"), isTrue);
    expect(bg.contains("title: '背景'"), isFalse);

    // 其余统一顶栏页面
    for (final rel in [
      'lib/screens/calibrate_screen.dart',
      'lib/screens/live_trim_screen.dart',
      'lib/screens/tpl_library_screen.dart',
      'lib/screens/update_screen.dart',
    ]) {
      expect(File(rel).readAsStringSync().contains('GlassTopBar('), isTrue,
          reason: rel);
    }
  });

  testWidgets('GlassTopBar：高度 = 状态栏+45，背景同款单层模糊，不拦点击、不报溢出',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(top: 34)),
        child: Scaffold(
          appBar: GlassTopBar(title: '测试', onBack: () {}),
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              GestureDetector(
                key: const ValueKey('probe'),
                behavior: HitTestBehavior.opaque,
                onTap: () => taps++,
                child: const SizedBox(width: 400, height: 40),
              ),
              const SizedBox(height: 1200, child: ColoredBox(color: Colors.red)),
            ],
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(tester.takeException(), isNull);

    // 布局高度 = 状态栏 34 + 45，背景视觉范围也是 34 + 45（不向下延伸）
    expect(tester.getSize(find.byType(GlassTopBar)).height, 34 + 45);
    expect(tester.getSize(find.byType(GlassTopFade)).height, 34 + 45);

    // 同款效果：仅 1 层 BackdropFilter，包在 ShaderMask(dstIn) 内
    final filters = tester.widgetList<BackdropFilter>(find.descendant(
        of: find.byType(GlassTopFade), matching: find.byType(BackdropFilter)));
    expect(filters.length, 1);
    final masks = tester.widgetList<ShaderMask>(find.descendant(
        of: find.byType(GlassTopFade), matching: find.byType(ShaderMask)));
    expect(masks.length, 1);
    expect(masks.first.blendMode, BlendMode.dstIn);

    // 栏底正下方（紧贴标题栏下沿）的探针按钮点击必须落到内容上
    final probeTop = tester.getTopLeft(find.byKey(const ValueKey('probe')));
    expect(probeTop.dy, 34 + 45);
    await tester.tapAt(Offset(probeTop.dx + 50, probeTop.dy + 3));
    await tester.pump();
    expect(taps, 1);
  });
}