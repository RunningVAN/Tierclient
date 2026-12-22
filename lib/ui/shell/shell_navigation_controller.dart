import 'package:flutter/foundation.dart';

/// Shell 主导航 tab 下标（与 [Shell] 中 `_navigationItems` 顺序一致）。
///
/// 只有一套实例体系：Astral 原生实例目录里的 TOML 文件。
/// 手动填写凭据、账户签发凭据都产出同一类实例文件，
/// 来源差异记录在实例自身的 `[muv]` 字段里，不再单开分类。
abstract final class ShellTab {
  /// 实例列表：原生实例 + 凭据实例统一管理。
  static const instances = 0;

  /// 兼容旧引用：凭据实例合并进实例页，指向实例 tab。
  static const tierhub = instances;

  /// 兼容旧引用：原「组网页」现在也是实例页。
  static const muv = instances;

  static const nodeInfo = 1;
  static const dashboard = 2;
  static const settings = 3;

  /// 冷启动默认停留的 tab：保持原生首屏（实例列表）。
  static const initial = instances;

  /// 需要秒级流量/节点指标轮询的 tab。
  static const pollingTabs = <int>{dashboard, nodeInfo};
}

class ShellNavigationController extends ChangeNotifier {
  int _selectedIndex = ShellTab.initial;

  int get selectedIndex => _selectedIndex;

  void navigateTo(int index) {
    if (_selectedIndex != index) {
      _selectedIndex = index;
      notifyListeners();
    }
  }
}
