import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shell_video_app/widgets/calibrate_scan_overlay.dart';
import 'package:shell_video_app/widgets/calibrate_view.dart';
import 'package:shell_video_app/widgets/compose_reveal.dart';

void main() {
  group('ComposeRevealState 时间轴', () {
    test('时间轴为 3.0 秒，t=0 全部图层隐藏，整体为静止刻度', () {
      expect(kComposeRevealTimelineMs, 3000);
      expect(kComposeRevealTotalMs, 3000);
      final s = ComposeRevealState.at(0);
      expect(s.bgOpacity, 0);
      expect(s.contentOpacity, 0);
      expect(s.shellOpacity, 0);
      expect(s.contentGlow, 0);
      expect(s.chipsOpacity, 0);
      expect(s.doneOpacity, 0);
      expect(s.blurFactor, 0);
      expect(s.stackScale, 1);
      expect(s.glowOpacity, 0);
      expect(s.waterOpacity, 0);
      expect(s.water2Opacity, 0);
      expect(s.shineOpacity, 0);
    });

    test('图层按 背景→内容(小且模糊)→手机壳(大) 依次入场，并在 1.08~1.60s 同步缩放', () {
      final s320 = ComposeRevealState.at(320);
      expect(s320.bgOpacity, 1);
      expect(s320.bgTy, lessThan(0));
      expect(s320.contentOpacity, 0);
      expect(s320.shellOpacity, 0);

      final s600 = ComposeRevealState.at(600);
      expect(s600.bgOpacity, 1);
      expect(s600.contentOpacity, 1);
      expect(s600.contentTy, lessThan(0)); // 从上方落入
      expect(s600.contentScale, closeTo(0.60, 0.02)); // 小尺寸落入
      expect(s600.contentBlurFactor, 8); // 光爆前保持模糊
      expect(s600.shellOpacity, 0);

      final s900 = ComposeRevealState.at(900);
      expect(s900.contentOpacity, 1);
      expect(s900.contentTy, closeTo(0, 0.02));
      expect(s900.contentRot, closeTo(0, 0.02));
      expect(s900.contentGlow, 0); // 蓝晕 1380–1680ms 才落定
      expect(s900.contentBlurFactor, 8);
      expect(s900.shellOpacity, 1); // 手机壳 700–860ms 盖下

      // 1.08–1.60s：手机壳缩小与内容放大同步进行
      final s1300 = ComposeRevealState.at(1300);
      final s1500 = ComposeRevealState.at(1500);
      expect(s1300.contentScale, greaterThan(0.60));
      expect(s1300.contentScale, greaterThan(1.0)); // 会先放大到 1.08 再回落到 1.0
      expect(s1300.shellScale, lessThan(1.28));
      expect(s1300.shellScale, greaterThan(1.0));
      expect(s1300.contentBlurFactor, closeTo(8, 1e-6)); // 叠好时仍模糊
      expect(s1500.contentScale, greaterThan(s1300.contentScale));
      expect(s1500.shellScale, lessThan(s1300.shellScale));
      expect(s1500.contentGlow, greaterThan(0)); // 落定蓝晕 1380–1680ms
      expect(s1500.shellOpacity, 1);
      expect(s1500.shellTy, closeTo(0, 0.02));
      expect(s1500.chipsOpacity, 0); // 已去掉提示标签

      final s1600 = ComposeRevealState.at(1600);
      expect(s1600.contentScale, closeTo(1.0, 1e-6));
      expect(s1600.shellScale, closeTo(1.0, 1e-6));
      expect(s1600.contentBlurFactor, 8); // 光爆前始终模糊，不提前清晰
    });

    test('吸气蓄力 → 全局光爆峰值 → 模糊浮出阶段（内容光爆后才变清晰）', () {
      final sIn = ComposeRevealState.at(1650);
      expect(sIn.stackScale, greaterThan(1)); // 1.58s 起先轻微吸气外扩
      expect(sIn.brightFactor, greaterThan(1));
      expect(sIn.flashOpacity, 0); // 全局光爆 1695ms 才开始

      final sPress = ComposeRevealState.at(1820);
      expect(sPress.stackScale, closeTo(0.955, 1e-6));
      expect(sPress.brightFactor, closeTo(1.11, 1e-6));
      expect(sPress.flashOpacity, closeTo(0.99, 1e-3)); // 全屏白亮过曝峰值

      final sPeak = ComposeRevealState.at(1800);
      expect(sPeak.flashOpacity, greaterThan(0.9));

      final s = ComposeRevealState.at(2000);
      expect(s.glowOpacity, greaterThan(0)); // 下方柔光晕 fx-bloom
      expect(s.glowScale, greaterThan(0.45));
      expect(s.flashOpacity, greaterThan(0)); // 全局光爆回落中
      expect(s.flashOpacity, lessThan(sPeak.flashOpacity));
      expect(s.waterOpacity, 0); // 液态融合双层水波已停用
      expect(s.water2Opacity, 0);
      expect(s.blurFactor, greaterThan(0));
      expect(s.contentBlurFactor, greaterThan(0)); // 光爆后才开始解除
      expect(s.brightFactor, greaterThan(1));
      expect(s.satFactor, greaterThan(1));
      expect(s.stackScale, lessThan(1));

      final sRevealDone = ComposeRevealState.at(2820);
      expect(sRevealDone.blurFactor, 0);
      expect(sRevealDone.contentBlurFactor, 0);
      expect(sRevealDone.brightFactor, closeTo(1, 1e-9));
      expect(sRevealDone.satFactor, closeTo(1, 1e-9));
      expect(sRevealDone.glowOpacity, 0);
      expect(sRevealDone.flashOpacity, 0);
      expect(sRevealDone.waterOpacity, 0);
      expect(sRevealDone.water2Opacity, 0);
    });

    test('结束态（控制器 value=1）为静止成品态', () {
      final s = ComposeRevealState.at(kComposeRevealTotalMs);
      expect(s.bgOpacity, closeTo(1, 1e-9));
      expect(s.bgTy, closeTo(0, 1e-9));
      expect(s.bgScale, closeTo(1, 1e-9));
      expect(s.contentOpacity, closeTo(1, 1e-9));
      expect(s.contentTy, closeTo(0, 1e-9));
      expect(s.contentScale, closeTo(1, 1e-9));
      expect(s.contentRot, closeTo(0, 1e-9));
      expect(s.contentGlow, closeTo(0, 1e-9));
      expect(s.contentBlurFactor, 0);
      expect(s.shellOpacity, closeTo(1, 1e-9));
      expect(s.shellTy, closeTo(0, 1e-9));
      expect(s.shellScale, closeTo(1, 1e-9));
      expect(s.stackScale, closeTo(1, 1e-9));
      expect(s.blurFactor, 0);
      expect(s.brightFactor, closeTo(1, 1e-9));
      expect(s.satFactor, closeTo(1, 1e-9));
      expect(s.glintOpacity, 0);
      expect(s.glowOpacity, 0);
      expect(s.waterOpacity, 0);
      expect(s.water2Opacity, 0);
      expect(s.flashOpacity, 0);
      expect(s.shineOpacity, 0);
      expect(s.chipsOpacity, 0);
      expect(s.doneOpacity, 0);
    });

    test('结尾玻璃高光 2620–3000ms 扫过并收尾', () {
      expect(ComposeRevealState.at(2600).shineOpacity, 0);
      final mid = ComposeRevealState.at(2810);
      expect(mid.shineOpacity, greaterThan(0.4));
      expect(mid.shineProgress, greaterThan(0));
      expect(mid.shineProgress, lessThan(1));
      expect(ComposeRevealState.at(3000).shineOpacity, 0);
      expect(ComposeRevealState.at(3000).shineProgress, 1);
    });
  });

  group('动效组件渲染无异常', () {
    testWidgets('ComposeRevealPainter + 胶囊组件各阶段可绘制', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 220,
                height: 360,
                child: Stack(
                  children: [
                    for (final ms in [0.0, 600.0, 1100.0, 1500.0, 1850.0, 2000.0, 2400.0, 2820.0, 3000.0])
                      Positioned.fill(
                        child: CustomPaint(
                          painter: ComposeRevealPainter(ComposeRevealState.at(ms)),
                        ),
                      ),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: RevealLayerChips(
                        state: ComposeRevealState.at(800),
                        unit: 0.74,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 10,
                      child: Center(child: RevealDonePill(unit: 0.74)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('背景'), findsOneWidget);
      expect(find.text('内容'), findsOneWidget);
      expect(find.text('手机壳'), findsOneWidget);
      expect(find.text('三合一 · 合成完成'), findsOneWidget);
    });

    testWidgets('CalibrateScanOverlay 扫描→扩散 1.5s→已鎖定 0.5s→变绿 1s→自动收尾衔接绿框',
        (tester) async {
      final rect = CalibrateRect(x: 200, y: 300, w: 600, h: 1300);
      var finished = 0;
      Widget build(CalibrateScanPhase phase) => MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  height: 600,
                  child: Column(
                    children: [
                      Expanded(
                        child: CalibrateScanOverlay(
                          imageWidth: 1000,
                          imageHeight: 2000,
                          rect: rect,
                          cornerR: 84,
                          phase: phase,
                          lockDurationMs: 3000,
                          onFinished: () => finished++,
                        ),
                      ),
                      CalibrateStatusPill(
                        phase: phase,
                        lockDurationMs: 3000,
                        unit: 1.0,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(build(CalibrateScanPhase.scanning));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(find.text('识别中 · 正在定位屏幕'), findsOneWidget);

      // 后台识别返回：立刻接上 3.0s 动效（阶段 A：力场由内向外变黄扩散 1.5s）
      await tester.pumpWidget(build(CalibrateScanPhase.locking));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.text('力场展开 · 正在贴合屏幕'), findsOneWidget);
      expect(find.text('已鎖定'), findsNothing);

      // 阶段 B（1.5s~2.0s）：已鎖定动画
      await tester.pump(const Duration(milliseconds: 1400)); // 约 1700ms
      expect(tester.takeException(), isNull);
      expect(find.text('已鎖定 · 正在校验'), findsOneWidget);
      expect(find.text('已鎖定'), findsOneWidget);

      // 阶段 C（2.0s~3.0s）：力场变绿淡出 + 红框内缩变绿 + 成功胶囊 / R 标签
      await tester.pump(const Duration(milliseconds: 500)); // 约 2200ms
      expect(tester.takeException(), isNull);
      expect(find.text('识别成功 · 屏幕已定位'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 400)); // 约 2600ms
      // 动画末尾不再弹出 R 标签提示
      expect(find.text('R'), findsNothing);

      // 动效收尾：回调通知外层自动衔接真实绿框，无需点击
      await tester.pump(const Duration(milliseconds: 500)); // 到 3000ms
      await tester.pump();
      expect(finished, 1);
      expect(find.text('识别成功 · 屏幕已定位'), findsNothing);
      expect(find.text('R'), findsNothing);
      expect(find.text('已鎖定'), findsNothing);

      // 外层收到回调后切 idle：不渲染任何东西
      await tester.pumpWidget(build(CalibrateScanPhase.idle));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('识别成功 · 屏幕已定位'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CalibrateScanOverlay 扫描中随识别保持循环，不依赖计时结束', (tester) async {
      final rect = CalibrateRect(x: 200, y: 300, w: 600, h: 1300);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 300,
              height: 600,
              child: Column(
                children: [
                  Expanded(
                    child: CalibrateScanOverlay(
                      imageWidth: 1000,
                      imageHeight: 2000,
                      rect: rect,
                      cornerR: 84,
                      phase: CalibrateScanPhase.scanning,
                    ),
                  ),
                  CalibrateStatusPill(
                    phase: CalibrateScanPhase.scanning,
                    unit: 1.0,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      // 远超 520ms 入场时间后仍处于等待识别状态，状态文案仍在
      await tester.pump(const Duration(seconds: 3));
      expect(find.text('识别中 · 正在定位屏幕'), findsOneWidget);
      expect(find.text('识别成功 · 屏幕已定位'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}