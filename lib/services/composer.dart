import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffmpeg_kit_flutter_video/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_video/return_code.dart';

import '../models/shell_template.dart';
import 'app_log.dart';
import 'app_settings.dart' show imageQualityMaxEdge;
import 'corner_mask.dart';
import 'image_utils.dart';
import 'video_info.dart';

/// 输出画质档位
enum Quality { original, p1080, p720 }

/// FFmpeg 合成引擎：视频合入手机壳
class Composer {
  /// 把 Flutter ARGB 色值转换为 FFmpeg color 滤镜参数。
  /// 保留旧版 white/black/transparent 字符串兼容性由 [_resolveBackground] 处理。
  static String colorToFfmpeg(int argb) {
    final a = (argb >> 24) & 0xFF;
    if (a == 0) return 'black@0.0';
    final rgb = argb & 0xFFFFFF;
    return '0x${rgb.toRadixString(16).padLeft(6, '0')}';
  }

  static String _resolveBackground(String background) {
    if (background == 'white' || background == 'black') return background;
    if (background == 'transparent') return 'black@0.0';
    if (RegExp(r'^0x[0-9a-fA-F]{6}$').hasMatch(background) ||
        background == 'black@0.0') {
      return background;
    }
    return 'white';
  }

  /// 合成带壳视频
  /// [onProgress] 0.0 ~ 1.0
  /// [ratio] 屏占比：屏幕占成品画布比例（<1 时画布=屏幕/ratio 四周留白，默认 1=原壳尺寸）
  /// [canvasRatio] 画布宽高比（如 9/16、16/9、3/4、4/3、1/1.414、1.414/1；0=按屏占比自然比例）
  /// [bgImagePath] 背景图（等比 cover 铺画布，可缩放/偏移）；为空时用 [background] 纯色
  static Future<void> composeVideo({
  /// true = 拉伸贴合屏幕孔（不保持宽高比）
  bool contentStretch = false,
    required ShellTemplate template,
    required String videoPath,
    required VideoInfo info,
    required String outputPath,
    String background = 'white',
    bool hardware = false,
    bool landscape = false,
    Quality quality = Quality.original,
    /// 导出帧率；0 = 用视频探测帧率
    int fpsOverride = 0,
    /// 裁剪起点（秒）
    double trimStartSec = 0,
    /// 裁剪时长（秒）：0 = 到结尾
    double trimDurationSec = 0,
    /// 实况动态照片：强制 H.264（Android 解析动态照片只认 H.264）
    bool motionPhoto = false,
    double ratio = 1.0,
    double canvasRatio = 0,
    String? bgImagePath,
    /// 背景高斯模糊开关与强度（sigma 2~40）
    bool bgBlur = false,
    double bgBlurSigma = 18,
    double bgScale = 1.0,
    double bgDx = 0,
    double bgDy = 0,
    void Function(double progress, String speed)? onProgress,
    void Function(String log)? onLog,
    double shellDx = 0,
  double shellDy = 0,
  /// 内容旋转 90° 次数：1=顺时针，3=逆时针（0=不转）
  int contentQuarterTurns = 0,
}) async {
    // 视频合成：R 角裁切（贴合壳圆角防裸露）+ 画面四边各裁 2px 去边缘绿线
    final maskPath = await _maskFor(template, template.screenW, template.screenH, 1.0);

    // 背景透明：画布用全透明色（PNG 输出保留 alpha），否则会变成白底
    final bgColor = _resolveBackground(background);
    final duration = info.durationSeconds.isFinite && info.durationSeconds > 0
        ? info.durationSeconds
        : 60.0;
    final fps = fpsOverride > 0
        ? fpsOverride.toDouble()
        : (info.fps.isFinite && info.fps > 0 && info.fps <= 240
            ? info.fps
            : 30.0);

    final scaleQuality = switch (quality) {
      Quality.original => 'trunc(iw/2)*2:trunc(ih/2)*2',
      // videoTemplate 已按短边缩模板；这里只按长边封顶且不向上放大。
      Quality.p1080 =>
        landscape ? 'min(iw\\,1920):-2' : '-2:min(ih\\,1920)',
      Quality.p720 =>
        landscape ? 'min(iw\\,1280):-2' : '-2:min(ih\\,1280)',
    };

    // 画布：默认 = 壳图 + 四周各扩短边1%（合计2%）外扩区背景色；
    // 屏占比模式 = 屏幕/ratio（≥壳尺寸），壳在画布内居中
    // 画布 = 壳框 ÷ 缩放 × 110%；壳框 = 屏幕框每边外扩「屏幕框宽 × 6%」
    // （ratio = 设计壳缩放 25%~100%：100% 时壳占画布 91%，四周留 10% 余量不会出框）
    final shellPad = (template.screenW * 0.06).round();
    // 正反/多机并排模板（wrapCase）：画布以整张壳图居中（完整显示背面+正面）；
    // 普通模板：画布以屏幕孔居中（原逻辑）
    final shellW = template.wrapCase
        ? template.caseWidth + shellPad * 2
        : template.screenW + shellPad * 2;
    final shellH = template.wrapCase
        ? template.caseHeight + shellPad * 2
        : template.screenH + shellPad * 2;
    var cw = 0, ch = 0, ccx = 0, ccy = 0;
    {
      var bw = shellW / ratio * 1.1;
      var bh = shellH / ratio * 1.1;
      // 画布比例：横屏取倒数（9:16 → 16:9）
      final cr = _canvasRatioFor(template, canvasRatio);
      if (cr > 0) {
        if (bw / bh > cr) {
          bh = bw / cr;
        } else {
          bw = bh * cr;
        }
      }
      cw = bw.round();
      ch = bh.round();
      if (cw.isOdd) cw += 1;
      if (ch.isOdd) ch += 1;
      // 壳（= 屏幕框每边外扩 shellPad）在画布居中 → 反推壳图左上角位置
      ccx = template.wrapCase
          ? (((cw - shellW) / 2).round() + shellPad + shellDx).round()
          : (((cw - shellW) / 2).round() - (template.screenX - shellPad) + shellDx).round();
      ccy = template.wrapCase
          ? (((ch - shellH) / 2).round() + shellPad + shellDy).round()
          : (((ch - shellH) / 2).round() - (template.screenY - shellPad) + shellDy).round();
      _logGeom('视频合成', template, cw, ch, ccx, ccy,
          shellDx: shellDx, shellDy: shellDy,
          extra: 'ratio=$ratio canvasRatio=$canvasRatio bg=$background');
    }

    final filter = StringBuffer()
      ..write('[0:v]${contentQuarterTurns == 1 ? 'transpose=1,' : contentQuarterTurns == 3 ? 'transpose=2,' : ''}'
          '${contentStretch ? 'scale=${template.screenW}:${template.screenH}:flags=bicubic,' : 'scale=${template.screenW + 4}:${template.screenH + 4}:flags=bicubic:force_original_aspect_ratio=increase,crop=${template.screenW}:${template.screenH}:((iw-${template.screenW})/2):((ih-${template.screenH})/2),'}'
          'setsar=1,format=rgba[v0];')
      ..write('[2:v]format=gray[mask];')
      ..write('[v0][mask]alphamerge[va];');

    // ── 背景层：背景图等比 cover 铺画布（可缩放/偏移，壳外永不露白）/ 纯色 ──
    final bgInputs = <String>[];
    if (bgImagePath != null) {
      final (iw, ih) = await imageSize(bgImagePath);
      final cover = math.max(cw / iw, ch / ih);
      final f = cover * bgScale.clamp(1.0, 5.0);
      var fw = (iw * f).round();
      var fh = (ih * f).round();
      if (fw.isOdd) fw += 1;
      if (fh.isOdd) fh += 1;
      var ox = (((cw - fw) / 2) + bgDx).round();
      var oy = (((ch - fh) / 2) + bgDy).round();
      final minOx = cw - fw;
      final minOy = ch - fh;
      if (ox < minOx) ox = minOx;
      if (ox > 0) ox = 0;
      if (oy < minOy) oy = minOy;
      if (oy > 0) oy = 0;
      filter
        ..write('color=c=white:s=${cw}x$ch:'
            'd=$duration[base];')
        ..write('[3:v]scale=$fw:$fh:force_original_aspect_ratio=disable,'
            '${bgBlur && bgBlurSigma > 0 ? 'gblur=sigma=${(bgBlurSigma * cw / 360.0).toStringAsFixed(1)},' : ''}setsar=1,format=rgba[bgv];')
        ..write('[base][bgv]overlay=$ox:$oy:format=auto[bg];');
      bgInputs.add('-i');
      bgInputs.add(_q(bgImagePath));
    } else {
      filter.write('color=c=$bgColor:s=${cw}x$ch:'
          'd=$duration[bg];');
    }

    // ── 内容贴屏幕 → 壳最后画（盖住内容圆弧外扩）──
    filter
      ..write('[bg][va]overlay=${ccx + template.screenX}:${ccy + template.screenY}:'
          'format=auto[bgv];')
      ..write('[bgv][1:v]overlay=$ccx:$ccy:format=auto,format=yuv420p[pre];')
      ..write('[pre]scale=$scaleQuality,setsar=1[vout]');

    final base = [
      '-y',
      '-hwaccel', 'auto',
      // 裁剪：-ss 放在 -i 之前（输入定位，快速且准确）
      if (trimStartSec > 0)
        ...['-ss', trimStartSec.toStringAsFixed(3)],
      '-i', _q(videoPath),
      '-i', _q(template.casePath),
      '-i', _q(maskPath),
      ...bgInputs,
      '-filter_complex', "'$filter'",
      '-map', '[vout]',
      '-map', '0:a?',
      '-r', fps.round().toString(),
      '-c:a', 'aac',
      '-b:a', '160k',
      // 裁剪时长（-t 在输入之后 = 限制输出时长）
      if (trimDurationSec > 0)
        ...['-t', trimDurationSec.toStringAsFixed(3)],
      '-movflags', '+faststart',
      // 输出进度到 stdout，SDK 据此触发 Statistics 回调（否则进度恒为 0/100）
      '-progress', 'pipe:1',
    ];

    final ok = await _encodeVideo(
      base: base,
      outputPath: outputPath,
      duration: duration,
      preferHardware: hardware,
      motionPhoto: motionPhoto,
      onProgress: onProgress,
      onLog: onLog,
    );
    if (!ok) {
      onLog?.call('[滤镜] $filter');
      throw Exception('视频合成失败');
    }
    // 抽第一帧缩略图（同名 .jpg）：校验文件存在，失败重试一次
    try {
      final thumb = outputPath.replaceAll(RegExp(r'\.mp4$'), '.jpg');
      for (var i = 0; i < 2; i++) {
        await FFmpegKit.execute(
          '-y -i "${outputPath.replaceAll('"', '"')}" -vframes 1 -q:v 3 "${thumb.replaceAll('"', '"')}"',
        );
        if (File(thumb).existsSync()) break;
      }
    } catch (_) {}
  }

  /// 遮罩：D 型屏（有独立右侧圆角）用壳图真实 alpha 外框裁切；其它用圆角遮罩
  static Future<String> _maskFor(ShellTemplate t, int outW, int outH, double k) async {
    if (t.cornerR2 > 0) {
      // D 型屏：用壳图屏幕孔的真实 alpha 当遮罩（= 真实 r 角轮廓，绝不溢出）
      final m = await CornerMask.fromCaseImage(
          t.casePath, t.screenX, t.screenY, t.screenW, t.screenH, outW, outH);
      if (m.isNotEmpty) return m;
    }
    final rl = (t.cornerR * k).round();
    final rr = (t.rightCornerR * k).round();
    // 横屏模板是竖屏模板逆时针转 90°：原左边（cornerR）变成下边，
    // 原右边（rightCornerR）变成上边 → 圆角遮罩按「上/下」分，不能再按「左/右」分，
    // 否则一边多裁、一边圆角露边。
    if (t.rotatedCcw) {
      return CornerMask.ensureTopBottom(outW, outH, rr, rl);
    }
    return CornerMask.ensure(outW, outH, rl, rr);
  }



  /// 抽取 [atSecond] 时刻合成一张带壳截图
  static Future<String> composeScreenshot({
  /// true = 拉伸贴合屏幕孔（不保持宽高比）
  bool contentStretch = false,
    required ShellTemplate template,
    required String videoPath,
    required double atSecond,
    required String outputPath,
    String background = 'white',
    bool landscape = false,
    double ratio = 1.0,
    double canvasRatio = 0,
    String? bgImagePath,
    /// 背景高斯模糊开关与强度（sigma 2~40）
    bool bgBlur = false,
    double bgBlurSigma = 18,
    double bgScale = 1.0,
    double bgDx = 0,
    double bgDy = 0,
    int contentQuarterTurns = 0,
}) async {
    final maskPath = await _maskFor(template, template.screenW, template.screenH, 1.0);
    // 背景透明：画布用全透明色（PNG 输出保留 alpha），否则会变成白底
    final bgColor = _resolveBackground(background);

    // 画布：默认 = 壳 + 四周各扩短边1%；屏占比模式 = 屏幕/ratio，壳居中
    // 画布 = 壳框 ÷ 缩放 × 110%；壳框 = 屏幕框每边外扩「屏幕框宽 × 6%」
    // （ratio = 设计壳缩放 25%~100%：100% 时壳占画布 91%，四周留 10% 余量不会出框）
    final shellPad = (template.screenW * 0.06).round();
    final shellW = template.wrapCase
        ? template.caseWidth + shellPad * 2
        : template.screenW + shellPad * 2;
    final shellH = template.wrapCase
        ? template.caseHeight + shellPad * 2
        : template.screenH + shellPad * 2;
    var cw = 0, ch = 0, ccx = 0, ccy = 0;
    {
      var bw = shellW / ratio * 1.1;
      var bh = shellH / ratio * 1.1;
      // 画布比例：横屏取倒数（9:16 → 16:9）
      final cr = _canvasRatioFor(template, canvasRatio);
      if (cr > 0) {
        if (bw / bh > cr) {
          bh = bw / cr;
        } else {
          bw = bh * cr;
        }
      }
      cw = bw.round();
      ch = bh.round();
      if (cw.isOdd) cw += 1;
      if (ch.isOdd) ch += 1;
      // 壳（= 屏幕框每边外扩 shellPad）在画布居中 → 反推壳图左上角位置
      ccx = template.wrapCase
          ? ((cw - shellW) / 2).round() + shellPad
          : ((cw - shellW) / 2).round() - (template.screenX - shellPad);
      ccy = template.wrapCase
          ? ((ch - shellH) / 2).round() + shellPad
          : ((ch - shellH) / 2).round() - (template.screenY - shellPad);
    }

    final filter = StringBuffer()
      ..write('[0:v]${contentQuarterTurns == 1 ? 'transpose=1,' : contentQuarterTurns == 3 ? 'transpose=2,' : ''}'
          '${contentStretch ? 'scale=${template.screenW}:${template.screenH}:flags=bicubic,' : 'scale=${template.screenW + 4}:${template.screenH + 4}:flags=bicubic:force_original_aspect_ratio=increase,crop=${template.screenW}:${template.screenH}:((iw-${template.screenW})/2):((ih-${template.screenH})/2),'}'
          'setsar=1,format=rgba[v0];')
      ..write('[2:v]format=gray[mask];')
      ..write('[v0][mask]alphamerge[va];');

    final bgInputs = <String>[];
    if (bgImagePath != null) {
      final (iw, ih) = await imageSize(bgImagePath);
      final cover = math.max(cw / iw, ch / ih);
      final f = cover * bgScale.clamp(1.0, 5.0);
      var fw = (iw * f).round();
      var fh = (ih * f).round();
      if (fw.isOdd) fw += 1;
      if (fh.isOdd) fh += 1;
      var ox = (((cw - fw) / 2) + bgDx).round();
      var oy = (((ch - fh) / 2) + bgDy).round();
      final minOx = cw - fw;
      final minOy = ch - fh;
      if (ox < minOx) ox = minOx;
      if (ox > 0) ox = 0;
      if (oy < minOy) oy = minOy;
      if (oy > 0) oy = 0;
      filter
        ..write('color=c=white:s=${cw}x$ch:d=1[base];')
        ..write('[3:v]scale=$fw:$fh:force_original_aspect_ratio=disable,'
            '${bgBlur && bgBlurSigma > 0 ? 'gblur=sigma=${(bgBlurSigma * cw / 360.0).toStringAsFixed(1)},' : ''}setsar=1,format=rgba[bgv];')
        ..write('[base][bgv]overlay=$ox:$oy:format=auto[bg];');
      bgInputs.addAll(['-i', _q(bgImagePath)]);
    } else {
      filter.write('color=c=$bgColor:s=${cw}x$ch:d=1[bg];');
    }

    filter
      ..write('[bg][va]overlay=${ccx + template.screenX}:${ccy + template.screenY}:'
          'format=auto[bgv];')
      ..write('[bgv][1:v]overlay=$ccx:$ccy:format=auto,format=rgba[vout]');

    final cmd = [
      '-y',
      '-ss', atSecond.toStringAsFixed(3),
      '-i', _q(videoPath),
      '-i', _q(template.casePath),
      '-i', _q(maskPath),
      ...bgInputs,
      '-filter_complex', "'$filter'",
      '-map', '[vout]',
      '-frames:v', '1',
      _q(outputPath),
    ].join(' ');

    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      throw Exception('截图合成失败: ${session.getOutput()}');
    }
    return outputPath;
  }

  /// 单帧图片合成带壳图（图片创作）：输入一张图片 → 输出带壳 PNG
  static Future<String> composeImage({
  /// true = 拉伸贴合屏幕孔（不保持宽高比）
  bool contentStretch = false,
    required ShellTemplate template,
    required String imagePath,
    required String outputPath,
    String background = 'white',
    bool landscape = false,
    double ratio = 1.0,
    double canvasRatio = 0,
    String? bgImagePath,
    /// 背景高斯模糊开关与强度（sigma 2~40）
    bool bgBlur = false,
    double bgBlurSigma = 18,
    double bgScale = 1.0,
    double bgDx = 0,
    double bgDy = 0,
    double shellDx = 0,
  double shellDy = 0,
  /// 内容旋转 90° 次数：1=顺时针，3=逆时针（0=不转）
  int contentQuarterTurns = 0,
    /// 图片导出画质：original（默认）/ 4k / 2k / 1080p —— 成品长边封顶，不放大
    String imageQuality = 'original',
}) async {
    // ── 内容分辨率保护 ──
    // 壳模板的屏幕孔可能很小（例：450×978），而输入图 1440×3136：
    // 画布是按模板算的 → 输出比输入还小，内容被缩小、导出变糊。
    // 这里按「内容 / 屏幕孔」的倍率把模板整体放大（上限 3x），保证内容按原分辨率合成。
    final (contentW0, contentH0) = await imageSize(imagePath);
    var boost = 1.0;
    if (template.screenW > 0 && template.screenH > 0) {
      final rotated = contentQuarterTurns == 1 || contentQuarterTurns == 3;
      final cw0 = rotated ? contentH0 : contentW0;
      final ch0 = rotated ? contentW0 : contentH0;
      boost = math.max(cw0 / template.screenW, ch0 / template.screenH);
      boost = boost.clamp(1.0, 3.0);
    }
    final k = boost;
    final sw = math.max(1, (template.screenW * k).round());
    final sh = math.max(1, (template.screenH * k).round());
    final sx = (template.screenX * k).round();
    final sy = (template.screenY * k).round();

    // 与视频合成一致：R 角裁切 + 四边裁 2px + 画布外扩 2% 白底
    final maskPath = await _maskFor(template, sw, sh, k);
    // 背景透明：画布用全透明色（PNG 输出保留 alpha），否则会变成白底
    final bgColor = _resolveBackground(background);

    // 画布 = 壳框 ÷ 缩放 × 110%；壳框 = 屏幕框每边外扩「屏幕框宽 × 6%」
    // （ratio = 设计壳缩放 25%~100%：100% 时壳占画布 91%，四周留 10% 余量不会出框）
    final shellPad = (sw * 0.06).round();
    // 正反/多机并排模板：画布以整张壳图（×k）居中；普通模板按屏幕孔居中
    final shellW = template.wrapCase
        ? (template.caseWidth * k).round() + shellPad * 2
        : sw + shellPad * 2;
    final shellH = template.wrapCase
        ? (template.caseHeight * k).round() + shellPad * 2
        : sh + shellPad * 2;
    var cw = 0, ch = 0, ccx = 0, ccy = 0;
    {
      var bw = shellW / ratio * 1.1;
      var bh = shellH / ratio * 1.1;
      // 画布比例：横屏取倒数（9:16 → 16:9）
      final cr = _canvasRatioFor(template, canvasRatio);
      if (cr > 0) {
        if (bw / bh > cr) {
          bh = bw / cr;
        } else {
          bw = bh * cr;
        }
      }
      cw = bw.round();
      ch = bh.round();
      if (cw.isOdd) cw += 1;
      if (ch.isOdd) ch += 1;
      // 壳（= 屏幕框每边外扩 shellPad）在画布居中 → 反推壳图左上角位置
      ccx = template.wrapCase
          ? (((cw - shellW) / 2).round() + shellPad + shellDx * k).round()
          : (((cw - shellW) / 2).round() - (sx - shellPad) + (shellDx * k)).round();
      ccy = template.wrapCase
          ? (((ch - shellH) / 2).round() + shellPad + shellDy * k).round()
          : (((ch - shellH) / 2).round() - (sy - shellPad) + (shellDy * k)).round();
    }

    final filter = StringBuffer()
      ..write('[0:v]${contentQuarterTurns == 1 ? 'transpose=1,' : contentQuarterTurns == 3 ? 'transpose=2,' : ''}'
          '${contentStretch ? 'scale=$sw:$sh:flags=bicubic,' : 'scale=${sw + 6}:${sh + 6}:force_original_aspect_ratio=increase,crop=$sw:$sh:((iw-$sw)/2):((ih-$sh)/2),'}'
          'setsar=1,format=rgba[v0];')
      ..write('[2:v]format=gray[mask];')
      ..write('[v0][mask]alphamerge[va];');

    final bgInputs = <String>[];
    if (bgImagePath != null) {
      final (iw, ih) = await imageSize(bgImagePath);
      final cover = math.max(cw / iw, ch / ih);
      final f = cover * bgScale.clamp(1.0, 5.0);
      var fw = (iw * f).round();
      var fh = (ih * f).round();
      if (fw.isOdd) fw += 1;
      if (fh.isOdd) fh += 1;
      var ox = (((cw - fw) / 2) + bgDx).round();
      var oy = (((ch - fh) / 2) + bgDy).round();
      final minOx = cw - fw;
      final minOy = ch - fh;
      if (ox < minOx) ox = minOx;
      if (ox > 0) ox = 0;
      if (oy < minOy) oy = minOy;
      if (oy > 0) oy = 0;
      filter
        ..write('color=c=white:s=${cw}x$ch:d=1[base];')
        ..write('[3:v]scale=$fw:$fh:force_original_aspect_ratio=disable,'
            '${bgBlur && bgBlurSigma > 0 ? 'gblur=sigma=${(bgBlurSigma * cw / 360.0).toStringAsFixed(1)},' : ''}setsar=1,format=rgba[bgv];')
        ..write('[base][bgv]overlay=$ox:$oy:format=auto[bg];');
      bgInputs.addAll(['-i', _q(bgImagePath)]);
    } else {
      filter.write('color=c=$bgColor:s=${cw}x$ch:d=1[bg];');
    }

    // 图片导出画质：成品长边封顶（4K=3840 / 2K=2560 / 1080P=1920），画布未超限时不放大
    final maxEdge = imageQualityMaxEdge(imageQuality);
    int ow = 0, oh = 0;
    if (maxEdge > 0 && math.max(cw, ch) > maxEdge) {
      final s = maxEdge / math.max(cw, ch);
      ow = ((cw * s).round()) & ~1;
      oh = ((ch * s).round()) & ~1;
      if (ow < 2) ow = 2;
      if (oh < 2) oh = 2;
    }

    filter
      ..write('[bg][va]overlay=${ccx + sx}:${ccy + sy}:'
          'format=auto[bgv];')
      ..write('[1:v]scale=trunc(iw*${k.toStringAsFixed(5)}/2)*2:'
              'trunc(ih*${k.toStringAsFixed(5)}/2)*2:flags=lanczos[cs];')
      ..write('[bgv][cs]overlay=$ccx:$ccy:format=auto,format=rgba[pre];');
    if (ow > 0) {
      filter.write('[pre]scale=$ow:$oh:flags=lanczos,setsar=1[vout]');
    } else {
      filter.write('[pre]null[vout]');
    }

    _logGeom('图片合成', template, cw, ch, ccx, ccy,
        inW: contentW0, inH: contentH0, boost: k,
        shellDx: shellDx, shellDy: shellDy,
        extra: 'bg=${bgImagePath != null ? 'img' : background} '
            'ratio=$ratio canvasRatio=$canvasRatio '
            'imageQuality=$imageQuality${ow > 0 ? ' → ${ow}x$oh' : ''}');
    final cmd = [
      '-y',
      '-i', _q(imagePath),
      '-i', _q(template.casePath),
      '-i', _q(maskPath),
      ...bgInputs,
      '-filter_complex', "'$filter'",
      '-map', '[vout]',
      '-frames:v', '1',
      _q(outputPath),
    ].join(' ');

    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      throw Exception('图片合成失败: ${session.getOutput()}');
    }
    return outputPath;
  }



  /// 合成几何日志（排查对齐问题用）：模板/输入/画布/壳位置/内容位置
  static void _logGeom(
    String tag,
    ShellTemplate t,
    int? cw,
    int? ch,
    int? ccx,
    int? ccy, {
    int? inW,
    int? inH,
    double boost = 1.0,
    double shellDx = 0,
    double shellDy = 0,
    String extra = '',
  }) {
    final sx = t.screenX, sy = t.screenY, sw = t.screenW, sh = t.screenH;
    AppLog.i('[$tag] 模板=${t.id} 壳图=${t.caseWidth}x${t.caseHeight} '
        '屏幕孔 x1=$sx y1=$sy x2=${sx + sw} y2=${sy + sh} w=$sw h=$sh r=${t.cornerR}');
    AppLog.i('[$tag] 输入=${inW ?? '-'}x${inH ?? '-'} 画布=${cw ?? '-'}x${ch ?? '-'} '
        'boost=${boost.toStringAsFixed(3)} '
        '壳位置=(${ccx ?? '-'},${ccy ?? '-'}) '
        '内容位置=(${(ccx ?? 0) + sx},${(ccy ?? 0) + sy}) 内容尺寸=${sw}x$sh '
        'shellD=(${shellDx.toStringAsFixed(1)},${shellDy.toStringAsFixed(1)}) $extra');
  }

  /// 内容分辨率保护（视频/实况用）：把模板整体放大到屏幕孔宽 ≈ target，
  /// 否则 4K/1080P 视频会被塞进 450~800 宽的屏幕孔里，导出必然糊。
  static Future<ShellTemplate> boostTemplate(
    ShellTemplate t, {
    double targetScreenW = 1600,
    double maxK = 3.0,
    double minK = 0.2,
  }) async {
    if (t.screenW <= 0 || t.caseWidth <= 0) return t;
    final k = (targetScreenW / t.screenW).clamp(minK, maxK);
    if ((k - 1.0).abs() < 0.02) return t;
    final w = (t.caseWidth * k).round();
    final h = (t.caseHeight * k).round();
    final dir = Directory('${Directory.systemTemp.path}/shell_boost');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final out = File('${dir.path}/${t.id}_$w.png');
    if (!out.existsSync()) {
      final cmd = [
        '-y', '-i', _q(t.casePath),
        '-vf', 'scale=$w:$h:flags=lanczos',
        '-frames:v', '1', _q(out.path),
      ].join(' ');
      final s = await FFmpegKit.execute(cmd);
      if (!ReturnCode.isSuccess(await s.getReturnCode())) {
        AppLog.i('[放大模板] 失败 ${t.id}: ${await s.getOutput()}');
        return t;
      }
      AppLog.i('[放大模板] ${t.id} ${t.caseWidth}x${t.caseHeight} → ${w}x$h (x${k.toStringAsFixed(2)})');
    }
    // 用 copyWith 保留 wrapCase / rotatedCcw 等全部字段：
    // 之前手工 new ShellTemplate 漏了 wrapCase，正反并排模板放大后变成按屏幕孔居中
    return t.copyWith(
      casePath: out.path,
      caseWidth: w,
      caseHeight: h,
      screenX: (t.screenX * k).round(),
      screenY: (t.screenY * k).round(),
      screenW: (t.screenW * k).round(),
      screenH: (t.screenH * k).round(),
      cornerR: (t.cornerR * k).round(),
      cornerR2: (t.cornerR2 * k).round(),
    );
  }



  /// 纯函数：videoTemplate() / qFor() 的画布缩放倍率（滑杆位移 / 模板放大用）。
  /// [ratio] = 传给 Composer 的等效屏占比（含画布大小 %），[canvasRatio] = 竖屏基准画布比例；
  /// 必须和 composeVideo 实际画布公式一致，否则横屏（比例取倒数）或改过画布大小时
  /// 模板会被多缩小一截 → 导出分辨率明显变低。
  static double qFor(ShellTemplate t,
      [Quality quality = Quality.original,
      double ratio = 0.7,
      double canvasRatio = 9 / 16]) {
    if (t.screenW <= 0) return 1.0;
    final pad = (t.screenW * 0.06).round();
    final shellW = t.wrapCase
        ? t.caseWidth + pad * 2
        : t.screenW + pad * 2;
    final shellH = t.wrapCase
        ? t.caseHeight + pad * 2
        : t.screenH + pad * 2;
    var bw = shellW / ratio * 1.1;
    var bh = shellH / ratio * 1.1;
    final cr = _canvasRatioFor(t, canvasRatio);
    if (cr > 0) {
      if (bw / bh > cr) {
        bh = bw / cr;
      } else {
        bw = bh * cr;
      }
    }
    final short = math.min(bw, bh);
    final target = switch (quality) {
      Quality.original => double.infinity,
      Quality.p1080 => 1080.0,
      Quality.p720 => 720.0,
    };
    // 原画档保留模板，但与 videoTemplate 一样受编码器 4096 长边安全上限约束。
    var q = short <= target ? 1.0 : target / short;
    final d = math.max(bw, bh) * q;
    if (d > 4096) q = 4096 / math.max(bw, bh);
    return q;
  }

  /// 视频 / 实况导出用：按最终画布直出，避免「先合成大画布再缩到 1080p」的双重采样。
  /// 目标：画布短边 ≈ 1080（不小于就不动），壳占比仍是设计值（ratio 0.7）。
  static Future<ShellTemplate> videoTemplate(
    ShellTemplate t, {
    Quality quality = Quality.original,
    double ratio = 0.7,
    double canvasRatio = 9 / 16,
  }) async {
    if (t.screenW <= 0) return t;
    final pad = (t.screenW * 0.06).round();
    final shellW = t.wrapCase
        ? t.caseWidth + pad * 2
        : t.screenW + pad * 2;
    final shellH = t.wrapCase
        ? t.caseHeight + pad * 2
        : t.screenH + pad * 2;
    var bw = shellW / ratio * 1.1;
    var bh = shellH / ratio * 1.1;
    final cr = _canvasRatioFor(t, canvasRatio);
    if (cr > 0) {
      if (bw / bh > cr) {
        bh = bw / cr;
      } else {
        bw = bh * cr;
      }
    }
    final q = qFor(t, quality, ratio, canvasRatio);
    final targetScreenW = t.screenW * q;
    lastTemplateQ = q;
    AppLog.i('[视频模板] 档位=${quality.name} 画布 ${bw.round()}x${bh.round()} '
        'canvasRatio=${canvasRatio.toStringAsFixed(3)} ratio=${ratio.toStringAsFixed(3)} '
        'q=${q.toStringAsFixed(3)}');
    return boostTemplate(t, targetScreenW: targetScreenW);
  }

  /// 画布宽高比在横屏要取倒数：横屏模板是竖屏模板逆时针转 90° 得到的，
  /// 竖屏选 9:16 时横屏就应该是 16:9。比例不翻转的话横屏画布会按竖屏比例算
  /// （宽高互换），壳在画布内只占很小一块，和预览对不上。
  static double _canvasRatioFor(ShellTemplate t, double r) {
    if (r <= 0) return 0;
    return t.caseWidth > t.caseHeight ? 1 / r : r;
  }

  /// 视频编码器自动降级：硬件 mediacodec → libx264 → mpeg4。
  ///
  /// 背景：部分修补版 ffmpeg 没编译 libx264（日志里会报 `Unknown encoder 'libx264'`），
  /// 而 mediacodec 是启用的；mpeg4 是 ffmpeg 内置编码器，几乎永远在，作为最后兜底。
  /// `Unknown encoder` 属于立即失败，逐个换掉几乎不耗时。
  /// 最近一次成功导出实际使用的视频编码器（诊断用）
  /// videoTemplate() 最近一次使用的缩放倍率（滑杆位移换算用）
  static double lastTemplateQ = 1.0;

  static String lastEncoder = '';

  /// 最近一次成功导出的完整 ffmpeg 命令（诊断用）
  static String lastCommand = '';

  static Future<bool> _encodeVideo({
    required List<String> base,
    bool motionPhoto = false,
    required String outputPath,
    required double duration,
    required bool preferHardware,
    void Function(double progress, String speed)? onProgress,
    void Function(String log)? onLog,
  }) async {
    // 实况动态照片：只允许 H.264（Android / 第三方 App 解析动态照片都只认 H.264，
    //   h264_mediacodec 在部分机型产出非标准码流、mpeg4 直接不被支持，
    //   都会导致「setDataSource failed: status = 0x80000000」）
    // 编码器备选（按可用性排序）：
    //   本工程 ffmpeg 精简版**没有 libx264**，日志会报 Unknown encoder 'libx264'，
    //   所以绝不能只押 libx264。实况动态照片要求「标准 H.264」，
    //   h264_mediacodec（硬件）在多数机型能产出标准 yuv420p H.264，优先试它；
    //   再退 openh264 / h264 软编；最后才退 mpeg4（第三方 App 可能不认，仅兜底）。
    // 实况动态照片：**只允许规范内的 AVC / HEVC**（mpeg4=mp4v 会被酷安拒绝）
    final attempts = <List<String>>[
      if (motionPhoto) ...[
        // 硬件 H.264（参数尽量精简，mediacodec 对 -bufsize 等经常报错）
        // ① 硬件 H.264 + 明确码率/High profile（默认码率极低 → 糊 + 横纹）

        ['-c:v', 'h264_mediacodec', '-b:v', '16M', '-maxrate', '20M',

         '-bufsize', '24M', '-profile:v', 'high'],

        ['-c:v', 'h264_mediacodec', '-b:v', '16M'],

        ['-c:v', 'h264_mediacodec'],
        ['-c:v', 'h264_mediacodec', '-b:v', '8M'],
        // 硬件 HEVC（规范允许 HEVC）
        ['-c:v', 'hevc_mediacodec', '-b:v', '8M'],
        // 软编（若该 ffmpeg 构建包含）
        ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
          '-pix_fmt', 'yuv420p'],
        ['-c:v', 'h264', '-pix_fmt', 'yuv420p'],
        ['-c:v', 'openh264', '-pix_fmt', 'yuv420p'],
        // ❌ 不再用 mpeg4 兜底：产出 mp4v 会被酷安/相册判为不合法
      ] else ...[
        if (preferHardware) ['-c:v', 'h264_mediacodec', '-b:v', '10M', '-bufsize', '20M'],
        ['-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18', '-pix_fmt', 'yuv420p'],
        ['-c:v', 'mpeg4', '-q:v', '3'],
      ],
    ];
    for (var i = 0; i < attempts.length; i++) {
      final ok = await _run(
        [...base, ...attempts[i], _q(outputPath)],
        duration,
        onProgress,
        onLog,
      );
      if (ok) {
        lastEncoder = attempts[i][1];
        lastCommand = [...base, ...attempts[i], _q(outputPath)].join(' ');
        onLog?.call('[编码器] 使用 ${attempts[i][1]} ✓');
        return true;
      }
      if (i < attempts.length - 1) {
        onLog?.call('[提示] 编码器 ${attempts[i][1]} 不可用，自动换下一个');
      }
    }
    return false;
  }

  /// 抽一帧作为实时预览的内容（不做整幅合成，快）
  static Future<String?> extractFrame({
    required String videoPath,
    required String outputPath,
    double atSecond = 0,
    /// >0 时按成品长边封顶缩小（实况「图片输出画质」：4K=3840 / 2K=2560 / 1080P=1920），只缩不放
    int maxEdge = 0,
  }) async {
    final vf = maxEdge > 0
        ? " -vf \"scale='if(gt(iw,ih),min(iw,$maxEdge),-2)'"
            ":'if(gt(iw,ih),-2,min(ih,$maxEdge))'\""
        : '';
    final cmd = '-y -ss ${atSecond.toStringAsFixed(3)} '
        '-i ${_q(videoPath)} -vframes 1$vf -q:v 3 ${_q(outputPath)}';
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) return null;
    return outputPath;
  }

  /// 批量抽帧做胶片条缩略图（90x160 cover 裁切）
  static Future<List<String>> extractThumbnails({
    required String videoPath,
    required String outDir,
    int count = 10,
    double durationSec = 0,
  }) async {
    final list = <String>[];
    for (var i = 0; i < count; i++) {
      final t = durationSec <= 0 ? 0.0 : (durationSec * i / count);
      final out = '$outDir/thumb_$i.jpg';
      final cmd = '-y -ss ${t.toStringAsFixed(3)} -i ${_q(videoPath)} '
          '-vframes 1 -q:v 5 -vf '
          '"scale=90:160:force_original_aspect_ratio=increase,crop=90:160" '
          '${_q(out)}';
      final session = await FFmpegKit.execute(cmd);
      final rc = await session.getReturnCode();
      if (ReturnCode.isSuccess(rc)) list.add(out);
    }
    return list;
  }

  static String _q(String p) => '"${p.replaceAll('"', '\\"')}"';

  /// 透明图合成：背景（纯色或图片）→ 透明外壳 → 内容（视频/图片）贴合屏幕透明区
  /// [bgColor] 背景色 0xRRGGBB（未选背景图时生效）
  /// [bgImagePath] 背景图（置于最底层；等比缩放不变形 + 用户偏移/缩放）
  /// [bgScale] 背景图缩放系数，1.0 = 等比铺满画布(cover)
  /// [bgDx]/[bgDy] 背景图相对居中的像素偏移
  /// [ratio] 屏占比：屏幕框占成品画布比例（如 0.9 = 标定框占 90%，四周等宽留白）
  /// [canvasRatio] 画布宽高比（9/16、16/9、3/4、4/3、1/1.414、1.414/1；0=按屏占比自然比例）
  static Future<void> composeTransparent({
  /// true = 拉伸贴合屏幕孔（不保持宽高比）
  bool contentStretch = false,
    required ShellTemplate template,
    /// 内容可选：为空时只做「背景 + 外壳」的静态图
    String? contentPath,
    required String outputPath,
    required bool isVideo,
    required int bgColor,
    String? bgImagePath,
    /// 背景高斯模糊开关与强度（sigma 2~40）
    bool bgBlur = false,
    double bgBlurSigma = 18,
    double bgScale = 1.0,
    double bgDx = 0,
    double bgDy = 0,
    required double ratio,
    double canvasRatio = 0,
    VideoInfo? info,
    Quality quality = Quality.original,
    /// 是否优先用硬件编码（我的页设置）
    bool hardware = true,
    /// 导出帧率；0 = 用视频探测帧率
    int fpsOverride = 0,
    /// 裁剪起点（秒）
    double trimStartSec = 0,
    /// 裁剪时长（秒）：0 = 到结尾
    double trimDurationSec = 0,
    /// 实况动态照片：强制 H.264（Android 解析动态照片只认 H.264）
    bool motionPhoto = false,
    void Function(double progress, String speed)? onProgress,
    void Function(String log)? onLog,
    double shellDx = 0,
  double shellDy = 0,
  /// 内容旋转 90° 次数：1=顺时针，3=逆时针（0=不转）
  int contentQuarterTurns = 0,
    /// 静态图片导出画质：original（默认）/ 4k / 2k / 1080p（长边封顶；视频导出不看它）
    String imageQuality = 'original',
}) async {
    final sw = template.screenW;
    final sh = template.screenH;
    // 内容可以为空：只做「背景 + 外壳」的静态图（屏幕区域保持透明，露出背景）
    final hasContent = contentPath != null && contentPath.isNotEmpty;
    // 没有内容就没有视频可编，按单帧输出
    final asVideo = isVideo && hasContent;
    // 遮罩圆弧统一外扩 5px（防白边）；溢出由外壳盖住（外壳最后画）
    final maskPath = await _maskFor(template, sw, sh, 1.0);

    // 画布 = 屏幕区 / 屏占比，四周等宽留白（偶数化）；可选画布宽高比调整
    // 画布 = 壳框 ÷ 缩放 × 110%；壳框 = 屏幕框每边外扩「屏幕框宽 × 6%」
    final shellPad = (sw * 0.06).round();
    // 正反/多机并排模板（wrapCase）：画布以整张壳图居中，屏幕位置 = 整壳偏移 + screenX/Y；
    // 普通模板：画布以屏幕孔居中（原逻辑）
    final shellW = template.wrapCase
        ? template.caseWidth + shellPad * 2
        : sw + shellPad * 2;
    final shellH = template.wrapCase
        ? template.caseHeight + shellPad * 2
        : sh + shellPad * 2;
    var bw = shellW / ratio * 1.1;
    var bh = shellH / ratio * 1.1;
    final cr = _canvasRatioFor(template, canvasRatio);
    if (cr > 0) {
      if (bw / bh > cr) {
        bh = bw / cr;
      } else {
        bw = bh * cr;
      }
    }
    var cw = bw.round();
    var ch = bh.round();
    if (cw.isOdd) cw += 1;
    if (ch.isOdd) ch += 1;
    final scx = ((cw - shellW) / 2).round() + shellPad + shellDx;
    final scy = ((ch - shellH) / 2).round() + shellPad + shellDy;
    final imgX = template.wrapCase ? scx : scx - template.screenX;
    final imgY = template.wrapCase ? scy : scy - template.screenY;
    // 内容贴屏幕孔的画布坐标：wrapCase 时 = 整壳偏移 + 屏幕孔坐标；普通模板 = scx/scy
    final contentX = template.wrapCase ? scx + template.screenX : scx;
    final contentY = template.wrapCase ? scy + template.screenY : scy;
    final ccx = imgX;
    final ccy = imgY;

    // 时长兜底：?? 只挡 null、挡不住 0（部分录屏文件读不到时长），
    // 时长 0 会让背景源变成 d=0 → ffmpeg 直接失败。
    // 这里和普通合成台 composeVideo 用同一个判据（<=0 就当未知，兜到 60 秒）
    final dur0 = info?.durationSeconds ?? 0;
    final durKnown = dur0.isFinite && dur0 > 0;
    final duration = asVideo ? (durKnown ? dur0 : 60.0) : 1.0;
    final fps0 = info?.fps ?? 0;
    final fps = fpsOverride > 0
        ? fpsOverride.toDouble()
        : (asVideo && fps0.isFinite && fps0 > 0 && fps0 <= 240 ? fps0 : 30.0);

    final String scaleQuality;
    if (asVideo) {
      // 画布短边已由 videoTemplate 的 q 缩到目标（1080/720），这里只按长边封顶且不向上放大：
      // 旧写法 -2:1920 会把方形/横屏/4:3 画布强行放大到 1920 长边（方形 1080→1920×1920，
      // 多耗 3 倍多像素），既慢又糊，输出分辨率还对不上。
      scaleQuality = switch (quality) {
        Quality.original => 'trunc(iw/2)*2:trunc(ih/2)*2',
        Quality.p1080 =>
          cw > ch ? 'min(iw\\,1920):-2' : '-2:min(ih\\,1920)',
        Quality.p720 =>
          cw > ch ? 'min(iw\\,1280):-2' : '-2:min(ih\\,1280)',
      };
    } else {
      // 静态图片：按「图片导出画质」长边封顶；原画质保持画布尺寸（不再被视频画质档位误缩）
      final maxEdge = imageQualityMaxEdge(imageQuality);
      if (maxEdge > 0 && math.max(cw, ch) > maxEdge) {
        final s = maxEdge / math.max(cw, ch);
        var ow = ((cw * s).round()) & ~1;
        var oh = ((ch * s).round()) & ~1;
        if (ow < 2) ow = 2;
        if (oh < 2) oh = 2;
        scaleQuality = '$ow:$oh';
      } else {
        scaleQuality = 'trunc(iw/2)*2:trunc(ih/2)*2';
      }
    }

    // 输入下标随“有没有内容”变化：有内容时 [0]=内容 [1]=外壳 [2]=遮罩
    final caseIdx = hasContent ? 1 : 0;
    final maskIdx = hasContent ? 2 : 1;
    final bgIdx = caseIdx + 2; // 有背景图时的输入下标

    final filter = StringBuffer();
    if (hasContent) {
      filter
        ..write('[0:v]${contentQuarterTurns == 1 ? 'transpose=1,' : contentQuarterTurns == 3 ? 'transpose=2,' : ''}'
            '${contentStretch ? 'scale=$sw:$sh:flags=bicubic,' : 'scale=${sw + 4}:${sh + 4}:force_original_aspect_ratio=increase,crop=$sw:$sh:((iw-$sw)/2):((ih-$sh)/2),'}'
            'setsar=1,format=rgba[v0];')
        ..write('[$maskIdx:v]format=gray[mask];')
        ..write('[v0][mask]alphamerge[va];');
    }

    // ── 背景层（最底层）──
    final bgPath = bgImagePath;
    if (bgPath != null) {
      // 背景图等比 cover，再乘用户缩放（0.5×~2×，默认 1×）：
      // 图 ≥ 画布 → 受覆盖约束（永不露底）；图 < 画布 → 居中（四周露出底色）
      final (iw, ih) = await imageSize(bgPath);
      final cover = math.max(cw / iw, ch / ih);
      final f = cover * bgScale.clamp(0.5, 2.0);
      var fw = (iw * f).round();
      var fh = (ih * f).round();
      if (fw.isOdd) fw += 1;
      if (fh.isOdd) fh += 1;
      var ox = (((cw - fw) / 2) + bgDx).round();
      var oy = (((ch - fh) / 2) + bgDy).round();
      if (fw >= cw) {
        final minOx = cw - fw; // 背景图右缘 ≥ 画布右缘
        if (ox < minOx) ox = minOx;
        if (ox > 0) ox = 0;
      } else {
        ox = ((cw - fw) / 2).round();
      }
      if (fh >= ch) {
        final minOy = ch - fh;
        if (oy < minOy) oy = minOy;
        if (oy > 0) oy = 0;
      } else {
        oy = ((ch - fh) / 2).round();
      }
      // 背景图盖在白色底上（图外露出白底兜底）
      filter
        ..write('color=c=white:s=${cw}x$ch:d=$duration[base];')
        // 视频背景不透明：直接用 yuv420p 叠（与 RGBA 中转逐像素一致，实测省约 5% 滤镜耗时）；
        // 静态图仍走 RGBA，保留透明 PNG 导出能力。
        ..write('[$bgIdx:v]scale=$fw:$fh:force_original_aspect_ratio=disable,'
            '${bgBlur && bgBlurSigma > 0 ? 'gblur=sigma=${(bgBlurSigma * cw / 360.0).toStringAsFixed(1)},' : ''}setsar=1,format=${asVideo ? 'yuv420p' : 'rgba'}[bgv];')
        ..write('[base][bgv]overlay=$ox:$oy:format=auto[bg0];');
    } else {
      // alpha=0 → 透明画布（自制/透明模板导出真透明 PNG）
      final alpha = (bgColor >> 24) & 0xFF;
      final hex = (bgColor & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
      final bgSpec = alpha == 0 ? 'black@0.0' : '0x$hex';
      filter.write('color=c=$bgSpec:s=${cw}x$ch:d=$duration[bg0];');
    }

    // ── 图层：背景（最底层）→ 内容（可选，R 角遮罩贴屏幕）→ 外壳（最后画，盖住内容圆弧外扩）──
    // 没有内容时跳过内容层：屏幕区域保持透明，直接露出背景
    var contentLayer = 'bg0';
    if (hasContent) {
      filter.write('[bg0][va]overlay=$contentX:$contentY:format=auto[bg1];');
      contentLayer = 'bg1';
    }
    filter
      ..write('[$contentLayer][$caseIdx:v]overlay=$ccx:$ccy:format=auto,'
          'format=${asVideo ? 'yuv420p' : 'rgba'}[pre];')
      ..write('[pre]scale=$scaleQuality,setsar=1[vout]');

    final bgInput = bgPath == null
        ? const <String>[]
        : <String>['-i', _q(bgPath)];
    final inputs = [
      '-y',
      // 裁剪起点：-ss 紧跟在其后要打开的输入之前（此处为内容视频）
      if (hasContent && trimStartSec > 0)
        ...['-ss', trimStartSec.toStringAsFixed(3)],
      if (hasContent) ...['-i', _q(contentPath)],
      '-i', _q(template.casePath),
      '-i', _q(maskPath),
      ...bgInput,
    ];

    if (asVideo) {
      final base = [
        ...inputs,
        '-filter_complex', "'$filter'",
        '-map', '[vout]',
        '-map', '0:a?',
        '-r', fps.round().toString(),
        '-c:a', 'aac',
        '-b:a', '160k',
        // 裁剪时长（-t 在输入之后 = 限制输出时长）
      if (trimDurationSec > 0)
        ...['-t', trimDurationSec.toStringAsFixed(3)],
      '-movflags', '+faststart',
        '-progress', 'pipe:1',
        // 时长没读到时背景源兜到 60 秒，用 -shortest 收在内容结束处，避免 60 秒定格画面
        if (!durKnown) '-shortest',
      ];
      final ok = await _encodeVideo(
        base: base,
        outputPath: outputPath,
        duration: duration,
        preferHardware: hardware,
        onProgress: onProgress,
        onLog: onLog,
      );
      if (!ok) {
        onLog?.call('[滤镜] $filter');
        throw Exception('视频合成失败');
      }
      // 抽第一帧缩略图
      try {
        final thumb = outputPath.replaceAll(RegExp(r'\.mp4$'), '.jpg');
        for (var i = 0; i < 2; i++) {
          await FFmpegKit.execute(
            '-y -i "${outputPath.replaceAll('"', '"')}" -vframes 1 -q:v 3 "${thumb.replaceAll('"', '"')}"',
          );
          if (File(thumb).existsSync()) break;
        }
      } catch (_) {}
      return;
    }

    final cmd = [
      ...inputs,
      '-filter_complex', "'$filter'",
      '-map', '[vout]',
      '-frames:v', '1',
      _q(outputPath),
    ].join(' ');
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) {
      throw Exception('图片合成失败: ${session.getOutput()}');
    }
  }

  static final _timeRe = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');

  static Future<bool> _run(
    List<String> cmdParts,
    double duration,
    void Function(double progress, String speed)? onProgress,
    void Function(String log)? onLog,
  ) async {
    final done = Completer<bool>();
    final started = DateTime.now();

    await FFmpegKit.executeAsync(
      cmdParts.join(' '),
      (session) async {
        final rc = await session.getReturnCode();
        done.complete(ReturnCode.isSuccess(rc));
        if (!ReturnCode.isSuccess(rc)) {
          final out = await session.getOutput() ?? '';
          // ffmpeg 输出前面全是输入/流信息，真正的错误夹杂在后面几行 →
          // 只挑“像错误”的行，挑不到就退回末尾 8 行（否则弹窗第一条永远是信息行）
          final lines = out
              .split('\n')
              .map((l) => l.trimRight())
              .where((l) => l.trim().isNotEmpty)
              .toList();
          const keys = [
            'Error', 'error', 'Invalid', 'invalid', 'failed', 'Failed',
            'Unable', 'unable', 'No such', 'not found', 'Conversion',
            'deprecated', 'Unknown', 'unknown', 'not supported', 'Cannot',
          ];
          var picked =
              lines.where((l) => keys.any((k) => l.contains(k))).toList();
          if (picked.length > 12) {
            picked = picked.sublist(picked.length - 12);
          }
          if (picked.isEmpty) {
            picked = lines.length > 8
                ? lines.sublist(lines.length - 8)
                : lines;
          }
          onLog?.call('[错误] ${picked.join('\n')}');
        }
      },
      (log) {
        final msg = log.getMessage().trim();
        if (msg.isEmpty) return;
        onLog?.call(msg);
        // 从 stderr 的 time=00:00:12.34 解析进度（硬编软编都输出，最可靠）
        if (onProgress != null && duration > 0) {
          final m = _timeRe.firstMatch(msg);
          if (m != null) {
            final h = int.parse(m.group(1)!);
            final min = int.parse(m.group(2)!);
            final sec = double.parse(m.group(3)!);
            final t = h * 3600 + min * 60 + sec;
            final p = (t / duration).clamp(0.0, 1.0).toDouble();
            final elapsed = DateTime.now().difference(started).inSeconds;
            var speed = '';
            if (elapsed > 0 && p > 0.01) {
              final remain = (elapsed / p) - elapsed;
              speed = '已用 ${_fmtDur(elapsed)} · 预计剩余 ${_fmtDur(remain.toInt())}';
            }
            onProgress(p, speed);
          }
        }
      },
      (stats) {
        // Statistics 回调保留作为兜底（软编路径）
        if (onProgress == null) return;
        final timeUs = stats.getTime();
        if (duration > 0 && timeUs > 0) {
          final p = (timeUs / (duration * 1e6)).clamp(0.0, 1.0).toDouble();
          onProgress(p, '');
        }
      },
    );

    return done.future;
  }

  static String _fmtDur(int sec) {
    if (sec < 60) return '$sec秒';
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m分$s秒';
  }

  /// 动图（GIF / 动态 WebP）转成 MP4，供裁切与合成使用
  static Future<String> gifToMp4({
    required String inputPath,
    required String outputPath,
  }) async {
    final cmd = '-y -i "$inputPath" -movflags +faststart '
        '-pix_fmt yuv420p -c:v libx264 -crf 20 -an "$outputPath"';
    final session = await FFmpegKit.execute(cmd);
    final rc = await session.getReturnCode();
    if (!ReturnCode.isSuccess(rc)) throw Exception('动图转换失败');
    return outputPath;
  }
}
