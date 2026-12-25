import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'models/shell_template.dart';
import 'screens/compose_screen.dart';
import 'services/app_log.dart';
import 'services/app_settings.dart';
import 'services/shared_view.dart';
import 'services/template_store.dart';
import 'theme/app_theme.dart';
import 'widgets/main_shell.dart'
    show gTplGroups, gTplHidden, gThemeMode, gContentFit;

/// 金标联盟 SharedView Kit 目标页专用入口。
///
/// 由原生 `SharedViewDetailActivity` 在独立引擎中启动；启动参数通过
/// `FlutterActivity.getInitialRoute()` 编码在路由里传入：
/// `/sharedview/<base64url(JSON)>`，JSON 含 `kind` / `payload` / `bounds` / `radius`。
@pragma('vm:entry-point')
Future<void> sharedViewMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppLog.install();

  final args = _decodeLaunchArgs();
  final kind = (args['kind'] as String?) ?? '';

  if (kind == 'compose') {
    await _initSharedState();
  }

  runApp(SharedViewApp(kind: kind, args: args));
}

Future<void> _initSharedState() async {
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
    debugPrint('SharedView 设置加载失败: $e');
  }
  try {
    await TemplateStore().init();
  } catch (e) {
    debugPrint('SharedView 模板库初始化失败: $e');
  }
}

Map<String, dynamic> _decodeLaunchArgs() {
  try {
    final route = ui.PlatformDispatcher.instance.defaultRouteName;
    final marker = route.lastIndexOf('/');
    if (marker < 0 || marker >= route.length - 1) return const {};
    var encoded = route.substring(marker + 1);
    // 兼容可能存在的 query 参数
    final q = encoded.indexOf('?');
    if (q >= 0) encoded = encoded.substring(0, q);
    if (encoded.isEmpty) return const {};
    final normalized = base64Url.normalize(encoded);
    final json = utf8.decode(base64Url.decode(normalized));
    final decoded = jsonDecode(json);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
  } catch (e) {
    debugPrint('SharedView 启动参数解析失败: $e');
    return const {};
  }
}

class SharedViewApp extends StatelessWidget {
  final String kind;
  final Map<String, dynamic> args;

  const SharedViewApp({super.key, required this.kind, required this.args});

  @override
  Widget build(BuildContext context) {
    final payloadRaw = args['payload'];
    Widget? page;
    if (kind == 'compose' && payloadRaw is String) {
      try {
        final p = jsonDecode(payloadRaw);
        if (p is Map) {
          final templateJson = p['template'];
          if (templateJson is Map) {
            final template = ShellTemplate.fromJson(
              Map<String, dynamic>.from(templateJson),
            );
            final modeName = p['mode'] as String? ?? 'video';
            final mode = ComposeMode.values.firstWhere(
              (e) => e.name == modeName,
              orElse: () => ComposeMode.video,
            );
            page = SharedViewHost(
              child: ComposeScreen(
                template: template,
                imageMode: p['imageMode'] == true,
                mode: mode,
              ),
            );
          }
        }
      } catch (e) {
        debugPrint('SharedView compose 参数解析失败: $e');
      }
    }

    final home = page ?? const _SharedViewFallback();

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
          home: home,
        );
      },
    );
  }
}

class _SharedViewFallback extends StatelessWidget {
  const _SharedViewFallback();

  @override
  Widget build(BuildContext context) {
    return SharedViewHost(
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('页面参数异常'),
              const SizedBox(height: 12),
              TextButton(
                onPressed: SharedViewBridge.finishHost,
                child: const Text('返回'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}