import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// 合成预览「三合一」动效时间轴（对齐最终版 HTML 演示，总时长 3.0s）：
///   0 ~ 1600ms    图层堆叠：背景 → 内容（0.60 倍小尺寸 + 8px 模糊落入）→
///                 手机壳（约 1.28 倍大尺寸盖下 + 斜向高光）→ 1.08~1.60s 壳缩小
///                 与内容放大【同步】完成，内容此时仍保持 8px 模糊
///   1520 ~ 1800ms 整体吸气 → 内收蓄力
///   1695 ~ 2180ms 全局光爆（整张卡片一次性白亮过曝 → 快速回落；无环、无水波、无射线）
///   1700 ~ 2220ms 轻微柔光晕（白蓝光团由小到大扩散，衬在全局光爆下方）
///   1840 ~ 2820ms 合成图整体 blur 20px → 清晰浮出（0.84 → 1.05 → 1）；
///                 内部内容也在光爆后才把 8px 模糊解除（1900 ~ 2520ms）
///   2620 ~ 3000ms 结尾玻璃高光扫过，收尾定住
/// 不再绘制图层胶囊 / 完成胶囊 / 比例角标（App 内已统一去掉提示标签）。
/// 控制器总时长 [kComposeRevealTotalMs]；值=1（结束态）时所有图层为静止成品态。
const double kComposeRevealTimelineMs = 3000;
const double kComposeRevealTotalMs = 3000;

double _clamp01(double x) => x < 0 ? 0 : (x > 1 ? 1 : x);
double _seg(double t, double a, double b) => _clamp01((t - a) / (b - a));
double _smooth(double x) {
  x = _clamp01(x);
  return x * x * (3 - 2 * x);
}
double _easeOutCubic(double x) {
  x = _clamp01(x);
  final inv = 1 - x;
  return 1 - inv * inv * inv;
}
double _easeOutQuart(double x) {
  x = _clamp01(x);
  final inv = 1 - x;
  return 1 - inv * inv * inv * inv;
}
double _easeInOutCubic(double x) {
  x = _clamp01(x);
  return x < .5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
}
double _easeOutBack(double x) {
  x = _clamp01(x);
  const c1 = 1.70158, c3 = c1 + 1;
  final y = x - 1;
  return 1 + c3 * y * y * y + c1 * y * y;
}

/// 某一时刻（ms）的全部动效数值；所有位移都是「相对预览卡高/宽的比例」，
/// 这样不同机型 / 不同画布比例下动效观感一致。
class ComposeRevealState {
  final double tMs;

  // 图层堆叠
  final double bgOpacity;
  final double bgTy; // 占卡高比例（负=上方）
  final double bgScale;

  final double contentOpacity;
  final double contentTy;
  final double contentScale;
  final double contentRot; // 弧度
  final double contentGlow; // 0..0.9 落定蓝晕（独立光晕层）
  /// 内容内部模糊因子（HTML 8px 基准）：光爆前保持 8px，光爆后 1900–2520ms 才解除
  final double contentBlurFactor;

  final double shellOpacity;
  final double shellTy;
  final double shellScale;

  // 整体（吸气蓄力 + 浮出）
  final double stackScale;
  final double blurFactor; // HTML 298 宽卡片下的 blur sigma；实际 sigma = blurFactor * (卡宽/298)
  final double brightFactor; // 亮度（蓄力轻微提亮 + 浮出过曝回落）
  final double satFactor; // 饱和度（浮出高饱和回落）

  // 斜向高光
  final double glintOpacity;
  final double glintProgress;

  // 光爆（全局光爆：flash = 全屏白亮过曝；glow = 下方柔光晕 bloom；water* 停用保留为 0）
  final double glowOpacity;
  final double glowScale;
  final double waterOpacity;
  final double waterScale;
  final double water2Opacity;
  final double water2Scale;
  final double flashOpacity;

  // 结尾玻璃高光扫过
  final double shineOpacity;
  final double shineProgress;

  // 图层胶囊 / 完成胶囊（已停用，保留字段兼容旧测试/组件）
  final double chipsOpacity;
  final int chip1;
  final int chip2;
  final int chip3;
  final double doneOpacity;
  final double doneScale;
  final double doneTy; // 占卡高比例

  const ComposeRevealState({
    required this.tMs,
    required this.bgOpacity,
    required this.bgTy,
    required this.bgScale,
    required this.contentOpacity,
    required this.contentTy,
    required this.contentScale,
    required this.contentRot,
    required this.contentGlow,
    required this.contentBlurFactor,
    required this.shellOpacity,
    required this.shellTy,
    required this.shellScale,
    required this.stackScale,
    required this.blurFactor,
    required this.brightFactor,
    required this.satFactor,
    required this.glintOpacity,
    required this.glintProgress,
    required this.glowOpacity,
    required this.glowScale,
    required this.waterOpacity,
    required this.waterScale,
    required this.water2Opacity,
    required this.water2Scale,
    required this.flashOpacity,
    required this.shineOpacity,
    required this.shineProgress,
    required this.chipsOpacity,
    required this.chip1,
    required this.chip2,
    required this.chip3,
    required this.doneOpacity,
    required this.doneScale,
    required this.doneTy,
  });

  factory ComposeRevealState.at(double ms) {
    final t = ms.clamp(0.0, kComposeRevealTotalMs);

    // ── 背景：80–600 从上方落下铺底 ──
    final pbg = _seg(t, 80, 600);
    final ebg = _easeOutCubic(pbg);
    final bgOpacity = _clamp01(_seg(t, 80, 320));
    final bgTy = (1 - ebg) * -(84 / 478);
    final bgScale = 0.9 + 0.1 * ebg;

    // ── 内容：420–760 从上方落入屏幕位；保持 0.60 倍小尺寸 + 8px 模糊 ──
    final pIn = _seg(t, 420, 760);
    final eIn = _easeOutCubic(pIn);
    final contentTy = -(170 / 478) * (1 - eIn);
    final contentRot =
        (-4 * (1 - _easeOutCubic(_seg(t, 420, 820)))) * math.pi / 180;
    final contentOpacity = _clamp01(_seg(t, 420, 580));
    double contentScale;
    if (t < 1080) {
      contentScale = 0.60 + 0.006 * math.sin(_seg(t, 760, 1080) * math.pi);
    } else {
      // 1.08–1.60s 与手机壳缩小同步：0.60 → 1.08 → 1.0
      final pgrow = _seg(t, 1080, 1600);
      final p1 = _easeOutCubic(_seg(pgrow, 0, 0.78));
      final p2 = _easeInOutCubic(_seg(pgrow, 0.78, 1));
      contentScale = 0.60 + 0.48 * p1 - 0.08 * p2;
    }
    final contentGlow = math.sin(_seg(t, 1380, 1680) * math.pi) * 0.9;
    // 内容内部模糊：光爆前一直保持 8px，1840ms 光爆启动后 1900–2520ms 才由模糊→清晰
    final contentBlurFactor =
        8 * (1 - _easeOutCubic(_seg(t, 1900, 2520)));

    // ── 手机壳：700–1080 以约 1.28 倍大尺寸盖下；1.08–1.60s 与内容同步缩到 1.0 ──
    final pcs = _seg(t, 700, 1080);
    final ecs = _easeOutBack(pcs);
    final shellOpacity = _clamp01(_seg(t, 700, 860));
    final enterS = 1.34 - 0.06 * _easeOutCubic(pcs); // 1.34 → 1.28
    final psh = _easeInOutCubic(_seg(t, 1080, 1600)); // 与内容放大同一段
    double shellScale = enterS + (1.0 - enterS) * psh; // 1.28 → 1.0
    shellScale *= 1 - 0.006 * math.sin(_seg(t, 1600, 1720) * math.pi);
    final shellTy = (1 - ecs) * -(125 / 478);

    // ── 壳边缘高光扫过 1280–1760 ──
    final pg = _seg(t, 1280, 1760);
    final glintOpacity =
        (pg > 0 && pg < 1) ? math.sin(math.pi * pg) * 0.58 : 0.0;
    final glintProgress = _easeInOutCubic(pg);

    // ── 整体：吸气蓄力 → 光爆中切换 → 模糊变清晰浮出 → 微呼吸收尾 ──
    double stackScale;
    double blurFactor = 0;
    double brightFactor = 1;
    double satFactor = 1;
    if (t < 1800) {
      final pIn2 = _easeInOutCubic(_seg(t, 1580, 1700));
      final pPress = _easeInOutCubic(_seg(t, 1700, 1800));
      stackScale = 1 + 0.025 * pIn2 - 0.07 * pPress; // 1 → 1.025 → 0.955
      brightFactor = 1 + 0.06 * pIn2 + 0.05 * pPress;
    } else if (t < 1840) {
      stackScale = 0.955;
      brightFactor = 1.11;
    } else {
      final r = _seg(t, 1840, 2820);
      final p1 = _easeOutCubic(_seg(r, 0, 0.72));
      final p2 = _easeInOutCubic(_seg(r, 0.72, 1));
      stackScale = 0.84 + 0.21 * p1 - 0.05 * p2; // 0.84 → 1.05 → 1.0
      if (t > 2760) {
        stackScale += 0.008 * math.sin(_seg(t, 2760, 3000) * math.pi);
      }
      final eb = _easeOutQuart(r);
      blurFactor = 20 * (1 - eb);
      brightFactor = 1 + 0.42 * (1 - eb);
      satFactor = 1 + 0.60 * (1 - eb);
    }

    // ── 全局光爆（对齐 HTML fx-global）：整张卡片一次性白亮过曝 → 快速回落，无环/无水波/无射线 ──
    // 全屏白亮：1695–1800ms 快速拉升，1825–2180ms 柔和回落，峰值 0.99
    final flashEnv =
        _smooth(_seg(t, 1695, 1800)) * (1 - _smooth(_seg(t, 1825, 2180)));
    final flashOpacity = _clamp01(0.99 * flashEnv);
    // 下方柔光晕（fx-bloom）：1700–2220ms 由小到大扩散，叠加一点白蓝光感
    final bp = _seg(t, 1700, 2220);
    double glowOpacity = 0;
    double glowScale = 0.45;
    if (bp > 0 && bp < 1) {
      glowOpacity = _clamp01(0.80 *
          _smooth(_seg(bp, 0, 0.20)) *
          (1 - _smooth(_seg(bp, 0.35, 1))));
      glowScale = 0.45 + 1.15 * _easeOutCubic(bp);
    }
    // 液态融合的双层水波已停用
    const double waterOpacity = 0;
    const double waterScale = 1;
    const double water2Opacity = 0;
    const double water2Scale = 1;

    // ── 结尾玻璃高光扫过 2620–3000 ──
    final sp = _seg(t, 2620, 3000);
    final shineOpacity =
        (sp > 0 && sp < 1) ? math.sin(math.pi * sp) * 0.5 : 0.0;
    final shineProgress = _easeInOutCubic(sp);

    // 提示标签已停用：不再计算/展示
    const chipsOpacity = 0.0;
    const chip1 = 0, chip2 = 0, chip3 = 0;
    const doneOpacity = 0.0, doneScale = 1.0, doneTy = 0.0;

    return ComposeRevealState(
      tMs: t,
      bgOpacity: bgOpacity,
      bgTy: bgTy,
      bgScale: bgScale,
      contentOpacity: contentOpacity,
      contentTy: contentTy,
      contentScale: contentScale,
      contentRot: contentRot,
      contentGlow: contentGlow,
      contentBlurFactor: contentBlurFactor,
      shellOpacity: shellOpacity,
      shellTy: shellTy,
      shellScale: shellScale,
      stackScale: stackScale,
      blurFactor: blurFactor,
      brightFactor: brightFactor,
      satFactor: satFactor,
      glintOpacity: glintOpacity,
      glintProgress: glintProgress,
      glowOpacity: glowOpacity,
      glowScale: glowScale,
      waterOpacity: waterOpacity,
      waterScale: waterScale,
      water2Opacity: water2Opacity,
      water2Scale: water2Scale,
      flashOpacity: flashOpacity,
      shineOpacity: shineOpacity,
      shineProgress: shineProgress,
      chipsOpacity: chipsOpacity,
      chip1: chip1,
      chip2: chip2,
      chip3: chip3,
      doneOpacity: doneOpacity,
      doneScale: doneScale,
      doneTy: doneTy,
    );
  }
}

/// 全局光爆 / 柔光晕 / 壳边缘高光 / 结尾玻璃高光绘制（对齐 HTML 最终版 fx-global）
class ComposeRevealPainter extends CustomPainter {
  final ComposeRevealState s;
  ComposeRevealPainter(this.s);

  Color _c(int r, int g, int b, double a) =>
      Color.fromRGBO(r, g, b, _clamp01(a));

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 298.0;

    // 1) 手机壳盖下时的斜向高光
    if (s.glintOpacity > 0.001) {
      final center = Offset(size.width / 2, size.height / 2);
      final dx = (-240 + 480 * s.glintProgress) * u;
      canvas.save();
      canvas.translate(center.dx + dx, center.dy);
      canvas.rotate(-0.31); // 约 -18°
      final w = 84 * u;
      final h = size.height * 1.5;
      final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
      final paint = Paint()
        ..shader = ui.Gradient.linear(
          rect.centerLeft,
          rect.centerRight,
          [
            _c(255, 255, 255, 0),
            _c(255, 255, 255, 0.62 * s.glintOpacity),
            _c(255, 255, 255, 0),
          ],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawRect(rect, paint);
      canvas.restore();
    }

    final center = Offset(size.width / 2, size.height / 2);

    // 2) 柔光晕（fx-bloom，衬在全局光爆下方，轻微白蓝光团）
    if (s.glowOpacity > 0.001) {
      final r = 160 * u * s.glowScale;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          center,
          r,
          [
            _c(255, 255, 255, 0.98 * s.glowOpacity),
            _c(219, 234, 254, 0.72 * s.glowOpacity),
            _c(147, 197, 253, 0.38 * s.glowOpacity),
            _c(37, 99, 235, 0),
          ],
          const [0.0, 0.28, 0.52, 0.72],
        );
      canvas.drawCircle(center, r, paint);
    }

    // 3) 全局光爆（fx-global）：整张卡片一次性白亮过曝 → 回落
    if (s.flashOpacity > 0.001) {
      final rect = Offset.zero & size;
      final r = size.longestSide * 0.72;
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(size.width * 0.50, size.height * 0.48),
          r,
          [
            _c(255, 255, 255, 1.0 * s.flashOpacity),
            _c(255, 250, 240, 1.0 * s.flashOpacity),
            _c(255, 248, 235, 0.94 * s.flashOpacity),
            _c(255, 255, 255, 0.78 * s.flashOpacity),
          ],
          const [0.0, 0.40, 0.70, 1.0],
        );
      canvas.drawRect(rect, paint);
    }

    // 6) 结尾玻璃高光扫过（无提示标签，靠这道高光收尾）
    if (s.shineOpacity > 0.001) {
      final dx = (-280 + 560 * s.shineProgress) * u;
      canvas.save();
      canvas.translate(center.dx + dx, center.dy);
      canvas.rotate(-0.31);
      final w = 110 * u;
      final h = size.height * 1.5;
      final rect = Rect.fromCenter(center: Offset.zero, width: w, height: h);
      final paint = Paint()
        ..shader = ui.Gradient.linear(
          rect.centerLeft,
          rect.centerRight,
          [
            _c(255, 255, 255, 0),
            _c(255, 255, 255, 0.55 * s.shineOpacity),
            _c(255, 255, 255, 0),
          ],
          const [0.0, 0.5, 1.0],
        );
      canvas.drawRect(rect, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ComposeRevealPainter old) =>
      old.s.tMs != s.tMs;
}

/// 左上角三个图层胶囊：背景 / 内容 / 手机壳
class RevealLayerChips extends StatelessWidget {
  final ComposeRevealState state;
  final double unit;
  const RevealLayerChips({
    super.key,
    required this.state,
    required this.unit,
  });

  Widget _chip(String label, Color dotA, Color dotB, int st) {
    final k = unit.clamp(0.88, 1.12);
    final checked = st == 2;
    final on = st == 1 && !checked;
    final bg = checked
        ? const Color(0xFFF0FCF4).withValues(alpha: .96)
        : on
            ? const Color(0xFFE8F4FF).withValues(alpha: .96)
            : Colors.white.withValues(alpha: .92);
    final fg = checked
        ? const Color(0xFF1B9A45)
        : on
            ? const Color(0xFF0A5FCC)
            : const Color(0xFF64748B);
    final border = checked
        ? const Color(0xFF34C759).withValues(alpha: .38)
        : on
            ? const Color(0xFF0A84FF).withValues(alpha: .38)
            : const Color(0x140F172A);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8 * k, vertical: 4.5 * k),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: .12),
            blurRadius: 8 * k,
            offset: Offset(0, 3 * k),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7.5 * k,
            height: 7.5 * k,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [dotA, dotB],
              ),
            ),
          ),
          SizedBox(width: 4 * k),
          Text(
            label,
            style: TextStyle(
              fontSize: 10 * k,
              height: 1.0,
              fontWeight: FontWeight.w800,
              color: fg,
            ),
          ),
          if (checked) ...[
            SizedBox(width: 3 * k),
            Icon(Icons.check_rounded, size: 11 * k, color: const Color(0xFF22B14C)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: state.chipsOpacity.clamp(0.0, 1.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _chip('背景', const Color(0xFF1D4ED8), const Color(0xFF34D399), state.chip1),
          SizedBox(height: 5 * unit.clamp(0.88, 1.12)),
          _chip('内容', const Color(0xFF22C55E), const Color(0xFF0EA5E9), state.chip2),
          SizedBox(height: 5 * unit.clamp(0.88, 1.12)),
          _chip('手机壳', const Color(0xFF17191E), const Color(0xFF17191E), state.chip3),
        ],
      ),
    );
  }
}

/// 「三合一 · 合成完成」胶囊
class RevealDonePill extends StatelessWidget {
  final double unit;
  const RevealDonePill({super.key, required this.unit});

  @override
  Widget build(BuildContext context) {
    final k = unit.clamp(0.9, 1.15);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 13 * k, vertical: 7 * k),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .95),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: const Color(0xFF34C759).withValues(alpha: .38)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF142850).withValues(alpha: .2),
            blurRadius: 18 * k,
            offset: Offset(0, 7 * k),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 14 * k,
            height: 14 * k,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFF34C759),
            ),
            child: Icon(Icons.check_rounded, size: 10.5 * k, color: Colors.white),
          ),
          SizedBox(width: 5 * k),
          Text(
            '三合一 · 合成完成',
            style: TextStyle(
              fontSize: 11 * k,
              height: 1.05,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF1B9A45),
            ),
          ),
        ],
      ),
    );
  }
}