import 'update_screen.dart';
import '../services/export_store.dart';

import '../services/app_log.dart';

import '../theme/app_theme.dart';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import '../widgets/pad_util.dart';
import '../widgets/glass_top_bar.dart';
import '../widgets/anchored_glass_menu.dart';
import '../services/device_profile.dart';
import 'package:flutter/services.dart';

import 'package:package_info_plus/package_info_plus.dart';



import '../services/app_settings.dart';

import '../services/composer.dart';

import '../services/template_store.dart';

import '../widgets/main_shell.dart'
    show gTplGroups, gContentFit, gTplHidden, gTab, gThemeMode;

import 'tpl_library_screen.dart';



/// 我的页：资料卡 + 设置列表

class MeScreen extends StatefulWidget {

  const MeScreen({super.key});



  @override

  State<MeScreen> createState() => _MeScreenState();

}



class _MeScreenState extends State<MeScreen> {

  AppSettings _settings = AppSettings();

  String _version = '--'; // 真实安装包版本（随 app 更新）

  int _tplCount = 0; // 已导入模板数（真实数量）

  int _tplTransparent = 0; // 其中透明模板数

  int _workCount = 0; // 作品数（图库）

  Future<void> _loadWorkCount() async {
    final list = await ExportStore().load();
    if (!mounted) return;
    setState(() => _workCount = list.length);
  }




  @override

  void initState() {

    super.initState();
    _loadWorkCount();

    SettingsStore().load().then((s) {

      if (mounted) setState(() => _settings = s);

    });

    PackageInfo.fromPlatform().then((pi) {

      if (mounted) setState(() => _version = pi.version);

    });

    _loadTplCount();

    // 「我的」页在 IndexedStack 里不会重建，切回来时刷新模板数量

    gTab.addListener(_onTabChanged);

  }



  @override

  void dispose() {

    gTab.removeListener(_onTabChanged);

    super.dispose();

  }



  void _onTabChanged() {

    if (gTab.value == 2) _loadTplCount(); // 2 = 我的

  }



  Future<void> _loadTplCount() async {

    try {

      final list = await TemplateStore().load();

      if (!mounted) return;

      setState(() {

        _tplCount = list.length;

        _tplTransparent = list.where((t) => t.isTransparent).length;

      });

    } catch (_) {/* 读不到就保持 0 */}

  }



    /// 打开「设置」二级页面
  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _SettingsScreen(initial: _settings),
      ),
    ).then((_) async {
      final fresh = await SettingsStore().load();
      if (mounted) setState(() => _settings = fresh);
    });
  }



    void _showHelp() {

    showDialog(

      context: context,

      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFFFCFDFF),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),

        title: const Text('帮助与说明'),

        content: const SingleChildScrollView(

          child: Text(

            '壳映支持图片、视频与实况照片创作：\n\n'

            '1. 在「创作」页选择模板，或导入自制壳图并完成标定；\n'

            '2. 导入本地素材，可调整背景、方向、屏占比和画面合成方式；\n'

            '3. 实时预览后导出带壳图片、视频、长截图或实况照片；\n'

            '4. 导出结果可在「图库 → 作品」查看，也可保存到系统相册。\n\n'

            '视频最长支持 30 分钟；导出帧率可选原视频、24、30、48、60、90 或 120 FPS，优先使用硬件加速，失败时自动回退软件编码。',

            style: TextStyle(fontSize: 13.5, height: 1.5),

          ),

        ),

        actions: [

          TextButton(onPressed: () => Navigator.pop(context), child: const Text('好的')),

        ],

      ),

    );

  }



  /// 创作者卡片：头像左 + 名字/职责右（两位创作者）
  Widget _creatorCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('创作者',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          _creatorRow(
            asset: 'assets/creators/dev.png',
            name: '酷安@真不叫地主',
            role: '开发者',
          ),
          Divider(height: 1, color: AppColors.divider),
          _creatorRow(
            asset: 'assets/creators/tpl.png',
            name: '酷安@SOCMTK9300',
            role: '模板提供',
          ),
        ],
      ),
    );
  }

  Widget _creatorRow({
    required String asset,
    required String name,
    required String role,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          // 头像
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.divider),
              image: DecorationImage(
                image: AssetImage(asset),
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(width: 14),
          // 名字 + 职责
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(role,
                    style: TextStyle(
                        fontSize: 12, color: AppColors.textSub)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statTile(String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 10.5, color: AppColors.textSub)),
        ],
      ),
    );
  }

  @override

  Widget build(BuildContext context) {
    final pad = isPadLandscape(context);
    // 18 Fold 合盖外屏：单列内容，右侧给右下竖胶囊让出 72
    final outer = isFoldOuter(context);
    final docked = pad || outer;
    // pad：列表限宽 640 居中，右侧让出竖向 Tab 胶囊；手机：原来左右 14、底部留 96
    final side = pad
        ? ((MediaQuery.sizeOf(context).width - kPadDockInset - 640) / 2)
            .clamp(14.0, 200.0)
            .toDouble()
        : 0.0;

    return Stack(
      children: [
        

        Positioned(

          top: 0,

          left: pad ? 0 : 14,

          right: pad ? kPadDockInset : (outer ? kFoldOuterDockInset : 14),

          bottom: docked ? 0 : 96,

          child: ListView(

            padding: EdgeInsets.only(top: 98, left: side, right: side, bottom: docked ? 24 : 0),

            physics: const AlwaysScrollableScrollPhysics(),

            children: [

              // 资料卡

              Container(

                padding: const EdgeInsets.all(16),

                decoration: BoxDecoration(

                  color: AppColors.card,

                  borderRadius: BorderRadius.circular(18),

                  boxShadow: [

                    BoxShadow(

                      color: Colors.black.withValues(alpha: .04),

                      blurRadius: 12,

                      offset: const Offset(0, 4),

                    ),

                  ],

                ),

                child: Column(

                  children: [

                    Row(

                  children: [

                    Container(

                      width: 46,

                      height: 46,

                      decoration: BoxDecoration(

                        gradient: const LinearGradient(

                          begin: Alignment.topLeft,

                          end: Alignment.bottomRight,

                          colors: [AppColors.accent, Color(0xFF3FA2FF)],

                        ),

                        borderRadius: BorderRadius.circular(14),

                      ),

                      child: const Icon(Icons.smartphone, color: Colors.white, size: 24),

                    ),

                    const SizedBox(width: 14),

                    Column(

                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [

                        const Text(

                          '壳映',

                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),

                        ),

                      ],

                    ),

                  ],

                ),

                    const SizedBox(height: 16),

                    Container(

                      padding: const EdgeInsets.only(top: 14),

                      decoration: BoxDecoration(

                        border: Border(

                          top: BorderSide(color: AppColors.divider, width: 1),

                        ),

                      ),

                      child: Row(

                        children: [

                          _statTile('$_workCount', '作品'),

                          _statTile('${_tplCount - _tplTransparent}', '抠图模板'),

                          _statTile('$_tplTransparent', '透明模板'),

                        ],

                      ),

                    ),

                  ],

                ),

              ),

              const SizedBox(height: 16),

              // ── 创作者卡片（第一张卡与分组列表之间）──
              _creatorCard(),
              const SizedBox(height: 16),

              // iOS 分组列表

              Container(

                decoration: BoxDecoration(

                  color: AppColors.card,

                  borderRadius: BorderRadius.circular(18),

                  boxShadow: [

                    BoxShadow(

                      color: Colors.black.withValues(alpha: .04),

                      blurRadius: 12,

                      offset: const Offset(0, 4),

                    ),

                  ],

                ),

                child: Column(

                  children: [

                    _ListRow(

                      icon: Icons.grid_view_outlined,

                      title: '模板管理',

                      subtitle: _tplCount == 0

                          ? '暂无模板，去创作页添加'

                          : '$_tplCount 款模板 · 透明 $_tplTransparent',

                      onTap: () => Navigator.push(

                        context,

                        MaterialPageRoute(builder: (_) => const TplLibraryScreen()),

                      ),

                    ),

                    _divider(),


                    _ListRow(
                      icon: Icons.settings_outlined,
                      title: '设置',

                      subtitle: '导出 · 排序 · 外观',

                      onTap: _openSettings,

                    ),


                    _divider(),


                    _ListRow(

                      icon: Icons.help_outline,

                      title: '帮助与说明',

                      subtitle: '',

                      onTap: _showHelp,

                    ),

                    _divider(),

                    _ListRow(
                      icon: Icons.bug_report_outlined,
                      title: '日志抓取',
                      subtitle: '导出运行日志 txt',
                      onTap: () => AppLog.exportAndShare(context),
                    ),

                    _divider(),

                    _ListRow(

                      icon: Icons.update_outlined,

                      title: '版本更新',

                      subtitle: _version,

                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const UpdateScreen()),
                      ),

                    ),

                  ],

                ),

              ),

            ],

          ),

        ),
        // 顶栏渐变模糊（只影响视觉，不拦点击）
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 100,
          child: IgnorePointer(
            child: ClipRect(
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (rect) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black,
                    Colors.black,
                    Color(0x8C000000),
                    Color(0x00000000),
                  ],
                  stops: [0.0, 0.70, 0.88, 1.0],
                ).createShader(rect),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          AppColors.bg.withValues(alpha: .98),
                          AppColors.bg.withValues(alpha: .92),
                          AppColors.bg.withValues(alpha: .55),
                          AppColors.bg.withValues(alpha: 0),
                        ],
                        stops: const [0.0, 0.62, 0.84, 1.0],
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(

          top: 40,

          left: 20,

          child: Text(

            '我的',

            style: TextStyle(

              fontSize: 26,

              fontWeight: FontWeight.w800,

              color: AppColors.text,

            ),

          ),

        ),

      ],

    );

  }



  Widget _divider() => Divider(

        height: 1,

        indent: 52,

        endIndent: 0,

        color: AppColors.dividerSoft,

      );

}



class _ListRow extends StatelessWidget {

  final IconData icon;

  final String title;

  final String subtitle;

  final VoidCallback onTap;



  const _ListRow({

    required this.icon,

    required this.title,

    required this.subtitle,

    required this.onTap,

  });



  @override

  Widget build(BuildContext context) {

    return InkWell(

      onTap: onTap,

      child: Padding(

        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),

        child: Row(

          children: [

            Container(

              width: 30,

              height: 30,

              decoration: BoxDecoration(

                color: AppColors.accent.withValues(alpha: .1),

                borderRadius: BorderRadius.circular(8),

              ),

              child: Icon(icon, size: 17, color: AppColors.accent),

            ),

            const SizedBox(width: 12),

            Expanded(

              child: Text(

                title,

                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),

              ),

            ),

            Text(

              subtitle,

              style: TextStyle(fontSize: 12, color: AppColors.textSub),

            ),

            const SizedBox(width: 4),

            Icon(Icons.chevron_right, size: 18, color: AppColors.textSub),

          ],

        ),

      ),

    );

  }

}



/// 导出设置分类：视频 / 图片 / 实况
enum _ExportKind { video, image, live }

/// 导出设置正文（视频 / 图片 / 实况三类共用）
class _ExportSettingsBody extends StatefulWidget {
  final AppSettings initial;
  final _ExportKind kind;
  final ValueChanged<AppSettings>? onChanged;

  const _ExportSettingsBody({
    required this.initial,
    required this.kind,
    this.onChanged,
  });

  @override
  State<_ExportSettingsBody> createState() => _ExportSettingsBodyState();
}

class _ExportSettingsBodyState extends State<_ExportSettingsBody> {
  late Quality _quality = widget.initial.quality;
  late bool _hardware = widget.initial.hardware;
  late int _fps = widget.initial.fps;
  late Quality _liveQuality = widget.initial.liveQuality;
  late bool _liveHardware = widget.initial.liveHardware;
  late int _liveFps = widget.initial.liveFps;
  late String _imageQuality = normImageQuality(widget.initial.imageQuality);
  late String _longQuality = normImageQuality(widget.initial.longQuality);
  late String _liveImageQuality =
      normImageQuality(widget.initial.liveImageQuality);

  static const _qualityOptions = [
    Quality.original,
    Quality.p1080,
    Quality.p720,
  ];
  static const _fpsOptions = [0, 24, 30, 48, 60, 90, 120];

  /// 改动即生效 + 立刻写盘（**只改本页字段**，其它设置保留）
  Future<void> _apply() async {
    final cur = await SettingsStore().load();
    late AppSettings next;
    switch (widget.kind) {
      case _ExportKind.video:
        next = cur.copyWith(
          quality: _quality,
          hardware: _hardware,
          fps: _fps,
        );
      case _ExportKind.image:
        next = cur.copyWith(
          imageQuality: _imageQuality,
          longQuality: _longQuality,
        );
      case _ExportKind.live:
        next = cur.copyWith(
          liveImageQuality: _liveImageQuality,
          liveQuality: _liveQuality,
          liveHardware: _liveHardware,
          liveFps: _liveFps,
        );
    }
    await SettingsStore().save(next);
    if (widget.kind == _ExportKind.image) {
      gImageQuality.value = _imageQuality;
      gLongQuality.value = _longQuality;
    }
    widget.onChanged?.call(next);
  }

  String _qLabel(Quality q) => switch (q) {
        Quality.original => '原画质',
        Quality.p1080 => '1080P',
        Quality.p720 => '720P',
      };

  Widget _qualityRow({
    required IconData icon,
    required String keyPrefix,
    required Quality value,
    required ValueChanged<Quality> onChanged,
    String label = '输出画质',
  }) =>
      GlassSelectRow(
        icon: icon,
        label: label,
        valueText: _qLabel(value),
        capsuleKey: Key(keyPrefix),
        menuWidth: 172,
        maxHeight: 240,
        options: const [
          SettingOption('原画质', Icons.auto_awesome_outlined),
          SettingOption('1080P', Icons.hd_outlined),
          SettingOption('720P', Icons.sd_outlined),
        ],
        selectedIndex: _qualityOptions.indexOf(value).clamp(0, 2),
        onPick: (i) => onChanged(_qualityOptions[i]),
      );

  Widget _fpsRow({
    required String keyPrefix,
    required int value,
    required ValueChanged<int> onChanged,
  }) =>
      GlassSelectRow(
        icon: Icons.speed_outlined,
        label: '导出帧率',
        valueText: value <= 0 ? '原帧率' : '$value fps',
        capsuleKey: Key(keyPrefix),
        menuWidth: 160,
        maxHeight: 400,
        options: [
          for (final f in _fpsOptions)
            SettingOption(f <= 0 ? '原帧率' : '$f fps', Icons.speed_outlined),
        ],
        selectedIndex: _fpsOptions.contains(value) ? _fpsOptions.indexOf(value) : 0,
        onPick: (i) => onChanged(_fpsOptions[i]),
      );

  Widget _hardwareRow({
    required String keyPrefix,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) =>
      GlassSelectRow(
        icon: Icons.memory_outlined,
        label: '编码方式',
        valueText: value ? '硬件加速' : '软件编码',
        capsuleKey: Key(keyPrefix),
        menuWidth: 172,
        maxHeight: 220,
        options: const [
          SettingOption('硬件加速', Icons.memory_outlined),
          SettingOption('软件编码', Icons.developer_board_outlined),
        ],
        selectedIndex: value ? 0 : 1,
        onPick: (i) => onChanged(i == 0),
      );

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
        child: Text(
          text,
          style: TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.textSub),
        ),
      );

  List<Widget> _rows() {
    switch (widget.kind) {
      case _ExportKind.video:
        return [
          _qualityRow(
            icon: Icons.high_quality_outlined,
            keyPrefix: 'select-quality',
            value: _quality,
            onChanged: (v) {
              setState(() => _quality = v);
              _apply();
            },
          ),
          _fpsRow(
            keyPrefix: 'select-fps',
            value: _fps,
            onChanged: (v) {
              setState(() => _fps = v);
              _apply();
            },
          ),
          _hardwareRow(
            keyPrefix: 'select-hardware',
            value: _hardware,
            onChanged: (v) {
              setState(() => _hardware = v);
              _apply();
            },
          ),
          _note('建议选 1080P + 30 帧：导出速度最快，效果最佳；'
              '选「原画质 + 原帧率」视频规格过高，导出会明显变慢。'),
        ];
      case _ExportKind.image:
        return [
          GlassSelectRow(
            icon: Icons.image_outlined,
            label: '图片导出画质',
            valueText: imageQualityLabel(_imageQuality),
            capsuleKey: const Key('select-image-quality'),
            menuWidth: 172,
            maxHeight: 280,
            options: [
              for (final q in kImageQualitySteps)
                SettingOption(q.$2, Icons.image_outlined),
            ],
            selectedIndex: kImageQualitySteps
                .indexWhere((e) => e.$1 == _imageQuality)
                .clamp(0, kImageQualitySteps.length - 1),
            onPick: (i) {
              setState(() => _imageQuality = kImageQualitySteps[i].$1);
              _apply();
            },
          ),
          GlassSelectRow(
            icon: Icons.photo_size_select_large_outlined,
            label: '长截图导出画质',
            valueText: imageQualityLabel(_longQuality),
            capsuleKey: const Key('select-long-quality'),
            menuWidth: 172,
            maxHeight: 280,
            options: [
              for (final q in kImageQualitySteps)
                SettingOption(q.$2, Icons.photo_size_select_large_outlined),
            ],
            selectedIndex: kImageQualitySteps
                .indexWhere((e) => e.$1 == _longQuality)
                .clamp(0, kImageQualitySteps.length - 1),
            onPick: (i) {
              setState(() => _longQuality = kImageQualitySteps[i].$1);
              _apply();
            },
          ),
          _note('图片导出画质按成品长边封顶（4K=3840 / 2K=2560 / 1080P=1920）；'
              '长截图按画布宽度封顶（4K=2160 / 2K=1440 / 1080P=1080）。只缩不放。'),
        ];
      case _ExportKind.live:
        return [
          // 实况 = 图片（封面帧）+ 视频，两类输出画质分别设置
          GlassSelectRow(
            icon: Icons.image_outlined,
            label: '图片输出画质',
            valueText: imageQualityLabel(_liveImageQuality),
            capsuleKey: const Key('select-live-image-quality'),
            menuWidth: 172,
            maxHeight: 280,
            options: [
              for (final q in kImageQualitySteps)
                SettingOption(q.$2, Icons.image_outlined),
            ],
            selectedIndex: kImageQualitySteps
                .indexWhere((e) => e.$1 == _liveImageQuality)
                .clamp(0, kImageQualitySteps.length - 1),
            onPick: (i) {
              setState(() => _liveImageQuality = kImageQualitySteps[i].$1);
              _apply();
            },
          ),
          _qualityRow(
            icon: Icons.high_quality_outlined,
            keyPrefix: 'select-live-quality',
            label: '视频输出画质',
            value: _liveQuality,
            onChanged: (v) {
              setState(() => _liveQuality = v);
              _apply();
            },
          ),
          _fpsRow(
            keyPrefix: 'select-live-fps',
            value: _liveFps,
            onChanged: (v) {
              setState(() => _liveFps = v);
              _apply();
            },
          ),
          _hardwareRow(
            keyPrefix: 'select-live-hardware',
            value: _liveHardware,
            onChanged: (v) {
              setState(() => _liveHardware = v);
              _apply();
            },
          ),
          _note('实况导出设置独立于视频/图片：图片输出画质管封面帧（按长边封顶，4K=3840 / '
              '2K=2560 / 1080P=1920），视频输出画质 / 帧率 / 编码方式管实况视频部分。'),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 6, 0, 24),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: glassCardGradient(),
        border: Border.all(color: glassCardBorder(), width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _rows(),
      ),
    );
  }
}

/// 创作页排序：拖动 + 眼睛隐藏 + 恢复默认（即时保存）
Future<void> showHomeSortSheet(BuildContext context) async {
  final s = await SettingsStore().load();
  final order = s.homeOrder.isEmpty
      ? List<String>.from(kDefaultHomeOrder)
      : List<String>.from(s.homeOrder);
  for (final k in kDefaultHomeOrder) {
    if (!order.contains(k)) order.add(k);
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _HomeSortSheet(
      order: order,
      hidden: List<String>.from(s.homeHidden),
      onChanged: (o, h) async {
        final cur = await SettingsStore().load();
        await SettingsStore().save(cur.copyWith(homeOrder: o, homeHidden: h));
        gHomeOrder.value = List<String>.from(o);
        gHomeHidden.value = List<String>.from(h);
      },
    ),
  );
}

class _HomeSortSheet extends StatefulWidget {
  final List<String> order;
  final List<String> hidden;
  final Future<void> Function(List<String>, List<String>) onChanged;
  const _HomeSortSheet({
    required this.order,
    required this.hidden,
    required this.onChanged,
  });
  @override
  State<_HomeSortSheet> createState() => _HomeSortSheetState();
}

class _HomeSortSheetState extends State<_HomeSortSheet> {
  late List<String> _order = List<String>.from(widget.order);
  late Set<String> _hidden = widget.hidden.toSet();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 96),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: glassCardGradient(),
          border: Border.all(color: glassCardBorder(), width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Text('创作页排序',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            ),
            const SizedBox(height: 4),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: Text('拖动调整顺序 · 点眼睛隐藏卡片',
                  style: TextStyle(fontSize: 11, color: Color(0xFF8A93A6))),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: _order.length * 46.0,
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: _order.length,
                onReorderItem: (o, n) {
                  setState(() {
                    _order.insert(n, _order.removeAt(o));
                  });
                  widget.onChanged(_order, _hidden.toList());
                },
                itemBuilder: (context, i) {
                  final key = _order[i];
                  final off = _hidden.contains(key);
                  return SizedBox(
                    key: ValueKey(key),
                    height: 46,
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.only(right: 10),
                            child: Icon(Icons.drag_handle,
                                size: 20, color: Color(0xFFB9C2D6)),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            kHomeCardNames[key] ?? key,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: off
                                  ? const Color(0xFFB6BECD)
                                  : const Color(0xFF12162A),
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () {
                            setState(() {
                              if (off) {
                                _hidden.remove(key);
                              } else {
                                _hidden.add(key);
                              }
                            });
                            widget.onChanged(_order, _hidden.toList());
                          },
                          child: Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: off
                                  ? const Color(0xFFF2F4F8)
                                  : const Color(0xFFEAF2FF),
                            ),
                            child: Icon(
                              off ? Icons.visibility_off : Icons.visibility,
                              size: 15,
                              color: off
                                  ? const Color(0xFFB6BECD)
                                  : AppColors.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  );
                },
              ),
            ),
            GestureDetector(
              onTap: () {
                setState(() {
                  _order = List<String>.from(kDefaultHomeOrder);
                  _hidden = <String>{};
                });
                widget.onChanged(_order, _hidden.toList());
                Navigator.pop(context);
              },
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.restart_alt, size: 16, color: AppColors.accent),
                    SizedBox(width: 4),
                    Text('恢复默认顺序',
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.accent)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


// ══════════════════════════════════════════════════════════════
// 设置（二级页面）+ 三级页面
// 设计语言：柔光玻璃卡片 + Material 线性图标 + 主色 #2F6BFF（与全 App 一致）
// ══════════════════════════════════════════════════════════════

/// 二级/三级页共用顶栏：全局统一 GlassTopBar（高 45、标签居中、Ø40 玻璃返回钮）
class _SettingsHeader extends StatelessWidget {
  final String title;
  const _SettingsHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    // 顶栏高 45、标题居中、左侧玻璃返回钮、渐变模糊到栏底为 0
    return GlassTopBar(
      title: title,
      onBack: () => Navigator.pop(context),
    );
  }
}

/// 设置项里的一个选项（菜单用）
class SettingOption {
  final String label;
  final IconData icon;
  const SettingOption(this.label, this.icon);
}

/// 全局统一的「胶囊 + 锚定玻璃菜单」选择器
/// —— 与「版本更新」页的更新源切换完全同款：
///    右侧 30 高胶囊（accent 8% 底、1px accent 18% 边框、圆角 15、12/w700 主色 + expand_more 17），
///    点击弹出锚定玻璃菜单，当前项行尾打勾。
/// 设置页里所有「选择 / 开关」都用它，替代分段按钮与 Switch。
class GlassSelectRow extends StatelessWidget {
  final IconData icon;
  final String label;

  /// 右侧胶囊显示的当前值
  final String valueText;

  /// 菜单选项（顺序即索引）
  final List<SettingOption> options;
  final int selectedIndex;
  final ValueChanged<int> onPick;

  /// 胶囊 key（测试 / 定位用）
  final Key? capsuleKey;
  final double menuWidth;
  final double maxHeight;

  const GlassSelectRow({
    super.key,
    required this.icon,
    required this.label,
    required this.valueText,
    required this.options,
    required this.selectedIndex,
    required this.onPick,
    this.capsuleKey,
    this.menuWidth = 180,
    this.maxHeight = 420,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 10),
          Builder(
            builder: (btnCtx) => GestureDetector(
              key: capsuleKey,
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                showAnchoredGlassMenu(
                  anchorContext: btnCtx,
                  menuWidth: menuWidth,
                  maxHeight: maxHeight,
                  items: [
                    for (var i = 0; i < options.length; i++)
                      AnchoredMenuItem(
                        icon: options[i].icon,
                        label: options[i].label,
                        checked: i == selectedIndex,
                        onTap: () => onPick(i),
                      ),
                  ],
                );
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 168),
                child: Container(
                  height: 30,
                  padding: const EdgeInsets.only(left: 11, right: 6),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: AppColors.accent.withValues(alpha: .18),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          valueText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(Icons.expand_more_rounded,
                          size: 17, color: AppColors.accent),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 开关类设置 → 胶囊菜单（开启 / 关闭）
class GlassSwitchRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Key? capsuleKey;

  const GlassSwitchRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
    this.capsuleKey,
  });

  @override
  Widget build(BuildContext context) {
    return GlassSelectRow(
      icon: icon,
      label: label,
      valueText: value ? '开启' : '关闭',
      capsuleKey: capsuleKey,
      menuWidth: 150,
      maxHeight: 200,
      options: const [
        SettingOption('开启', Icons.check_circle_outline),
        SettingOption('关闭', Icons.remove_circle_outline),
      ],
      selectedIndex: value ? 0 : 1,
      onPick: (i) => onChanged(i == 0),
    );
  }
}

/// 打开设置页（合成台右上角设置按钮直达）
Future<void> openSettingsPage(BuildContext context) async {
  final s = await SettingsStore().load();
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => _SettingsScreen(initial: s)),
  );
}

/// 二级页面：设置（分组列表）
class _SettingsScreen extends StatefulWidget {
  final AppSettings initial;
  const _SettingsScreen({required this.initial});

  @override
  State<_SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<_SettingsScreen> {
  late AppSettings _s = widget.initial;

  AppSettings _copy({
    bool? autoPickBg,
    bool? autoSaveBg,
    bool? bootAnim,
    String? themeMode,
    String? contentFit,
    int? canvasVideo,
    int? canvasImage,
    int? canvasLive,
    int? canvasLong,
  }) =>
      // 用 copyWith 只改指定字段，其余（画质/图片画质/实况设置等）原样保留
      _s.copyWith(
        autoSaveBg: autoSaveBg,
        autoPickBg: autoPickBg,
        bootAnim: bootAnim,
        themeMode: themeMode,
        contentFit: contentFit,
        canvasVideo: canvasVideo,
        canvasImage: canvasImage,
        canvasLive: canvasLive,
        canvasLong: canvasLong,
      );

  @override
  void initState() {
    super.initState();
    // 从磁盘重新读一次，避免进页面时用的是旧快照
    SettingsStore().load().then((v) {
      if (mounted) setState(() => _s = v);
    });
  }

  Future<void> _save() async {
    // 只覆盖本页负责的字段，其它设置从磁盘读回后再写，避免互相冲掉
    final cur = await SettingsStore().load();
    _s = cur.copyWith(
      autoSaveBg: _s.autoSaveBg,
      autoPickBg: _s.autoPickBg,
      bootAnim: _s.bootAnim,
      themeMode: _s.themeMode,
      contentFit: _s.contentFit,
      canvasVideo: _s.canvasVideo,
      canvasImage: _s.canvasImage,
      canvasLive: _s.canvasLive,
      canvasLong: _s.canvasLong,
    );
    await SettingsStore().save(_s);
    gAutoPickBg.value = _s.autoPickBg;
    gContentFit.value = _s.contentFit;
    gThemeMode.value = AppTheme.parse(_s.themeMode);
    gCanvasVideo.value = normCanvasSize(_s.canvasVideo);
    gCanvasImage.value = normCanvasSize(_s.canvasImage);
    gCanvasLive.value = normCanvasSize(_s.canvasLive);
    gCanvasLong.value = normCanvasSize(_s.canvasLong);
  }

  /// 设置某一项合成画布大小（100~125，每 5 一档）
  Future<void> _setCanvas({int? video, int? image, int? live, int? long}) async {
    setState(() => _s = _copy(
          canvasVideo: video,
          canvasImage: image,
          canvasLive: live,
          canvasLong: long,
        ));
    await _save();
  }

  /// 进入对应导出设置子页（视频 / 图片 / 实况），返回后刷新一级摘要
  Future<void> _openExportSettings(_ExportKind kind) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _ExportSettingsPage(initial: _s, kind: kind),
      ),
    );
    final fresh = await SettingsStore().load();
    if (mounted) setState(() => _s = fresh);
  }

  @override
  Widget build(BuildContext context) {
    final pad = isPadLandscape(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Row(
        children: [
          Expanded(
            flex: pad ? 2 : 6,
            child: Column(
        children: [
          const _SettingsHeader(title: '设置'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
              children: [
                _groupTitle('创作与导出'),
                _card([
                  // 画面合成 & 自动留存背景：从导出默认设置外移到一级界面
                  GlassSelectRow(
                    icon: Icons.aspect_ratio_outlined,
                    label: '画面合成',
                    valueText: _s.contentFit == 'stretch' ? '拉伸贴合' : '等比裁切',
                    capsuleKey: const Key('select-content-fit'),
                    menuWidth: 178,
                    maxHeight: 220,
                    options: const [
                      SettingOption('等比裁切', Icons.crop_free),
                      SettingOption('拉伸贴合', Icons.open_in_full),
                    ],
                    selectedIndex: _s.contentFit == 'stretch' ? 1 : 0,
                    onPick: (i) async {
                      setState(() =>
                          _s = _copy(contentFit: i == 0 ? 'cover' : 'stretch'));
                      await _save();
                    },
                  ),
                  GlassSwitchRow(
                    icon: Icons.save_outlined,
                    label: '自动留存模板背景',
                    value: _s.autoSaveBg,
                    capsuleKey: const Key('switch-auto-save-bg'),
                    onChanged: (v) async {
                      setState(() => _s = _copy(autoSaveBg: v));
                      await _save();
                    },
                  ),
                  _row(Icons.movie_outlined, '视频导出设置',
                      '${_s.qualityLabel} · ${_s.fpsLabel} · ${_s.hardwareLabel}',
                      () => _openExportSettings(_ExportKind.video)),
                  _row(
                      Icons.image_outlined,
                      '图片导出设置',
                      '${imageQualityLabel(_s.imageQuality)} · 长截图 '
                          '${imageQualityLabel(_s.longQuality)}',
                      () => _openExportSettings(_ExportKind.image)),
                  _row(Icons.motion_photos_on_outlined, '实况导出设置',
                      '图片 ${_s.liveImageQualityLabel} · 视频 ${_s.liveQualityLabel} · '
                          '${_s.liveFpsLabel} · ${_s.liveHardwareLabel}',
                      () => _openExportSettings(_ExportKind.live)),
                  _row(Icons.sort_outlined, '模板库排序', null, () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const _TplSortPage()),
                    );
                  }),
                  _row(Icons.view_week_outlined, '创作页排序', null, () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const _HomeSortPage()),
                    );
                  }),
                ]),
                _groupTitle('画布大小调整'),
                _card([
                  GlassSelectRow(
                    icon: Icons.movie_outlined,
                    label: '视频合成',
                    valueText: '${_s.canvasVideo}%',
                    capsuleKey: const Key('canvas-size-video'),
                    menuWidth: 150,
                    maxHeight: 330,
                    options: [
                      for (final p in kCanvasSizeSteps)
                        SettingOption('$p%', Icons.aspect_ratio_outlined),
                    ],
                    selectedIndex: kCanvasSizeSteps.indexOf(
                        normCanvasSize(_s.canvasVideo)),
                    onPick: (i) =>
                        _setCanvas(video: kCanvasSizeSteps[i]),
                  ),
                  GlassSelectRow(
                    icon: Icons.image_outlined,
                    label: '图片合成',
                    valueText: '${_s.canvasImage}%',
                    capsuleKey: const Key('canvas-size-image'),
                    menuWidth: 150,
                    maxHeight: 330,
                    options: [
                      for (final p in kCanvasSizeSteps)
                        SettingOption('$p%', Icons.aspect_ratio_outlined),
                    ],
                    selectedIndex: kCanvasSizeSteps.indexOf(
                        normCanvasSize(_s.canvasImage)),
                    onPick: (i) =>
                        _setCanvas(image: kCanvasSizeSteps[i]),
                  ),
                  GlassSelectRow(
                    icon: Icons.motion_photos_on_outlined,
                    label: '实况合成',
                    valueText: '${_s.canvasLive}%',
                    capsuleKey: const Key('canvas-size-live'),
                    menuWidth: 150,
                    maxHeight: 330,
                    options: [
                      for (final p in kCanvasSizeSteps)
                        SettingOption('$p%', Icons.aspect_ratio_outlined),
                    ],
                    selectedIndex: kCanvasSizeSteps.indexOf(
                        normCanvasSize(_s.canvasLive)),
                    onPick: (i) => _setCanvas(live: kCanvasSizeSteps[i]),
                  ),
                  GlassSelectRow(
                    icon: Icons.photo_size_select_large_outlined,
                    label: '长截图合成',
                    valueText: '${_s.canvasLong}%',
                    capsuleKey: const Key('canvas-size-long'),
                    menuWidth: 150,
                    maxHeight: 330,
                    options: [
                      for (final p in kCanvasSizeSteps)
                        SettingOption('$p%', Icons.aspect_ratio_outlined),
                    ],
                    selectedIndex: kCanvasSizeSteps.indexOf(
                        normCanvasSize(_s.canvasLong)),
                    onPick: (i) => _setCanvas(long: kCanvasSizeSteps[i]),
                  ),
                ]),
                _groupTitle('界面'),
                _card([
                  GlassSwitchRow(
                    icon: Icons.brush_outlined,
                    label: '自动取色',
                    value: _s.autoPickBg,
                    capsuleKey: const Key('switch-auto-pick-bg'),
                    onChanged: (v) async {
                      setState(() => _s = _copy(autoPickBg: v));
                      await _save();
                    },
                  ),
                  GlassSelectRow(
                    icon: Icons.brightness_6_outlined,
                    label: '背景模式',
                    valueText: _s.themeModeLabel,
                    capsuleKey: const Key('select-theme-mode'),
                    menuWidth: 175,
                    options: const [
                      SettingOption('白色', Icons.light_mode_outlined),
                      SettingOption('黑色', Icons.dark_mode_outlined),
                      SettingOption('跟随系统', Icons.brightness_auto_outlined),
                    ],
                    selectedIndex: switch (_s.themeMode) {
                      'dark' => 1,
                      'system' => 2,
                      _ => 0,
                    },
                    onPick: (i) async {
                      setState(() => _s = _copy(
                          themeMode: const ['light', 'dark', 'system'][i]));
                      await _save();
                    },
                  ),
                ]),
                _groupTitle('数据'),
                _card([
                  GlassSwitchRow(
                    icon: Icons.play_circle_outline,
                    label: '开屏动画',
                    value: _s.bootAnim,
                    capsuleKey: const Key('switch-boot-anim'),
                    onChanged: (v) async {
                      setState(() => _s = _copy(bootAnim: v));
                      await _save();
                    },
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
          ),
          if (pad) ...[
            const VerticalDivider(width: 1),
            Expanded(
              flex: 4,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (k, title) in const [
                      (_ExportKind.video, '视频导出设置'),
                      (_ExportKind.image, '图片导出设置'),
                      (_ExportKind.live, '实况导出设置'),
                    ]) ...[
                      _groupTitle(title),
                      _ExportSettingsBody(
                        initial: _s,
                        kind: k,
                        onChanged: (fresh) {
                          if (mounted) setState(() => _s = fresh);
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _groupTitle(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Text(s,
            style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textSub,
                letterSpacing: .3)),
      );

  Widget _card(List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: glassCardGradient(),
          border: Border.all(color: glassCardBorder(), width: 1.5),
        ),
        // stretch：让每行铺满卡片宽度，右侧 › 才能与其它行对齐
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _row(IconData icon, String label, String? value, VoidCallback? onTap) {
    // 右侧统一结构：值（定宽右对齐）+ 箭头位（无箭头也占位）→ 所有行箭头严格对齐
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.accent),
            const SizedBox(width: 12),
            Expanded(
              flex: 1,
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.w700)),
            ),
            if (value != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, color: AppColors.textSub)),
              ),
            // 箭头：固定 20px + 左间距 6；无箭头时用等宽留白占位
            const SizedBox(width: 6),
            SizedBox(
              width: 20,
              child: onTap != null
                  ? Icon(Icons.chevron_right,
                      size: 20, color: AppColors.textFaint)
                  : null,
            ),
          ],
        ),
      ),
    );
  }

}

/// 三级页：导出设置（按视频 / 图片 / 实况拆分）
class _ExportSettingsPage extends StatelessWidget {
  final AppSettings initial;
  final _ExportKind kind;
  const _ExportSettingsPage({required this.initial, required this.kind});

  @override
  Widget build(BuildContext context) {
    final title = switch (kind) {
      _ExportKind.video => '视频导出设置',
      _ExportKind.image => '图片导出设置',
      _ExportKind.live => '实况导出设置',
    };
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          _SettingsHeader(title: title),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
              child: _ExportSettingsBody(initial: initial, kind: kind),
            ),
          ),
        ],
      ),
    );
  }
}

/// 三级页：模板库排序（原弹卡内容）
/// 三级页：模板库排序（全宽卡片，与导出默认设置同宽）
class _TplSortPage extends StatefulWidget {
  const _TplSortPage();

  @override
  State<_TplSortPage> createState() => _TplSortPageState();
}

class _TplSortPageState extends State<_TplSortPage> {
  late List<String> _order = () {
    final cur = tplGroupOrder();
    return cur.isEmpty ? <String>[] : List<String>.from(cur);
  }();

  late Set<String> _hidden = gTplHidden.value.toSet();

  Future<void> _save() async {
    final s = await SettingsStore().load();
    await SettingsStore().save(
        s.copyWith(tplGroups: _order, tplHidden: _hidden.toList()));
    gTplGroups.value = _order;
    gTplHidden.value = _hidden.toList();
  }

  Future<void> _reset() async {
    setState(() {
      _order = <String>[];
      _hidden = <String>{};
    });
    // ⚠️ 不能 new 一个默认 AppSettings 覆盖：那把其它设置全清空了
    await _save();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    // 仅小米 18 Fold：模板库分组走右下竖胶囊（一屏 6 个，其余上滑）→ 排序页显示「前 6」分区
    final isFold = DeviceProfile.isXiaomi18Fold;
    return _SortScaffold(
      title: '模板库排序',
      hint: isFold
          ? '拖动右侧 ≡ 调整顺序，点眼睛隐藏 / 显示\n前 6 个直接显示在右侧竖栏，其余上滑查看'
          : '拖动右侧 ≡ 调整分组顺序，点眼睛隐藏/显示',
      order: _order,
      hidden: _hidden,
      topCount: isFold ? 6 : null,
      onReorder: (oldI, newI) {
        setState(() {
                    final it = _order.removeAt(oldI);
          _order.insert(newI, it);
        });
        _save();
      },
      onToggle: (k) {
        setState(() {
          if (!_hidden.remove(k)) _hidden.add(k);
        });
        _save();
      },
      onReset: _reset,
    );
  }
}

/// 三级页：创作页排序（全宽卡片）
class _HomeSortPage extends StatefulWidget {
  const _HomeSortPage();

  @override
  State<_HomeSortPage> createState() => _HomeSortPageState();
}

class _HomeSortPageState extends State<_HomeSortPage> {
  late List<String> _order = () {
    final cur = gHomeOrder.value;
    return cur.isEmpty ? List<String>.from(kDefaultHomeOrder) : List<String>.from(cur);
  }();

  late Set<String> _hidden = gHomeHidden.value.toSet();

  Future<void> _save() async {
    final s = await SettingsStore().load();
    await SettingsStore().save(
        s.copyWith(homeOrder: _order, homeHidden: _hidden.toList()));
    gHomeOrder.value = _order;
    gHomeHidden.value = _hidden.toList();
  }

  Future<void> _reset() async {
    setState(() {
      _order = List<String>.from(kDefaultHomeOrder);
      _hidden = <String>{};
    });
    gHomeOrder.value = <String>[];
    gHomeHidden.value = <String>[];
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    return _SortScaffold(
      title: '创作页排序',
      hint: '拖动右侧 ≡ 调整卡片顺序，点眼睛隐藏/显示',
      order: _order,
      hidden: _hidden,
      labelOf: (k) => kHomeCardNames[k] ?? k,
      onReorder: (oldI, newI) {
        setState(() {
                    final it = _order.removeAt(oldI);
          _order.insert(newI, it);
        });
        _save();
      },
      onToggle: (k) {
        setState(() {
          if (!_hidden.remove(k)) _hidden.add(k);
        });
        _save();
      },
      onReset: _reset,
    );
  }
}

/// 排序页通用骨架（全宽卡片 + 拖动 + 眼睛 + 恢复默认）
class _SortScaffold extends StatelessWidget {
  final String title;
  final String hint;
  final List<String> order;
  final Set<String> hidden;
  final String Function(String)? labelOf;
  final void Function(int, int) onReorder;
  final void Function(String) onToggle;
  final VoidCallback onReset;
  /// 仅小米 18 Fold 传入（6）：前 N 个可见分组在竖栏里直接显示，其余上滑查看
  final int? topCount;

  const _SortScaffold({
    required this.title,
    required this.hint,
    required this.order,
    required this.hidden,
    required this.onReorder,
    required this.onToggle,
    required this.onReset,
    this.labelOf,
    this.topCount,
  });

  @override
  Widget build(BuildContext context) {
    // 可见分组序号（1 起，跳过隐藏项）与「前 N」分区线所在的下标
    final ords = <int, int>{};
    int? bandAfter;
    var seen = 0;
    for (var i = 0; i < order.length; i++) {
      if (hidden.contains(order[i])) continue;
      seen++;
      ords[i] = seen;
      if (topCount != null && seen == topCount) bandAfter = i;
    }
    final showTop = topCount != null;
    final hasMore = bandAfter != null && bandAfter < order.length - 1;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          _SettingsHeader(title: title),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 30),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
                  child: Text(hint,
                      style: TextStyle(
                          fontSize: 11.5, color: AppColors.textSub)),
                ),
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: glassCardGradient(),
                    border: Border.all(color: glassCardBorder(), width: 1.5),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: order.length,
                    onReorderItem: onReorder,
                    proxyDecorator: (child, i, anim) => Material(
                      color: Colors.transparent,
                      child: child,
                    ),
                    itemBuilder: (ctx, i) {
                      final k = order[i];
                      final isHidden = hidden.contains(k);
                      final label = labelOf?.call(k) ?? k;
                      final ord = ords[i];
                      final bandHere = hasMore && bandAfter == i;
                      final row = Container(
                        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: bandHere
                                  ? Colors.transparent
                                  : const Color(0xFFF2F5FA),
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (showTop) ...[
                              Container(
                                width: 18,
                                height: 18,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: (ord != null &&
                                          ord <= topCount! &&
                                          !isHidden)
                                      ? AppColors.accent.withValues(alpha: .12)
                                      : Colors.transparent,
                                  border: Border.all(
                                    color: (ord != null &&
                                            ord <= topCount! &&
                                            !isHidden)
                                        ? AppColors.accent
                                            .withValues(alpha: .45)
                                        : AppColors.textFaint
                                            .withValues(alpha: .5),
                                    width: 1.2,
                                  ),
                                ),
                                child: Text(
                                  ord != null ? '$ord' : '–',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: (ord != null &&
                                            ord <= topCount! &&
                                            !isHidden)
                                        ? AppColors.accent
                                        : AppColors.textFaint,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                            ],
                            Expanded(
                              child: Text(label,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: isHidden
                                          ? AppColors.textFaint
                                          : AppColors.text)),
                            ),
                            GestureDetector(
                              onTap: () => onToggle(k),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: Icon(
                                  isHidden
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 19,
                                  color: isHidden
                                      ? AppColors.textFaint
                                      : AppColors.textSub,
                                ),
                              ),
                            ),
                            ReorderableDragStartListener(
                              index: i,
                              child: Icon(Icons.drag_handle,
                                  size: 20, color: AppColors.textFaint),
                            ),
                          ],
                        ),
                      );
                      if (!bandHere) {
                        return Container(key: ValueKey(k), child: row);
                      }
                      return Container(
                        key: ValueKey(k),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            row,
                            // 「前 6 个」分区条：以下分组在竖栏里上滑查看
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                              decoration: const BoxDecoration(
                                color: Color(0xFFF5F9FF),
                                border: Border(
                                  bottom:
                                      BorderSide(color: Color(0xFFE4ECF6)),
                                ),
                              ),
                              child: Text(
                                '前 $topCount 个 · 竖栏直接可见   以下分组上滑查看',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: onReset,
                  child: Container(
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(24),
                      border:
                          Border.all(color: glassCardBorder(), width: 1.5),
                    ),
                    child: Text('恢复默认顺序',
                        style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.accent)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
