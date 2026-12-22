import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 全局二级页统一顶栏（竖屏状态）：
///   · 栏高 45（不含状态栏；原 Material 默认 56），返回钮/标题在 45 内垂直居中
///   · 标题水平居中（整栏宽度），左侧返回钮贴左
///   · 返回钮：Ø40 玻璃圆钮（左 12、白边 1.5、轻阴影、chevron_left 22）
///   · 背景：沿用「创作」主界面顶部同款渐变模糊（单层 σ18 + ShaderMask 上实下虚 + 底色渐变），
///     视觉范围铺满「状态栏 + 45 栏」，见 [GlassTopFade]。
///
/// 两种用法：
///   1. `Scaffold(appBar: GlassTopBar(title: ..., onBack: ...))`（实现 PreferredSizeWidget）
///   2. 直接嵌在 Column 顶部（自带 SafeArea，如设置二级页）
class GlassTopBar extends StatelessWidget implements PreferredSizeWidget {
  const GlassTopBar({
    super.key,
    required this.title,
    this.onBack,
    this.titleSize = 24,
    this.actions = const <Widget>[],
  });

  final String title;
  final VoidCallback? onBack;
  final double titleSize;

  /// 右侧附加控件（如模板库外屏的「＋」、背景库的计数），靠右 12 居中
  final List<Widget> actions;

  /// 顶栏高度（不含状态栏）
  static const double barHeight = 45;

  @override
  Size get preferredSize => const Size.fromHeight(barHeight);

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final visualH = topInset + barHeight;
    return Stack(
      children: [
        // 渐变模糊背景：视觉范围 = 状态栏 + 45 栏（不影响布局、不拦点击）
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: visualH,
          child: const GlassTopFade(),
        ),
        SafeArea(
          bottom: false,
          child: SizedBox(
            width: double.infinity,
            height: barHeight,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (onBack != null)
                  Positioned(
                    left: 12,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: onBack,
                        child: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.fill,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: .85),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: .06),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Icon(Icons.chevron_left,
                              size: 22, color: AppColors.text),
                        ),
                      ),
                    ),
                  ),
                // 居中标题：左右各让出 60，避免与返回钮/右侧控件重叠
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 60),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: titleSize,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                ),
                if (actions.isNotEmpty)
                  Positioned(
                    right: 12,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: actions,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 顶栏渐变模糊背景（纯视觉，IgnorePointer 不拦点击）：
/// 与「创作」主界面顶部（home_screen）完全同款，只是高度压到「状态栏 + 45 栏」：
///   ① ShaderMask(dstIn) 上实下虚蒙版：黑 → 黑(70%) → 55%黑(88%) → 透明(100%)
///   ② BackdropFilter σ = 18 高斯模糊
///   ③ 底色渐变：AppColors.bg α .98 → .92(62%) → .55(84%) → 0(100%)
class GlassTopFade extends StatelessWidget {
  const GlassTopFade({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black,
              Colors.black,
              Color(0x8C000000),
              Color(0x00000000),
            ],
            stops: [0.0, 0.70, 0.88, 1.0],
          ).createShader(rect),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    AppColors.bg.withValues(alpha: .98),
                    AppColors.bg.withValues(alpha: .92),
                    AppColors.bg.withValues(alpha: .55),
                    AppColors.bg.withValues(alpha: 0),
                  ],
                  stops: const [0.0, 0.62, 0.84, 1.0],
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}