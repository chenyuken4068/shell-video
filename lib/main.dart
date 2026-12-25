import 'package:ffmpeg_kit_flutter_video/ffmpeg_kit_config.dart';
import 'package:flutter/material.dart';

import 'services/app_log.dart';
import 'services/device_profile.dart';
import 'services/app_settings.dart';
import 'services/shared_view.dart';
// 让 AOT 编译把 SharedView 目标页入口纳入程序；函数上的 vm:entry-point 防止被裁剪
// ignore: unused_import
import 'shared_view_main.dart';
import 'theme/app_theme.dart';

import 'widgets/boot_splash.dart';
import 'widgets/main_shell.dart';

import 'services/template_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLog.install();
  // 机型识别（平板 / 小米 18 Fold）：首帧前读取，否则布局判定拿不到机型
  try {
    await DeviceProfile.load();
  } catch (_) {}
  // 预热金标联盟 SharedView Kit 支持状态（不支持时模板卡点击直接回退普通跳转）
  SharedViewBridge.warmUp();

  // ① 先读设置（独立 try：模板库初始化失败也不能让设置回默认）
  try {
    final settings = await SettingsStore().load();
    gContentFit.value = settings.contentFit;
    gTplGroups.value = settings.tplGroups;
    gTplHidden.value = settings.tplHidden;
    gHomeOrder.value = settings.homeOrder;
    gHomeHidden.value = settings.homeHidden;
    gAutoPickBg.value = settings.autoPickBg;
    gCanvasVideo.value = normCanvasSize(settings.canvasVideo);
    gCanvasImage.value = normCanvasSize(settings.canvasImage);
    gCanvasLive.value = normCanvasSize(settings.canvasLive);
    gCanvasLong.value = normCanvasSize(settings.canvasLong);
    gImageQuality.value = normImageQuality(settings.imageQuality);
    gLongQuality.value = normImageQuality(settings.longQuality);
    gThemeMode.value = AppTheme.parse(settings.themeMode);
    AppTheme.current = gThemeMode.value;
  } catch (e) {
    debugPrint('设置加载失败: $e');
  }

  // ② 再初始化模板库（首启复制内置壳图）
  try {
    await TemplateStore().init();
  } catch (e) {
    debugPrint('模板库初始化失败: $e');
  }

  // FFmpeg 全局日志（仅调试输出，避免静默）
  FFmpegKitConfig.enableLogCallback((log) {
    debugPrint('[ffmpeg] ${log.getMessage()}');
  });

  runApp(const ShellVideoApp());
}

class ShellVideoApp extends StatelessWidget {
  const ShellVideoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: gThemeMode,
      builder: (context, mode, _) {
        AppTheme.current = mode;
        return MaterialApp(
          title: '壳映',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: mode,
          home: const BootSplash(child: MainShell()),
        );
      },
    );
  }
}
