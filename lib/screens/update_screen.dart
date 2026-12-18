import 'dart:convert';
import 'dart:io';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/app_log.dart';
import '../services/app_settings.dart';
import '../theme/app_theme.dart';
import '../widgets/anchored_glass_menu.dart';
import '../widgets/liquid_glass.dart';

/// 远程更新清单地址（多源容错，国内网络自动降级）
///
/// 说明：raw.githubusercontent.com / github.com 在国内经常超时，
/// 这里按「国内可达性」排序依次尝试：
///   ① api.github.com（内容 API，最稳）
///   ② gcore.jsdelivr.net（CDN 镜像）
///   ③ fastly.jsdelivr.net（CDN 备用）
///   ④ raw.githubusercontent.com（直连，海外/兜底）
const String kGithubOwner = 'chenyuken4068';
const String kGithubRepo = 'shell-video';
const String kVersionJsonUrl =
    'https://raw.githubusercontent.com/chenyuken4068/shell-video/main/version.json';

/// APK 下载代理（GitHub 直链在国内不可达时自动走这里）
const String kApkProxy = 'https://gh-proxy.com/';

String _apiContentsUrl() =>
    'https://api.github.com/repos/$kGithubOwner/$kGithubRepo/contents/version.json';
String _jsdelivrUrl(String host) =>
    'https://$host/gh/$kGithubOwner/$kGithubRepo@main/version.json';

/// 把 github.com 链接转成可用的代理链接（国内网络用）
String proxiedUrl(String url) {
  if (!url.contains('github.com')) return url;
  if (url.startsWith(kApkProxy)) return url;
  return kApkProxy + url;
}

/// 兜底：远程清单拉取失败时视为已是最新（留空 = 不提示更新）
const String kRemoteLatestVersion = '';

int compareAppVersions(String a, String b) {
  final pa = RegExp(r'\d+').allMatches(a).map((m) => int.parse(m.group(0)!)).toList();
  final pb = RegExp(r'\d+').allMatches(b).map((m) => int.parse(m.group(0)!)).toList();
  final length = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < length; i++) {
    final av = i < pa.length ? pa[i] : 0;
    final bv = i < pb.length ? pb[i] : 0;
    if (av != bv) return av.compareTo(bv);
  }
  return 0;
}

bool isRemoteUpdateAvailable({
  required String currentVersion,
  required String currentBuild,
  required String remoteVersion,
  required String remoteBuild,
}) {
  if (currentVersion.isEmpty || remoteVersion.isEmpty) return false;
  final versionResult = compareAppVersions(remoteVersion, currentVersion);
  if (versionResult != 0) return versionResult > 0;
  return (int.tryParse(remoteBuild) ?? 0) > (int.tryParse(currentBuild) ?? 0);
}

/// 版本更新页（二级页面）：参考 ColorOS / HyperOS 更新页
/// 两种状态：有新版本（Hero + 更新内容 + 立即更新）/ 已是最新（勾 + 版本信息 + 检查更新）
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  bool _checking = true;
  String _current = '';
  String _build = '';
  String _latest = '';
  String _latestBuild = '';
  String _lastCheck = '';
  String _apkUrl = '';
    List<(String, String)> _remoteNotes = const [];
  bool _netError = false;

  /// 当前版本更新内容（内置 changelog：新增 / 优化 / 修复）
  static const List<(String, String)> _changelog = [
    ('新增', '多颜色模板（OPPO / vivo 共 33 色）'),
    ('新增', '背景自动取色 + 0~100 高斯模糊'),
    ('新增', '实况照片预览播放'),
    ('新增', '模板库自制分组合并 + 类型标签'),
    ('优化', '屏幕框标定算法（贴合更准）'),
    ('优化', '比例切换改为同画布连续缩放'),
    ('修复', '若干细节问题'),
  ];

  bool get _hasUpdate => isRemoteUpdateAvailable(
        currentVersion: _current,
        currentBuild: _build,
        remoteVersion: _latest,
        remoteBuild: _latestBuild,
      );

  @override
  void initState() {
    super.initState();
    _loadSourceAndCheck();
  }

  String _lastSource = '';
  /// 更新源：proxy = 国内代理（默认）/ direct = GitHub 直连
  String _source = 'proxy';

  Future<void> _loadSourceAndCheck() async {
    try {
      final s = await SettingsStore().load();
      _source = s.updateSource == 'direct' ? 'direct' : 'proxy';
    } catch (_) {}
    await _check();
  }

  Future<void> _setSource(String v) async {
    if (_source == v) return;
    setState(() => _source = v);
    try {
      final store = SettingsStore();
      final s = await store.load();
      await store.save(s.copyWith(updateSource: v));
    } catch (e) {
      AppLog.i('保存更新源失败: $e');
    }
    await _check();
  }

  /// 按当前更新源拉取版本清单；全部失败返回 null
  Future<Map<String, dynamic>?> _fetchManifest() async {
    // GitHub 直连：只走 raw.githubusercontent.com（海外/直连网络）
    if (_source == 'direct') {
      try {
        final body = await _get(kVersionJsonUrl);
        if (body != null) {
          final m = jsonDecode(body);
          if (m is Map<String, dynamic>) {
            _lastSource = 'raw直连';
            return m;
          }
        }
      } catch (e) {
        AppLog.i('raw直连 失败: $e');
      }
      return null;
    }
    // 国内代理：GitHub 内容 API → jsDelivr CDN → gh-proxy 代理 raw
    try {
      final body = await _get(_apiContentsUrl(), headers: {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'ShellVideoApp',
      });
      if (body != null) {
        final j = jsonDecode(body) as Map<String, dynamic>;
        if (j['content'] is String) {
          final b64 = (j['content'] as String).replaceAll(RegExp(r"\s"), "");
          final txt = utf8.decode(base64Decode(b64));
          final m = jsonDecode(txt);
          if (m is Map<String, dynamic>) {
            _lastSource = 'api.github.com';
            return m;
          }
        }
      }
    } catch (e) {
      AppLog.i('api.github.com 失败: $e');
    }
    // ② jsDelivr CDN 镜像
    for (final host in const ['gcore.jsdelivr.net', 'fastly.jsdelivr.net']) {
      try {
        final body = await _get(_jsdelivrUrl(host));
        if (body != null) {
          final m = jsonDecode(body);
          if (m is Map<String, dynamic>) {
            _lastSource = host;
            return m;
          }
        }
      } catch (e) {
        AppLog.i('$host 失败: $e');
      }
    }
    // ③ gh-proxy 代理 raw（国内兜底）
    try {
      final body = await _get('https://gh-proxy.com/$kVersionJsonUrl');
      if (body != null) {
        final m = jsonDecode(body);
        if (m is Map<String, dynamic>) {
          _lastSource = 'gh-proxy';
          return m;
        }
      }
    } catch (e) {
      AppLog.i('gh-proxy raw 失败: $e');
    }
    return null;
  }

  Future<String?> _get(String url, {Map<String, String>? headers}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'ShellVideoApp');
      headers?.forEach((k, v) => req.headers.set(k, v));
      final res = await req.close().timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      return await res.transform(utf8.decoder).join();
    } finally {
      client.close();
    }
  }


  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _check() async {
    _netError = false; // 每次检查前复位，避免上次失败一直显示「网络不可用」
    setState(() => _checking = true);
    String cur = '-';
    String build = '-';
    try {
      final info = await PackageInfo.fromPlatform();
      cur = info.version;
      build = info.buildNumber;
    } catch (_) {}
    // 拉取 GitHub 上的 version.json（失败则视为已是最新）
    String latest = kRemoteLatestVersion.isEmpty ? cur : kRemoteLatestVersion;
    String apkUrl = '';
    String remoteBuild = '';
        List<(String, String)> notes = const [];
    final m = await _fetchManifest();
    if (m != null) {
      latest = (m['version'] as String?)?.trim().isNotEmpty == true
          ? m['version'] as String
          : latest;
      apkUrl = (m['apkUrl'] as String?) ?? '';
      remoteBuild = (m['build'] ?? '').toString();
            final raw = m['notes'];
      if (raw is List) {
        notes = raw
            .whereType<List>()
            .where((e) => e.length >= 2)
            .map((e) => (e[0].toString(), e[1].toString()))
            .toList();
      }
      AppLog.i('更新检查: 命中源=$_lastSource 版本=$latest');
    } else {
      AppLog.i('更新检查失败: 所有源都不可达');
      _netError = true;
    }
    if (!mounted) return;
    setState(() {
      _current = cur;
      _build = build;
      _latest = latest;
      _latestBuild = remoteBuild;
      _apkUrl = apkUrl;
            _remoteNotes = notes;
      _lastCheck = _netError ? '网络不可用' : '刚刚';
      _checking = false;
      AppLog.i('更新检查: 当前=$cur 远程=$latest 网络错误=$_netError');
    });
  }

  @override
  Widget build(BuildContext context) {
    final safeTop = MediaQuery.paddingOf(context).top;
    return Scaffold(
      backgroundColor: AppColors.bg,
      extendBodyBehindAppBar: true,
      // 悬浮底栏：extendBody 让内容从它下方穿过（不占布局空间）
      extendBody: true,
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: SizedBox(height: 64, child: _bottomButton()),
        ),
      ),
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(safeTop + 64),
        child: _topBar(context),
      ),
      body: Column(
        children: [
          const SizedBox(height: 0),
          Expanded(
            child: _checking
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: CircularProgressIndicator(strokeWidth: 2.4),
                        ),
                        SizedBox(height: 12),
                        Text('正在检查更新…',
                            style: TextStyle(
                                fontSize: 12.5, color: AppColors.textSub)),
                      ],
                    ),
                  )
                : ListView(
                    // 底部留出悬浮底栏的高度 + 余量，最后一张卡片能滚到悬浮底栏上方
                    padding: EdgeInsets.fromLTRB(
                      16,
                      MediaQuery.paddingOf(context).top + 72,
                      16,
                      MediaQuery.paddingOf(context).bottom + 104,
                    ),
                    children: [
                      _hero(),
                      _changelogCard(),
                      const SizedBox(height: 4),
                      _versionCard(),
                      const SizedBox(height: 60),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// 玻璃顶栏（照模板库：上实下虚 + 模糊）
  Widget _topBar(BuildContext context) {
    final safeTop = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: safeTop + 64,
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
            top: safeTop + 10,
            height: 44,
            child: Row(
                children: [
                  const SizedBox(width: 12),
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
                      child: Icon(Icons.chevron_left,
                          size: 22, color: AppColors.text),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Text('版本更新',
                      style: TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w800)),
                ],
              ),
          ),
        ],
      ),
    );
  }

  Widget _hero() {
    return Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF5B9BFF), Color(0xFF2F6BFF)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2F6BFF).withValues(alpha: .28),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: const Icon(Icons.smartphone, size: 44, color: Colors.white),
        ),
        const SizedBox(height: 14),
        const Text('壳映 ShellVideo',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_hasUpdate ? _latest : _current,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.accent)),
            const SizedBox(width: 8),
            Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: _hasUpdate
                    ? AppColors.accent.withValues(alpha: .12)
                    : const Color(0xFFE7F7EE),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                _hasUpdate ? '发现新版本' : '已是最新',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color:
                      _hasUpdate ? AppColors.accent : const Color(0xFF1E7B38),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Text(
          _hasUpdate
              ? '当前版本 $_current · 可更新至 $_latest'
              : '当前版本 $_current（build $_build）· 上次检查：$_lastCheck',
          style: TextStyle(fontSize: 11.5, color: AppColors.textSub),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  List<(String, String)> get _notes =>
      _remoteNotes.isNotEmpty ? _remoteNotes : _changelog;

  Widget _changelogCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: glassCardGradient(),
        border: Border.all(color: glassCardBorder(), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_hasUpdate ? '更新内容' : '本版本更新内容',
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(height: 11),
          for (int i = 0; i < _notes.length; i++)
            _notes[i].$1 == '§'
                // 分区标题（新增与优化 / 修复）
                ? Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 10, bottom: 8),
                    child: Text(
                      _notes[i].$2,
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w800),
                    ),
                  )
                : Padding(
              padding: EdgeInsets.only(bottom: i == _notes.length - 1 ? 0 : 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    margin: const EdgeInsets.only(top: 7),
                    decoration: const BoxDecoration(
                      color: Color(0xFFC3C9D6),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: RichText(
                      text: TextSpan(
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.55,
                          color: Color(0xFF3B4356),
                        ),
                        children: [
                          TextSpan(
                            text: '${_notes[i].$1} ',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppColors.accent),
                          ),
                          TextSpan(text: _notes[i].$2),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _versionCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: glassCardGradient(),
        border: Border.all(color: glassCardBorder(), width: 1.5),
      ),
      child: Column(
        children: [
          _infoRow('当前版本', '$_current (build $_build)'),
          _divider(),
          _infoRow('最新版本', _latest),
          _divider(),
          _infoRow('上次检查', _lastCheck),
          _divider(),
          _sourceRow(),
        ],
      ),
    );
  }

  /// 更新源切换：显示当前源，点击弹出与模板库三点一致的锚定玻璃菜单，选中项打勾
  Widget _sourceRow() {
    final label = _source == 'direct' ? 'GitHub 直连' : '国内代理';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          const Text('更新源',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const Spacer(),
          Builder(
            builder: (btnCtx) => GestureDetector(
              key: const Key('update-source-anchor'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _showSourceMenu(btnCtx),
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
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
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
        ],
      ),
    );
  }

  Future<void> _showSourceMenu(BuildContext anchorContext) async {
    await showAnchoredGlassMenu(
      anchorContext: anchorContext,
      items: [
        AnchoredMenuItem(
          icon: Icons.cloud_outlined,
          label: '国内代理',
          checked: _source == 'proxy',
          onTap: () => _setSource('proxy'),
        ),
        AnchoredMenuItem(
          icon: Icons.language_rounded,
          label: 'GitHub 直连',
          checked: _source == 'direct',
          onTap: () => _setSource('direct'),
        ),
      ],
    );
  }

  Widget _infoRow(String l, String r) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Text(l,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            Text(r,
                style: TextStyle(
                    fontSize: 12, color: AppColors.textSub)),
          ],
        ),
      );

  Widget _divider() => const Divider(height: 1, color: Color(0xFFF1F4F9));

  Widget _bottomButton() {
    final has = _hasUpdate;
    return GestureDetector(
      onTap: has
          ? () async {
              final raw = _apkUrl.isNotEmpty
                  ? _apkUrl
                  : 'https://github.com/chenyuken4068/shell-video/releases/latest';
              final url = _source == 'direct' ? raw : proxiedUrl(raw);
              try {
                final ok = await launchUrl(Uri.parse(url),
                    mode: LaunchMode.externalApplication);
                if (!ok && mounted) _toast('无法打开下载链接');
              } catch (e) {
                if (mounted) _toast('打开链接失败: $e');
              }
            }
          : _check,
      child: LiquidGlass(
        borderRadius: 32,
        blur: 24,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Container(
            height: 50,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF4A90FF), Color(0xFF2F6BFF)],
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2F6BFF).withValues(alpha: .30),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Text(
              has ? '下载更新' : '检测更新',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ),
    );
  }
}
