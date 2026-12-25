import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'composer.dart';

/// 默认导出设置（我的页可改，制作台读取为默认值）
class AppSettings {
  String background; // white / black
  Quality quality;
  bool hardware;
  int fps; // 导出帧率；0 = 原帧率（用视频探测值）
  bool autoSaveBg; // 自动留存模板背景（色值/背景图/缩放偏移）
  bool autoPickBg; // 自动取色：从素材首帧提取主色当背景（AuraPlayer 取色思路）
  bool bootAnim; // 开屏动画（启动时显示合成台原理图动画）
  String contentFit; // 画面合成方式：cover = 等比裁切（默认）/ stretch = 拉伸贴合
  String themeMode; // 背景模式：light = 白色（默认）/ dark = 黑色 / system = 跟随系统
  String updateSource; // 版本更新源：proxy = 国内代理（默认）/ direct = GitHub 直连
  /// 画布大小（相对壳宽的百分比，100~125，每 5 一档；默认 125 = 原固定系数）
  int canvasVideo; // 视频合成画布
  int canvasImage; // 图片合成画布
  int canvasLive; // 实况合成画布
  int canvasLong; // 长截图合成画布
  /// 图片导出画质：original = 原画质（默认）/ 4k / 2k / 1080p
  String imageQuality; // 普通图片（含透明壳图片）导出画质
  String longQuality; // 长截图导出画质
  /// 实况导出设置（与视频/图片导出设置相互独立）
  String liveImageQuality; // 实况图片（封面帧）输出画质：original / 4k / 2k / 1080p
  Quality liveQuality; // 实况视频输出画质
  int liveFps; // 实况导出帧率；0 = 原帧率
  bool liveHardware; // 实况编码方式
  List<String> tplGroups; // 模板库分组顺序（空 = 用内置默认顺序）
  List<String> tplHidden; // 模板库被隐藏的分组

  /// 创作页卡片顺序（空 = 默认顺序）
  List<String> homeOrder;

  /// 创作页被隐藏的卡片
  List<String> homeHidden;

  AppSettings({
    this.background = 'white',
    this.quality = Quality.original,
    this.hardware = true,
    this.fps = 0,
    this.autoSaveBg = true,
    this.autoPickBg = true,
    this.bootAnim = true,
    this.contentFit = 'cover',
    this.themeMode = 'light',
    this.updateSource = 'proxy',
    this.canvasVideo = 125,
    this.canvasImage = 125,
    this.canvasLive = 125,
    this.canvasLong = 125,
    this.imageQuality = 'original',
    this.longQuality = 'original',
    this.liveImageQuality = 'original',
    this.liveQuality = Quality.original,
    this.liveFps = 0,
    this.liveHardware = true,
    this.tplGroups = const [],
    this.tplHidden = const [],
    this.homeOrder = const [],
    this.homeHidden = const [],
  });

  /// 只改指定字段，其余保持（**关键**：避免局部保存把其它设置清成默认值）
  AppSettings copyWith({
    String? background,
    Quality? quality,
    bool? hardware,
    int? fps,
    bool? autoSaveBg,
    bool? autoPickBg,
    bool? bootAnim,
    String? contentFit,
    String? themeMode,
    String? updateSource,
    int? canvasVideo,
    int? canvasImage,
    int? canvasLive,
    int? canvasLong,
    String? imageQuality,
    String? longQuality,
    Quality? liveQuality,
    String? liveImageQuality,
    int? liveFps,
    bool? liveHardware,
    List<String>? tplGroups,
    List<String>? tplHidden,
    List<String>? homeOrder,
    List<String>? homeHidden,
  }) =>
      AppSettings(
        background: background ?? this.background,
        quality: quality ?? this.quality,
        hardware: hardware ?? this.hardware,
        fps: fps ?? this.fps,
        autoSaveBg: autoSaveBg ?? this.autoSaveBg,
        autoPickBg: autoPickBg ?? this.autoPickBg,
        bootAnim: bootAnim ?? this.bootAnim,
        contentFit: contentFit ?? this.contentFit,
        themeMode: themeMode ?? this.themeMode,
        updateSource: updateSource ?? this.updateSource,
        canvasVideo: canvasVideo ?? this.canvasVideo,
        canvasImage: canvasImage ?? this.canvasImage,
        canvasLive: canvasLive ?? this.canvasLive,
        canvasLong: canvasLong ?? this.canvasLong,
        imageQuality: imageQuality ?? this.imageQuality,
        longQuality: longQuality ?? this.longQuality,
        liveQuality: liveQuality ?? this.liveQuality,
        liveImageQuality: liveImageQuality ?? this.liveImageQuality,
        liveFps: liveFps ?? this.liveFps,
        liveHardware: liveHardware ?? this.liveHardware,
        tplGroups: tplGroups ?? this.tplGroups,
        tplHidden: tplHidden ?? this.tplHidden,
        homeOrder: homeOrder ?? this.homeOrder,
        homeHidden: homeHidden ?? this.homeHidden,
      );

  String get bgLabel => background == 'white' ? '白底' : '黑底';
  String get qualityLabel => switch (quality) {
        Quality.original => '原画质',
        Quality.p1080 => '1080P',
        Quality.p720 => '720P',
      };
  String get hardwareLabel => hardware ? '硬件加速' : '软件编码';
  String get fpsLabel => fps <= 0 ? '原帧率' : '${fps}fps';
  String get autoSaveBgLabel => autoSaveBg ? '自动留存' : '不留存';
  String get liveQualityLabel => switch (liveQuality) {
        Quality.original => '原画质',
        Quality.p1080 => '1080P',
        Quality.p720 => '720P',
      };
  String get liveHardwareLabel => liveHardware ? '硬件加速' : '软件编码';
  String get liveFpsLabel => liveFps <= 0 ? '原帧率' : '${liveFps}fps';
  String get liveImageQualityLabel => imageQualityLabel(liveImageQuality);
  String get autoPickBgLabel => autoPickBg ? '自动取色' : '关闭';
  String get themeModeLabel => switch (themeMode) {
        'dark' => '黑色',
        'system' => '跟随系统',
        _ => '白色',
      };

  Map<String, dynamic> toJson() => {
        'background': background,
        'quality': quality.name,
        'hardware': hardware,
        'fps': fps,
        'autoSaveBg': autoSaveBg,
        'autoPickBg': autoPickBg,
        'bootAnim': bootAnim,
        'contentFit': contentFit,
        'themeMode': themeMode,
        'updateSource': updateSource,
        'canvasVideo': canvasVideo,
        'canvasImage': canvasImage,
        'canvasLive': canvasLive,
        'canvasLong': canvasLong,
        'imageQuality': imageQuality,
        'longQuality': longQuality,
        'liveQuality': liveQuality.name,
        'liveImageQuality': liveImageQuality,
        'liveFps': liveFps,
        'liveHardware': liveHardware,
        'tplGroups': tplGroups,
        'tplHidden': tplHidden,
    'homeOrder': homeOrder,
    'homeHidden': homeHidden,
      };

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        background: j['background'] as String? ?? 'white',
        quality: Quality.values.asNameMap()[j['quality']] ?? Quality.original,
        hardware: j['hardware'] as bool? ?? true,
        fps: (j['fps'] as num?)?.toInt() ?? 0,
        autoSaveBg: j['autoSaveBg'] as bool? ?? true,
        autoPickBg: j['autoPickBg'] as bool? ?? true,
        bootAnim: j['bootAnim'] as bool? ?? true,
        contentFit: j['contentFit'] as String? ?? 'cover',
        themeMode: j['themeMode'] as String? ?? 'light',
        updateSource: j['updateSource'] as String? ?? 'proxy',
        canvasVideo: normCanvasSize(j['canvasVideo']),
        canvasImage: normCanvasSize(j['canvasImage']),
        canvasLive: normCanvasSize(j['canvasLive']),
        canvasLong: normCanvasSize(j['canvasLong']),
        imageQuality: normImageQuality(j['imageQuality']),
        longQuality: normImageQuality(j['longQuality']),
        liveQuality:
            Quality.values.asNameMap()[j['liveQuality']] ?? Quality.original,
        liveImageQuality: normImageQuality(j['liveImageQuality']),
        liveFps: (j['liveFps'] as num?)?.toInt() ?? 0,
        liveHardware: j['liveHardware'] as bool? ?? true,
        tplGroups:
            (j['tplGroups'] as List?)?.map((e) => e.toString()).toList() ?? const [],
        tplHidden:
            (j['tplHidden'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    homeOrder:
        (j['homeOrder'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    homeHidden:
        (j['homeHidden'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      );
}

class SettingsStore {
  Directory? _root;

  Future<File> _file() async {
    if (_root == null) {
      final docs = await getApplicationDocumentsDirectory();
      _root = Directory(p.join(docs.path, 'shell_video_app'));
      await _root!.create(recursive: true);
    }
    return File(p.join(_root!.path, 'settings.json'));
  }

  Future<AppSettings> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return AppSettings();
      final j = jsonDecode(await f.readAsString());
      if (j is Map<String, dynamic>) return AppSettings.fromJson(j);
    } catch (_) {}
    return AppSettings();
  }

  Future<void> save(AppSettings s) async {
    final f = await _file();
    // flush: true —— 保证杀进程/退出前数据真正落盘
    await f.writeAsString(jsonEncode(s.toJson()), flush: true);
  }
}

/// 画布大小可选档位（壳宽百分比）：100%~125%，每 5% 一档
const List<int> kCanvasSizeSteps = [100, 105, 110, 115, 120, 125];

/// 画布大小默认值（125% = 原固定系数）
const int kCanvasSizeDefault = 125;

/// 把任意读入值规整到合法档位（容错：非档位值回退默认 125）
int normCanvasSize(dynamic v) {
  final n = (v is num) ? v.round() : kCanvasSizeDefault;
  return kCanvasSizeSteps.contains(n) ? n : kCanvasSizeDefault;
}

/// 图片导出画质档位（值 / 显示名）
const List<(String, String)> kImageQualitySteps = [
  ('original', '原画质'),
  ('4k', '4K'),
  ('2k', '2K'),
  ('1080p', '1080P'),
];

/// 规整图片画质值（非法值回退原画质）
String normImageQuality(dynamic v) {
  final s = v?.toString() ?? 'original';
  return kImageQualitySteps.any((e) => e.$1 == s) ? s : 'original';
}

/// 图片导出画质显示名
String imageQualityLabel(String v) {
  for (final e in kImageQualitySteps) {
    if (e.$1 == v) return e.$2;
  }
  return '原画质';
}

/// 普通图片画质对应的成品「长边」上限（像素）；原画质 = 0 不限制
int imageQualityMaxEdge(String v) => switch (v) {
      '4k' => 3840,
      '2k' => 2560,
      '1080p' => 1920,
      _ => 0,
    };

/// 长截图画质对应的画布「宽」上限（像素）；原画质 = 0 不限制
/// （长截图高度动辄几万，按宽度封顶才有意义：1080P≈手机截屏宽，2K/4K 依次加宽）
int longQualityMaxWidth(String v) => switch (v) {
      '4k' => 2160,
      '2k' => 1440,
      '1080p' => 1080,
      _ => 0,
    };

/// 图片导出画质（全局；设置页改、合成台读）
final ValueNotifier<String> gImageQuality = ValueNotifier<String>('original');
final ValueNotifier<String> gLongQuality = ValueNotifier<String>('original');

/// 合成画布大小（全局；设置页改、合成台读）——100~125，单位 %
final ValueNotifier<int> gCanvasVideo = ValueNotifier<int>(kCanvasSizeDefault);
final ValueNotifier<int> gCanvasImage = ValueNotifier<int>(kCanvasSizeDefault);
final ValueNotifier<int> gCanvasLive = ValueNotifier<int>(kCanvasSizeDefault);
final ValueNotifier<int> gCanvasLong = ValueNotifier<int>(kCanvasSizeDefault);

/// 自动取色开关（我的 → 通用设置）
final ValueNotifier<bool> gAutoPickBg = ValueNotifier<bool>(true);

/// 创作页卡片顺序（空 = 默认）
final ValueNotifier<List<String>> gHomeOrder = ValueNotifier<List<String>>([]);

/// 创作页被隐藏的卡片
final ValueNotifier<List<String>> gHomeHidden = ValueNotifier<List<String>>([]);

/// 创作页卡片的默认顺序（key 与 home_screen 一致）
const List<String> kDefaultHomeOrder = [
  'create',   // 开始创作
  'newShell', // 添加新壳
  'tplLib',   // 模板库
  'bgLib',    // 背景库
  'recent',   // 最近作品
];

/// 卡片显示名
const Map<String, String> kHomeCardNames = {
  'create': '开始创作',
  'newShell': '添加新壳',
  'tplLib': '模板库',
  'bgLib': '背景库',
  'recent': '最近作品',
};
