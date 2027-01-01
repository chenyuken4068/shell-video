import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/app_log.dart';
import '../services/app_settings.dart';
import '../services/app_update.dart';
import '../theme/app_theme.dart';
import '../widgets/anchored_glass_menu.dart';
import '../widgets/glass_top_bar.dart';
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

/// 全局：当前是否有可更新版本（创作页右上角「有新版本」提示监听）
final ValueNotifier<bool> gUpdateAvailable = ValueNotifier<bool>(false);

Future<void>? _updateCheckInFlight;
int _lastUpdateCheckMs = 0;

/// 后台静默检查更新：只更新 [gUpdateAvailable]，不弹窗、不阻塞界面。
/// [minInterval] 内重复调用直接跳过，避免每次切页都请求清单。
Future<void> checkAppUpdateOnStart({
  Duration minInterval = const Duration(minutes: 5),
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  if (_updateCheckInFlight != null) return _updateCheckInFlight!;
  if (now - _lastUpdateCheckMs < minInterval.inMilliseconds) {
    return Future.value();
  }
  _lastUpdateCheckMs = now;
  final fut = _runSilentUpdateCheck().whenComplete(() {
    _updateCheckInFlight = null;
  });
  _updateCheckInFlight = fut;
  return fut;
}

Future<void> _runSilentUpdateCheck() async {
  try {
    var source = 'proxy';
    try {
      final s = await SettingsStore().load();
      source = s.updateSource == 'direct' ? 'direct' : 'proxy';
    } catch (_) {}
    var cur = '';
    var build = '';
    try {
      final info = await PackageInfo.fromPlatform();
      cur = info.version;
      build = info.buildNumber;
    } catch (_) {}
    final m = await _fetchManifestBySource(source);
    if (m == null) return; // 网络失败保留现有状态，不把已有提示闪掉
    final latest = (m['version'] as String?)?.trim() ?? '';
    final remoteBuild = (m['build'] ?? '').toString();
    final has = isRemoteUpdateAvailable(
      currentVersion: cur,
      currentBuild: build,
      remoteVersion: latest,
      remoteBuild: remoteBuild,
    );
    gUpdateAvailable.value = has;
    AppLog.i('静默更新检查: 当前=$cur 远程=$latest 有更新=$has');
  } catch (e) {
    AppLog.i('静默更新检查失败: $e');
  }
}

/// 按更新源拉取版本清单；全部失败返回 null
Future<Map<String, dynamic>?> _fetchManifestBySource(
  String source, {
  void Function(String source)? onSource,
}) async {
  // GitHub 直连：只走 raw.githubusercontent.com（海外/直连网络）
  if (source == 'direct') {
    try {
      final body = await _getText(kVersionJsonUrl);
      if (body != null) {
        final m = jsonDecode(body);
        if (m is Map<String, dynamic>) {
          onSource?.call('raw直连');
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
    final body = await _getText(_apiContentsUrl(), headers: {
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
          onSource?.call('api.github.com');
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
      final body = await _getText(_jsdelivrUrl(host));
      if (body != null) {
        final m = jsonDecode(body);
        if (m is Map<String, dynamic>) {
          onSource?.call(host);
          return m;
        }
      }
    } catch (e) {
      AppLog.i('$host 失败: $e');
    }
  }
  // ③ gh-proxy 代理 raw（国内兜底）
  try {
    final body = await _getText('https://gh-proxy.com/$kVersionJsonUrl');
    if (body != null) {
      final m = jsonDecode(body);
      if (m is Map<String, dynamic>) {
        onSource?.call('gh-proxy');
        return m;
      }
    }
  } catch (e) {
    AppLog.i('gh-proxy raw 失败: $e');
  }
  return null;
}

Future<String?> _getText(String url, {Map<String, String>? headers}) async {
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

/// 版本更新页（二级页面）：参考 ColorOS / HyperOS 更新页
/// 两种状态：有新版本（Hero + 更新内容 + 立即更新）/ 已是最新（勾 + 版本信息 + 检查更新）
class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen>
    with WidgetsBindingObserver {
  bool _checking = true;
  String _current = '';
  String _build = '';
  String _latest = '';
  String _latestBuild = '';
  String _lastCheck = '';
  String _apkUrl = '';
    List<(String, String)> _remoteNotes = const [];
  bool _netError = false;

  // ── 应用内更新状态（下载安装包 → 拉起系统安装器）────────────────
  bool _downloading = false;
  double _dlProgress = 0; // 0~1；<0 表示服务器未返回总大小
  int _dlReceived = 0;
  int _dlTotal = 0;
  double _dlSpeed = 0; // B/s
  String _dlSourceLabel = '';
  ApkDownloader? _dlTask;
  String? _apkPath; // 已下载完成的安装包
  String _apkVersion = ''; // 已缓存安装包对应的版本
  bool _installing = false;
  bool _waitingInstallPermission = false;

  /// 当前版本更新内容（内置 changelog：新增 / 优化 / 修复；'§' 为分区标题）
  static const List<(String, String)> _changelog = [
    ('§', '新增'),
    ('新增', '应用内更新：版本更新页直接下载安装包（默认国内代理，支持断点续传），下载完成自动拉起系统安装'),
    ('新增', '长截图自动识别：导入长截图自动切换到「长截图」模式，等比裁切 / 拉伸贴合两种设置都能导出完整、不变形的带壳长图'),
    ('§', '优化'),
    ('优化', '全局二级页顶栏统一为 45 高、标题居中（导入与标定 / 裁剪台 / 模板库 / 背景库 / 设置 / 版本更新）'),
    ('优化', '设置页移除「底栏玻璃效果」选项，玻璃效果统一为柔光玻璃'),
    ('§', '修复'),
    ('修复', '长截图预览与导出改用当前配色 / 竖版模板，换色后不再用错手机壳'),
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
    WidgetsBinding.instance.addObserver(this);
    _loadSourceAndCheck();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dlTask?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从系统「安装未知应用」授权页返回：尝试拉起安装（未授权会再次提示）
    if (state == AppLifecycleState.resumed && _waitingInstallPermission) {
      _waitingInstallPermission = false;
      _installApk();
    }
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
    if (_downloading) {
      _toast('正在下载，完成后再切换更新源');
      return;
    }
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
  Future<Map<String, dynamic>?> _fetchManifest() {
    return _fetchManifestBySource(
      _source,
      onSource: (s) => _lastSource = s,
    );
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
    // 该版本已下载过安装包（例如上次点取消安装）→ 直接显示「立即安装」
    String? cachedPath;
    final hasNew = isRemoteUpdateAvailable(
      currentVersion: cur,
      currentBuild: build,
      remoteVersion: latest,
      remoteBuild: remoteBuild,
    );
    // 同步创作页右上角更新提示；网络失败（m == null）时保留原状态
    if (m != null) gUpdateAvailable.value = hasNew;
    if (hasNew) {
      try {
        final f = await ApkDownloader.cachedApk(latest);
        cachedPath = f?.path;
      } catch (_) {}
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
      _apkPath = cachedPath;
      _apkVersion = cachedPath == null ? '' : latest;
      _dlProgress = 0;
      _dlReceived = 0;
      _dlTotal = 0;
      _dlSpeed = 0;
      _dlSourceLabel = '';
      AppLog.i('更新检查: 当前=$cur 远程=$latest 网络错误=$_netError 已缓存安装包=${cachedPath != null}');
    });
  }

  // ── 应用内更新：下载安装包 → 拉起系统安装器 ─────────────────────

  /// 下载源显示名（实际命中的地址，代理失败回退直链后会变）
  String _downloadSourceLabel(String url) {
    if (url.startsWith(kApkProxy) || url.contains('gh-proxy')) return '国内代理';
    if (url.contains('github.com') || url.contains('githubusercontent.com')) {
      return 'GitHub 直连';
    }
    return '直链';
  }

  String _fmtBytes(int b) {
    if (b <= 0) return '0 B';
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  /// 点击「下载更新」：App 内直接下载 APK。
  /// 默认走国内代理（kApkProxy），代理失败自动回退 GitHub 直链；支持断点续传。
  Future<void> _startDownload() async {
    if (_downloading) return;
    final ver = _latest.isEmpty ? _current : _latest;
    final raw = _apkUrl.isNotEmpty
        ? _apkUrl
        : 'https://github.com/chenyuken4068/shell-video/releases/latest';
    // 下载源与更新源一致：国内代理（默认）或 GitHub 直连
    final preferred = _source == 'direct' ? raw : proxiedUrl(raw);
    final urls = <String>[preferred];
    if (preferred != raw) urls.add(raw);
    final task = ApkDownloader();
    _dlTask = task;
    final sw = Stopwatch()..start();
    var lastTick = 0;
    var lastBytes = 0;
    if (mounted) {
      setState(() {
        _downloading = true;
        _dlProgress = 0;
        _dlReceived = 0;
        _dlTotal = 0;
        _dlSpeed = 0;
        _dlSourceLabel = _source == 'direct' ? 'GitHub 直连' : '国内代理';
        _apkPath = null;
      });
    }
    try {
      final file = await task.download(
        urls: urls,
        fileName: ApkDownloader.fileNameFor(ver),
        onProgress: (received, total, url) {
          final ms = sw.elapsedMilliseconds;
          var speed = _dlSpeed;
          if (ms - lastTick >= 400) {
            if (lastTick > 0 && ms > lastTick) {
              speed = (received - lastBytes) * 1000 / (ms - lastTick);
            }
            lastTick = ms;
            lastBytes = received;
          }
          if (!mounted) return;
          setState(() {
            _dlReceived = received;
            _dlTotal = total;
            _dlProgress =
                total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : -1;
            _dlSpeed = speed;
            _dlSourceLabel = _downloadSourceLabel(url);
          });
        },
      );
      if (!mounted) return;
      if (file != null) {
        setState(() {
          _downloading = false;
          _dlProgress = 1;
          _apkPath = file.path;
          _apkVersion = ver;
        });
        _toast('v$ver 安装包下载完成');
        await _installApk();
      } else if (task.cancelled) {
        setState(() => _downloading = false);
        _toast('已取消下载，下次点击可续传');
      } else {
        setState(() => _downloading = false);
        _toast('下载失败，请检查网络或切换更新源后重试');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _downloading = false);
      _toast('下载失败: $e');
    } finally {
      if (identical(_dlTask, task)) _dlTask = null;
    }
  }

  void _cancelDownload() {
    _dlTask?.cancel();
  }

  /// 删除缓存安装包后重新下载
  Future<void> _redownload() async {
    final ver = _apkVersion.isEmpty ? _latest : _apkVersion;
    await ApkDownloader.clearCache(ver);
    if (!mounted) return;
    setState(() => _apkPath = null);
    await _startDownload();
  }

  /// 拉起系统安装器；没有「安装未知应用」权限时引导去设置，返回后自动继续
  Future<void> _installApk() async {
    final path = _apkPath;
    if (path == null || _installing) return;
    setState(() => _installing = true);
    try {
      final can = await ApkInstaller.canInstall();
      if (!can) {
        _waitingInstallPermission = true;
        if (mounted) setState(() => _installing = false);
        if (mounted) _showInstallPermissionDialog();
        return;
      }
      final ok = await ApkInstaller.install(path);
      if (!ok && mounted) _toast('无法拉起系统安装，请检查系统权限后重试');
    } catch (e) {
      if (mounted) _toast('安装失败: $e');
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  void _showInstallPermissionDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('需要安装权限',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: const Text(
          '请在系统设置中允许「壳映」安装未知应用，返回后会自动继续安装。',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () {
              _waitingInstallPermission = false;
              Navigator.pop(ctx);
            },
            child: Text('取消', style: TextStyle(color: AppColors.textSub)),
          ),
          FilledButton(
            key: const Key('update-open-install-settings'),
            onPressed: () {
              Navigator.pop(ctx);
              ApkInstaller.openSettings();
            },
            child: const Text('去设置'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
      // 统一顶栏：高 45、标签居中、左侧玻璃返回钮
      appBar: GlassTopBar(
        title: '版本更新',
        onBack: () => Navigator.pop(context),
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
                      MediaQuery.paddingOf(context).top + 65,
                      16,
                      MediaQuery.paddingOf(context).bottom + 104,
                    ),
                    children: [
                      _hero(),
                      _changelogCard(),
                      if (_downloading || _apkPath != null) _downloadCard(),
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
                : _notes[i].$1 == 'img'
                    // 日志配图
                    ? Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.asset(_notes[i].$2,
                              fit: BoxFit.fitWidth, width: double.infinity),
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

  /// 应用内更新进度卡：下载中显示进度条 / 速度 / 来源，下载完成显示「可安装」
  Widget _downloadCard() {
    final downloading = _downloading;
    final done = _apkPath != null;
    final p = _dlProgress;
    final percent = p >= 0 ? (p * 100).floor().clamp(0, 100) : null;
    final srcLabel = _dlSourceLabel.isEmpty ? '国内代理' : _dlSourceLabel;
    final String subLine;
    if (done) {
      subLine =
          '安装包 ${_fmtBytes(_dlTotal > 0 ? _dlTotal : _dlReceived)} · 下载源：$srcLabel';
    } else if (_dlTotal > 0) {
      subLine =
          '${_fmtBytes(_dlReceived)} / ${_fmtBytes(_dlTotal)} · ${_fmtBytes(_dlSpeed.round())}/s · 下载源：$srcLabel';
    } else {
      subLine = '${_fmtBytes(_dlReceived)} · ${_fmtBytes(_dlSpeed.round())}/s · 下载源：$srcLabel';
    }
    return Container(
      key: const Key('update-download-card'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: glassCardGradient(),
        border: Border.all(color: glassCardBorder(), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  downloading ? '正在下载 v$_latest' : '已下载 v$_apkVersion',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                downloading ? (percent == null ? '下载中…' : '$percent%') : '可安装',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: downloading
                      ? AppColors.accent
                      : const Color(0xFF1E7B38),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: downloading ? (p >= 0 ? p : null) : 1,
              minHeight: 6,
              backgroundColor: const Color(0xFFEDF1F7),
              valueColor: AlwaysStoppedAnimation<Color>(
                downloading ? AppColors.accent : const Color(0xFF34C759),
              ),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: Text(subLine,
                    style: TextStyle(fontSize: 11, color: AppColors.textSub)),
              ),
              if (done)
                GestureDetector(
                  key: const Key('update-redownload'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _redownload,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '重新下载',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottomButton() {
    final has = _hasUpdate;
    final String label;
    if (_downloading) {
      final p = _dlProgress;
      label = p >= 0
          ? '下载中 ${(p * 100).floor()}% · 点击取消'
          : '下载中… 点击取消';
    } else if (has && _apkPath != null) {
      label = _installing ? '正在拉起安装…' : '立即安装';
    } else if (has) {
      label = '下载更新';
    } else {
      label = '检测更新';
    }
    final VoidCallback onTap = _downloading
        ? _cancelDownload
        : has
            ? (_apkPath != null ? _installApk : _startDownload)
            : _check;
    return GestureDetector(
      onTap: onTap,
      child: LiquidGlass(
        borderRadius: 32,
        blur: 24,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Container(
            height: 50,
            alignment: Alignment.center,
            clipBehavior: Clip.antiAlias,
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_downloading && _dlProgress > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: _dlProgress.clamp(0.0, 1.0).toDouble(),
                      child: ColoredBox(
                        color: Colors.white.withValues(alpha: .22),
                      ),
                    ),
                  ),
                Center(
                  child: Text(
                    label,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
