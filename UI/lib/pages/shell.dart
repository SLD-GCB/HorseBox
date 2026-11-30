import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../pages/connections_page.dart';
import '../pages/credentials_page.dart';
import '../pages/home_page.dart';
import '../pages/logs_page.dart';
import '../pages/panel_page.dart';
import '../pages/profiles_page.dart';
import '../pages/settings_page.dart';
import '../pages/ssh_page.dart';
import '../widgets/password_keyboard.dart';
import '../state/app_state.dart';
import '../widgets/capsule_nav.dart';

/// 主框架：桌面用悬浮侧边胶囊，安卓用悬浮底部胶囊。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.state});

  final AppState state;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  bool _navCollapsed = false;
  bool _androidNavHidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从后台切回来时刷新一次面板用量，别让用户看到几小时前的数字。
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.state.refreshUsage());
    }
  }

  static const _items = <CapsuleNavItem>[
    CapsuleNavItem(
      label: '首页',
      icon: Icons.bolt_outlined,
      activeIcon: Icons.bolt,
    ),
    CapsuleNavItem(
      label: '订阅',
      icon: Icons.cloud_outlined,
      activeIcon: Icons.cloud,
    ),
    CapsuleNavItem(
      label: '日志',
      icon: Icons.article_outlined,
      activeIcon: Icons.article,
    ),
    CapsuleNavItem(
      label: '连接',
      icon: Icons.swap_vert_outlined,
      activeIcon: Icons.swap_vert,
    ),
    CapsuleNavItem(label: '面板', icon: Icons.apps, activeIcon: Icons.apps),
    CapsuleNavItem(
      label: '配置',
      icon: Icons.build_outlined,
      activeIcon: Icons.build,
    ),
    CapsuleNavItem(
      label: '密码本',
      icon: Icons.vpn_key_outlined,
      activeIcon: Icons.vpn_key,
    ),
    CapsuleNavItem(
      label: '设置',
      icon: Icons.settings_outlined,
      activeIcon: Icons.settings,
    ),
  ];

  List<Widget> get _pages => [
    HomePage(
      state: widget.state,
      onOpenProfiles: () => setState(() => _index = 1),
    ),
    ProfilesPage(state: widget.state),
    LogsPage(state: widget.state),
    ConnectionsPage(state: widget.state),
    PanelPage(state: widget.state),
    SshPage(state: widget.state),
    CredentialsPage(state: widget.state),
    SettingsPage(state: widget.state),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final desktop =
        !Platform.isAndroid && MediaQuery.sizeOf(context).width >= 760;
    final body = IndexedStack(index: _index, children: _pages);
    if (desktop) {
      return Scaffold(
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: body),
              Positioned(
                left: 14,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!_navCollapsed)
                        CapsuleNav(
                          items: _items,
                          index: _index,
                          onChanged: (value) => setState(() {
                            _index = value;

                            PasswordKeyboard.hide();
                            _navCollapsed = false;
                          }),
                          axis: Axis.vertical,
                        ),
                      const SizedBox(height: 8),
                      Material(
                        color: scheme.primary.withValues(alpha: dark ? 0.2 : 0.1),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () =>
                              setState(() => _navCollapsed = !_navCollapsed),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(
                              _navCollapsed
                                  ? Icons.chevron_right
                                  : Icons.chevron_left,
                              size: 18,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final isPanel = _pages[_index] is PanelPage;
    return Scaffold(
      extendBody: isPanel,
      body: isPanel
          ? Stack(
              children: [
                Positioned.fill(child: body),
                Positioned(
                  right: 12,
                  bottom: _androidNavHidden ? 18 : 92,
                  child: Material(
                    color: scheme.primary.withValues(alpha: dark ? 0.9 : 0.92),
                    shape: const CircleBorder(),
                    elevation: 4,
                    child: IconButton(
                      tooltip: _androidNavHidden ? '显示导航' : '隐藏导航',
                      onPressed: () => setState(
                        () => _androidNavHidden = !_androidNavHidden,
                      ),
                      icon: Icon(
                        _androidNavHidden
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            )
          : SafeArea(child: body),
      bottomNavigationBar: _androidNavHidden
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                child: LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          CapsuleNav(
                            items: _items,
                            index: _index,
                            compact: true,
                            onChanged: (value) => setState(() {
                              _index = value;
                              _androidNavHidden = _pages[value] is PanelPage;

                              PasswordKeyboard.hide();
                              _navCollapsed = false;
                            }),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
