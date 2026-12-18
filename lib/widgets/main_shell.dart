import '../theme/app_theme.dart';

import 'package:flutter/material.dart';

import 'sdf_glass_nav.dart';
import 'package:flutter_liquid_glass_kit/flutter_liquid_glass_kit.dart';

import '../screens/home_screen.dart';
import '../screens/library_screen.dart';
import '../screens/me_screen.dart';

/// 全局当前 Tab（合成完成"打开图库"等跨页跳转用）
final ValueNotifier<int> gTab = ValueNotifier<int>(0);

/// 主框架：创作 / 图库 / 我的 三 Tab + 液态玻璃悬浮底栏（flutter_liquid_glass_kit）
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

/// 底栏玻璃效果（设置页可切换，即时生效）：matte = 柔光玻璃 / liquid = 液态玻璃
final ValueNotifier<String> gNavGlass = ValueNotifier<String>('matte');
/// 画面合成方式：cover = 等比裁切 / stretch = 拉伸贴合
final ValueNotifier<String> gContentFit = ValueNotifier<String>('cover');

/// 液态玻璃通透度（越小越透，0.02 ~ 0.30），设置页可调，即时生效
final ValueNotifier<double> gNavGlassOpacity = ValueNotifier<double>(0.11);

/// 模板库分组顺序（空 = 内置默认顺序）
final ValueNotifier<List<String>> gTplGroups =
    ValueNotifier<List<String>>(const []);

/// 模板库被隐藏的分组
final ValueNotifier<List<String>> gTplHidden =
    ValueNotifier<List<String>>(const []);

/// 主题模式：浅色 / 深色 / 跟随系统（设置页可切换，即时生效）
final ValueNotifier<ThemeMode> gThemeMode = ValueNotifier<ThemeMode>(ThemeMode.light);

class _MainShellState extends State<MainShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    gTab.addListener(_onGlobalTab);
  }

  @override
  void dispose() {
    gTab.removeListener(_onGlobalTab);
    super.dispose();
  }

  void _onGlobalTab() {
    if (mounted && gTab.value != _tab) {
      setState(() => _tab = gTab.value);
    }
  }

  void _switchTo(int i) {
    gTab.value = i;
    if (mounted) setState(() => _tab = i);
  }

    @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge(
            <Listenable>[gNavGlass, gNavGlassOpacity, gThemeMode]),
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          // 页面内容（IndexedStack 保留各页状态）
          IndexedStack(
            index: _tab,
            // 按主题模式带 key：切深浅色时强制重建这三页，
            // 否则 AppColors 是静态色板、widget 又完全相同，Flutter 会跳过重建 → 卡片/标题保持旧色
            children: [
              HomeScreen(key: ValueKey('home-${gThemeMode.value.name}')),
              LibraryScreen(key: ValueKey('lib-${gThemeMode.value.name}')),
              MeScreen(key: ValueKey('me-${gThemeMode.value.name}')),
            ],
          ),
          // 液态玻璃悬浮底栏（flutter_liquid_glass_kit 组件：
          // Android 使用 matte-glass 渲染 = 磨砂模糊 + 高光边框 + 半透明染色 + 分层阴影）
          if (gNavGlass.value == 'liquid')
            Positioned(
              left: 20,
              right: 20,
              bottom: 16 + MediaQuery.paddingOf(context).bottom,
              child: SdfGlassNavBar(
                opacity: gNavGlassOpacity.value,
                currentIndex: _tab,
                onTap: _switchTo,
                items: const [
                  SdfNavItem(
                      icon: Icons.add_box_outlined,
                      activeIcon: Icons.add_box,
                      label: '创作'),
                  SdfNavItem(
                      icon: Icons.video_library_outlined,
                      activeIcon: Icons.video_library,
                      label: '图库'),
                  SdfNavItem(
                      icon: Icons.person_outline,
                      activeIcon: Icons.person,
                      label: '我的'),
                ],
              ),
            )
          else
            LiquidGlassFloatingNavBar(
              child:   LiquidGlassNavBar(
                // 底色：纯白 + 模糊（原来走包的自适应 tint = 近白偏灰 0xFFF8F8FA）
                // 柔光玻璃：透明度（通透 ↔ 实）+ 外圈高光描边
                settings: (AppColors.isDark
                        ? LiquidGlassSettings.matteDark
                        : LiquidGlassSettings.matteLight)
                    .copyWith(
                // 柔光玻璃（原版）：纯白着色 + 模糊 + 外圈高光描边
                tintOpacity: 0.03 + gNavGlassOpacity.value * 0.85,
                blurSigma: 8 + gNavGlassOpacity.value * 45,
                borderOpacity: 0.55,
                borderWidth: 1.5,
                ),
                currentIndex: _tab,
                onTap: _switchTo,
                // Android 指示器动画：弹性缩放跟随
                androidAnimationStyle: LiquidGlassNavBarAnimationStyle.elastic,
                // 关闭包自带胶囊：改用自己叠加的「置顶磨砂胶囊」
                indicatorColor: Color(0x14FFFFFF),
                // 配色：选中 = 墨黑，未选中 = 灰黑（纯黑白，不带主题蓝）
                activeColor: AppColors.accent,
                inactiveColor: AppColors.isDark
                    ? Colors.white.withValues(alpha: .82)
                    : const Color(0xFF1A2233),
                items: [
                  LiquidGlassNavItem(
                    icon: Icon(Icons.add_box_outlined),
                    activeIcon: Icon(Icons.add_box),
                    label: '创作',
                  ),
                  LiquidGlassNavItem(
                    icon: Icon(Icons.video_library_outlined),
                    activeIcon: Icon(Icons.video_library),
                    label: '图库',
                  ),
                  LiquidGlassNavItem(
                    icon: Icon(Icons.person_outline),
                    activeIcon: Icon(Icons.person),
                    label: '我的',
                  ),
                ],
                ),
            ),
        ],
      ),
    );
  }
}
