import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'app_log.dart';

/// 金标联盟 SharedView Kit（应用内共享元素 / 一镜到底）Flutter 侧桥接。
///
/// 主 Activity 提供 [MethodChannel] 启动能力；目标页由独立的
/// `SharedViewDetailActivity` 承载（Dart 入口 `sharedViewMain`）。
/// 设备 ROM 不支持时 [isSupported] 返回 false，调用方应回退到普通
/// `Navigator.push`，不按品牌或系统版本硬编码分支。
class SharedViewBridge {
  static const _channel = MethodChannel('com.daike.shell_video_app/shared_view');
  static const _hostChannel =
      MethodChannel('com.daike.shell_video_app/shared_view_host');

  static bool? _supported;
  static String? _diagnostics;

  /// 一镜到底总开关。
  /// 小米 18 Fold（protocol=100）等系统支持 SharedView 的机型上，从模板卡
  /// 拉起 SharedViewDetailActivity 会卡死/无响应，因此暂时关闭并统一回退
  /// 普通页面跳转；待原生转场流程排查稳定后再开启。
  static const bool enabled = false;

  /// 是否已确认当前设备支持（预热完成后为同步可读状态）。
  static bool get isSupportedSync => enabled && _supported == true;

  /// 最近一次能力诊断信息（协议版本 / Kit 版本 / extras），用于日志排查。
  static String? get diagnostics => _diagnostics;

  /// 应用/页面启动时预热支持状态。
  static Future<bool> warmUp() => isSupported();

  /// 协议版本 > 0 表示当前设备支持一镜到底转场。
  static Future<bool> isSupported() async {
    final cached = _supported;
    if (cached != null) return cached;
    try {
      final supported = await _channel.invokeMethod<bool>('isSupported') ?? false;
      _supported = supported;
      try {
        final info = await _channel.invokeMethod<String>('diagnostics');
        if (info != null && info.isNotEmpty) {
          _diagnostics = info;
          AppLog.i('[SharedView] 能力检测: $info');
        }
      } catch (_) {/* 诊断信息失败不影响能力判断 */}
      if (_diagnostics == null) {
        AppLog.i('[SharedView] 系统支持状态: $supported');
      }
      return supported;
    } catch (e) {
      // 通道尚未就绪时不要缓存 false，否则会永久回退普通跳转
      AppLog.i('[SharedView] 能力查询失败（稍后重试）: $e');
      return false;
    }
  }

  /// 从 [anchorKey] 包裹的 RepaintBoundary 卡片发起共享元素转场。
  ///
  /// [kind] 为目标页类型（如 `compose`），[payload] 为目标页参数 JSON。
  /// 成功拉起原生目标 Activity 返回 true；不支持或失败返回 false，
  /// 调用方回退普通页面跳转。
  static Future<bool> openFromAnchor({
    required GlobalKey anchorKey,
    required String kind,
    required String payload,
    double radiusLogical = 16,
  }) async {
    try {
      final ctx = anchorKey.currentContext;
      if (ctx == null) {
        AppLog.i('[SharedView] 启动失败: 找不到卡片上下文');
        return false;
      }
      final render = ctx.findRenderObject();
      if (render is! RenderRepaintBoundary || !render.hasSize) {
        AppLog.i('[SharedView] 启动失败: 卡片不是有效的 RepaintBoundary');
        return false;
      }
      final dpr = MediaQuery.maybeOf(ctx)?.devicePixelRatio ??
          ui.PlatformDispatcher.instance.views.first.devicePixelRatio;

      if (!isSupportedSync) {
        AppLog.i('[SharedView] 未触发: 系统声明不支持（${_diagnostics ?? '协议版本 0'}）');
        return false;
      }

      // 点击回调里偶尔会遇到上一帧尚未完全落盘；等一帧再截图。
      for (var i = 0; i < 3 && render.debugNeedsPaint; i++) {
        await WidgetsBinding.instance.endOfFrame;
      }
      if (render.debugNeedsPaint) {
        AppLog.i('[SharedView] 启动失败: 卡片尚未完成绘制');
        return false;
      }

      final origin = render.localToGlobal(Offset.zero);
      final rect = <int>[
        (origin.dx * dpr).round(),
        (origin.dy * dpr).round(),
        ((origin.dx + render.size.width) * dpr).round(),
        ((origin.dy + render.size.height) * dpr).round(),
      ];
      if (rect[2] <= rect[0] || rect[3] <= rect[1]) {
        AppLog.i('[SharedView] 启动失败: 卡片 bounds 无效 $rect');
        return false;
      }

      final image = await render.toImage(pixelRatio: dpr.clamp(1.0, 2.0));
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final png = data?.buffer.asUint8List();
      if (png == null || png.isEmpty) {
        AppLog.i('[SharedView] 启动失败: 卡片截图失败');
        return false;
      }

      final ok = await _channel.invokeMethod<bool>('start', {
        'kind': kind,
        'payload': payload,
        'rect': rect,
        'radius': radiusLogical * dpr,
        'png': png,
      });
      AppLog.i('[SharedView] 原生启动结果: ${ok == true ? '已拉起转场' : '未触发/被拒绝'} '
          '(rect=$rect, radius=${(radiusLogical * dpr).toStringAsFixed(1)}, png=${png.length}B)');
      return ok == true;
    } catch (e) {
      AppLog.i('[SharedView] 启动异常，回退普通跳转: $e');
      return false;
    }
  }

  /// 目标页（sharedViewMain 入口）退出时调用：由原生先刷新返回转场参数再 finish。
  static Future<void> finishHost() async {
    try {
      await _hostChannel.invokeMethod('finish');
    } catch (_) {
      await SystemNavigator.pop();
    }
  }
}

/// 目标页根节点：拦截返回手势 / 返回键 / `Navigator.maybePop`，
/// 交给原生 finish()（内部会调用 overrideViewAnimationTransition）。
class SharedViewHost extends StatelessWidget {
  final Widget child;

  const SharedViewHost({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          SharedViewBridge.finishHost();
        }
      },
      child: child,
    );
  }
}