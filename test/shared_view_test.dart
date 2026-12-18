import 'package:flutter_test/flutter_test.dart';
import 'package:shell_video_app/services/shared_view.dart';

void main() {
  test('一镜到底暂时关闭：系统声明支持时不走 SharedView 转场', () {
    expect(SharedViewBridge.enabled, isFalse);
    expect(SharedViewBridge.isSupportedSync, isFalse);
  });
}