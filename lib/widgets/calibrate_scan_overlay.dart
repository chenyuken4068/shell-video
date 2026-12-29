import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'calibrate_view.dart' show CalibrateRect;

/// 导入与标定 · 屏幕定位对焦动效阶段
enum CalibrateScanPhase {
  /// 不显示动效（手动标定 / 动效结束）
  idle,

  /// 等待后台识别：全画布小六边形蜂窝力场（橙色呼吸）+ 红色四边外框
  scanning,

  /// 后台识别已返回：立刻接上 3.0s 动效 ——
  /// 1.5s 力场由内向外逐格变黄铺满画布 → 0.5s 已鎖定 → 1.0s 力场变绿淡出 + 红框内缩变绿
  locking,
}

/// 叠加在 [CalibrateView] 之上的蜂窝力场扫描 / 锁定动效层（IgnorePointer 包裹）。
/// 坐标与 [CalibrateView] 完全一致：按图片宽高比居中适配，图像像素坐标 × scale。
class CalibrateScanOverlay extends StatefulWidget {
  final double imageWidth;
  final double imageHeight;

  /// 目标屏幕矩形（图片像素坐标）：等待阶段是默认占位，锁定阶段是后台识别结果
  final CalibrateRect rect;

  /// 圆角半径（图片像素）
  final double cornerR;
  final CalibrateScanPhase phase;

  /// 识别返回后的锁定动效总时长（ms）：固定 3000ms（扩散 1500 + 已鎖定 500 + 变绿 1000）
  final int lockDurationMs;

  /// 锁定动效播完（画面已与标定视图的真实绿色框完全一致）时回调，
  /// 外层收到后自动切回 idle 移除动效层，无需用户点击屏幕
  final VoidCallback? onFinished;

  const CalibrateScanOverlay({
    super.key,
    required this.imageWidth,
    required this.imageHeight,
    required this.rect,
    required this.cornerR,
    required this.phase,
    this.lockDurationMs = 3000,
    this.onFinished,
  });

  @override
  State<CalibrateScanOverlay> createState() => _CalibrateScanOverlayState();
}

class _HexTile {
  final Path path;
  final double normDist;
  const _HexTile(this.path, this.normDist);
}

class _HexField {
  final List<_HexTile> tiles;
  final Path all;
  const _HexField(this.tiles, this.all);
}

class _CalibrateScanOverlayState extends State<CalibrateScanOverlay>
    with TickerProviderStateMixin {
  // 二号机 / 力场配色
  static const _red = Color(0xFFFF3B30);
  static const _amber = Color(0xFFFFD23F);

  /// 进入扫描后的 520ms 入场（力场淡入 + 红框出现），之后等待阶段只做呼吸
  late final AnimationController _enter;

  /// 力场 / 红框律动呼吸循环 900ms
  late final AnimationController _pulse;

  /// 识别返回后的 3.0s 动效（扩散 1.5s → 已鎖定 0.5s → 锁定变绿 1s）
  late final AnimationController _lock;

  /// 锁定后子阶段固定按 3000ms 计时（子段时间轴与 lockDurationMs 无关）
  static const double _lockTimelineMs = 3000;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 520));
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900));
    _lock = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3000))
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed &&
            widget.phase == CalibrateScanPhase.locking) {
          // 最终帧已与 CalibrateView 的真实绿框完全一致，通知外层自动衔接
          Future.microtask(() {
            if (mounted && widget.phase == CalibrateScanPhase.locking) {
              widget.onFinished?.call();
            }
          });
        }
      });
    _applyPhase();
  }

  @override
  void didUpdateWidget(covariant CalibrateScanOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _applyPhase();
  }

  void _applyPhase() {
    switch (widget.phase) {
      case CalibrateScanPhase.idle:
        _enter.stop();
        _pulse.stop();
        _lock.stop();
        _lock.value = 0;
        break;
      case CalibrateScanPhase.scanning:
        _lock.stop();
        _lock.value = 0;
        _enter.forward(from: 0);
        _pulse.repeat();
        break;
      case CalibrateScanPhase.locking:
        _enter.value = 1;
        // 识别返回后的扩散/已鎖定阶段红框继续律动，直到 2.0s 开始内缩变绿才停
        _pulse.repeat();
        _lock.duration = Duration(
            milliseconds: math.max(3000, widget.lockDurationMs));
        _lock.forward(from: 0);
        break;
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _pulse.dispose();
    _lock.dispose();
    super.dispose();
  }

  static double _seg(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);
  static double _clamp01(double x) => x.clamp(0.0, 1.0);
  static double _smooth(double x) {
    x = _clamp01(x);
    return x * x * (3 - 2 * x);
  }

  static double _easeOutCubic(double x) {
    x = _clamp01(x);
    final inv = 1 - x;
    return 1 - inv * inv * inv;
  }

  /// 铺满整个画布（canvasRect，含四角边缘）的小六边形蜂窝：
  /// 按实际显示尺寸等比例生成，任何画布比例都不拉伸；每行按左右边界求列范围，
  /// 只要六边形碰到画布就绘制，边缘允许只显示半个由画布裁切。
  static _HexField _buildHexField(Rect canvasRect) {
    final unit = canvasRect.width / 220.0;
    final r = 7.6 * unit;
    final cr = 6.0 * unit;
    final dx = r * math.sqrt(3);
    final dy = 1.5 * r;
    final center = canvasRect.center;
    final halfW = canvasRect.width / 2;
    final halfH = canvasRect.height / 2;
    final rows = ((halfH + cr) / dy).ceil() + 1;
    final maxD = math.sqrt(halfW * halfW + halfH * halfH);
    final tiles = <_HexTile>[];
    final all = Path();
    for (var rr = -rows; rr <= rows; rr++) {
      final cy = center.dy + rr * dy;
      if (cy < canvasRect.top - cr || cy > canvasRect.bottom + cr) continue;
      final shift = rr / 2.0;
      final qMin = ((-halfW - cr) / dx - shift).floor();
      final qMax = ((halfW + cr) / dx - shift).ceil();
      for (var q = qMin; q <= qMax; q++) {
        final cx = center.dx + (q + shift) * dx;
        if (cx < canvasRect.left - cr || cx > canvasRect.right + cr) {
          continue;
        }
        final p = _hexPath(cx, cy, cr);
        all.addPath(p, Offset.zero);
        final d = math.sqrt(
            (cx - center.dx) * (cx - center.dx) +
                (cy - center.dy) * (cy - center.dy));
        tiles.add(_HexTile(p, (d / maxD).clamp(0.0, 1.0)));
      }
    }
    return _HexField(tiles, all);
  }

  static Path _hexPath(double cx, double cy, double r) {
    final p = Path();
    for (var i = 0; i < 6; i++) {
      final a = math.pi / 180 * (60 * i - 90);
      final x = cx + r * math.cos(a);
      final y = cy + r * math.sin(a);
      if (i == 0) {
        p.moveTo(x, y);
      } else {
        p.lineTo(x, y);
      }
    }
    p.close();
    return p;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.phase == CalibrateScanPhase.idle) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(builder: (context, cons) {
      final maxW = cons.maxWidth;
      final maxH = cons.maxHeight;
      final aspect = widget.imageWidth / widget.imageHeight;
      var dw = maxW;
      var dh = dw / aspect;
      if (dh > maxH) {
        dh = maxH;
        dw = dh * aspect;
      }
      final dx = (maxW - dw) / 2;
      final dy = (maxH - dh) / 2;
      final scale = dw / widget.imageWidth;
      final imgRect = Rect.fromLTWH(dx, dy, dw, dh);
      final target = Rect.fromLTWH(
        dx + widget.rect.x * scale,
        dy + widget.rect.y * scale,
        widget.rect.w * scale,
        widget.rect.h * scale,
      );
      final radius = widget.cornerR * scale;
      // UI 小尺寸参考（相对图片显示宽度）
      final u = (dw / 260).clamp(0.85, 1.35);
      // 力场铺满整个画布（预览卡全部区域），不只覆盖模板图片；边缘六边形能画半个就画半个
      final canvasRect = Rect.fromLTWH(0, 0, maxW, maxH);
      final field = _buildHexField(canvasRect);

      return AnimatedBuilder(
        animation: Listenable.merge([_enter, _pulse, _lock]),
        builder: (context, _) {
          final phase = widget.phase;
          final enter = _enter.value;
          final pulseP = _pulse.value;
          final lockP = _lock.value;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _ScanPainter(
                    imgRect: imgRect,
                    canvasRect: canvasRect,
                    target: target,
                    radius: radius,
                    phase: phase,
                    enter: enter,
                    pulseP: pulseP,
                    lockP: lockP,
                    field: field,
                    lockDurationMs: widget.lockDurationMs,
                  ),
                ),
              ),
              _buildAtTag(phase, enter, lockP, imgRect, u),
              if (phase == CalibrateScanPhase.locking) ...[
                _buildLockWord(lockP, imgRect),
              ],
            ],
          );
        },
      );
    });
  }

  // ── 力场左上角小标签 AT FIELD / LOCK ON ─────────────────────

  Widget _buildAtTag(CalibrateScanPhase phase, double enter, double lockP,
      Rect imgRect, double u) {
    double op;
    String text;
    if (phase == CalibrateScanPhase.scanning) {
      op = _easeOutCubic(_seg(enter, 120 / 520, 560 / 520)) * 0.90;
      text = 'AT FIELD';
    } else {
      final t = lockP * _lockTimelineMs;
      if (t < 1500) {
        final pa = _seg(t, 0, 1500);
        text = 'AT FIELD · SPREAD';
        op = 0.90 * (1 - _smooth(_seg(pa, 0.84, 1)));
      } else if (t < 2000) {
        final pb = _seg(t, 1500, 2000);
        text = 'LOCK ON';
        op = _smooth(_seg(pb, 0, 0.12)) *
            (1 - _smooth(_seg(pb, 0.72, 1)));
      } else {
        op = 0;
        text = 'LOCK ON';
      }
    }
    if (op <= 0.001) return const SizedBox.shrink();
    final ux = imgRect.width / 220;
    final uy = imgRect.height / 400;
    return Positioned(
      left: imgRect.left + 18 * ux,
      top: imgRect.top + 16 * uy,
      child: IgnorePointer(
        child: Opacity(
          opacity: op.clamp(0.0, 1.0),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 5 * u, vertical: 3 * u),
            decoration: BoxDecoration(
              color: const Color(0x9E160A00),
              borderRadius: BorderRadius.circular(4 * u),
              border: Border.all(
                  color: const Color(0xFFFF9630).withValues(alpha: .55)),
            ),
            child: Text(
              text,
              style: TextStyle(
                fontSize: 7.5 * u,
                height: 1.0,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2 * u,
                color: const Color(0xFFFFC069),
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── 锁定瞬间盖在力场中央的繁体「已鎖定」印记 ──────────────────

  Widget _buildLockWord(double lockP, Rect imgRect) {
    final t = lockP * _lockTimelineMs;
    if (t < 1500) return const SizedBox.shrink();
    final pb = _seg(t, 1500, 2000);
    final pc = _seg(t, 2000, 3000);
    final inT = _easeOutCubic(_seg(pb, 0, 0.18));
    final outT = 1 - _easeOutCubic(_seg(pc, 0, 0.20));
    final op = (inT * outT).clamp(0.0, 1.0);
    if (op <= 0.001) return const SizedBox.shrink();
    final sc = 1.42 - 0.42 * _easeOutCubic(_seg(pb, 0, 0.24));
    final pulse = 1 + 0.55 * math.sin(_seg(pb, 0, 0.35) * math.pi);
    final baseColor = Color.lerp(
        const Color(0xFFFFF2C2), Colors.white, _clamp01(pulse - 1))!;
    final fs = (imgRect.width * 0.132).clamp(18.0, 64.0);
    final barH = fs * 1.18;
    return Positioned(
      left: imgRect.left,
      width: imgRect.width,
      top: imgRect.center.dy - fs * 0.66,
      child: IgnorePointer(
        child: Center(
          child: Opacity(
            opacity: op,
            child: Transform.scale(
              scale: sc,
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal: fs * 0.34, vertical: fs * 0.22),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Color(0x002E0800),
                      Color(0xCC2E0800),
                      Color(0xDD1C0400),
                      Color(0xCC2E0800),
                      Color(0x002E0800),
                    ],
                    stops: [0.0, 0.14, 0.5, 0.86, 1.0],
                  ),
                  border: Border(
                    top: BorderSide(
                        color: _amber.withValues(alpha: .70), width: 1),
                    bottom: BorderSide(
                        color: _amber.withValues(alpha: .70), width: 1),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 3, height: barH, color: _red),
                    SizedBox(width: fs * 0.20),
                    Text(
                      '已鎖定',
                      style: TextStyle(
                        fontSize: fs,
                        height: 1.0,
                        fontWeight: FontWeight.w900,
                        letterSpacing: fs * 0.20,
                        color: baseColor,
                        shadows: [
                          Shadow(
                              color: _amber.withValues(alpha: .95),
                              blurRadius: fs * 0.30),
                          Shadow(
                              color: const Color(0xFFFF7A18)
                                  .withValues(alpha: .90),
                              blurRadius: fs * 0.62),
                          Shadow(
                              color: _red.withValues(alpha: .65),
                              blurRadius: fs * 1.05),
                        ],
                      ),
                    ),
                    SizedBox(width: fs * 0.04),
                    Container(width: 3, height: barH, color: _red),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 状态胶囊：独立摆在整个画布下方（不遮挡力场与红/绿框）。
/// 阶段：等待定位 → 力场展开 · 正在贴合屏幕 → 已鎖定 · 正在校验 → 识别成功 · 屏幕已定位
class CalibrateStatusPill extends StatefulWidget {
  final CalibrateScanPhase phase;
  final int lockDurationMs;
  final double unit;

  const CalibrateStatusPill({
    super.key,
    required this.phase,
    this.lockDurationMs = 3000,
    this.unit = 1.0,
  });

  @override
  State<CalibrateStatusPill> createState() => _CalibrateStatusPillState();
}

class _CalibrateStatusPillState extends State<CalibrateStatusPill>
    with TickerProviderStateMixin {
  static const _red = Color(0xFFFF3B30);
  static const _green = Color(0xFF34C759);
  static const _greenDeep = Color(0xFF1B9A45);
  static const double _lockTimelineMs = 3000;

  late final AnimationController _enter;
  late final AnimationController _dots;
  late final AnimationController _lock;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 520));
    _dots = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 840));
    _lock = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 3000));
    _applyPhase();
  }

  @override
  void didUpdateWidget(covariant CalibrateStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _applyPhase();
  }

  void _applyPhase() {
    switch (widget.phase) {
      case CalibrateScanPhase.idle:
        _enter.stop();
        _dots.stop();
        _lock.stop();
        _lock.value = 0;
        break;
      case CalibrateScanPhase.scanning:
        _lock.stop();
        _lock.value = 0;
        _enter.forward(from: 0);
        _dots.repeat();
        break;
      case CalibrateScanPhase.locking:
        _enter.value = 1;
        _dots.repeat();
        _lock.duration =
            Duration(milliseconds: math.max(3000, widget.lockDurationMs));
        _lock.forward(from: 0);
        break;
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _dots.dispose();
    _lock.dispose();
    super.dispose();
  }

  static double _seg(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);
  static double _clamp01(double x) => x.clamp(0.0, 1.0);
  static double _easeOutCubic(double x) {
    x = _clamp01(x);
    final inv = 1 - x;
    return 1 - inv * inv * inv;
  }

  static double _easeOutBack(double x) {
    x = _clamp01(x);
    const c1 = 1.70158, c3 = c1 + 1;
    final y = x - 1;
    return 1 + c3 * y * y * y + c1 * y * y;
  }

  Widget _pillShell({
    required Widget child,
    required Color border,
    required double u,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 12 * u, vertical: 7 * u),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: .14),
            blurRadius: 18 * u,
            offset: Offset(0, 7 * u),
          ),
        ],
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.phase == CalibrateScanPhase.idle) {
      return const SizedBox.shrink();
    }
    final u = widget.unit.clamp(0.85, 1.35).toDouble();
    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _dots, _lock]),
      builder: (context, _) {
        final phase = widget.phase;
        final enter = _enter.value;
        final scanP = _dots.value;
        final lockP = _lock.value;
        String text;
        Color border;
        Color fg;
        bool ok = false;
        double op;
        double sc;
        double ty = 0;

        if (phase == CalibrateScanPhase.scanning) {
          op = _clamp01(_seg(enter, 0.5, 0.9));
          sc = 0.9 + 0.1 * _easeOutCubic(_seg(enter, 0.5, 0.86));
          ty = (1 - _easeOutCubic(_seg(enter, 0.5, 0.86))) * 10 * u;
          text = '识别中 · 正在定位屏幕';
          border = _red.withValues(alpha: .30);
          fg = const Color(0xFFB3261E);
        } else {
          final t = lockP * _lockTimelineMs;
          if (t < 1500) {
            op = 1;
            sc = 1;
            text = '力场展开 · 正在贴合屏幕';
            border = _red.withValues(alpha: .30);
            fg = const Color(0xFFB3261E);
          } else if (t < 2000) {
            op = 1;
            sc = 1;
            text = '已鎖定 · 正在校验';
            border = _red.withValues(alpha: .30);
            fg = const Color(0xFFB3261E);
          } else {
            final pc = _seg(t, 2000, 3000);
            op = _clamp01(_seg(pc, 0, 0.04)) *
                (1 - _clamp01(_seg(pc, 0.86, 0.98)));
            sc = 0.86 + 0.14 * _easeOutBack(_seg(pc, 0, 0.42));
            text = '识别成功 · 屏幕已定位';
            border = _green.withValues(alpha: .42);
            fg = _greenDeep;
            ok = true;
          }
        }
        if (op <= 0.001) return const SizedBox.shrink();

        return Opacity(
          opacity: op.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, ty),
            child: Transform.scale(
              scale: sc,
              child: _pillShell(
                u: u,
                border: border,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (ok)
                      Container(
                        width: 15 * u,
                        height: 15 * u,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: _green,
                        ),
                        child: Icon(Icons.check_rounded,
                            size: 11 * u, color: Colors.white),
                      )
                    else
                      Icon(Icons.center_focus_strong,
                          size: 13 * u, color: _red),
                    SizedBox(width: 5 * u),
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 10.5 * u,
                        height: 1.1,
                        fontWeight: ok ? FontWeight.w800 : FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    if (!ok) ...[
                      SizedBox(width: 5 * u),
                      _ScanDots(progress: scanP, size: 3.2 * u, color: _red),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScanDots extends StatelessWidget {
  final double progress;
  final double size;
  final Color color;
  const _ScanDots(
      {required this.progress, required this.size, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        final phase = (progress * 2 - i * 0.18) * math.pi * 2;
        final a = 0.32 + 0.68 * ((math.sin(phase) + 1) / 2);
        return Padding(
          padding: EdgeInsets.only(left: i == 0 ? 0 : size * 0.9),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: a),
            ),
          ),
        );
      }),
    );
  }
}

/// 全画布小六边形蜂窝力场：等待(橙呼吸) → 逐格由内向外变黄 1.5s → 已鎖定 0.5s → 变绿淡出 1s；
/// 同时红色四边外框在最上层，整框变绿阶段向屏幕孔内缩并变绿。无扫描条、无同心环、无脉冲、无整片缩放。
class _ScanPainter extends CustomPainter {
  final Rect imgRect;
  final Rect canvasRect;
  final Rect target;
  final double radius;
  final CalibrateScanPhase phase;
  final double enter;
  final double pulseP;
  final double lockP;
  final _HexField field;
  final int lockDurationMs;

  _ScanPainter({
    required this.imgRect,
    required this.canvasRect,
    required this.target,
    required this.radius,
    required this.phase,
    required this.enter,
    required this.pulseP,
    required this.lockP,
    required this.field,
    required this.lockDurationMs,
  });

  // 二号机 / 力场色板（与 HTML 最终版一致）
  static const _red = Color(0xFFFF3B30);
  static const _orange = Color(0xFFFF8A1F);
  static const _yellow = Color(0xFFFFD84A);
  static const _fieldGreen = Color(0xFF34DC6E);

  // 与 CalibrateView._RectPainter 的实心绿完全一致，保证动效收尾无缝衔接真实绿框
  static const _greenFinal = Color(0xFF00DC5A);

  static const double _lockTimelineMs = 3000;

  double _seg(double t, double a, double b) =>
      ((t - a) / (b - a)).clamp(0.0, 1.0);
  double _clamp01(double x) => x.clamp(0.0, 1.0);
  double _smooth(double x) {
    x = _clamp01(x);
    return x * x * (3 - 2 * x);
  }

  double _easeOutCubic(double x) {
    x = _clamp01(x);
    final inv = 1 - x;
    return 1 - inv * inv * inv;
  }

  double _easeInOutCubic(double x) {
    x = _clamp01(x);
    return x < .5 ? 4 * x * x * x : 1 - math.pow(-2 * x + 2, 3) / 2;
  }

  Color _mix(Color a, Color b, double p) =>
      Color.lerp(a, b, _clamp01(p))!;

  // ── 1) 全画布小六边形蜂窝力场 ────────────────────────────────
  void _paintField(Canvas canvas) {
    final unit = canvasRect.width / 220.0;
    final fill = Paint()..style = PaintingStyle.fill;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.miter;

    // 力场铺满整个画布（含四角与边缘，能画半个就画半个），不裁剪到模板图片区域
    canvas.save();
    canvas.clipRect(canvasRect);

    if (phase == CalibrateScanPhase.scanning) {
      final inP = _easeOutCubic(_seg(enter, 120 / 520, 560 / 520));
      final breath = 0.88 + 0.08 * math.sin(pulseP * math.pi * 2);
      final op = (inP * breath).clamp(0.0, 1.0);
      if (op > 0.002) {
        final hi = _mix(_orange, Colors.white, 0.28);
        // 柔光
        canvas.drawPath(
          field.all,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2 * unit
            ..color = _orange.withValues(alpha: .28 * op)
            ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, 3.2 * unit),
        );
        fill.color = _orange.withValues(alpha: .22 * op);
        stroke
          ..color = hi.withValues(alpha: .78 * op)
          ..strokeWidth = 0.9 * unit;
        canvas.drawPath(field.all, fill);
        canvas.drawPath(field.all, stroke);
      }
      canvas.restore();
      return;
    }

    final t = lockP * _lockTimelineMs;

    if (t < 1500) {
      // 阶段 A（1.5s）：由画布中心向外逐格变黄铺满整个画布
      final pa = _seg(t, 0, 1500);
      const atOp = 0.90;
      final atFlash = 0.18 *
          _easeOutCubic(_seg(pa, 0, 0.12)) *
          (1 - _smooth(_seg(pa, 0.14, 0.45)));
      for (final tile in field.tiles) {
        final delay = tile.normDist * 0.68; // 中心最先亮，四周/四角约 0.68*1.5s
        final lp = _easeOutCubic(_seg(pa, delay, delay + 0.28));
        final hit = math.sin(_seg(pa, delay, delay + 0.30) * math.pi);
        var col = _mix(_orange, _yellow, lp);
        if (atFlash > 0.01) {
          col = _mix(col, Colors.white, (atFlash * 0.38).clamp(0.0, 0.5));
        }
        final hi = _mix(col, Colors.white, 0.28);
        final fa = ((0.20 + 0.34 * lp + 0.26 * hit) * atOp)
            .clamp(0.0, 1.0);
        final sa = ((0.72 + 0.26 * lp) * atOp).clamp(0.0, 1.0);
        final sw = (0.9 + 0.7 * hit) * unit;
        fill.color = col.withValues(alpha: fa);
        stroke
          ..color = hi.withValues(alpha: sa)
          ..strokeWidth = sw;
        canvas.drawPath(tile.path, fill);
        canvas.drawPath(tile.path, stroke);
      }
      canvas.restore();
      return;
    }

    // 阶段 B / C：整片同色（已鎖定黄 → 变绿淡出）
    Color col;
    double op;
    if (t < 2000) {
      final pb = _seg(t, 1500, 2000);
      final hit = _easeOutCubic(_seg(pb, 0, 0.18));
      final flash = hit * (1 - _smooth(_seg(pb, 0.18, 0.72)));
      col = _mix(_yellow, Colors.white, (flash * 0.38).clamp(0.0, 0.5));
      op = 0.90;
    } else {
      final pc = _seg(t, 2000, 3000);
      col = _mix(_yellow, _fieldGreen, _easeInOutCubic(_seg(pc, 0, 0.80)));
      op = 0.90 * (1 - _smooth(_seg(pc, 0.34, 0.92)));
    }
    if (op <= 0.002) {
      canvas.restore();
      return;
    }
    final hi = _mix(col, Colors.white, 0.28);
    // 柔光
    canvas.drawPath(
      field.all,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4 * unit
        ..color = col.withValues(alpha: .24 * op)
        ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, 3.4 * unit),
    );
    fill.color = col.withValues(alpha: .54 * op);
    stroke
      ..color = hi.withValues(alpha: .98 * op)
      ..strokeWidth = 0.95 * unit;
    canvas.drawPath(field.all, fill);
    canvas.drawPath(field.all, stroke);
    canvas.restore();
  }

  // ── 2) 锁定角标：围绕画布中心 150×150 区域的四角 L 形括号 ────────
  void _paintBrackets(Canvas canvas) {
    if (phase != CalibrateScanPhase.locking) return;
    final t = lockP * _lockTimelineMs;
    double op;
    double scale;
    if (t < 1500) return;
    if (t < 2000) {
      final pb = _seg(t, 1500, 2000);
      op = _smooth(_seg(pb, 0, 0.18)) * 0.95;
      scale = 1.22 - 0.22 * _easeOutCubic(_seg(pb, 0, 0.28));
    } else {
      final pc = _seg(t, 2000, 3000);
      op = 0.95 * (1 - _smooth(_seg(pc, 0, 0.30)));
      scale = 0.86 - 0.06 * _easeInOutCubic(_seg(pc, 0, 0.40));
    }
    if (op <= 0.002) return;
    final unit = imgRect.width / 220.0;
    final c = imgRect.center;
    final half = 75 * unit;
    final l = 20 * unit;
    final p = Path();
    final corners = [
      [c.dx - half, c.dy - half, 1.0, 1.0],
      [c.dx + half, c.dy - half, -1.0, 1.0],
      [c.dx - half, c.dy + half, 1.0, -1.0],
      [c.dx + half, c.dy + half, -1.0, -1.0],
    ];
    for (final c0 in corners) {
      final x = c0[0], y = c0[1], sx = c0[2], sy = c0[3];
      p
        ..moveTo(x + (sx > 0 ? l : -l), y)
        ..lineTo(x, y)
        ..lineTo(x, y + (sy > 0 ? l : -l));
    }
    final hi = _mix(_yellow, Colors.white, 0.28);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(scale);
    canvas.translate(-c.dx, -c.dy);
    // 柔光
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0 * unit
        ..strokeCap = StrokeCap.round
        ..color = _yellow.withValues(alpha: .35 * op)
        ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, 3.0 * unit),
    );
    canvas.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0 * unit
        ..strokeCap = StrokeCap.round
        ..color = hi.withValues(alpha: op),
    );
    canvas.restore();
  }

  // ── 3) 红色四边外框（环绕画布 → 整框变绿阶段向屏幕孔内缩变绿）──
  void _paintFrame(Canvas canvas) {
    final ux = imgRect.width / 220;
    final targetRRect =
        RRect.fromRectAndRadius(target, Radius.circular(math.max(0, radius)));

    // 外框沿整个画布卡片四周贴合：上下左右四条边都贴画布边（不再按模板图片 imgRect 内缩留白）
    final outerRect = canvasRect.deflate(1.5);
    final outerRadius = Radius.circular(22.5);
    final outer = RRect.fromRectAndRadius(outerRect, outerRadius);

    final t = lockP * _lockTimelineMs;
    final beforeLock = phase == CalibrateScanPhase.scanning || t < 2000;
    if (beforeLock) {
      final appear = phase == CalibrateScanPhase.scanning
          ? _easeOutCubic(_seg(enter, 80 / 520, 420 / 520))
          : 1.0;
      if (appear <= 0.001) return;
      // 律动：红框从贴边状态缓慢向内缩一点再撑回（幅度约 2.2%，始终贴着画布边呼吸），
      // 等待识别和 1.5s 扩散 / 已鎖定期间持续，像随时要锁定
      final wave = 0.5 - 0.5 * math.cos(pulseP * math.pi * 2);
      final breath = 1 - 0.022 * wave;
      final scaled = Rect.fromCenter(
        center: outer.center,
        width: outer.width * breath,
        height: outer.height * breath,
      );
      final rr = RRect.fromRectAndRadius(
          scaled, Radius.circular(outerRadius.x * breath));

      // 淡红填充
      canvas.drawRRect(
          rr, Paint()..color = _red.withValues(alpha: 0.025 * appear));
      // 红色柔光：随律动一起呼吸增强
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6 * ux
          ..color = _red.withValues(alpha: (.34 + .12 * wave) * appear)
          ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, 5 * ux),
      );
      // 红色四边主线（在最上层，压在六边形之上）
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4 * ux
          ..color = _red.withValues(alpha: appear),
      );
      return;
    }

    // ── 阶段 C（1.0s）──
    // 红色四边从画布四周向屏幕孔内缩（0~0.76），整段由红 #FF3B30 → 绿 #00DC5A
    final pc = _seg(t, 2000, 3000);
    final shrink = _easeInOutCubic(_seg(pc, 0, 0.76));
    final mix = _easeInOutCubic(_seg(pc, 0.06, 1.0));
    final color = Color.lerp(_red, _greenFinal, mix)!;
    final settle = _easeInOutCubic(_seg(pc, 0.72, 0.95));
    final moving = RRect.lerp(outer, targetRRect, shrink)!;

    // 外框内淡色填充
    canvas.drawRRect(moving, Paint()..color = color.withValues(alpha: 0.065));
    // 柔光：变绿后逐渐收掉，交棒给 1px 实心绿框
    final glowA = (0.55 * (1 - settle)).clamp(0.0, 1.0);
    if (glowA > 0.01) {
      canvas.drawRRect(
        moving,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6 * ux
          ..color = color.withValues(alpha: glowA)
          ..maskFilter = ui.MaskFilter.blur(BlurStyle.normal, 5 * ux),
      );
    }
    // 四边主线（收尾收到 1px，与 CalibrateView 的 1px 绿框一致）
    final strokeW = 2.6 * ux + (1.0 - 2.6 * ux) * settle;
    canvas.drawRRect(
      moving,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW
        ..color = color,
    );

    // 最终落定：框外 28% 压暗 + 屏幕孔实心绿，与 CalibrateView 完全一致
    final fillT = _easeInOutCubic(_seg(pc, 0.80, 1.0));
    if (fillT > 0.001) {
      final outside = Path()
        ..addRect(imgRect)
        ..addRRect(targetRRect)
        ..fillType = PathFillType.evenOdd;
      canvas.drawPath(
        outside,
        Paint()..color = Colors.black.withValues(alpha: 0.28 * fillT),
      );
      canvas.drawRRect(
        targetRRect,
        Paint()..color = _greenFinal.withValues(alpha: fillT),
      );
      canvas.drawRRect(
        targetRRect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = _greenFinal.withValues(alpha: fillT),
      );
    }

    // 删掉屏幕孔上放大后消失的绿色扩散脉冲：只保留“红框内缩 → 变绿锁死屏幕孔”
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (imgRect.isEmpty || target.isEmpty) return;

    // 1) 全画布小六边形蜂窝力场
    _paintField(canvas);
    // 2) 锁定 L 形括号（压在力场之上）
    _paintBrackets(canvas);
    // 3) 红 / 绿四边外框（最上层，始终在六边形上面）
    _paintFrame(canvas);
  }

  @override
  bool shouldRepaint(covariant _ScanPainter old) =>
      old.imgRect != imgRect ||
      old.canvasRect != canvasRect ||
      old.target != target ||
      old.radius != radius ||
      old.phase != phase ||
      old.enter != enter ||
      old.pulseP != pulseP ||
      old.lockP != lockP ||
      old.field != field ||
      old.lockDurationMs != lockDurationMs;
}