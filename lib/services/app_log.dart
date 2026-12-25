import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// 简易运行日志
/// · 安装后接管 debugPrint，并缓存最近 2000 行
/// · 可在「我的 → 日志抓取」导出 txt 并分享
class AppLog {
  static const int _max = 2000;
  static final List<String> _lines = [];
  static DebugPrintCallback? _old;
  static bool _installed = false;

  static void install() {
    if (_installed) return;
    _installed = true;
    _old = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      _old?.call(message, wrapWidth: wrapWidth);
      add(message);
    };
    add('===== AppLog 已安装 =====');
    add('平台: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}');
  }

  /// 手动打点：直接进缓冲（release 包里 debugPrint 会被节流，不能只靠它）
  static void i(String message) {
    add('[壳映] $message');
    debugPrint('[壳映] $message');
  }

  static void add(String? message) {
    if (message == null || message.isEmpty) return;
    final t = DateTime.now();
    final ts = '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}:'
        '${t.second.toString().padLeft(2, '0')}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
    if (_lines.length >= _max) _lines.removeAt(0);
    _lines.add('$ts  $message');
  }

  static int get lineCount => _lines.length;

  /// 导出成 txt，返回文件路径
  static Future<String> exportToFile() async {
    // 用缓存目录：微信/QQ 分享时通过 FileProvider 可读
    final docs = await getTemporaryDirectory();
    final dir = Directory(p.join(docs.path, 'logs'));
    await dir.create(recursive: true);
    final now = DateTime.now();
    final name = 'log_${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}.txt';
    final f = File(p.join(dir.path, name));
    String extra = '';
    try {
      extra = await _debugTemplateDump();
    } catch (e) {
      extra = '\n[模板诊断导出失败] $e\n';
    }
    await f.writeAsString('${_lines.join('\n')}\n$extra', flush: true);
    return f.path;
  }

  /// 【临时诊断】导出日志时附带 App 本地 templates.json 与已下载 HD 壳图的实际像素尺寸，
  /// 用于排查「标定几何与壳图分辨率不一致导致长截图只剩一半」的问题。
  static Future<String> _debugTemplateDump() async {
    final b = StringBuffer();
    final docs = await getApplicationDocumentsDirectory();
    b.writeln('\n===== 本地标定数据 templates.json（临时诊断导出）=====');
    final idx = File(p.join(
        docs.path, 'shell_video_app', 'templates', 'templates.json'));
    b.writeln('path: ${idx.path}');
    if (await idx.exists()) {
      b.writeln(await idx.readAsString());
    } else {
      b.writeln('(templates.json 不存在)');
    }
    b.writeln('\n===== 已下载 HD 壳图（实际像素尺寸）=====');
    final hdRoot = Directory(p.join(docs.path, 'hd_templates'));
    if (await hdRoot.exists()) {
      await for (final e in hdRoot.list(recursive: true)) {
        if (e is! File) continue;
        if (!e.path.toLowerCase().endsWith('.png')) continue;
        final sz = _pngSizeOf(e);
        b.writeln('${e.path}  =>  ${sz ?? "读取失败"}  (${await e.length()} bytes)');
      }
    } else {
      b.writeln('(hd_templates 目录不存在)');
    }
    // 模板目录里的壳图文件也列一下（自定义/旧内置模板）
    final tplRoot = Directory(p.join(docs.path, 'shell_video_app', 'templates'));
    b.writeln('\n===== templates 目录壳图文件 =====');
    if (await tplRoot.exists()) {
      await for (final e in tplRoot.list(recursive: true)) {
        if (e is! File) continue;
        if (!e.path.toLowerCase().endsWith('.png')) continue;
        final sz = _pngSizeOf(e);
        b.writeln('${e.path}  =>  ${sz ?? "读取失败"}  (${await e.length()} bytes)');
      }
    }
    return b.toString();
  }

  static String? _pngSizeOf(File f) {
    try {
      final raf = f.openSync();
      try {
        final bytes = raf.readSync(24);
        if (bytes.length < 24 || bytes[0] != 0x89) return null;
        int be(int i) =>
            (bytes[i] << 24) | (bytes[i + 1] << 16) | (bytes[i + 2] << 8) | bytes[i + 3];
        return '${be(16)}x${be(20)}';
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return null;
    }
  }

  /// 导出并调起分享
  static Future<void> exportAndShare(BuildContext context) async {
    try {
      final path = await exportToFile();
      if (!context.mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(path, mimeType: 'text/plain', name: p.basename(path))],
          text: '壳映运行日志（${_lines.length} 行）',
        ),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('日志已生成：$path')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('日志导出失败: $e')),
      );
    }
  }
}
