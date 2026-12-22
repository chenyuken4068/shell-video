import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../services/device_profile.dart';

/// 是否平板（参考 AuraPlayer）：
///   机型市场名命中 pad / tablet / 平板  或  smallestWidthDp >= 600  或  短边 >= 600dp
bool isTabletDevice(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  final v = View.of(context);
  final phys = v.physicalSize / v.devicePixelRatio;
  return DeviceProfile.looksLikeTablet ||
      DeviceProfile.smallestWidthDp >= 600 ||
      s.shortestSide >= 600 ||
      phys.shortestSide >= 600;
}

/// 折叠机（小米 18 Fold）：展开内屏 / 合盖外屏 的判定
/// 展开内屏约 900×637dp，合盖外屏约 445×652dp（竖）；不写死尺寸，只看当前窗口
bool isFoldUnfolded(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  final v = View.of(context);
  final phys = v.physicalSize / v.devicePixelRatio;
  final w = math.max(s.width, phys.width);
  final h = math.max(s.height, phys.height);
  return w > h && w >= 840;
}

/// Pad 布局判定：
///   · 小米 18 Fold（识别命中）→ 展开态（横屏且宽 >= 840dp）走 pad 布局；合盖仍是手机布局
///   · 其他设备 → 原规则：平板 + 横屏 + 宽 >= 900dp（手机横屏/小窗仍走手机布局）
bool isPadLandscape(BuildContext context) {
  if (DeviceProfile.isXiaomi18Fold) return isFoldUnfolded(context);
  final s = MediaQuery.sizeOf(context);
  final v = View.of(context);
  final phys = v.physicalSize / v.devicePixelRatio;
  final w = s.width >= phys.width ? s.width : phys.width;
  final h = s.height >= phys.height ? s.height : phys.height;
  return isTabletDevice(context) && w > h && w >= 900;
}

/// 平板判断（仅宽 >= 900 也算 pad 横屏）
bool isPadWide(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width >= 900 && s.width > s.height * 1.15;
}

/// 小米 18 Fold 合盖外屏（识别命中 + 非展开态）：
///   合盖竖 445×652dp / 合盖横 652×445dp 都命中，走「单区内容 + 右下竖向 Tab 胶囊」
///   排除内屏竖持（637×900dp，短边 ~637）：那是内屏，仍走手机单列布局
bool isFoldOuter(BuildContext context) {
  if (!DeviceProfile.isXiaomi18Fold) return false;
  if (isFoldUnfolded(context)) return false;
  final s = MediaQuery.sizeOf(context);
  final v = View.of(context);
  final phys = v.physicalSize / v.devicePixelRatio;
  final shortest = math.min(
    math.min(s.width, s.height),
    math.min(phys.width, phys.height),
  );
  return shortest < kFoldOuterMaxShortSide;
}

/// 外屏短边上限：外屏 ~445dp、内屏 ~637dp，取 560 作为分界
const double kFoldOuterMaxShortSide = 560;

/// 外屏右侧竖胶囊让出的宽度（右 6 + 胶囊 56 + 间隔 10）
const double kFoldOuterDockInset = 72;

/// 外屏右下竖胶囊几何（与展开内屏胶囊同一位置语义：贴右下）
const double kFoldOuterDockWidth = 56;
const double kFoldOuterDockRight = 6;
const double kFoldOuterDockBottom = 12;

/// 导出按钮 / 完成态按钮：Ø46 正圆（和控件胶囊的宽度一致）
const double kFoldOuterDockBtn = 46;

/// 当前页面要给右侧竖胶囊让出的宽度：pad 98 / 外屏 72 / 其他 0
double dockInset(BuildContext context) {
  if (isPadLandscape(context)) return kPadDockInset;
  if (isFoldOuter(context)) return kFoldOuterDockInset;
  return 0;
}

/// 是否有右下竖向 Tab 胶囊（pad 展开态 / 18 Fold 外屏 共用一套导航形态）
bool hasSideDock(BuildContext context) =>
    isPadLandscape(context) || isFoldOuter(context);

/// Pad 页面右侧要让出的宽度（右下竖向 Tab 胶囊 76 + 右边距 14 + 间隙 8）
const double kPadDockInset = 98;