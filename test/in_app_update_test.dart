import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/services/app_update.dart';

/// 构造一段以 ZIP 头（PK\x03\x04）开头的假 APK 数据
Uint8List _fakeApk([int size = 200000]) {
  final b = Uint8List(size);
  b[0] = 0x50;
  b[1] = 0x4B;
  b[2] = 0x03;
  b[3] = 0x04;
  for (var i = 4; i < size; i++) {
    b[i] = i % 251;
  }
  return b;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathCh = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tmp;

  setUp(() async {
    // TestWidgetsFlutterBinding 默认拦截所有 HttpClient（一律返回 400），
    // 这里要用本机 HttpServer 验证真实下载链路，解除拦截。
    HttpOverrides.global = null;
    tmp = await Directory.systemTemp.createTemp('update_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathCh, (call) async => tmp.path);
    // 清理下载目录（每个用例独立）
    final dir = Directory('${tmp.path}/updates');
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathCh, null);
    try {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    } catch (_) {}
  });

  group('ApkDownloader 文件名与缓存', () {
    test('fileNameFor：版本号生成安全文件名', () {
      expect(ApkDownloader.fileNameFor('3.3.21'), 'ShellVideo_3.3.21.apk');
      expect(ApkDownloader.fileNameFor('v3.3/21 beta'), 'ShellVideo_v3.3_21_beta.apk');
      expect(ApkDownloader.fileNameFor(''), 'ShellVideo_latest.apk');
    });

    test('cachedApk：不存在返回 null；写入完整 APK 后可命中；clearCache 清掉', () async {
      expect(await ApkDownloader.cachedApk('9.9.9'), isNull);
      final dir = await ApkDownloader.updatesDir();
      expect(dir.path.endsWith('updates'), isTrue);
      final f = File('${dir.path}/${ApkDownloader.fileNameFor('9.9.9')}');
      await f.writeAsBytes(_fakeApk(4096));
      final hit = await ApkDownloader.cachedApk('9.9.9');
      expect(hit, isNotNull);
      expect(hit!.existsSync(), isTrue);
      expect(await hit.length(), 4096);
      await ApkDownloader.clearCache('9.9.9');
      expect(await f.exists(), isFalse);
      expect(await ApkDownloader.cachedApk('9.9.9'), isNull);
    });

    test('cachedApk：HTML 错误页（非 ZIP 头）不算有效安装包', () async {
      final dir = await ApkDownloader.updatesDir();
      final f = File('${dir.path}/${ApkDownloader.fileNameFor('9.9.8')}');
      await f.writeAsString('<html>Proxy error</html>');
      expect(await ApkDownloader.cachedApk('9.9.8'), isNull);
    });
  });

  group('ApkDownloader 下载', () {
    late HttpServer server;
    late String base;
    final apk = _fakeApk(300000);

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        final res = req.response;
        final path = req.uri.path;
        if (path == '/html') {
          // 模拟代理返回 200 但内容是错误页
          res.headers.contentType = ContentType.html;
          res.write('<html>rate limited</html>');
          await res.close();
          return;
        }
        if (path == '/error') {
          res.statusCode = 502;
          res.write('bad gateway');
          await res.close();
          return;
        }
        if (path != '/apk') {
          res.statusCode = 404;
          await res.close();
          return;
        }
        // 支持 Range 续传
        final range = req.headers.value(HttpHeaders.rangeHeader);
        if (range != null && range.startsWith('bytes=')) {
          final start = int.parse(range.substring(6).split('-').first);
          final rest = apk.sublist(start);
          res.statusCode = 206;
          res.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-${apk.length - 1}/${apk.length}');
          res.headers.contentLength = rest.length;
          res.add(rest);
          await res.close();
          return;
        }
        res.headers.contentType = ContentType.binary;
        res.contentLength = apk.length;
        // 分几段写，产生多次进度回调
        const chunk = 60000;
        for (var i = 0; i < apk.length; i += chunk) {
          res.add(apk.sublist(i, i + chunk > apk.length ? apk.length : i + chunk));
          await res.flush();
        }
        await res.close();
      });
    });

    tearDown(() async {
      await server.close(force: true);
    });

    test('首次地址返回错误页 → 校验非 ZIP 后回退下一地址，下完并报告进度', () async {
      final task = ApkDownloader();
      final progress = <(int, int, String)>[];
      final file = await task.download(
        urls: ['$base/html', '$base/apk'],
        fileName: 'ShellVideo_1.0.0.apk',
        onProgress: (r, t, u) => progress.add((r, t, u)),
      );
      expect(file, isNotNull);
      final got = await file!.readAsBytes();
      expect(got.length, apk.length);
      expect(got, apk);
      expect(progress.isNotEmpty, isTrue);
      expect(progress.last.$1, apk.length);
      expect(progress.last.$2, apk.length);
      expect(progress.last.$3, '$base/apk');
      // .part 临时文件已重命名清理
      expect(await File('${file.path}.part').exists(), isFalse);
    });

    test('第一个地址 502 → 自动回退到第二个地址', () async {
      final task = ApkDownloader();
      final file = await task.download(
        urls: ['$base/error', '$base/apk'],
        fileName: 'ShellVideo_1.0.1.apk',
        onProgress: (_, _, _) {},
      );
      expect(file, isNotNull);
      expect(await file!.length(), apk.length);
    });

    test('全部失败返回 null，不留下伪装成安装包的文件', () async {
      final task = ApkDownloader();
      final file = await task.download(
        urls: ['$base/error', '$base/html'],
        fileName: 'ShellVideo_1.0.2.apk',
        onProgress: (_, _, _) {},
      );
      expect(file, isNull);
      final dir = await ApkDownloader.updatesDir();
      expect(await File('${dir.path}/ShellVideo_1.0.2.apk').exists(), isFalse);
      expect(await ApkDownloader.cachedApk('1.0.2'), isNull);
    });

    test('断点续传：已有半截 .part 时带 Range 请求，只补剩余部分', () async {
      final dir = await ApkDownloader.updatesDir();
      final name = ApkDownloader.fileNameFor('2.0.0');
      final part = File('${dir.path}/$name.part');
      const half = 120000;
      await part.writeAsBytes(apk.sublist(0, half), flush: true);
      final task = ApkDownloader();
      final progress = <int>[];
      final file = await task.download(
        urls: ['$base/apk'],
        fileName: name,
        onProgress: (r, _, _) => progress.add(r),
      );
      expect(file, isNotNull);
      final got = await file!.readAsBytes();
      expect(got.length, apk.length);
      expect(got, apk);
      // 进度从已下载的 half 起算，不会从头再来
      expect(progress.first, greaterThanOrEqualTo(half));
    });

    test('下载中取消：返回 null 且 cancelled=true，保留 .part 供下次续传', () async {
      final slow = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final firstChunk = Completer<void>();
      slow.listen((req) async {
        final res = req.response;
        res.headers.contentType = ContentType.binary;
        res.contentLength = apk.length;
        res.add(apk.sublist(0, 50000));
        await res.flush();
        if (!firstChunk.isCompleted) firstChunk.complete();
        // 挂起连接等待客户端取消
        await Future<void>.delayed(const Duration(seconds: 5));
        try {
          await res.close();
        } catch (_) {}
      });
      final task = ApkDownloader();
      final started = Completer<void>();
      final fut = task.download(
        urls: ['http://127.0.0.1:${slow.port}/apk'],
        fileName: 'ShellVideo_2.1.0.apk',
        onProgress: (r, _, _) {
          if (r > 0 && !started.isCompleted) started.complete();
        },
      );
      await started.future.timeout(const Duration(seconds: 5));
      task.cancel();
      final file = await fut.timeout(const Duration(seconds: 5));
      expect(file, isNull);
      expect(task.cancelled, isTrue);
      await slow.close(force: true);
    });
  });

  group('应用内更新接入（源码/清单断言）', () {
    test('版本更新页：App 内下载 + 安装按钮状态，保留国内代理默认源', () {
      final src = File('lib/screens/update_screen.dart').readAsStringSync();
      expect(src.contains("import '../services/app_update.dart';"), isTrue);
      // 不再跳浏览器
      expect(src.contains('url_launcher'), isFalse);
      expect(src.contains('launchUrl'), isFalse);
      // 默认国内代理 + 代理失败回退直链
      expect(src.contains("String _source = 'proxy';"), isTrue);
      expect(src.contains("_source == 'direct' ? raw : proxiedUrl(raw)"), isTrue);
      expect(src.contains('if (preferred != raw) urls.add(raw);'), isTrue);
      // 按钮四态：下载更新 / 下载中取消 / 立即安装 / 检测更新
      expect(src.contains("label = '下载更新';"), isTrue);
      expect(src.contains('· 点击取消'), isTrue);
      expect(src.contains("'立即安装'"), isTrue);
      expect(src.contains("'正在拉起安装…'"), isTrue);
      expect(src.contains("label = '检测更新';"), isTrue);
      // 下载卡片 + 进度 + 安装权限引导
      expect(src.contains('_downloadCard()'), isTrue);
      expect(src.contains('LinearProgressIndicator('), isTrue);
      expect(src.contains('ApkDownloader.cachedApk('), isTrue);
      expect(src.contains('ApkInstaller.canInstall()'), isTrue);
      expect(src.contains('ApkInstaller.install(path)'), isTrue);
      expect(src.contains('ApkInstaller.openSettings()'), isTrue);
      // 从授权页返回自动继续安装
      expect(src.contains('with WidgetsBindingObserver'), isTrue);
      expect(src.contains('didChangeAppLifecycleState'), isTrue);
    });

    test('Android 原生：安装权限、FileProvider 与 apk_install 通道', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest.contains('android.permission.REQUEST_INSTALL_PACKAGES'), isTrue);
      expect(manifest.contains('androidx.core.content.FileProvider'), isTrue);
      expect(manifest.contains(r'android:authorities="${applicationId}.fileprovider"'), isTrue);
      expect(manifest.contains('@xml/file_paths'), isTrue);
      final paths =
          File('android/app/src/main/res/xml/file_paths.xml').readAsStringSync();
      expect(paths.contains('<cache-path'), isTrue);
      expect(paths.contains('path="updates/"'), isTrue);
      final kt = File(
              'android/app/src/main/kotlin/com/daike/shell_video_app/MainActivity.kt')
          .readAsStringSync();
      expect(kt.contains('com.daike.shell_video_app/apk_install'), isTrue);
      expect(kt.contains('canRequestPackageInstalls'), isTrue);
      expect(kt.contains('FileProvider.getUriForFile'), isTrue);
      expect(kt.contains('application/vnd.android.package-archive'), isTrue);
      expect(kt.contains('ACTION_MANAGE_UNKNOWN_APP_SOURCES'), isTrue);
      expect(kt.contains('FLAG_GRANT_READ_URI_PERMISSION'), isTrue);
    });
  });
}