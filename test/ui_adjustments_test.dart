import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/theme/app_theme.dart';
import 'package:shell_video_app/widgets/anchored_glass_menu.dart';
import 'package:shell_video_app/widgets/group_bar.dart';

String _src(String rel) {
  var d = Directory.current;
  while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.path) {
    d = d.parent;
  }
  return File('${d.path}/$rel').readAsStringSync();
}

void _noop() {}

void main() {
  testWidgets('锚定玻璃菜单：选中项行尾打勾，未选中不打勾', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (ctx) => GestureDetector(
                key: const Key('menu-host'),
                onTap: () => showAnchoredGlassMenu(
                  anchorContext: ctx,
                  items: [
                    AnchoredMenuItem(
                      icon: Icons.cloud_outlined,
                      label: '国内代理',
                      checked: true,
                      onTap: () {},
                    ),
                    const AnchoredMenuItem(
                      icon: Icons.language_rounded,
                      label: 'GitHub 直连',
                      onTap: _noop,
                    ),
                  ],
                ),
                child: const SizedBox(width: 80, height: 32, child: Text('打开')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('menu-host')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.byKey(const Key('anchored-glass-menu')), findsOneWidget);
    expect(find.byKey(const Key('anchored_menu_check')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('anchored_menu_item_国内代理')),
        matching: find.byKey(const Key('anchored_menu_check')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('anchored_menu_item_GitHub 直连')),
        matching: find.byKey(const Key('anchored_menu_check')),
      ),
      findsNothing,
    );
  });

  testWidgets('模板库底栏：未选中黑色、选中蓝色', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: GroupBar(
                  groups: const ['自制', '小米', '华为', 'OPPO'],
                  selected: '自制',
                  onChanged: (_) {},
                  onImport: () {},
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    final selected = tester.widget<Text>(find.text('自制'));
    final unselected = tester.widget<Text>(find.text('小米'));
    expect(selected.style?.color, AppColors.accent);
    expect(unselected.style?.color, const Color(0xFF111214));
  });

  test('版本更新页：上次检查下方有更新源切换，默认国内代理，底栏仅文字', () {
    final src = _src('lib/screens/update_screen.dart');
    expect(src.contains("String _source = 'proxy';"), isTrue);
    expect(src.contains('_showSourceMenu(btnCtx)'), isTrue);
    expect(src.contains("label: '国内代理'"), isTrue);
    expect(src.contains("label: 'GitHub 直连'"), isTrue);
    expect(src.contains("checked: _source == 'proxy'"), isTrue);
    expect(src.contains("checked: _source == 'direct'"), isTrue);
    expect(src.contains("_infoRow('上次检查', _lastCheck)"), isTrue);
    expect(src.contains("_sourceRow()"), isTrue);
    // 下载/检测按钮不再带图标
    expect(src.contains('Icons.refresh_rounded'), isFalse);
    expect(src.contains('Icons.download_rounded'), isFalse);
    // 直连与代理下载地址分流
    expect(src.contains("_source == 'direct' ? raw : proxiedUrl(raw)"), isTrue);
  });

  test('设置持久化：updateSource 默认 proxy 且可保存/读取', () {
    final src = _src('lib/services/app_settings.dart');
    expect(src.contains("this.updateSource = 'proxy'"), isTrue);
    expect(src.contains("j['updateSource'] as String? ?? 'proxy'"), isTrue);
    expect(src.contains("'updateSource': updateSource"), isTrue);
  });

  test('图库批量底栏：未选黑色、全选选中蓝色、删除红色', () {
    final src = _src('lib/screens/library_screen.dart');
    expect(
      src.contains(
          'selected ? AppColors.accent : const Color(0xFF111214)'),
      isTrue,
    );
    expect(src.contains('selected: all'), isTrue);
  });

  test('合成台返回钮与模板库统一：接入 GlassTopBar（40 圆 + 白边 + 左 12 + 标题 24 w800）', () {
    final src = _src('lib/screens/compose_screen.dart');
    // 合成台已统一用 GlassTopBar（与模板库/背景库/导入标定/裁剪台同一实现）
    expect(src.contains('appBar: GlassTopBar('), isTrue);
    expect(src.contains('appBar: AppBar('), isFalse);
    final bar = _src('lib/widgets/glass_top_bar.dart');
    expect(bar.contains('EdgeInsets.symmetric(horizontal: 60)'), isTrue);
    expect(bar.contains('width: 40,') && bar.contains('height: 40,'), isTrue);
    expect(bar.contains('width: 1.5'), isTrue);
    expect(bar.contains('size: 22, color: AppColors.text'), isTrue);
    // 默认标题字号 24
    expect(bar.contains('this.titleSize = 24,'), isTrue);
    expect(bar.contains('fontSize: titleSize,') && bar.contains('fontWeight: FontWeight.w800,'), isTrue);
  });
}