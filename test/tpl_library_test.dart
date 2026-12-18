import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shell_video_app/models/shell_template.dart';
import 'package:shell_video_app/screens/tpl_library_screen.dart';
import 'package:shell_video_app/services/template_store.dart';

/// 内存版数据源，规避测试环境的文件 IO 限制
class _FakeStore extends TemplateStore {
  @override
  Future<List<ShellTemplate>> load() async => [];
}

/// 带两条自制模板的数据源：一条抠图、一条透明
class _FakeStoreWithData extends TemplateStore {
  final deleted = <String>[];

  @override
  Future<List<ShellTemplate>> load() async => const [
        ShellTemplate(
          id: 'c1',
          name: '我的抠图壳',
          casePath: '/tmp/a.png',
          caseWidth: 1000,
          caseHeight: 2000,
          screenX: 50,
          screenY: 60,
          screenW: 900,
          screenH: 1800,
          cornerR: 90,
        ),
        ShellTemplate(
          id: 'c2',
          name: '我的透明壳',
          casePath: '/tmp/b.png',
          caseWidth: 1000,
          caseHeight: 2000,
          screenX: 50,
          screenY: 60,
          screenW: 900,
          screenH: 1800,
          cornerR: 90,
          isTransparent: true,
        ),
      ];

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
  }
}

/// 内置小米14（非高清下载）用于验证官方模板的锚定菜单
class _FakeStoreWithBuiltIn extends TemplateStore {
  @override
  Future<List<ShellTemplate>> load() async => const [
        ShellTemplate(
          id: 'builtin_xiaomi14',
          name: '小米 14',
          casePath: '/tmp/xiaomi14.png',
          caseWidth: 1000,
          caseHeight: 2000,
          screenX: 50,
          screenY: 60,
          screenW: 900,
          screenH: 1800,
          cornerR: 90,
          builtIn: true,
          isTransparent: true,
        ),
      ];
}

void main() {
  testWidgets('模板库：chips 分组 + 空态引导 + 品牌机型卡', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: TplLibraryScreen(store: _FakeStore())),
    );
    await tester.pumpAndSettle();

    // 顶栏
    expect(find.text('模板库'), findsOneWidget);
    // 悬浮底栏：自制（抠图+透明合并）+ 小米 + 其他
    expect(find.text('自制'), findsWidgets);
    expect(find.text('小米'), findsWidgets);
    expect(find.text('其他'), findsWidgets);
    // 其余分组在「其他」弹出卡片里
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    for (final g in ['常用', '华为', 'OPPO', 'vivo', '三星', '荣耀']) {
      expect(find.text(g), findsWidgets);
    }
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    // 旧的「标定透明模板」卡片已移除
    expect(find.textContaining('标定透明模板'), findsNothing);

    // 默认在「自制」，测试数据源为空 → 合并空态引导
    expect(find.text('还没有自制模板'), findsOneWidget);


    // 切换品牌：华为
    await tester.tap(find.text('其他'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('华为'));
    await tester.pump();
    expect(find.textContaining('Mate 90'), findsOneWidget);
    expect(find.textContaining('Mate 80'), findsOneWidget);
    expect(find.textContaining('Mate 70'), findsOneWidget);
    // Mate 60 是品牌页最后一张，ListView 懒加载可能还没构建 → 先滚动再断言
    await tester.drag(find.byType(ListView).last, const Offset(0, -360));
    await tester.pump();
    expect(find.textContaining('Mate 60'), findsOneWidget);
  });

  testWidgets('模板库：自制分组合并展示抠图与透明模板（带标签）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: TplLibraryScreen(store: _FakeStoreWithData())),
    );
    await tester.pumpAndSettle();

    // 合并分组：两条自制模板都显示
    expect(find.text('我的抠图壳'), findsOneWidget);
    expect(find.text('我的透明壳'), findsOneWidget);
    // 卡片右上角标签区分类型
    expect(find.text('抠图'), findsOneWidget);
    expect(find.text('透明'), findsOneWidget);
  });

  testWidgets('自制模板卡：三点右上 + 箭头右下，点三点弹出锚定玻璃菜单', (tester) async {
    final store = _FakeStoreWithData();
    await tester.pumpWidget(
      MaterialApp(home: TplLibraryScreen(store: store)),
    );
    await tester.pumpAndSettle();

    final more = find.byKey(const Key('tpl_more_c1'));
    expect(more, findsOneWidget);
    final moreRect = tester.getRect(more);
    // 三点热区 44×44，位于卡片右上（屏幕右半侧、名称上方）
    expect(moreRect.width, 44);
    expect(moreRect.height, 44);
    expect(moreRect.center.dx, greaterThan(600));

    // 长按不再弹菜单
    await tester.longPress(find.text('我的抠图壳'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('anchored-glass-menu')), findsNothing);

    // 点三点 → 锚定弹出
    await tester.tap(more);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    final menu = find.byKey(const Key('anchored-glass-menu'));
    expect(menu, findsOneWidget);
    // 动画早期：菜单顶部必须贴着按钮下缘缩放，不能从屏幕正上方开始
    final earlyRect = tester.getRect(menu);
    expect((earlyRect.top - moreRect.bottom).abs() < 1.0, isTrue);
    expect(earlyRect.width, lessThan(200));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('重新标定'), findsOneWidget);
    expect(find.text('标记为透明模板'), findsOneWidget);
    expect(find.text('导出并分享'), findsOneWidget);
    expect(find.text('保存到手机文件夹'), findsOneWidget);
    expect(find.text('删除模板'), findsOneWidget);
    // 首项不默认选中（无高亮底色）
    final firstRowMaterial = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const Key('anchored_menu_item_重新标定')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(firstRowMaterial.color, Colors.transparent);

    final menuRect = tester.getRect(menu);
    // 宽 200、顶部贴按钮下缘、右缘对齐按钮右缘
    expect(menuRect.width, 200);
    expect((menuRect.top - moreRect.bottom).abs() < 0.5, isTrue);
    expect((menuRect.right - moreRect.right).abs() < 0.5, isTrue);

    // 点外部关闭
    await tester.tapAt(const Offset(20, 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('anchored-glass-menu')), findsNothing);

    // 再打开并点删除：菜单关闭且调用删除
    await tester.tap(more);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    await tester.tap(find.text('删除模板'));
    await tester.pumpAndSettle();
    expect(store.deleted, contains('c1'));
    expect(find.byKey(const Key('anchored-glass-menu')), findsNothing);
  });

  testWidgets('官方模板卡：已可用时右上三点，菜单含重新标定/导出/保存，内置非下载无删除', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: TplLibraryScreen(store: _FakeStoreWithBuiltIn())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('小米').first);
    await tester.pumpAndSettle();

    final more = find.byKey(const Key('tpl_more_model_14'));
    // 小米分组重排后「小米 14」在列表底部，需要滚动到可见
    await tester.scrollUntilVisible(more, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(more, findsOneWidget);
    await tester.tap(more);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));

    expect(find.text('重新标定'), findsOneWidget);
    expect(find.text('导出并分享'), findsOneWidget);
    expect(find.text('保存到手机文件夹'), findsOneWidget);
    expect(find.text('删除模板'), findsNothing);
  });

  testWidgets('窄屏 360dp：抠图/透明胶囊与右侧热区布局无溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: TplLibraryScreen(store: _FakeStoreWithData())),
    );
    await tester.pumpAndSettle();
    expect(find.text('我的抠图壳'), findsOneWidget);
    expect(find.text('我的透明壳'), findsOneWidget);
    expect(find.text('抠图'), findsOneWidget);
    expect(find.text('透明'), findsOneWidget);
    // 三点热区仍在卡片内且不压住名称
    final more = tester.getRect(find.byKey(const Key('tpl_more_c1')));
    final name = tester.getRect(find.text('我的抠图壳'));
    expect(more.left, greaterThan(name.right - 1));
  });

  test('官方模板菜单源码：已下载高清模板含删除项并调用 HdTemplates.remove', () {
    var d = Directory.current;
    while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.path) {
      d = d.parent;
    }
    final src =
        File('${d.path}/lib/screens/tpl_library_screen.dart').readAsStringSync();
    expect(src.contains('if (hdAvailable && hdDownloaded)'), isTrue);
    expect(src.contains("label: '删除模板'"), isTrue);
    expect(src.contains('await HdTemplates.remove(key);'), isTrue);
    // 自制模板长按回调已移除
    expect(src.contains('onLongPress: onLongPress'), isFalse);
  });
}
