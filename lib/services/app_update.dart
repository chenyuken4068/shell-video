import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_log.dart';

/// App 内更新：安装包下载（断点续传、多源回退）与系统安装器拉起。
///
/// 下载文件放在 `<cache>/updates/ShellVideo_<版本>.apk`，通过原生 FileProvider
/// （authority: `<applicationId>.fileprovider`，见 res/xml/file_paths.xml）授权给
/// 系统包安装器，全程不需要存储权限。
class ApkDownloader {
  ApkDownloader();

  HttpClient? _client;
  bool _cancelled = false;

  bool get cancelled => _cancelled;

  /// 取消下载（关闭连接；已下载的 `.part` 保留，下次续传）
  void cancel() {
    _cancelled = true;
    try {
      _client?.close(force: true);
    } catch (_) {}
  }

  /// 更新包缓存目录：`<cache>/updates`（与 file_paths.xml 的 cache-path 一致）
  static Future<Directory> updatesDir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory(p.join(tmp.path, 'updates'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  /// 缓存文件名：`ShellVideo_<版本>.apk`（版本号里不安全的字符替换为下划线）
  static String fileNameFor(String version) {
    final safe = version.trim().replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    return 'ShellVideo_${safe.isEmpty ? 'latest' : safe}.apk';
  }

  /// 已下载好的完整安装包（存在、非空、是 ZIP/APK 头）；否则 null
  static Future<File?> cachedApk(String version) async {
    try {
      final dir = await updatesDir();
      final f = File(p.join(dir.path, fileNameFor(version)));
      if (await f.exists() && await _looksLikeApk(f)) return f;
    } catch (e) {
      AppLog.i('cachedApk: $e');
    }
    return null;
  }

  /// 删除某版本的缓存安装包（含未下完的 .part）
  static Future<void> clearCache(String version) async {
    try {
      final dir = await updatesDir();
      final f = File(p.join(dir.path, fileNameFor(version)));
      if (await f.exists()) await f.delete();
      final part = File('${f.path}.part');
      if (await part.exists()) await part.delete();
    } catch (e) {
      AppLog.i('clearCache: $e');
    }
  }

  static Future<bool> _looksLikeApk(File f) async {
    try {
      if (await f.length() < 4) return false;
      final raf = await f.open();
      try {
        final head = await raf.read(4);
        // APK 本质是 ZIP：以 PK 开头（PK\x03\x04 本地文件头 / PK\x05\x06 空包）
        return head.length >= 2 && head[0] == 0x50 && head[1] == 0x4B;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// 依次尝试 [urls] 下载到缓存目录；全部失败返回 null。
  ///
  /// [onProgress] 参数：已收字节、总字节（0 = 服务器未给 Content-Length）、当前命中的 url。
  /// 下载结果会校验「ZIP 文件头」，避免把代理返回的错误页/HTML 当安装包。
  Future<File?> download({
    required List<String> urls,
    required String fileName,
    required void Function(int received, int total, String url) onProgress,
  }) async {
    if (_cancelled) return null;
    final dir = await updatesDir();
    final target = File(p.join(dir.path, fileName));
    final part = File('${target.path}.part');
    // 已有同版本的完整安装包，直接复用
    if (await target.exists() && await _looksLikeApk(target)) return target;

    var lastError = '';
    for (final url in urls) {
      if (_cancelled) break;
      try {
        final ok = await _downloadOne(url, target, part, onProgress);
        if (ok) {
          AppLog.i('APK 下载完成: $url → ${target.path} (${await target.length()} B)');
          return target;
        }
      } catch (e) {
        lastError = '$e';
        AppLog.i('APK 下载源失败 $url: $e');
        if (_cancelled) break;
      }
    }
    AppLog.i('APK 下载失败: ${_cancelled ? '用户取消' : lastError.isEmpty ? '所有下载源均失败' : lastError}');
    return null;
  }

  Future<bool> _downloadOne(
    String url,
    File target,
    File part,
    void Function(int received, int total, String url) onProgress,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 20)
      ..autoUncompress = false;
    _client = client;
    IOSink? sink;
    try {
      // 断点续传：已下了一部分则带 Range 请求
      var have = await part.exists() ? await part.length() : 0;
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'ShellVideoApp');
      req.headers.set('Accept', '*/*');
      // 安装包本身已压缩，要求原样传输，避免代理 gzip 后 Content-Length 失效
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (have > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$have-');
      final res = await req.close().timeout(const Duration(seconds: 20));
      final code = res.statusCode;
      if (code != 200 && code != 206) {
        AppLog.i('APK HTTP $code: $url');
        await res.drain<void>();
        return false;
      }
      // 服务器不支持续传（返回 200）则从头写
      var append = code == 206 && have > 0;
      if (!append) have = 0;
      var total = 0;
      if (res.contentLength > 0) total = res.contentLength + (append ? have : 0);
      sink = part.openWrite(
        mode: append ? FileMode.append : FileMode.write,
      );
      var received = have;
      var lastReport = 0;
      final sw = Stopwatch()..start();
      await for (final chunk in res) {
        if (_cancelled) break;
        sink.add(chunk);
        received += chunk.length;
        // 进度节流：首片立即上报，之后约 10fps，避免每个分片都触发界面重建
        final ms = sw.elapsedMilliseconds;
        if (lastReport == 0 || ms - lastReport >= 100) {
          lastReport = ms == 0 ? 1 : ms;
          onProgress(received, total, url);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (_cancelled) return false;
      if (total > 0 && received != total) {
        AppLog.i('APK 长度不符 $received/$total: $url');
        return false;
      }
      onProgress(received, total > 0 ? total : received, url);
      // 校验确实是 APK（ZIP）
      if (!await _looksLikeApk(part)) {
        AppLog.i('APK 内容校验失败（非 ZIP/APK）: $url');
        try {
          await part.delete();
        } catch (_) {}
        return false;
      }
      if (await target.exists()) await target.delete();
      await part.rename(target.path);
      return true;
    } catch (e) {
      if (!_cancelled) AppLog.i('APK 下载异常 $url: $e');
      return false;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close(force: true);
      _client = null;
    }
  }
}

/// 通过原生 MethodChannel 拉起系统安装器（FileProvider + ACTION_VIEW）
class ApkInstaller {
  ApkInstaller._();

  static const MethodChannel _ch = MethodChannel('com.daike.shell_video_app/apk_install');

  /// 是否已有「安装未知应用」权限（Android 8.0+ 需用户授权）
  static Future<bool> canInstall() async {
    try {
      return await _ch.invokeMethod<bool>('canInstall') ?? false;
    } catch (e) {
      AppLog.i('ApkInstaller.canInstall: $e');
      return false;
    }
  }

  /// 拉起系统安装界面；成功拉起返回 true
  static Future<bool> install(String apkPath) async {
    try {
      return await _ch.invokeMethod<bool>('install', {'path': apkPath}) ?? false;
    } catch (e) {
      AppLog.i('ApkInstaller.install: $e');
      return false;
    }
  }

  /// 打开系统「安装未知应用」授权页
  static Future<void> openSettings() async {
    try {
      await _ch.invokeMethod('openInstallSettings');
    } catch (e) {
      AppLog.i('ApkInstaller.openSettings: $e');
    }
  }
}