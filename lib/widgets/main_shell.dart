import '../theme/app_theme.dart';
import '../services/app_log.dart';
import '../services/device_profile.dart';
import 'pad_util.dart';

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
  String _lastLayout = '';

  @override
  void initState() {
    super.initState();
    gTab.addListener(_onGlobalTab);
    // 兜底：main() 里未读到时再读一次（如热重启），读到后触发重建切布局
    if (!DeviceProfile.loaded) {
      DeviceProfile.load().then((_) {
        if (mounted) setState(() {});
      });
    }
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

  /// pad / 小米 18 Fold（展开内屏 + 合盖外屏）：右下角竖向悬浮 Tab 胶囊
  /// （参考 iPhone Duo 右侧竖排 Tab）
  ///   · 展开内屏：宽 68、项 56×58
  ///   · 合盖外屏：宽 56、项 48×52（贴右下，右 6 / 底 12）
  Widget _sideDock(BuildContext context, {required bool outer}) {
    const items = [
      (Icons.add_box_outlined, Icons.add_box, '创作'),
      (Icons.video_library_outlined, Icons.video_library, '图库'),
      (Icons.person_outline, Icons.person, '我的'),
    ];
    final dim = AppColors.isDark ? Colors.white70 : const Color(0xFF1A2233);
    final dockW = outer ? kFoldOuterDockWidth : 68.0;
    final itemW = outer ? 46.0 : 56.0;
    final itemH = outer ? 52.0 : 58.0;
    return Container(
      width: dockW,
      padding: EdgeInsets.all(outer ? 5 : 5),
      decoration: BoxDecoration(
        color: AppColors.card.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(dockW / 2),
        border: Border.all(color: AppColors.divider, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppColors.isDark ? .35 : .10),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _switchTo(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: itemW,
                height: itemH,
                margin: EdgeInsets.only(top: i == 0 ? 0 : 2),
                decoration: BoxDecoration(
                  color: _tab == i
                      ? AppColors.accent.withValues(alpha: .12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(itemH / 2),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(_tab == i ? items[i].$2 : items[i].$1,
                        size: outer ? 18 : 20,
                        color: _tab == i ? AppColors.accent : dim),
                    SizedBox(height: outer ? 2 : 3),
                    Text(items[i].$3,
                        style: TextStyle(
                            fontSize: outer ? 9.5 : 10,
                            fontWeight:
                                _tab == i ? FontWeight.w800 : FontWeight.w500,
                            color: _tab == i ? AppColors.accent : dim)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _build(BuildContext context) {
    final pad = isPadLandscape(context);
    // 18 Fold 合盖外屏：单区内容 + 右下竖胶囊（不套 pad 双栏）
    final outer = isFoldOuter(context);
    final docked = pad || outer;
    // 诊断：布局切换（折叠 ↔ 展开）时记一条日志
    final sz = MediaQuery.sizeOf(context);
    final tag =
        '${pad ? 'pad' : (outer ? 'foldOuter' : 'phone')}|${sz.width.round()}x${sz.height.round()}';
    if (tag != _lastLayout) {
      _lastLayout = tag;
      AppLog.i('[Layout] $tag fold18=${DeviceProfile.isXiaomi18Fold}');
    }
    if (docked) {
      // pad 横屏 / 小米 18 Fold 展开 或 合盖外屏：页面铺满，右下角悬浮竖向 Tab 胶囊
      // （三页内容各自让出 dockInset 宽，避免被胶囊压住）
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: Stack(
          children: [
            Positioned.fill(
              child: IndexedStack(
                index: _tab,
                children: [
                  HomeScreen(key: ValueKey('home-${gThemeMode.value.name}')),
                  LibraryScreen(key: ValueKey('lib-${gThemeMode.value.name}')),
                  MeScreen(key: ValueKey('me-${gThemeMode.value.name}')),
                ],
              ),
            ),
            Positioned(
              right: outer ? kFoldOuterDockRight : 4,
              bottom: (outer ? kFoldOuterDockBottom : 12) +
                  MediaQuery.paddingOf(context).bottom,
              child: _sideDock(context, outer: outer),
            ),
          ],
        ),
      );
    }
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
