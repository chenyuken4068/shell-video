import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/theme/app_theme.dart';
import 'package:shell_video_app/widgets/media_card.dart';

void main() {
  test('源码：保存/提示弹窗统一为图库 SaveToast 玻璃胶囊，成功绿字 / 失败红字 / 其他黑字', () {
    final mc = File('lib/widgets/media_card.dart').readAsStringSync();
    expect(mc.contains('enum SaveToastKind { success, error, info }'), isTrue);
    expect(mc.contains('OverlayEntry showSaveToast('), isTrue);
    expect(mc.contains('final Color tint;'), isTrue);
    // 三色：成功绿、失败红、其他跟随主题文字（黑）
    expect(mc.contains('tint = okColor;'), isTrue);
    expect(mc.contains('tint = errColor;'), isTrue);
    expect(mc.contains('tint = AppColors.text;'), isTrue);
    expect(mc.contains('color: tint,'), isTrue);

    // 合成台：保存三态（成功/无权限/异常）改为胶囊；导出失败不再叠黑色 toast
    final compose = File('lib/screens/compose_screen.dart').readAsStringSync();
    expect(compose.contains("showSaveToast(context,\n            kind: SaveToastKind.success, message: '已保存到相册')"),
        isTrue);
    expect(compose.contains("kind: SaveToastKind.error, message: '保存失败，请检查相册权限'"), isTrue);
    expect(compose.contains("kind: SaveToastKind.error, message: '保存失败: \$e'"), isTrue);
    expect(compose.contains("SnackBar(content: Text('已保存到相册'))"), isFalse);
    expect(compose.contains("_toast('导出失败: \$e')"), isFalse);
    expect(compose.contains("_toast('实况导出失败: \$e')"), isFalse);
    expect(compose.contains('_showFailLog(e)'), isTrue); // 失败详情对话框保留
    expect(compose.contains("kind: SaveToastKind.error, message: '已存到作品，未获得相册权限'"), isTrue);
    expect(compose.contains('导出结果页'), isFalse);

    // 图库批量保存 → 胶囊（全成功绿字，有失败红字）
    final lib = File('lib/screens/library_screen.dart').readAsStringSync();
    expect(lib.contains('showSaveToast('), isTrue);
    expect(lib.contains("message: '已保存 \$ok / \${list.length} 个到相册'"), isTrue);
    expect(lib.contains("SnackBar(content: Text('已保存 \$ok / \${list.length} 个到相册'))"), isFalse);

    // 模板库：保存模板到文件（成功绿/失败红）、高清未下载提示（普通黑字）
    final tpl = File('lib/screens/tpl_library_screen.dart').readAsStringSync();
    expect(tpl.contains("kind: SaveToastKind.success,\n            message: '已保存: \${p.basename(saved)}'"), isTrue);
    expect(tpl.contains("kind: SaveToastKind.error, message: '保存失败: \$e'"), isTrue);
    expect(tpl.contains('kind: SaveToastKind.info,'), isTrue);
    expect(tpl.contains('backgroundColor: Colors.transparent,'), isFalse);

    // 创作页：导入新壳 / 透明模板成功 → 绿字胶囊
    final home = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(home.contains("kind: SaveToastKind.success, message: '新壳模板已添加'"), isTrue);
    expect(home.contains("kind: SaveToastKind.success, message: '透明模板已添加'"), isTrue);
    expect(home.contains("SnackBar(content: Text('新壳模板已添加'))"), isFalse);
    expect(home.contains("SnackBar(content: Text('透明模板已添加'))"), isFalse);
  });

  testWidgets('SaveToast：成功绿字、失败红字、其他黑字', (tester) async {
    final okColor = const Color(0xFF22A06B);
    final errColor = const Color(0xFFE5484D);

    Future<Color> pumpKind(SaveToast s) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Stack(children: [s])),
      ));
      final msg = s.message ?? (s.ok ? '已保存到相册' : '保存失败，请检查相册权限');
      final text = tester.widget<Text>(find.text(msg));
      final color = text.style!.color!;
      // 冲掉 2 秒自动关闭定时器
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpWidget(const SizedBox());
      return color;
    }

    expect(
      await pumpKind(SaveToast(ok: true, onDone: () {})),
      okColor,
    );
    expect(
      await pumpKind(SaveToast(ok: false, onDone: () {})),
      errColor,
    );
    expect(
      await pumpKind(SaveToast(
        ok: true,
        kind: SaveToastKind.info,
        message: '提示文案',
        icon: Icons.download_rounded,
        onDone: () {},
      )),
      AppColors.text,
    );
    expect(
      await pumpKind(SaveToast(
        ok: true,
        kind: SaveToastKind.error,
        message: '保存失败: xx',
        onDone: () {},
      )),
      errColor,
    );
  });
}