import 'package:flutter/painting.dart';
/// 手机壳模板：壳图 + 屏幕区域参数
class ShellTemplate {
  final String id;
  final String name;
  final String casePath; // 壳图绝对路径
  final int caseWidth;
  final int caseHeight;
  final int screenX;
  final int screenY;
  final int screenW;
  final int screenH;
  final int cornerR; // 屏幕圆角半径（左/统一）
  final int cornerR2; // 右侧圆角（D 型屏；0 = 同 cornerR）
  final bool builtIn;
  /// true = 全透明模板（屏幕区域透明，无需抠图，可带背景）
  final bool isTransparent;
  /// true = 竖屏模板逆时针转 90° 得到的横屏模板：
  /// cornerR（原左边）此时对应【下边】圆角，rightCornerR（原右边）对应【上边】圆角
  final bool rotatedCcw;
  /// true = 正反/多机并排模板：画布以【整张壳图】居中（完整显示背面+正面，屏幕按标定位置在右侧），
  /// false = 普通单机模板：画布以【屏幕孔】居中（原逻辑）
  final bool wrapCase;

  const ShellTemplate({
    required this.id,
    required this.name,
    required this.casePath,
    required this.caseWidth,
    required this.caseHeight,
    required this.screenX,
    required this.screenY,
    required this.screenW,
    required this.screenH,
    required this.cornerR,
    this.cornerR2 = 0,
    this.builtIn = false,
    this.isTransparent = false,
    this.rotatedCcw = false,
    this.wrapCase = false,
  });

  ShellTemplate copyWith({
    String? name,
    String? casePath,
    int? caseWidth,
    int? caseHeight,
    int? screenX,
    int? screenY,
    int? screenW,
    int? screenH,
    int? cornerR,
    int? cornerR2,
    bool? isTransparent,
    bool? rotatedCcw,
    bool? wrapCase,
  }) {
    return ShellTemplate(
      id: id,
      name: name ?? this.name,
      casePath: casePath ?? this.casePath,
      caseWidth: caseWidth ?? this.caseWidth,
      caseHeight: caseHeight ?? this.caseHeight,
      screenX: screenX ?? this.screenX,
      screenY: screenY ?? this.screenY,
      screenW: screenW ?? this.screenW,
      screenH: screenH ?? this.screenH,
      cornerR: cornerR ?? this.cornerR,
      cornerR2: cornerR2 ?? this.cornerR2,
      builtIn: builtIn,
      isTransparent: isTransparent ?? this.isTransparent,
      rotatedCcw: rotatedCcw ?? this.rotatedCcw,
      wrapCase: wrapCase ?? this.wrapCase,
    );
  }

  /// 右侧圆角：没单独给（D 型屏）时沿用 cornerR
  int get rightCornerR => cornerR2 > 0 ? cornerR2 : cornerR;

  /// 原生横版壳图：壳图本身宽 > 高（如小米 18 Fold 内屏 900×640，屏幕 769×544）。
  /// 这类模板的「竖屏」是横版壳图顺时针转 90° 得到的，
  /// 与普通模板（竖版壳图逆时针转 90° 得横屏）方向相反，方向逻辑要单独处理。
  bool get isWideNative => caseWidth > caseHeight;

  /// 预览用圆角（乘以缩放 k）：
  /// 竖屏模板：左边 cornerR（小）、右边 rightCornerR（D 型屏大圆角）；
  /// 横屏（rotatedCcw）模板：逆时针转 90° 后原右边变成【上边】、原左边变成【下边】，
  /// 所以上边两角 = rightCornerR，下边两角 = cornerR（不能仍按左右分）。
  BorderRadius cornerBR(double k) => rotatedCcw
      ? BorderRadius.only(
          topLeft: Radius.circular(rightCornerR * k),
          topRight: Radius.circular(rightCornerR * k),
          bottomLeft: Radius.circular(cornerR * k),
          bottomRight: Radius.circular(cornerR * k),
        )
      : BorderRadius.only(
          topLeft: Radius.circular(cornerR * k),
          bottomLeft: Radius.circular(cornerR * k),
          topRight: Radius.circular(rightCornerR * k),
          bottomRight: Radius.circular(rightCornerR * k),
        );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'casePath': casePath,
        'caseWidth': caseWidth,
        'caseHeight': caseHeight,
        'screenX': screenX,
        'screenY': screenY,
        'screenW': screenW,
        'screenH': screenH,
        'cornerR': cornerR,
        'cornerR2': cornerR2,
        'builtIn': builtIn,
        'isTransparent': isTransparent,
        'wrapCase': wrapCase,
      };

  factory ShellTemplate.fromJson(Map<String, dynamic> json) {
    return ShellTemplate(
      id: json['id'] as String,
      name: json['name'] as String,
      casePath: json['casePath'] as String,
      caseWidth: (json['caseWidth'] as num).toInt(),
      caseHeight: (json['caseHeight'] as num).toInt(),
      screenX: (json['screenX'] as num).toInt(),
      screenY: (json['screenY'] as num).toInt(),
      screenW: (json['screenW'] as num).toInt(),
      screenH: (json['screenH'] as num).toInt(),
      cornerR: (json['cornerR'] as num).toInt(),
      cornerR2: (json['cornerR2'] as num?)?.toInt() ?? 0,
      builtIn: json['builtIn'] as bool? ?? false,
      isTransparent: json['isTransparent'] as bool? ?? false,
      wrapCase: json['wrapCase'] as bool? ?? false,
    );
  }

  String describe() {
    return '屏幕区域 x=$screenX y=$screenY ${screenW}x$screenH 圆角R=$cornerR';
  }

  /// 竖版壳图逆时针旋转 90° 后同步变换屏幕框。
  ShellTemplate rotatedCounterClockwise(String rotatedPath) => copyWith(
        casePath: rotatedPath,
        caseWidth: caseHeight,
        caseHeight: caseWidth,
        screenX: screenY,
        screenY: caseWidth - screenX - screenW,
        screenW: screenH,
        screenH: screenW,
        rotatedCcw: true,
      );

  /// 横版壳图顺时针旋转 90° 后同步变换屏幕框（[rotatedCounterClockwise] 的逆变换）。
  /// 原生横版模板（小米 18 Fold 内屏）用它换算成竖版基准：
  /// 屏幕 (x, y) → (旧高 − y − h, x)，宽高互换。
  ShellTemplate rotatedClockwise(String rotatedPath) => copyWith(
        casePath: rotatedPath,
        caseWidth: caseHeight,
        caseHeight: caseWidth,
        screenX: caseHeight - screenY - screenH,
        screenY: screenX,
        screenW: screenH,
        screenH: screenW,
        rotatedCcw: false,
      );

  /// 壳图实际像素尺寸与标定几何不一致时（如旋转时按 4096 长边降采样），
  /// 等比例缩放全部几何参数，保证导出时外壳与屏幕孔仍严格对齐。
  ShellTemplate scaledToCaseSize(int realW, int realH) {
    if (caseWidth <= 0 || caseHeight <= 0 || realW <= 0 || realH <= 0) {
      return this;
    }
    final fx = realW / caseWidth;
    final fy = realH / caseHeight;
    if ((fx - 1).abs() < 0.001 && (fy - 1).abs() < 0.001) return this;
    return copyWith(
      caseWidth: realW,
      caseHeight: realH,
      screenX: (screenX * fx).round(),
      screenY: (screenY * fy).round(),
      screenW: (screenW * fx).round().clamp(1, 1 << 30),
      screenH: (screenH * fy).round().clamp(1, 1 << 30),
      cornerR: (cornerR * fx).round().clamp(1, 1 << 30),
      cornerR2: cornerR2 > 0 ? (cornerR2 * fx).round().clamp(1, 1 << 30) : 0,
    );
  }

  /// 复制一份模板并替换壳图路径（多颜色切换用）
  ShellTemplate withCasePath(String path) => ShellTemplate(
        id: id,
        name: name,
        casePath: path,
        caseWidth: caseWidth,
        caseHeight: caseHeight,
        screenX: screenX,
        screenY: screenY,
        screenW: screenW,
        screenH: screenH,
        cornerR: cornerR,
        cornerR2: cornerR2,
        builtIn: builtIn,
        isTransparent: isTransparent,
        rotatedCcw: rotatedCcw,
        wrapCase: wrapCase,
      );
}
