import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// 锚定玻璃菜单项
class AnchoredMenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// 首项高亮（重新标定）
  final bool highlight;

  /// 危险操作（删除模板）
  final bool destructive;

  /// 当前选中项：行尾显示打勾（同 AuraPlayer 玻璃下拉）
  final bool checked;

  const AnchoredMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlight = false,
    this.destructive = false,
    this.checked = false,
  });
}

/// 以 [anchorContext] 对应的按钮为锚点弹出玻璃菜单（参考 AuraPlayer 的 GlassDropdownMenu）。
///
/// 规则：
/// - 水平右缘对齐按钮右缘，右侧保留 [trailingScreenInset] 安全边距；
/// - 垂直贴按钮下缘，下方空间不足时自动翻转到按钮上方；
/// - 宽 [menuWidth]、圆角 25、最大高 [maxHeight]，超出可滚动；
/// - 不压暗全屏，点外部 / 返回键关闭；
/// - 展开从顶部中心 scale 0.24 → 1（轻微回弹）+ 透明度 0 → 1。
Future<void> showAnchoredGlassMenu({
  required BuildContext anchorContext,
  required List<AnchoredMenuItem> items,
  double menuWidth = 200,
  double maxHeight = 440,
  double trailingScreenInset = 12,
}) async {
  if (items.isEmpty) return;

  final overlay = Overlay.of(anchorContext, rootOverlay: true);
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  final anchorBox = anchorContext.findRenderObject() as RenderBox?;
  if (overlayBox == null ||
      anchorBox == null ||
      !anchorBox.hasSize ||
      !overlayBox.hasSize) {
    return;
  }

  final anchorTopLeft =
      anchorBox.localToGlobal(Offset.zero, ancestor: overlayBox);
  final anchorRect = anchorTopLeft & anchorBox.size;
  final screen = overlayBox.size;

  // 菜单自然高度：每项 48 + 上下内边距 6*2 + 分隔余量
  final naturalHeight = items.length * 48.0 + 12.0;
  final menuHeight = math.min(maxHeight, naturalHeight);

  final safeBottom = MediaQuery.paddingOf(anchorContext).bottom;
  final spaceBelow = screen.height - anchorRect.bottom - safeBottom;
  final spaceAbove = anchorRect.top;
  final showAbove = spaceBelow < menuHeight + 8 && spaceAbove > menuHeight + 8;

  final right = math.max(
    trailingScreenInset,
    math.min(
      screen.width - anchorRect.right,
      screen.width - trailingScreenInset - menuWidth,
    ),
  );

  final route = _AnchoredMenuRoute<void>(
    builder: (routeContext, animation) {
      final menu = _AnchoredGlassMenu(
        width: menuWidth,
        maxHeight: maxHeight,
        items: items,
        onItemTap: (item) {
          Navigator.of(routeContext).pop();
          item.onTap();
        },
      );
      // 缩放/淡入只作用在菜单本体上：原点为菜单顶部中心（贴着三点按钮下缘），
      // 不能作用在整屏 Stack 上，否则会从屏幕正上方开始缩放。
      final fade = CurvedAnimation(
        parent: animation,
        curve: const Interval(0.0, 0.46, curve: Curves.easeOut),
        reverseCurve: Curves.easeIn,
      );
      final scale = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeIn,
      );
      final animatedMenu = FadeTransition(
        opacity: fade,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.24, end: 1.0).animate(scale),
          alignment: showAbove ? Alignment.bottomCenter : Alignment.topCenter,
          child: menu,
        ),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          if (showAbove)
            Positioned(
              right: right,
              bottom: screen.height - anchorRect.top,
              child: animatedMenu,
            )
          else
            Positioned(
              right: right,
              top: anchorRect.bottom,
              child: animatedMenu,
            ),
        ],
      );
    },
  );
  await Navigator.of(anchorContext, rootNavigator: true).push(route);
}

class _AnchoredMenuRoute<T> extends PopupRoute<T> {
  final Widget Function(BuildContext context, Animation<double> animation)
      builder;

  _AnchoredMenuRoute({required this.builder});

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => '关闭菜单';

  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return builder(context, animation);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

class _AnchoredGlassMenu extends StatelessWidget {
  final double width;
  final double maxHeight;
  final List<AnchoredMenuItem> items;
  final ValueChanged<AnchoredMenuItem> onItemTap;

  const _AnchoredGlassMenu({
    required this.width,
    required this.maxHeight,
    required this.items,
    required this.onItemTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('anchored-glass-menu'),
      width: width,
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(25),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .16),
            blurRadius: 28,
            spreadRadius: 0,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .80),
              borderRadius: BorderRadius.circular(25),
              border: Border.all(
                color: Colors.white.withValues(alpha: .72),
                width: 1.2,
              ),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          thickness: 1,
                          indent: 12,
                          endIndent: 12,
                          color: Colors.black.withValues(alpha: .05),
                        ),
                      _MenuRow(
                        item: items[i],
                        onTap: () => onItemTap(items[i]),
                      ),
                    ],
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

class _MenuRow extends StatelessWidget {
  final AnchoredMenuItem item;
  final VoidCallback onTap;

  const _MenuRow({required this.item, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = item.destructive
        ? const Color(0xFFFF3B30)
        : (item.checked ? AppColors.accent : const Color(0xFF1F2328));
    return Material(
      color: item.highlight
          ? AppColors.accent.withValues(alpha: .10)
          : Colors.transparent,
      child: InkWell(
        key: Key('anchored_menu_item_${item.label}'),
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                Icon(item.icon,
                    size: 22,
                    color: item.destructive
                        ? const Color(0xFFFF3B30)
                        : AppColors.accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight:
                          item.highlight ? FontWeight.w700 : FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
                if (item.checked)
                  const Icon(
                    Icons.check_rounded,
                    key: Key('anchored_menu_check'),
                    size: 20,
                    color: AppColors.accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}