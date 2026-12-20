import 'dart:ui' show ImageFilter;
import '../theme/app_theme.dart';

import 'dart:io';

import 'dart:convert';

import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:path/path.dart' as p;

import 'package:path_provider/path_provider.dart';

import 'package:share_plus/share_plus.dart';

import '../models/shell_template.dart';


import '../services/template_pack.dart';

import '../services/template_colors.dart';
import '../services/hd_templates.dart';
import '../services/template_store.dart';
import '../services/shared_view.dart';

import '../widgets/anchored_glass_menu.dart';
import '../widgets/main_shell.dart' show gTplGroups, gTplHidden;
import '../widgets/group_bar.dart';
import '../widgets/pad_util.dart';

import 'calibrate_screen.dart';

import 'compose_screen.dart';

/// 机型目录项

class _Model {

  final String brand; // 华为

  final String series; // Mate

  final String model; // Mate 90

  final String? templateId; // 已内置模板 id（如 builtin_xiaomi14）

  final bool isCommon; // 属于"常用"组

  /// 卡片标题：不填就用「品牌 机型」（比如一加 15 归在 OPPO 下，但名字只显示「一加 15」）

  final String? displayName;

  const _Model({

    required this.brand,

    required this.series,

    required this.model,

    this.templateId,

    this.isCommon = false,

    this.displayName,

  });

  String get fullName => displayName ?? '$brand $model';

}

const _kModels = <_Model>[

  // 常用

  _Model(brand: '小米', series: '数字系列', model: '18 Fold', displayName: '小米 18 Fold', templateId: 'builtin_xiaomi_18fold_c1'),
  _Model(brand: '小米', series: '数字系列', model: '18 Fold 内屏', displayName: '小米 18 Fold 内屏', templateId: 'builtin_xiaomi_18fold_inner_c1'),
  _Model(brand: '小米', series: '数字系列', model: '17 Ultra 徕卡版', displayName: '小米 17 Ultra 徕卡版', templateId: 'builtin_xiaomi_17ultra_c1'),
  _Model(brand: '小米', series: '数字系列', model: '17 Pro', templateId: 'builtin_xiaomi17pro'),
  _Model(brand: '小米', series: '数字系列', model: '15 Ultra', displayName: '小米 15 Ultra', templateId: 'builtin_xiaomi_15ultra_c1'),
  _Model(brand: '小米', series: '数字系列', model: '15 Pro', displayName: '小米 15 Pro', templateId: 'builtin_xiaomi_15pro_c1'),
  _Model(brand: '小米', series: '数字系列', model: '14', templateId: 'builtin_xiaomi14'),

  _Model(brand: '华为', series: 'Mate 系列', model: 'Mate 60', isCommon: true),

  // 华为（含内置模板）

    _Model(brand: '华为', series: 'Mate 系列', model: 'Mate 90'),

  _Model(brand: '华为', series: 'Mate 系列', model: 'Mate 80'),

  _Model(brand: '华为', series: 'Mate 系列', model: 'Mate 70'),

  _Model(brand: '华为', series: 'Mate 系列', model: 'Mate 60'),

  // 小米（含内置模板）







  _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X10 Pro Max', displayName: 'OPPO Find X10 Pro Max', templateId: 'builtin_oppo_findx10promax_moonwhite'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X9S Pro', displayName: 'OPPO Find X9S Pro', templateId: 'builtin_oppo_findx9spro_freewhite'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X9 Ultra', displayName: 'OPPO Find X9 Ultra', templateId: 'builtin_oppo_findx9ultra_glacier'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X9 Pro', displayName: 'OPPO Find X9 Pro', templateId: 'builtin_oppo_findx9pro_frostwhite'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X9', displayName: 'OPPO Find X9', templateId: 'builtin_oppo_findx9_frostwhite'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X8s', displayName: 'OPPO Find X8s', templateId: 'builtin_oppo_findx8s_sakura'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X8 Ultra', displayName: 'OPPO Find X8 Ultra', templateId: 'builtin_oppo_findx8ultra_dawn'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X8', displayName: 'OPPO Find X8', templateId: 'builtin_oppo_findx8_white'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X7', displayName: 'OPPO Find X7', templateId: 'builtin_oppo_findx7_c7'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X6', displayName: 'OPPO Find X6', templateId: 'builtin_oppo_findx6_c6'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X5', displayName: 'OPPO Find X5', templateId: 'builtin_oppo_findx5_c5'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X3', displayName: 'OPPO Find X3', templateId: 'builtin_oppo_findx3_c4'),
    _Model(brand: 'OPPO', series: 'Find 系列', model: 'Find X2', displayName: 'OPPO Find X2', templateId: 'builtin_oppo_findx2_c3'),
    _Model(brand: '一加', series: '数字系列', model: '一加 16', displayName: '一加 16', templateId: 'builtin_oneplus16_mingri'),
_Model(brand: '一加', series: '数字系列', model: '一加 15T', displayName: '一加 15T', templateId: 'builtin_oneplus15t_zhiyu'),
_Model(brand: '一加', series: '数字系列', model: '一加 15', displayName: '一加 15', templateId: 'builtin_oneplus15_yuansha'),
_Model(brand: '一加', series: '数字系列', model: '一加 13T', displayName: '一加 13T', templateId: 'builtin_oneplus13t_chenwu'),
_Model(brand: '一加', series: '数字系列', model: '一加 13', displayName: '一加 13', templateId: 'builtin_oneplus13_bailu'),

  _Model(brand: '真我', series: 'GT 系列', model: '真我 GT8 Pro', displayName: '真我 GT8 Pro', templateId: 'builtin_realme_gt8pro_white'),
_Model(brand: '真我', series: 'GT 系列', model: '真我 GT8', displayName: '真我 GT8', templateId: 'builtin_realme_gt8_white'),
_Model(brand: 'iQOO', series: '数字系列', model: 'iQOO 15 Ultra', displayName: 'iQOO 15 Ultra', templateId: 'builtin_iqoo15ultra_silver2049'),
_Model(brand: 'iQOO', series: '数字系列', model: 'iQOO 16', displayName: 'iQOO 16', templateId: 'builtin_iqoo16_chuanqi'),
_Model(brand: 'iQOO', series: '数字系列', model: 'iQOO 15', displayName: 'iQOO 15', templateId: 'builtin_iqoo15_chuanqi'),
_Model(brand: 'iQOO', series: 'Neo 系列', model: 'iQOO Neo11', displayName: 'iQOO Neo11'),

  // vivo（含内置模板）

  // 三星（含内置模板）

  
    _Model(brand: 'vivo', series: 'X 系列', model: 'vivo X500', displayName: 'vivo X500', templateId: 'builtin_vivo_vivox500_v24'),
    _Model(brand: 'vivo', series: 'X 系列', model: 'vivo X300 Ultra', displayName: 'vivo X300 Ultra', templateId: 'builtin_vivo_vivox300ultra_v19'),
    _Model(brand: 'vivo', series: 'X 系列', model: 'vivo X300 Pro', displayName: 'vivo X300 Pro', templateId: 'builtin_vivo_vivox300pro_v15'),
    _Model(brand: 'vivo', series: 'X 系列', model: 'vivo X300', displayName: 'vivo X300', templateId: 'builtin_vivo_vivox300_v10'),
    _Model(brand: 'vivo', series: 'X 系列', model: 'vivo X200 Pro mini', displayName: 'vivo X200 Pro mini', templateId: 'builtin_vivo_vivox200promini_v6'),
    _Model(brand: 'vivo', series: 'X 系列', model: 'vivo X100', displayName: 'vivo X100', templateId: 'builtin_vivo_vivox100_v1'),
    _Model(brand: '三星', series: 'S 系列', model: 'S26 Ultra', displayName: '三星 Galaxy S26 Ultra', templateId: 'builtin_samsung_s26u_xingshuang'),

  _Model(brand: '三星', series: 'S 系列', model: 'Galaxy S25 Ultra', displayName: '三星 Galaxy S25 Ultra', templateId: 'builtin_samsung_s25u_tiyin'),

  

  _Model(brand: '三星', series: 'S 系列', model: 'S24 Ultra', displayName: '三星 Galaxy S24 Ultra', templateId: 'builtin_samsung_s24u_timu'),

  

  // 荣耀（含内置模板）

  

  _Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic9 Pro Max', displayName: '荣耀 Magic9 Pro Max', templateId: 'builtin_honor_magic9pm_yinyan'),
_Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic9 超能版', displayName: '荣耀 Magic9 超能版', templateId: 'builtin_honor_magic9x_kaichang'),
_Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic9', displayName: '荣耀 Magic9', templateId: 'builtin_honor_magic9_kaichang'),
  _Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic8 Pro Air', displayName: '荣耀 Magic8 Pro Air', templateId: 'builtin_honor_magic8proair_c1'),
  _Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic8 RSR 保时捷设计', displayName: '荣耀 Magic8 RSR 保时捷设计', templateId: 'builtin_honor_magic8rsr_c1'),
_Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic8 Pro', displayName: '荣耀 Magic8 Pro', templateId: 'builtin_honor_magic8p_xuebai'),
_Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic8', displayName: '荣耀 Magic8', templateId: 'builtin_honor_magic8_xuebai'),
_Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic7 Pro'),

  _Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic7'),

  _Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic6 Pro'),

  _Model(brand: '荣耀', series: 'Magic 系列', model: 'Magic6'),
  // 红米（REDMI，独立分组）
  _Model(brand: '红米', series: 'K 系列', model: 'K70', displayName: 'REDMI K70', templateId: 'builtin_redmi_k70_c1'),

];

/// 模板库二级页：品牌分类 + 机型列表

class TplLibraryScreen extends StatefulWidget {

  final String? initialBrand;

  /// true = 实况创作入口（模板选完进实况模式合成台）
  final bool liveMode;

  /// 可注入的数据源（测试用；为空时使用真实 TemplateStore）

  final TemplateStore? store;

  /// true = 选模板后进入图片创作台；false = 视频合成台

  final bool imageMode;

  /// true = 模板库管理模式（查看全部自制模板，可长按删除）

  final bool manageMode;

  const TplLibraryScreen({

    super.key,

    this.initialBrand,
    this.liveMode = false,

    this.store,

    this.imageMode = false,

    this.manageMode = false,

  });

  @override

  State<TplLibraryScreen> createState() => _TplLibraryScreenState();

}

class _TplLibraryScreenState extends State<TplLibraryScreen> {

  /// 默认分组顺序（可在「分组排序」里调整 / 隐藏）

  static const _defaultChips = [
    '自制',
    '小米',
    '红米',
    '常用',
    '华为',

    'OPPO',
    'iQOO',
    '一加',
    '真我',

    'vivo',

    '三星',

    '荣耀',];

  /// 当前显示顺序：用户顺序 → 过滤隐藏 → 漏掉的分组自动补到末尾

    /// 旧分组名 → 新分组名（自制抠图 / 自制透明 → 自制）
  static const _legacyGroups = {
    '自制抠图': '自制',
    '自制透明': '自制',
  };

  String _norm(String g) => _legacyGroups[g] ?? g;

List<String> get _chips {
    final order = gTplGroups.value.map(_norm).toList();
    final hidden = gTplHidden.value.map(_norm).toList();

    final out = <String>[];

    for (final c in order) {

      if (_defaultChips.contains(c) && !hidden.contains(c) && !out.contains(c)) {

        out.add(c);

      }

    }

    for (final c in _defaultChips) {

      if (!out.contains(c) && !hidden.contains(c)) out.add(c);

    }

    return out;

  }

  /// 分组显示名：自制抠图→抠图、自制透明→透明
  String _groupLabel(String g) {
    switch (g) {
      case '自制':
        return '自制';
      case '自制抠图':
        return '抠图';
      case '自制透明':
        return '透明';
      default:
        return g;
    }
  }

  late String _brand =
      widget.initialBrand ?? (_chips.isEmpty ? '自制抠图' : _chips.first);

  List<ShellTemplate> _templates = [];

  bool _loading = true;

  @override

  void initState() {

    super.initState();

    HdTemplates.tick.addListener(_onHdTick);

    SharedViewBridge.warmUp();

    HdTemplates.init();

    _load();

  }

  void _onHdTick() {

    if (mounted) setState(() {});

  }

  Future<void> _load() async {

    try {

      final store = widget.store ?? TemplateStore();

      final list = await store.load();

      if (!mounted) return;

      setState(() {

        _templates = list;

        _loading = false;

      });

    } catch (e) {

      debugPrint('模板库加载失败: $e');

      if (!mounted) return;

      setState(() => _loading = false);

    }

  }

  /// 全部内置分组（含被隐藏的），用于排序弹窗展示

  static const List<String> _allGroups = _defaultChips;

  /// 当前完整顺序（含隐藏项）：用户顺序 → 补上漏掉的分组

  static List<String> currentGroupOrder() {

    final out = <String>[];

    for (final c in gTplGroups.value) {

      if (_allGroups.contains(c) && !out.contains(c)) out.add(c);

    }

    for (final c in _allGroups) {

      if (!out.contains(c)) out.add(c);

    }

    return out;

  }

  /// 自制类分组（自制抠图 / 自制透明）

  bool get _isCustomTab =>
      _brand == '自制' || _brand == '自制抠图' || _brand == '自制透明';

  List get _shown {

    // 自制抠图 =「添加新壳」标定出的抠图模板；自制透明 =「添加新壳 · 透明」标定出的透明模板。

    // 内置模板不进自制分组（它们归各自品牌分组 / 常用），避免小米14 这种在自制里重复出现

    if (_brand == '自制') {
      // 自制分组 = 抠图模板 + 透明模板合并（卡片右上角标签区分）
      return _templates.where((t) => !t.builtIn).toList();
    }

    if (_brand == '自制抠图') {

      return _templates

          .where((t) => !t.isTransparent && !t.builtIn)

          .toList();

    }

    if (_brand == '自制透明') {

      return _templates

          .where((t) => t.isTransparent && !t.builtIn)

          .toList();

    }

    if (_brand == '常用') return _kModels.where((m) => m.isCommon).toList();

    // 品牌分类排除"常用"组专属条目，避免同一机型重复出现

    return _kModels.where((m) => m.brand == _brand && !m.isCommon).toList();

  }

  /// 合成台统一入口：**透明模板 → 透明合成台；普通（抠图）模板 → 普通合成台**。

  /// 所有打开模板的入口都必须走这里，避免某个分组里点进去跑错台子。

  /// 模板卡片专属 RepaintBoundary key（用于 SharedView 截图）
  final Map<String, GlobalKey> _cardKeys = {};
  bool _sharedViewBusy = false;

  GlobalKey _cardKey(String id) => _cardKeys.putIfAbsent(id, () => GlobalKey());

  ComposeMode _composeModeFor(ShellTemplate t) {
    if (widget.liveMode) return ComposeMode.live;
    if (widget.imageMode) {
      return t.isTransparent
          ? ComposeMode.transparentImage
          : ComposeMode.image;
    }
    return t.isTransparent ? ComposeMode.transparentVideo : ComposeMode.video;
  }

  void _pushCompose(ShellTemplate t) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ComposeScreen(
          template: t,
          imageMode: widget.imageMode,
          mode: _composeModeFor(t),
        ),
      ),
    );
  }

  /// 优先走金标联盟 SharedView Kit 一镜到底；不支持/失败时回退普通 push。
  Future<void> _pushComposeShared(ShellTemplate t, GlobalKey anchorKey) async {
    if (_sharedViewBusy) return;
    if (!SharedViewBridge.isSupportedSync) {
      _pushCompose(t);
      return;
    }
    _sharedViewBusy = true;
    try {
      final mode = _composeModeFor(t);
      final payload = jsonEncode({
        'template': t.toJson(),
        'imageMode': widget.imageMode,
        'mode': mode.name,
      });
      final ok = await SharedViewBridge.openFromAnchor(
        anchorKey: anchorKey,
        kind: 'compose',
        payload: payload,
        radiusLogical: 16,
      );
      if (!ok && mounted) _pushCompose(t);
    } finally {
      _sharedViewBusy = false;
    }
  }

  void _openCustom(ShellTemplate t, GlobalKey anchorKey) {
    _pushComposeShared(t, anchorKey);
  }

  bool _isBuiltIn(_Model m) {

    if (m.templateId == null) return false;

    return _templates.any((t) => t.id == m.templateId);

  }

  ShellTemplate? _templateOf(_Model m) {
    if (m.templateId == null) return null;
    // 品牌分组的官方模板屏幕区均为透明挖孔：统一按透明模板处理，保留背景能力
    // 已下载高清 → 优先用高清壳图 + 高清屏幕框
    final hd = HdTemplates.buildTemplate(m.templateId, m.fullName);
    ShellTemplate? stored;
    for (final t in _templates) {
      if (t.id == m.templateId) {
        stored = t;
        break;
      }
    }
    if (hd != null) {
      // 官方模板「重新标定」后会以同一 id 写回存储，壳图路径与高清壳图一致 → 用改过的标定参数
      if (stored != null && stored.casePath == hd.casePath) {
        return stored.copyWith(isTransparent: true);
      }
      return hd.copyWith(isTransparent: true);
    }
    if (stored != null) return stored.copyWith(isTransparent: true);
    return null;
  }

  /// 未下载高清模板的悬浮提示（样式同图库保存成功）
  void _hdHint(_Model m) {
    final busy = HdTemplates.progressOf(m.templateId) != null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.transparent,
          elevation: 0,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 90),
          duration: const Duration(seconds: 2),
          content: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.text.withValues(alpha: .88),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: .18)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .18),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(busy ? Icons.downloading_rounded : Icons.download_rounded,
                    size: 18, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    busy
                        ? '「${m.fullName}」高清模板下载中…'
                        : '「${m.fullName}」还未下载，点右侧下载键下载',
                    style: const TextStyle(
                        fontSize: 12.5,
                        color: Colors.white,
                        fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
  }


  void _open(_Model m, GlobalKey anchorKey) {

    final t = _templateOf(m);

    if (t != null) {

      _pushComposeShared(t, anchorKey);

      return;

    }

    ScaffoldMessenger.of(context)

      ..hideCurrentSnackBar()

      ..showSnackBar(SnackBar(

        content: Text('「${m.fullName}」壳图未导入，请在创作页点击"添加新壳"导入'),

        duration: const Duration(seconds: 2),

      ));

  }

  /// 自制模板卡「更多」菜单：以右上角三点按钮为锚点弹出玻璃卡片
  Future<void> _showTemplateMenu(BuildContext anchorContext, ShellTemplate t) async {
    await showAnchoredGlassMenu(
      anchorContext: anchorContext,
      items: [
        AnchoredMenuItem(
          icon: Icons.tune_rounded,
          label: '重新标定',
          onTap: () => _recalibTemplate(t),
        ),
        AnchoredMenuItem(
          icon: t.isTransparent
              ? Icons.layers_outlined
              : Icons.layers_clear_outlined,
          label: t.isTransparent ? '取消透明标记' : '标记为透明模板',
          onTap: () => _toggleTemplateTransparent(t),
        ),
        AnchoredMenuItem(
          icon: Icons.ios_share_rounded,
          label: '导出并分享',
          onTap: () => _shareTemplate(t),
        ),
        AnchoredMenuItem(
          icon: Icons.save_alt_rounded,
          label: '保存到手机文件夹',
          onTap: () => _saveTemplateToFile(t),
        ),
        AnchoredMenuItem(
          icon: Icons.delete_outline_rounded,
          label: '删除模板',
          destructive: true,
          onTap: () => _deleteCustomTemplate(t),
        ),
      ],
    );
  }

  /// 官方模板「更多」菜单：重新标定 / 导出分享 / 保存 / 删除（已下载的高清模板）
  Future<void> _showModelTemplateMenu(
    BuildContext anchorContext,
    _Model m,
    ShellTemplate t,
  ) async {
    final hdAvailable = HdTemplates.modelKeyOf(m.templateId) != null;
    final hdDownloaded = HdTemplates.isDownloaded(m.templateId);
    await showAnchoredGlassMenu(
      anchorContext: anchorContext,
      items: [
        AnchoredMenuItem(
          icon: Icons.tune_rounded,
          label: '重新标定',
          onTap: () => _recalibTemplate(t),
        ),
        AnchoredMenuItem(
          icon: Icons.ios_share_rounded,
          label: '导出并分享',
          onTap: () => _shareTemplate(t),
        ),
        AnchoredMenuItem(
          icon: Icons.save_alt_rounded,
          label: '保存到手机文件夹',
          onTap: () => _saveTemplateToFile(t),
        ),
        if (hdAvailable && hdDownloaded)
          AnchoredMenuItem(
            icon: Icons.delete_outline_rounded,
            label: '删除模板',
            destructive: true,
            onTap: () => _deleteHdTemplate(m, t),
          ),
      ],
    );
  }

  Future<void> _recalibTemplate(ShellTemplate t) async {
    // 用现有标定框打开标定页（编辑模式），保存后即可用新逻辑重新计算
    final saved = await Navigator.push<bool?>(
      context,
      MaterialPageRoute(
        builder: (_) => CalibrateScreen(
          imagePath: t.casePath,
          imageWidth: t.caseWidth,
          imageHeight: t.caseHeight,
          transparentMode: t.isTransparent,
          existing: t,
        ),
      ),
    );
    if (!mounted) return;
    if (saved == true) {
      _toast('已更新「${t.name}」的标定');
      await _load();
    }
  }

  Future<void> _toggleTemplateTransparent(ShellTemplate t) async {
    final store = widget.store ?? TemplateStore();
    await store.updateParams(t.copyWith(isTransparent: !t.isTransparent));
    if (!mounted) return;
    _toast(t.isTransparent ? '已取消透明标记' : '已标记为透明模板');
    await _load();
  }

  Future<void> _deleteCustomTemplate(ShellTemplate t) async {
    final store = widget.store ?? TemplateStore();
    await store.delete(t.id);
    if (!mounted) return;
    _toast('已删除「${t.name}」');
    await _load();
  }

  /// 删除已下载的官方高清模板（恢复为「未下载」，需要时可重新下载）
  Future<void> _deleteHdTemplate(_Model m, ShellTemplate t) async {
    final key = HdTemplates.modelKeyOf(m.templateId);
    if (key == null) return;
    await HdTemplates.remove(key);
    // 清理该高清模板重新标定后写回的覆盖记录
    if (t.casePath.contains('hd_templates')) {
      final store = widget.store ?? TemplateStore();
      await store.delete(t.id);
    }
    if (!mounted) return;
    _toast('已删除「${m.fullName}」的高清模板');
    setState(() {});
    await _load();
  }

  // ───────────────── 模板导出 / 导入 ─────────────────

  String _safeFileName(String name) {

    var s = name.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_').trim();

    if (s.length > 30) s = s.substring(0, 30);

    return s.isEmpty ? 'template' : s;

  }

  /// 打包成 .shtpl（放缓存目录），失败返回 null

  Future<String?> _buildPack(ShellTemplate t) async {

    try {

      final tmp = await getTemporaryDirectory();

      final dir = Directory(p.join(tmp.path, 'tpl_share'));

      await dir.create(recursive: true);

      final out =

          p.join(dir.path, '带壳模板-${_safeFileName(t.name)}.${TemplatePack.ext}');

      await TemplatePack.write(t, out);

      return out;

    } catch (e) {

      if (mounted) _toast('导出模板失败: $e');

      return null;

    }

  }

  /// 导出并分享（系统分享面板：微信 / QQ / 文件…）

  Future<void> _shareTemplate(ShellTemplate t) async {

    final path = await _buildPack(t);

    if (path == null || !mounted) return;

    try {

      await SharePlus.instance.share(ShareParams(

        files: [XFile(path, mimeType: 'application/zip')],

        text: '带壳视频模板「${t.name}」',

      ));

    } catch (e) {

      if (mounted) _toast('分享失败: $e');

    }

  }

  /// 保存模板到手机文件夹（系统选择器，无需存储权限）

  Future<void> _saveTemplateToFile(ShellTemplate t) async {

    final path = await _buildPack(t);

    if (path == null || !mounted) return;

    try {

      final bytes = await File(path).readAsBytes();

      final saved = await FilePicker.platform.saveFile(

        dialogTitle: '保存模板到手机文件夹',

        fileName: '带壳模板-${_safeFileName(t.name)}.${TemplatePack.ext}',

        bytes: Uint8List.fromList(bytes),

      );

      if (!mounted) return;

      if (saved != null) _toast('已保存: ${p.basename(saved)}');

    } catch (e) {

      if (mounted) _toast('保存失败: $e');

    }

  }

  /// 导入模板：选文件 → 校验 → 预览确认 → 写库（按透明标记自动分组）

  Future<void> _importTemplate() async {

    try {

      final res = await FilePicker.platform.pickFiles(

        type: FileType.custom,

        allowedExtensions: [TemplatePack.ext, ...TemplatePack.legacyExts],

        allowMultiple: false,

      );

      final path = res?.files.single.path;

      if (path == null || !mounted) return;

      final tmp = await getTemporaryDirectory();

      final workDir = p.join(tmp.path, 'tpl_import');

      final data = await TemplatePack.parse(path, workDir: workDir);

      if (!mounted) return;

      final ok = await showDialog<bool>(

        context: context,

        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.card,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: glassCardBorder(), width: 1.5),
          ),

          title: const Text(
            '导入模板',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),

          content: SingleChildScrollView(

            child: Column(

              mainAxisSize: MainAxisSize.min,

              crossAxisAlignment: CrossAxisAlignment.start,

              children: [

                Center(

                  child: ClipRRect(

                    borderRadius: BorderRadius.circular(12),

                    child: Image.file(

                      File(data.imagePath),

                      height: 160,

                      fit: BoxFit.contain,

                      errorBuilder: (_, _, _) => const SizedBox(

                        height: 80,

                        child: Center(child: Text('图片预览失败')),

                      ),

                    ),

                  ),

                ),

                const SizedBox(height: 12),

                Text('名字：${data.name}',

                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),

                const SizedBox(height: 4),

                Text('壳图：${data.sizeLabel}',

                    style: TextStyle(fontSize: 12, color: AppColors.textSub)),

                Text('屏幕框：${data.screenLabel}',

                    style: TextStyle(fontSize: 12, color: AppColors.textSub)),

                Text('类型：${data.isTransparent ? '透明模板（落到自制透明）' : '抠图模板（落到自制抠图）'}',

                    style: TextStyle(fontSize: 12, color: AppColors.textSub)),

              ],

            ),

          ),

          actions: [

            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),

            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('导入')),

          ],

        ),

      );

      if (ok != true || !mounted) return;

      final t = await TemplatePack.importInto(

        path,

        store: widget.store ?? TemplateStore(),

        workDir: workDir,

      );

      if (!mounted) return;

      _toast('已导入「${t.name}」');

      await _load();

    } on TemplatePackException catch (e) {

      if (mounted) _toast('导入失败：${e.message}');

    } catch (e) {

      if (mounted) _toast('导入失败：$e');

    }

  }

  void _toast(String msg) {

    ScaffoldMessenger.of(context)

      ..hideCurrentSnackBar()

      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));

  }

  @override

  Widget build(BuildContext context) {
    final safeTop = MediaQuery.paddingOf(context).top;
      final headerH = safeTop + 64.0; // 顶栏(渐隐)总高 = 状态栏 + 64

    return Scaffold(
      backgroundColor: AppColors.bg,
      extendBodyBehindAppBar: true,
      extendBody: true,
      // 顶栏：上实下虚（实色 → 模糊透明），标题行下移 40
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(headerH),
        child: Stack(
          children: [
            Positioned.fill(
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
          Positioned(
              left: 12,
              right: 14,
              top: safeTop + 8,
              height: 44,
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.fill,
                        shape: BoxShape.circle,
        border: Border.all(
          color: Colors.white.withValues(alpha: .85),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
                      ),
                      child: Icon(Icons.chevron_left, size: 22, color: AppColors.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '模板库',
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  // 18 Fold 外屏：原底部 GroupBar 的「＋ 导入模板」上移到右上角圆钮
                  if (isFoldOuter(context))
                    GestureDetector(
                      onTap: _importTemplate,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: AppColors.fill,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .85),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .06),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Icon(Icons.add_rounded,
                            size: 20, color: AppColors.text),
                      ),
                    ),
                ],
              ),
            ),
            ],
        
            
),
      ),
      body: SafeArea(
        top: false,
        child: Stack(
          children: [
          Column(

          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [

            // 机型 / 模板列表

            Expanded(

              child: _loading

                  ? const Center(child: CircularProgressIndicator())

                  : _isCustomTab && _shown.isEmpty

                      ? _EmptyHint(
                              transparent: _brand == '自制透明',
                              merged: _brand == '自制',
                            )

                      : ListView.builder(

                      padding: isPadLandscape(context)
                          ? EdgeInsets.fromLTRB(178, safeTop + 72, 14, 24)
                          : isFoldOuter(context)
                              ? EdgeInsets.fromLTRB(
                                  14, safeTop + 72, kFoldOuterDockInset, 24)
                              : EdgeInsets.fromLTRB(14, safeTop + 72, 14, 120),

                      itemCount: _shown.length,

                      itemBuilder: (context, i) {

                        if (_isCustomTab) {

                          final t = _shown[i] as ShellTemplate;

                          final anchorKey = _cardKey('custom:${t.id}');

                          return Padding(

                            padding: const EdgeInsets.only(bottom: 10),

                            child: RepaintBoundary(

                              key: anchorKey,

                              child: _CustomCard(

                                t: t,

                                onTap: () => _openCustom(t, anchorKey),

                                onMore: (ctx) => _showTemplateMenu(ctx, t),

                              ),

                            ),

                          );

                        }

                        final m = _shown[i] as _Model;

                        final built = _isBuiltIn(m);

                        final t = _templateOf(m);

                        final anchorKey = _cardKey('model:${m.brand}:${m.fullName}');

                        return Padding(

                          padding: const EdgeInsets.only(bottom: 10),

                          child: RepaintBoundary(

                            key: anchorKey,

                            child: _ModelCard(

                            model: m,

                            builtIn: built,

                            thumbPath: t?.casePath,

                            hdAvailable: HdTemplates.modelKeyOf(m.templateId) != null,

                            hdDownloaded: HdTemplates.isDownloaded(m.templateId),

                            hdProgress: HdTemplates.progressOf(m.templateId),

                            hdSize: HdTemplates.modelOf(m.templateId)?.size ?? 0,

                            onTap: () {
                              // 未下载高清 → 只提示，不下载（下载键在右侧单独触发）
                              if (HdTemplates.modelKeyOf(m.templateId) != null &&
                                  !HdTemplates.isDownloaded(m.templateId)) {
                                _hdHint(m);
                                return;
                              }
                              _open(m, anchorKey);
                            },

                            onMore: t != null &&
                                    (HdTemplates.modelKeyOf(m.templateId) == null ||
                                        HdTemplates.isDownloaded(m.templateId))
                                ? (ctx) => _showModelTemplateMenu(ctx, m, t)
                                : null,

                            onDownload: () {
                              final key = HdTemplates.modelKeyOf(m.templateId);
                              if (key != null &&
                                  !HdTemplates.isDownloaded(m.templateId) &&
                                  HdTemplates.progressOf(m.templateId) == null) {
                                HdTemplates.download(key);
                              }
                            },

                          ),

                          ),

                        );

                      },

                    ),

            ),

          ],

        ), 
          if (isPadLandscape(context))
            Positioned(
              left: 12,
              top: safeTop + 72,
              bottom: 12,
              width: 152,
              child: _padGroupRail(context),
            ),
          // 18 Fold 合盖外屏：机型分组改到右下竖胶囊（一屏 6 个，上滑看其余）
          if (!isPadLandscape(context) && isFoldOuter(context))
            Positioned(
              right: kFoldOuterDockRight,
              bottom: kFoldOuterDockBottom +
                  MediaQuery.paddingOf(context).bottom,
              child: _foldOuterGroupDock(context),
            ),
          if (!isPadLandscape(context) && !isFoldOuter(context))
          Positioned(
            left: 20,
            right: 20,
            bottom: 16 + MediaQuery.paddingOf(context).bottom,
            child: GroupBar(
              groups: _chips,
              selected: _brand,
              labelOf: _groupLabel,
              onChanged: (g) => setState(() => _brand = g),
              onImport: _importTemplate,
            ),
          ),
          ]),

      ),

    );

  }


  /// pad 横屏：左侧竖排分组（替代底部 GroupBar）
  Widget _padGroupRail(BuildContext context) {
    final chips = _chips;
    return Container(
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.divider, width: 1),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        children: [
          for (final g in chips)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                    setState(() => _brand = g);
                },
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: g == _brand
                        ? AppColors.accent.withValues(alpha: .12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(_groupLabel(g),
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              g == _brand ? FontWeight.w800 : FontWeight.w500,
                          color:
                              g == _brand ? AppColors.accent : AppColors.text)),
                ),
              ),
            ),
          const SizedBox(height: 4),
          GestureDetector(
            onTap: _importTemplate,
            child: Container(
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.add, color: AppColors.accent),
            ),
          ),
        ],
      ),
    );
  }

  /// 18 Fold 合盖外屏：机型分组竖胶囊（贴右下 · 一屏 6 个 · 内部上滑看其余）
  /// 几何沿用主界面右下 Tab 胶囊：宽 56 / 右 6 / 底 12 / 圆角 28 / 项 46×52 / 间距 2
  /// 6 项一屏 → 5 + 52×6 + 2×5 + 5 = 332；不要滚动条、不要上划线 / 渐变遮罩
  Widget _foldOuterGroupDock(BuildContext context) {
    final chips = _chips;
    final selected = chips.contains(_brand) ? _brand : (chips.isEmpty ? '' : chips.first);
    final maxH = MediaQuery.sizeOf(context).height -
        MediaQuery.paddingOf(context).top -
        96 -
        kFoldOuterDockBottom -
        MediaQuery.paddingOf(context).bottom;
    const want = 332.0;
    final h = maxH < want ? maxH : want;
    return Container(
      width: kFoldOuterDockWidth,
      height: h,
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.card.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(kFoldOuterDockWidth / 2),
        border: Border.all(color: AppColors.divider, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppColors.isDark ? .35 : .10),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ListView.separated(
        padding: EdgeInsets.zero,
        physics: const ClampingScrollPhysics(),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(height: 2),
        itemBuilder: (ctx, i) {
          final g = chips[i];
          final on = g == selected;
          final label = _groupLabel(g);
          return Center(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                if (g != _brand) setState(() => _brand = g);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 46,
                height: 52,
                decoration: BoxDecoration(
                  color: on
                      ? AppColors.accent.withValues(alpha: .14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(26),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      g == '自制'
                          ? Icons.folder_outlined
                          : Icons.smartphone_outlined,
                      size: 18,
                      color: on ? AppColors.accent : AppColors.textSub,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: label.length > 2 ? 8.2 : 9.5,
                        fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                        color: on ? AppColors.accent : AppColors.textSub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}



/// 自制分组为空时的引导（不提供导入入口，导入统一在「创作」页）

class _EmptyHint extends StatelessWidget {

  final bool transparent;
  final bool merged;

  const _EmptyHint({required this.transparent, this.merged = false});

  @override

  Widget build(BuildContext context) {

    return Center(

      child: Padding(

        padding: const EdgeInsets.fromLTRB(30, 0, 30, 60),

        child: Column(

          mainAxisSize: MainAxisSize.min,

          children: [

            Container(

              width: 56,

              height: 56,

              decoration: BoxDecoration(

                color: AppColors.accent.withValues(alpha: .08),

                shape: BoxShape.circle,

              ),

              child: Icon(

                transparent ? Icons.layers_clear_outlined : Icons.layers_outlined,

                size: 26,

                color: AppColors.accent,

              ),

            ),

            const SizedBox(height: 14),

            Text(

              merged
                  ? '还没有自制模板'
                  : transparent
                      ? '还没有透明模板'
                      : '还没有抠图模板',

              style: TextStyle(

                fontSize: 15,

                fontWeight: FontWeight.w800,

                color: AppColors.text,

              ),

            ),

            const SizedBox(height: 8),

            Text(

              transparent

                  ? '去「创作」页点「添加新壳 · 透明」\n导入透明 PNG 标定，自动识别、可融合背景'

                  : '去「创作」页点「添加新壳」\n导入带壳图并标定屏幕区域（纯色壁纸抠图最准）',

              textAlign: TextAlign.center,

              style: TextStyle(fontSize: 12, height: 1.55, color: AppColors.textSub),

            ),

          ],

        ),

      ),

    );

  }

}

/// 类型胶囊：透明（紫点）/ 抠图（蓝点），统一放在卡片第二行
class _TypeCapsule extends StatelessWidget {
  final bool transparent;

  const _TypeCapsule({required this.transparent});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .86),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: .95), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .08),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: transparent ? const Color(0xFF7A4BFF) : AppColors.accent,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            transparent ? '透明' : '抠图',
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF5A6478),
            ),
          ),
        ],
      ),
    );
  }
}

/// 机型卡（116 高横条）：右上三点「更多」、右下下载/进度或 › 箭头
class _ModelCard extends StatelessWidget {
  final _Model model;
  final bool builtIn;
  final String? thumbPath;
  final bool hdAvailable;
  final bool hdDownloaded;
  final double? hdProgress;
  final int hdSize;
  final VoidCallback onTap;
  final VoidCallback? onDownload;
  final void Function(BuildContext anchorContext)? onMore;

  const _ModelCard({
    required this.model,
    required this.builtIn,
    required this.thumbPath,
    this.hdAvailable = false,
    this.hdDownloaded = false,
    this.hdProgress,
    this.hdSize = 0,
    required this.onTap,
    this.onDownload,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final ready = hdAvailable ? hdDownloaded : builtIn;
    final status = hdAvailable
        ? (hdProgress != null
            ? '下载中 ${(hdProgress! * 100).toStringAsFixed(0)}%'
            : hdDownloaded
                ? '已下载'
                : '未下载')
        : (builtIn ? '已内置 · 可直接制作' : '待导入壳图');
    final statusColor =
        (hdAvailable || builtIn) ? AppColors.accent : AppColors.textSub;

    return Stack(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          // 长按不再弹菜单，也不触发进入合成台
          onLongPress: () {},
          child: Container(
            height: 116,
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: _thumb(),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 56),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          model.fullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: statusColor,
                                ),
                              ),
                            ),
                            if (ready) ...[
                              const SizedBox(width: 6),
                              const _TypeCapsule(transparent: true),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (onMore != null)
          Positioned(
            right: 8,
            top: 8,
            child: Builder(
              builder: (btnCtx) => Semantics(
                button: true,
                label: '${model.fullName} 更多',
                child: GestureDetector(
                  key: Key('tpl_more_model_${model.model}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onMore!(btnCtx),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(
                      Icons.more_vert_rounded,
                      size: 22,
                      color: AppColors.textSub,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (hdAvailable && !hdDownloaded)
          Positioned(
            right: 8,
            bottom: 8,
            child: GestureDetector(
              key: Key('tpl_download_model_${model.model}'),
              behavior: HitTestBehavior.opaque,
              onTap: onDownload,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: hdProgress != null
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            value: hdProgress,
                            strokeWidth: 2.2,
                            color: AppColors.accent,
                          ),
                        )
                      : const Icon(Icons.download_rounded,
                          color: AppColors.accent, size: 22),
                ),
              ),
            ),
          )
        else
          Positioned(
            right: 8,
            bottom: 8,
            child: IgnorePointer(
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Icon(
                    Icons.chevron_right,
                    size: 24,
                    color: AppColors.textSub,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _thumb() {

    // ① 优先用「正反展示图」（assets 里的 _display.webp）
    final disp = kTemplateDisplayFile[model.templateId];
    if (disp != null && disp.isNotEmpty) {
      final vs = kColorVariants[model.templateId];
      return Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            disp,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => _placeholder(),
          ),
          // 颜色圆点（取色的实色）
          if (vs != null && vs.length > 1)
            Positioned(
              left: 0,
              right: 0,
              bottom: 1,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final c in vs)
                    Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(c.color),
                        border: Border.all(color: Colors.white, width: 1),
                        boxShadow: [
                          BoxShadow(
                              color: Colors.black.withValues(alpha: .10),
                              blurRadius: 2),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    }

    // ② 回退：正面壳图
    if (builtIn && thumbPath != null && File(thumbPath!).existsSync()) {

      return Image.file(

        File(thumbPath!),

        fit: BoxFit.contain,

        cacheWidth: 120,

        errorBuilder: (_, _, _) => _placeholder(),

      );

    }

    return _placeholder();

  }

  Widget _placeholder() {

    return Container(

      decoration: BoxDecoration(

        gradient: LinearGradient(

          begin: Alignment.topLeft,

          end: Alignment.bottomRight,

          colors: [

            AppColors.fill,

            AppColors.fill,

          ],

        ),

      ),

      child: Center(
        child: Icon(Icons.smartphone_outlined, size: 30, color: AppColors.textFaint),
      ),

    );

  }

}

/// 自制模板卡（导入标定保存的模板）：右上三点「更多」、右下 › 箭头、第二行类型胶囊
class _CustomCard extends StatelessWidget {

  final ShellTemplate t;

  final VoidCallback onTap;

  final void Function(BuildContext anchorContext) onMore;

  const _CustomCard({
    required this.t,
    required this.onTap,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final hasImg = t.casePath.isNotEmpty && File(t.casePath).existsSync();

    return Stack(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          // 长按不再弹菜单，也不触发进入合成台
          onLongPress: () {},
          child: Container(
            height: 116,
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 96,
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: hasImg
                          ? Image.file(
                              File(t.casePath),
                              fit: BoxFit.contain,
                              cacheWidth: 120,
                              errorBuilder: (_, _, _) => _ph(),
                            )
                          : _ph(),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 56),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                '${t.screenW}x${t.screenH} · R${t.cornerR}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                softWrap: false,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.accent,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _TypeCapsule(transparent: t.isTransparent),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          right: 8,
          top: 8,
          child: Builder(
            builder: (btnCtx) => Semantics(
              button: true,
              label: '${t.name} 更多',
              child: GestureDetector(
                key: Key('tpl_more_${t.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onMore(btnCtx),
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Icon(
                    Icons.more_vert_rounded,
                    size: 22,
                    color: AppColors.textSub,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 8,
          bottom: 8,
          child: IgnorePointer(
            child: SizedBox(
              width: 44,
              height: 44,
              child: Center(
                child: Icon(
                  Icons.chevron_right,
                  size: 24,
                  color: AppColors.textSub,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _ph() {

    return Container(

      decoration: BoxDecoration(

        gradient: LinearGradient(

          begin: Alignment.topLeft,

          end: Alignment.bottomRight,

          colors: [AppColors.fill, AppColors.fill],

        ),

      ),

      child: Center(
        child: Icon(Icons.smartphone_outlined, size: 30, color: AppColors.textFaint),
      ),

    );

  }

}

/// 分组排序弹窗：拖拽排序 + 逐项隐藏 + 恢复默认顺序

class GroupSortSheet extends StatefulWidget {

  final List<String> order;

  final List<String> hidden;

  const GroupSortSheet({super.key, required this.order, required this.hidden});

  @override

  State<GroupSortSheet> createState() => GroupSortSheetState();

}

class GroupSortSheetState extends State<GroupSortSheet> {

  late List<String> _order = List<String>.from(widget.order);

  late Set<String> _hidden = widget.hidden.toSet();

  @override

  Widget build(BuildContext context) {

    return Container(

      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.all(Radius.circular(24)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFFFFF), Color(0xFFF7F9FD)],
        ),
        border: Border(
          top: BorderSide(color: glassCardBorder(), width: 1.5),
        ),
      ),

      child: Column(

        mainAxisSize: MainAxisSize.min,

        crossAxisAlignment: CrossAxisAlignment.start,

        children: [

          const Text('分组排序',

              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),

          const SizedBox(height: 4),

          Text('前三个在悬浮底栏展示',

              style: TextStyle(fontSize: 11.5, color: AppColors.textSub)),

          const SizedBox(height: 10),

          SizedBox(

            height: _order.length * 46.0,

            child: ReorderableListView.builder(

              buildDefaultDragHandles: false,

              itemCount: _order.length,

              onReorderItem: (oldIndex, newIndex) {
                setState(() {
                  final item = _order.removeAt(oldIndex);
                  _order.insert(newIndex, item);
                });
                Navigator.pop(
                    context, (List<String>.from(_order), _hidden.toList()));
              },

              itemBuilder: (context, i) {

                final name = _order[i];

                final off = i >= 3; // 第 4 个起变淡（前三个上底栏）

                return SizedBox(

                  key: ValueKey(name),

                  height: 46,

                  child: Row(

                    children: [

                      ReorderableDragStartListener(

                        index: i,

                        child: Padding(

                          padding: EdgeInsets.only(right: 10),

                          child: Icon(Icons.drag_handle,

                              size: 20, color: AppColors.textSub),

                        ),

                      ),

                      Expanded(

                        child: Text(

                          name,

                          style: TextStyle(

                            fontSize: 14,

                            fontWeight: FontWeight.w600,

                            color: off

                                ? AppColors.textFaint

                                : AppColors.text,

                          ),

                        ),

                      ),

                    ],

                  ),

                );

              },

            ),

          ),

          const SizedBox(height: 8),

          Row(

            children: [

              TextButton.icon(

                onPressed: () {
                  setState(() {
                    _order = List<String>.from(_kDefaultGroupOrder);
                    _hidden = <String>{};
                  });
                  Navigator.pop(
                      context, (List<String>.from(_order), <String>[]));
                },

                icon: const Icon(Icons.restart_alt, size: 18),

                label: const Text('恢复默认顺序'),

              ),

            ],

          ),

        ],

      ),

    );

  }

}

/// 分组默认顺序（与模板库内置顺序一致）

const List<String> _kDefaultGroupOrder = [

  '自制抠图',

  '常用',

  '自制透明',

  '华为',

  '小米',

  'OPPO',

  'vivo',

  '三星',

  '荣耀',

];

/// 模板库分组的当前顺序（供「设置 → 模板库排序」页面使用）
List<String> tplGroupOrder() => _TplLibraryScreenState.currentGroupOrder();
