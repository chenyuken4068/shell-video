import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shell_video_app/models/shell_template.dart';
import 'package:shell_video_app/screens/library_screen.dart' show deleteMediaWithThumbnail;
import 'package:shell_video_app/screens/update_screen.dart'
    show compareAppVersions, isRemoteUpdateAvailable;
import 'package:shell_video_app/services/app_settings.dart';
import 'package:shell_video_app/services/composer.dart';
import 'package:shell_video_app/services/longshot_composer.dart';
import 'package:shell_video_app/services/motion_photo_exporter.dart';
import 'package:shell_video_app/services/video_info.dart';

/// 2026-12 版本（3.3.8+394）功能回归测试：
/// 覆盖设置序列化 / 画布与长截图几何 / 动态照片打包 / 视频标签 / 模板资源完整性。
void main() {
  // ── 1. 设置 ────────────────────────────────────────────────
  group('AppSettings', () {
    test('默认值符合设计（原画质/硬件加速/原帧率/cover/light）', () {
      final s = AppSettings();
      expect(s.background, 'white');
      expect(s.quality, Quality.original);
      expect(s.hardware, true);
      expect(s.fps, 0);
      expect(s.autoSaveBg, true);
      expect(s.autoPickBg, true);
      expect(s.bootAnim, true);
      expect(s.contentFit, 'cover');
      expect(s.themeMode, 'light');
      expect(s.updateSource, 'proxy');
      expect(s.tplGroups, isEmpty);
      expect(s.tplHidden, isEmpty);
      expect(s.homeOrder, isEmpty);
      expect(s.homeHidden, isEmpty);
    });

    test('toJson/fromJson 全字段往返', () {
      final s = AppSettings(
        background: 'black',
        quality: Quality.p720,
        hardware: false,
        fps: 60,
        autoSaveBg: false,
        autoPickBg: false,
        bootAnim: false,
        contentFit: 'stretch',
        themeMode: 'dark',
        updateSource: 'direct',
        tplGroups: const ['华为', '小米'],
        tplHidden: const ['三星'],
        homeOrder: const ['tplLib', 'create'],
        homeHidden: const ['recent'],
      );
      final r = AppSettings.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(r.background, 'black');
      expect(r.quality, Quality.p720);
      expect(r.hardware, false);
      expect(r.fps, 60);
      expect(r.autoSaveBg, false);
      expect(r.autoPickBg, false);
      expect(r.bootAnim, false);
      expect(r.contentFit, 'stretch');
      expect(r.themeMode, 'dark');
      expect(r.updateSource, 'direct');
      expect(r.tplGroups, ['华为', '小米']);
      expect(r.tplHidden, ['三星']);
      expect(r.homeOrder, ['tplLib', 'create']);
      expect(r.homeHidden, ['recent']);
    });

    test('旧版本 settings.json（缺新字段）可平滑升级', () {
      final r = AppSettings.fromJson({'background': 'white', 'quality': 'p1080'});
      expect(r.quality, Quality.p1080);
      expect(r.contentFit, 'cover');
      expect(r.autoPickBg, true);
      expect(r.bootAnim, true);
      expect(r.homeOrder, isEmpty);
      expect(r.themeMode, 'light');
      expect(r.updateSource, 'proxy');
    });

    test('非法 quality 字符串回落为 original', () {
      final r = AppSettings.fromJson({'quality': '8k'});
      expect(r.quality, Quality.original);
    });

    test('copyWith 只改指定字段，其余保持不变', () {
      final base = AppSettings(
        quality: Quality.p1080,
        fps: 30,
        contentFit: 'stretch',
        homeOrder: const ['recent'],
        tplHidden: const ['vivo'],
      );
      final next = base.copyWith(quality: Quality.p720, fps: 60);
      expect(next.quality, Quality.p720);
      expect(next.fps, 60);
      expect(next.contentFit, 'stretch');
      expect(next.homeOrder, ['recent']);
      expect(next.tplHidden, ['vivo']);
      expect(next.autoSaveBg, base.autoSaveBg);
    });

    test('展示文案', () {
      expect(AppSettings().bgLabel, '白底');
      expect(AppSettings(background: 'black').bgLabel, '黑底');
      expect(AppSettings(quality: Quality.p720).qualityLabel, '720P');
      expect(AppSettings(hardware: false).hardwareLabel, '软件编码');
      expect(AppSettings(fps: 0).fpsLabel, '原帧率');
      expect(AppSettings(fps: 90).fpsLabel, '90fps');
      expect(AppSettings(themeMode: 'system').themeModeLabel, '跟随系统');
    });

    test('底栏玻璃效果设置已移除：玻璃只保留柔光玻璃（液态玻璃分支与旧字段清理）', () {
      final me = File('lib/screens/me_screen.dart').readAsStringSync();
      final shell = File('lib/widgets/main_shell.dart').readAsStringSync();
      final glass = File('lib/widgets/app_glass.dart').readAsStringSync();
      final settings = File('lib/services/app_settings.dart').readAsStringSync();
      // 设置页不再有入口与三级页
      expect(me.contains('底栏玻璃效果'), isFalse);
      expect(me.contains('_NavGlassPage'), isFalse);
      expect(me.contains('_pickNavGlass'), isFalse);
      expect(me.contains('液态玻璃'), isFalse);
      expect(me.contains('glass_preview_tile'), isFalse);
      // 底栏固定柔光玻璃，没有液态玻璃分支
      expect(shell.contains('sdf_glass_nav'), isFalse);
      expect(shell.contains('SdfGlassNavBar'), isFalse);
      expect(shell.contains('gNavGlass'), isFalse);
      expect(shell.contains('kNavGlassOpacity = 0.02'), isTrue);
      expect(shell.contains('LiquidGlassSettings.matteLight'), isTrue);
      expect(glass.contains('kNavGlassOpacity'), isTrue);
      // 设置模型不再保留 navGlass / navGlassOpacity 字段（旧 settings.json 里的值被忽略）
      expect(settings.contains('navGlass'), isFalse);
    });

    test('首页默认卡片顺序包含创建页全部 5 张卡', () {
      expect(kDefaultHomeOrder, ['create', 'newShell', 'tplLib', 'bgLib', 'recent']);
      for (final k in kDefaultHomeOrder) {
        expect(kHomeCardNames.containsKey(k), isTrue, reason: '缺少名称: $k');
      }
    });
  });

  // ── 2. 模板 / 画布几何 ────────────────────────────────────
  const xiaomi14 = ShellTemplate(
    id: 'builtin_xiaomi14',
    name: '小米14',
    casePath: 'assets/templates/xiaomi14.png',
    caseWidth: 1397,
    caseHeight: 2984,
    screenX: 95,
    screenY: 157,
    screenW: 1198,
    screenH: 2670,
    cornerR: 119,
  );

  group('Composer', () {
    test('qFor：原画受 4096 长边安全上限约束；720P/1080P 按短边封顶', () {
      expect(Composer.qFor(xiaomi14, Quality.original),
          closeTo(4096 / 4422, 0.001));
      final q720 = Composer.qFor(xiaomi14, Quality.p720);
      final q1080 = Composer.qFor(xiaomi14, Quality.p1080);
      expect(q720, lessThanOrEqualTo(1.0));
      expect(q1080, lessThanOrEqualTo(1.0));
      expect(q720, lessThan(q1080));
      expect(q1080, closeTo(1080 / 2487.375, 0.001));
      expect(q720, closeTo(720 / 2487.375, 0.001));
    });

    test('qFor 在所有画质档统一应用 4096 长边上限', () {
      // 构造超长模板：1080P、720P 与原画都应遵守同一 4096 上限。
      final big = ShellTemplate(
        id: 'big',
        name: 'big',
        casePath: '',
        caseWidth: 1000,
        caseHeight: 4000,
        screenX: 20,
        screenY: 20,
        screenW: 960,
        screenH: 3960,
        cornerR: 40,
      );
      expect(Composer.qFor(big, Quality.p1080), lessThanOrEqualTo(1.0));
      expect(Composer.qFor(big, Quality.original), lessThan(1.0));
    });

    test('背景色支持任意 RGB，透明色单独映射', () {
      expect(Composer.colorToFfmpeg(0xFF123ABC), '0x123abc');
      expect(Composer.colorToFfmpeg(0xFFFF0000), '0xff0000');
      expect(Composer.colorToFfmpeg(0xFF000000), '0x000000');
      expect(Composer.colorToFfmpeg(0x00000000), 'black@0.0');
    });

    test('多配色模板逆时针旋转使用自身几何和路径', () {
      const variant = ShellTemplate(
        id: 'variant', name: '其他配色', casePath: 'variant.png',
        caseWidth: 2092, caseHeight: 2630,
        screenX: 904, screenY: 300, screenW: 1000, screenH: 2000,
        cornerR: 80,
      );
      final r = variant.rotatedCounterClockwise('rotated.png');
      expect(r.casePath, 'rotated.png');
      expect(r.caseWidth, 2630);
      expect(r.caseHeight, 2092);
      expect(r.screenX, 300);
      expect(r.screenY, 188);
      expect(r.screenW, 2000);
      expect(r.screenH, 1000);
      expect(r.cornerR, 80);
    });

    test('screenW<=0 的坏模板不崩溃', () async {
      const bad = ShellTemplate(
        id: 'bad',
        name: '坏模板',
        casePath: '',
        caseWidth: 0,
        caseHeight: 0,
        screenX: 0,
        screenY: 0,
        screenW: 0,
        screenH: 0,
        cornerR: 0,
      );
      expect(Composer.qFor(bad, Quality.p1080), 1.0);
      expect(identical(await Composer.videoTemplate(bad), bad), isTrue);
    });
  });

  group('LongshotComposer.layout', () {
    test('长图：画布宽 = 壳宽/0.8，缺口 = 内容高 - 屏幕高', () {
      final L = LongshotComposer.layout(
        template: xiaomi14,
        contentWidth: 1080,
        contentHeight: 9000,
      );
      final canvasW = (1397 / 0.8).roundToDouble(); // 1746
      final s = canvasW / 1397;
      final screenW = 1198 * s;
      final screenH = 2670 * s;
      final contentH = 9000 * screenW / 1080;
      expect(L.canvasW, 1746);
      expect(L.shellScale, closeTo(s, 1e-9));
      expect(L.contentH, closeTo(contentH, 1e-6));
      expect(L.gap, closeTo(contentH - screenH, 1e-6));
      expect(L.cut, closeTo((157 + 2670 * 0.84) * s, 1e-6));
      expect(L.canvasH, closeTo(90 + (2984 * s + (contentH - screenH)) + 90, 1e-6));
    });

    test('内容比屏幕短：缺口为 0 不为负', () {
      final L = LongshotComposer.layout(
        template: xiaomi14,
        contentWidth: 1080,
        contentHeight: 100,
      );
      expect(L.gap, 0);
      expect(L.canvasH, closeTo(90 + 2984 * L.shellScale + 90, 1e-6));
    });

    test('自定义边距 / shellRatio 生效', () {
      final L = LongshotComposer.layout(
        template: xiaomi14,
        contentWidth: 1080,
        contentHeight: 4000,
        shellRatio: 0.9,
        topMargin: 10,
        bottomMargin: 20,
      );
      expect(L.canvasW, (1397 / 0.9).roundToDouble());
      expect(L.topMargin, 10);
      final s = L.shellScale;
      expect(L.canvasH,
          closeTo(10 + L.caseH * s + L.gap + 20, 1e-6));
    });
  });

  // ── 2.1 长截图识别（图片模式自动切长截图）──────────────────────
  group('LongshotComposer.isLongShot', () {
    test('小米 17 Pro / Find X10 Pro Max 屏幕孔（约 2.17）：小米14 长截图 1200×5464 命中', () {
      // 小米 17 Pro：1195×2599；OPPO Find X10 Pro Max（高清）：1804×3922
      for (final hole in [(1195, 2599), (1804, 3922)]) {
        expect(
          LongshotComposer.isLongShot(1200, 5464,
              screenW: hole.$1, screenH: hole.$2),
          isTrue,
          reason: 'hole=$hole',
        );
      }
    });

    test('普通截图 / 普通照片不误判', () {
      // 小米 14 普通截图 1200×2669（≈屏幕孔比例）、9:16 照片 1080×1920、4:3 横图
      expect(LongshotComposer.isLongShot(1200, 2669, screenW: 1195, screenH: 2599),
          isFalse);
      expect(LongshotComposer.isLongShot(1080, 1920, screenW: 1195, screenH: 2599),
          isFalse);
      expect(LongshotComposer.isLongShot(4000, 3000, screenW: 1195, screenH: 2599),
          isFalse);
      // 横版超宽图不按长截图处理
      expect(LongshotComposer.isLongShot(6000, 1000, screenW: 1195, screenH: 2599),
          isFalse);
      // 坏参数不命中
      expect(LongshotComposer.isLongShot(0, 5464, screenW: 1195, screenH: 2599),
          isFalse);
      expect(LongshotComposer.isLongShot(1200, 5464, screenW: 0, screenH: 0),
          isFalse);
    });

    test('阈值：屏幕孔高宽比 ×1.3（2.17 → 2.83）', () {
      // 2.8 倍高宽比（1200×3360）不命中；3.0 倍（1200×3600）命中
      expect(LongshotComposer.isLongShot(1200, 3360, screenW: 1195, screenH: 2599),
          isFalse);
      expect(LongshotComposer.isLongShot(1200, 3600, screenW: 1195, screenH: 2599),
          isTrue);
    });
  });

  // ── 3. 动态照片（实况）打包 ─────────────────────────────────
  group('MotionPhotoExporter.build', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('mp_test_');
    });
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('JPEG 头插入 APP1/XMP，MP4 原样追加在尾部', () async {
      // 伪造一张最小 JPEG（SOI + APP0 + EOI）和一段 mp4
      final jpeg = Uint8List.fromList([
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00,
        0x00, 0x01, 0x00, 0x01, 0x00, 0x00, // APP0
        0xFF, 0xD9, // EOI
      ]);
      final mp4 = Uint8List.fromList(
          List<int>.generate(4096, (i) => i % 251)..setAll(0, [0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70]));
      final jp = '${tmp.path}/cover.jpg';
      final vp = '${tmp.path}/clip.mp4';
      final op = '${tmp.path}/out/live.jpg';
      await File(jp).writeAsBytes(jpeg);
      await File(vp).writeAsBytes(mp4);

      final outPath = await MotionPhotoExporter.build(
          videoPath: vp, jpegPath: jp, outPath: op, coverMs: 1200);
      expect(outPath, op);
      final out = await File(op).readAsBytes();

      // 结构：SOI(2) + APP1(FFE1 + len2 + payload) + 原 JPEG 剩余部分(从第 3 字节起) + MP4
      expect(out[0], 0xFF);
      expect(out[1], 0xD8);
      expect(out[2], 0xFF);
      expect(out[3], 0xE1);
      final segLen = (out[4] << 8) | out[5];
      const prefixLen = 'http://ns.adobe.com/xap/1.0/\x00'.length;
      final xmpLen = segLen - 2 - prefixLen;
      final xmp = utf8.decode(out.sublist(6 + prefixLen, 6 + prefixLen + xmpLen));
      expect(xmp, contains('GCamera:MotionPhoto="1"'));
      expect(xmp, contains('OpCamera:VideoLength="4096"'));
      expect(xmp, contains('Item:Semnatic="MotionPhoto"'.replaceAll('Semnatic', 'Semantic')));
      expect(xmp, contains('Item:Length="4096"'));
      expect(xmp, contains('GCamera:MotionPhotoPresentationTimestampUs="1200000"'));
      expect(xmp, contains('OpCamera:OLivePhotoVersion="2"'));

      // 核对：out = jpeg[0..2] + APP1(2+2+payload) + jpeg[2..] + mp4
      final payloadLen = prefixLen + xmpLen;
      expect(out.length, jpeg.length + 2 + 2 + payloadLen + mp4.length);
      // JPEG 主体：SOI 后紧跟 APP1，再接原 JPEG 第 3 字节起的内容
      final jpegTailStart = 6 + payloadLen;
      expect(out.sublist(jpegTailStart, jpegTailStart + jpeg.length - 2),
          jpeg.sublist(2));
      // MP4 尾部原样
      expect(out.sublist(out.length - mp4.length), mp4);
    });

    test('coverMs=0 时时间戳为 0', () async {
      final jp = '${tmp.path}/c.jpg';
      final vp = '${tmp.path}/c.mp4';
      await File(jp).writeAsBytes([0xFF, 0xD8, 0xFF, 0xD9]);
      await File(vp).writeAsBytes(List<int>.filled(16, 1));
      final op = '${tmp.path}/o.jpg';
      await MotionPhotoExporter.build(videoPath: vp, jpegPath: jp, outPath: op);
      final s = latin1.decode(await File(op).readAsBytes());
      expect(s, contains('MotionPhotoPresentationTimestampUs="0"'));
      expect(s, contains('OpCamera:VideoLength="16"'));
    });
  });

  // ── 4. 视频信息标签 ──────────────────────────────────────
  group('VideoInfo', () {
    test('分辨率标签四档', () {
      String rl(int w, int h) => VideoInfo(
              width: w, height: h, durationSeconds: 0, fps: 30, rotation: 0, hasAudio: true)
          .resolutionLabel;
      expect(rl(3840, 2160), '4K');
      expect(rl(2160, 3840), '4K');
      expect(rl(1920, 1080), '1080P');
      expect(rl(1440, 3200), '1080P');
      expect(rl(720, 1280), '720P');
      expect(rl(480, 854), '标清');
    });

    test('时长标签', () {
      String dl(double s) => VideoInfo(
              width: 1, height: 1, durationSeconds: s, fps: 30, rotation: 0, hasAudio: true)
          .durationLabel;
      expect(dl(0), '00:00');
      expect(dl(65), '01:05');
      expect(dl(600), '10:00');
      expect(dl(3599), '59:59');
      expect(dl(59.6), '01:00');
      expect(dl(-1), '00:00');
      expect(dl(double.nan), '00:00');
    });
  });

  group('版本更新比较', () {
    test('逐段比较语义版本，拒绝旧版本', () {
      expect(compareAppVersions('3.3.10', '3.3.9'), greaterThan(0));
      expect(compareAppVersions('3.3.8', '3.3.8'), 0);
      expect(compareAppVersions('3.3.7', '3.3.8'), lessThan(0));
      expect(isRemoteUpdateAvailable(
        currentVersion: '3.3.12', currentBuild: '399',
        remoteVersion: '3.3.7', remoteBuild: '999'), isFalse);
    });

    test('同版本仅在远程 build 更高时提示更新', () {
      expect(isRemoteUpdateAvailable(
        currentVersion: '3.3.12', currentBuild: '399',
        remoteVersion: '3.3.12', remoteBuild: '400'), isTrue);
      expect(isRemoteUpdateAvailable(
        currentVersion: '3.3.12', currentBuild: '399',
        remoteVersion: '3.3.8', remoteBuild: '394'), isFalse);
      expect(isRemoteUpdateAvailable(
        currentVersion: '3.3.12', currentBuild: '399',
        remoteVersion: '3.3.13', remoteBuild: '1'), isTrue);
    });
  });

  group('作品删除', () {
    test('删除媒体时同步删除同名 jpg 缩略图', () async {
      final tmp = await Directory.systemTemp.createTemp('delete_media_');
      try {
        final media = File(p.join(tmp.path, 'work.mp4'));
        final thumb = File(p.join(tmp.path, 'work.jpg'));
        await media.writeAsBytes([1, 2, 3]);
        await thumb.writeAsBytes([4, 5]);
        await deleteMediaWithThumbnail(media.path);
        expect(await media.exists(), isFalse);
        expect(await thumb.exists(), isFalse);
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    });

    test('原图为 jpg 时不会把同一路径删除两次', () async {
      final tmp = await Directory.systemTemp.createTemp('delete_jpg_');
      try {
        final media = File(p.join(tmp.path, 'work.jpg'));
        await media.writeAsBytes([1]);
        await deleteMediaWithThumbnail(media.path);
        expect(await media.exists(), isFalse);
      } finally {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      }
    });
  });

  // ── 5. 模板资源完整性（离线可验证的数据一致性）──────────────
  group('模板资源完整性', () {
    late Directory root;
    setUpAll(() {
      var d = Directory.current;
      // 允许从任意 cwd 运行：向上找含 pubspec.yaml 的目录
      while (!File('${d.path}/pubspec.yaml').existsSync() && d.parent.path != d.path) {
        d = d.parent;
      }
      root = d;
    });

    test('index.json 内置模板文件存在且屏幕框在图内', () {
      final idx = jsonDecode(
          File('${root.path}/assets/templates/index.json').readAsStringSync());
      final list = (idx is Map ? idx['templates'] : idx) as List;
      expect(list.length, 2);
      for (final t in list) {
        final f = File('${root.path}/assets/templates/${t['file']}');
        expect(f.existsSync(), isTrue, reason: '缺少壳图 ${t['file']}');
        final sz = _pngSize(f.readAsBytesSync());
        expect(t['x'] >= 0 && t['y'] >= 0, isTrue);
        expect(t['x'] + t['w'] <= sz.$1, isTrue, reason: '${t['id']} 屏幕框超宽');
        expect(t['y'] + t['h'] <= sz.$2, isTrue, reason: '${t['id']} 屏幕框超高');
        expect(t['r'] <= (t['w'] < t['h'] ? t['w'] : t['h']) ~/ 2, isTrue);
      }
      // vivo X500 Pro Max：已从内置迁到高清模板库（正面图按屏幕孔居中，正反图整壳居中）
      final hd0 = jsonDecode(
          File('${root.path}/assets/hd_templates.json').readAsStringSync()) as Map;
      final x5pm = (hd0['models'] as Map)['vivo_vivox500promax'] as Map?;
      expect(x5pm, isNotNull);
      expect((x5pm!['colors'] as Map).length, 8);
      for (final e in (x5pm['colors'] as Map).entries) {
        final tid = '${e.key}';
        final isFront = tid.endsWith('_front');
        expect((e.value as Map)['wrapCase'] == true, isFront ? isFalse : isTrue,
            reason: '$tid wrapCase 不正确');
      }
    });

    test('HD 清单：45 个机型包存在、大小与清单一致、包内配色图与几何匹配', () {
      final hd = jsonDecode(
          File('${root.path}/assets/hd_templates.json').readAsStringSync()) as Map;
      final models = hd['models'] as Map<String, dynamic>;
      expect(models.length, 47);
      var colors = 0;
      for (final e in models.entries) {
        final zp = File('${root.path}/hd/${e.value['zip']}');
        expect(zp.existsSync(), isTrue, reason: '缺少 ${e.value['zip']}');
        final bytes = zp.readAsBytesSync();
        expect(bytes.length, e.value['size'], reason: '${e.key} 大小与清单不符');
        final decoded = ZipDecoder().decodeBytes(bytes, verify: true);
        final byName = <String, ArchiveFile>{
          for (final f in decoded.files) if (f.isFile) p.basename(f.name): f,
        };
        for (final c in (e.value['colors'] as Map).entries) {
          colors++;
          final g = c.value as Map;
          final entry = byName[g['file']];
          expect(entry != null, isTrue, reason: '${e.key} 包内缺少 ${g['file']}');
          final sz = _pngSize(entry!.readBytes() ?? const <int>[]);
          expect(g['x'] >= 0 && g['y'] >= 0, isTrue);
          expect(g['x'] + g['w'] <= sz.$1, isTrue, reason: '${c.key} 超宽');
          expect(g['y'] + g['h'] <= sz.$2, isTrue, reason: '${c.key} 超高');
          expect(g['r'] <= (g['w'] < g['h'] ? g['w'] : g['h']) ~/ 2, isTrue,
              reason: '${c.key} 圆角过大');
        }
      }
      expect(colors, 269);
    });

    test('颜色变体表：基准色在变体表内、每个变体都有展示图且都在 HD 或内置清单中', () {
      final src = File('${root.path}/lib/services/template_colors.dart').readAsStringSync();
      final hd = jsonDecode(
          File('${root.path}/assets/hd_templates.json').readAsStringSync()) as Map;
      final hdIds = <String>{
        for (final m in (hd['models'] as Map).values)
          for (final c in (m['colors'] as Map).keys) 'builtin_$c'
      };
      final idx = jsonDecode(
          File('${root.path}/assets/templates/index.json').readAsStringSync());
      for (final t in ((idx is Map ? idx['templates'] : idx) as List)) {
        hdIds.add('builtin_${t['id']}');
      }
      final blocks = RegExp(r"'(builtin_[a-z0-9_]+)':\s*\[(.*?)\]\s*,", dotAll: true)
          .allMatches(src);
      var groups = 0, variants = 0;
      for (final b in blocks) {
        final key = b.group(1)!;
        final ids = RegExp(r"ColorVariant\('([^']+)',\s*'([^']+)',\s*0x")
            .allMatches(b.group(2)!)
            .map((m) => m.group(2)!)
            .toList();
        if (ids.isEmpty) continue;
        groups++;
        expect(ids.contains(key), isTrue, reason: '基准色应在变体表内: $key');
        for (final id in ids) {
          variants++;
          expect(hdIds.contains(id), isTrue, reason: '$id 不在 HD 清单');
          expect(src.contains("'$id': '"), isTrue, reason: '$id 缺少展示图映射');
          final f = File('${root.path}/assets/templates/'
              '${id.replaceFirst('builtin_', '')}_display.webp');
          expect(f.existsSync(), isTrue, reason: '缺少展示图文件 $id');
        }
      }
      expect(groups, 41);
      expect(variants, 261);
    });

    test('异常双机配色不开放切换，幽灵机型入口已移除', () {
      final colors = File('${root.path}/lib/services/template_colors.dart').readAsStringSync();
      final variants = RegExp(r"ColorVariant\('[^']+',\s*'([^']+)'")
          .allMatches(colors).map((m) => m.group(1)!).toSet();
      expect(variants.contains('builtin_redmi_k70_c4'), isFalse);
      expect(variants.contains('builtin_redmi_k70_c5'), isFalse);
      expect(variants.contains('builtin_redmi_k70_c6'), isTrue);
      final models = File('${root.path}/lib/screens/tpl_library_screen.dart').readAsStringSync();
      expect(models.contains('builtin_huawei_pura90_promax'), isFalse);
    });

    test('普通视频和实况导出均携带背景色与 contentStretch', () {
      final src = File('${root.path}/lib/screens/compose_screen.dart').readAsStringSync();
      final calls = RegExp(r'Composer\.composeVideo\([\s\S]*?onProgress:')
          .allMatches(src).map((m) => m.group(0)!).toList();
      expect(calls.length, 2);
      for (final call in calls) {
        expect(call, contains('background: _backgroundFfmpegColor'));
        expect(call, contains("contentStretch: gContentFit.value == 'stretch'"));
      }
      expect(src, contains('HdTemplates.buildTemplate(v.templateId)'));
      // 切色后 _activeTemplate 必须换成新配色（横屏用旋转稿/横版原图，竖屏用竖版基准）
      expect(src, contains('_activeTemplate = _landscape'));
      expect(src, contains('(land ?? wideBase ?? resolved)'));
    });

    test('合成台预览与导出共用 contentFit 设置并随设置刷新', () {
      final src = File('${root.path}/lib/screens/compose_screen.dart').readAsStringSync();
      expect(src, contains("gContentFit.value == 'stretch' ? BoxFit.fill : BoxFit.cover"));
      expect(src, contains('gContentFit.addListener(_onContentFitChanged)'));
      expect(src, contains('gContentFit.removeListener(_onContentFitChanged)'));
      expect(RegExp(r'fit: _previewContentFit,').allMatches(src).length, 3);
    });

    test('长截图素材：图片模式自动切长截图模式，预览/导出用当前配色竖版模板', () {
      final src = File('${root.path}/lib/screens/compose_screen.dart').readAsStringSync();
      expect(src, contains('LongshotComposer.isLongShot('));
      expect(src, contains('_enterLongMode(notify: true)'));
      expect(src, contains('ShellTemplate get _longTemplate'));
      // 长截图画布大小可调（默认 125% 对应原 shellRatio 0.8），预览/导出都走 _longShellRatio
      final longCalls = RegExp(r'LongshotComposer\.compose\([\s\S]*?shellRatio: _longShellRatio,')
          .allMatches(src).map((m) => m.group(0)!).toList();
      expect(longCalls.length, 2);
      for (final call in longCalls) {
        expect(call, contains('template: _longTemplate,'));
        expect(call, isNot(contains('template: widget.template,')));
      }
      // 换色后预览要重算
      expect(src, contains('_longTemplate.casePath,'));
    });

    test('启动不再弹更新弹窗，版本更新内容保留在「版本更新」页', () {
      final shell = File('${root.path}/lib/widgets/main_shell.dart').readAsStringSync();
      expect(shell.contains('_checkFirstLaunch'), isFalse);
      expect(shell.contains('新版本 \$version'), isFalse);
      expect(shell.contains('changelog_'), isFalse);
      final update = File('${root.path}/lib/screens/update_screen.dart').readAsStringSync();
      expect(update.contains('_changelog'), isTrue);
      expect(update.contains('本版本更新内容'), isTrue);
      final manifest = jsonDecode(File('${root.path}/version.json').readAsStringSync());
      expect(manifest['version'], '3.3.16');
      expect(manifest['build'], '416');
    });

    test('展示图映射覆盖 162 个文件（含两张原图回退），无死链', () {
      final src = File('${root.path}/lib/services/template_colors.dart').readAsStringSync();
      final map = RegExp(r"'(builtin_[a-z0-9_]+)':\s*'([^']+\.(?:png|webp))'")
          .allMatches(src)
          .toList();
      expect(map.length, 270);
      for (final m in map) {
        final f = File('${root.path}/${m.group(2)}');
        expect(f.existsSync(), isTrue, reason: '死链 ${m.group(2)}');
      }
    });
  });
}

/// 读取 PNG 头里的宽高（最小实现，避免测试层依赖解码器）
(int, int) _pngSize(List<int> b) {
  if (b.length < 24 ||
      b[0] != 0x89 ||
      b[1] != 0x50 ||
      b[2] != 0x4E ||
      b[3] != 0x47) {
    throw StateError('不是 PNG');
  }
  final w = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
  final h = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
  return (w, h);
}