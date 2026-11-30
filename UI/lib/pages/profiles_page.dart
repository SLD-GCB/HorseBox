import 'dart:async';

import 'package:flutter/material.dart';
import 'package:horsebox_backend/horsebox_backend.dart';

import '../state/app_state.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/qr_import.dart';
import '../widgets/password_keyboard.dart';
import '../widgets/section.dart';

/// 订阅管理：展开后可填证书指纹、查看节点。
class ProfilesPage extends StatefulWidget {
  const ProfilesPage({super.key, required this.state});

  final AppState state;

  @override
  State<ProfilesPage> createState() => _ProfilesPageState();
}

class _ProfilesPageState extends State<ProfilesPage> {
  bool _adding = false;
  String? _expandedId;
  final Map<String, List<SubscriptionNode>> _nodes = {};
  final Set<String> _loading = {};
  final Map<String, String> _errors = {};

  /// key = profileId::tag，value = 延迟毫秒，-1 表示失败。
  final Map<String, int> _delays = {};
  final Set<String> _testing = {};

  String _delayKey(Profile profile, String tag) => '${profile.id}::$tag';

  @override
  void initState() {
    super.initState();
    // 进页面就把每个订阅的用量拉一遍，不用等用户逐条点刷新。
    for (final profile in widget.state.profiles) {
      unawaited(widget.state.refreshUsage(profile: profile));
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _scanImport() async {
    final raw = await scanImportSource(context);
    if (raw == null || !mounted) return;
    setState(() => _adding = true);
    try {
      final message = await widget.state.importFromQr(raw);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _add() async {
    final result = await showDialog<(String, String, String)>(
      context: context,
      builder: (context) => const _ProfileDialog(),
    );
    if (result == null) return;
    setState(() => _adding = true);
    try {
      await widget.state.addProfile(
        result.$1,
        name: result.$2,
        certPin: result.$3,
      );
      final profile = widget.state.profiles.last;
      _expandedId = profile.id;
      await _load(profile);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('订阅已添加，共 ${_nodes[profile.id]?.length ?? 0} 个节点'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _toggle(Profile profile) async {
    if (_expandedId == profile.id) {
      setState(() => _expandedId = null);
      return;
    }
    setState(() {
      _expandedId = profile.id;
    });
    if (!_nodes.containsKey(profile.id) && !_loading.contains(profile.id)) {
      await _load(profile);
    }
  }

  Future<void> _load(Profile profile) async {
    setState(() {
      _loading.add(profile.id);
      _errors.remove(profile.id);
      _delays.removeWhere((key, _) => key.startsWith('${profile.id}::'));
    });
    try {
      final nodes = await widget.state.fetchNodes(profile);
      if (!mounted) return;
      setState(() => _nodes[profile.id] = nodes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errors[profile.id] = '$e');
    } finally {
      if (mounted) setState(() => _loading.remove(profile.id));
    }
  }

  Future<void> _selectNode(Profile profile, String tag) async {
    final applied = await widget.state.selectNode(profile, tag);
    if (!mounted) return;
    final name = tag.isEmpty ? '自动选择' : tag;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(applied ? '已切换到 $name' : '$name 已保存，重新连接后生效')),
    );
  }

  Future<void> _testNode(
    Profile profile,
    String tag, {
    bool silent = false,
  }) async {
    if (!widget.state.isConnected || profile.id != widget.state.activeId) {
      if (!silent) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请先切换到该订阅并连接')));
      }
      return;
    }
    final key = _delayKey(profile, tag);
    if (_testing.contains(key)) return;
    setState(() => _testing.add(key));
    try {
      final delay = await widget.state.testNode(tag);
      if (!mounted) return;
      setState(() => _delays[key] = delay);
    } catch (e) {
      if (!mounted) return;
      setState(() => _delays[key] = -1);
      if (!silent) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _testing.remove(key));
    }
  }

  Future<void> _testAll(Profile profile, List<SubscriptionNode> nodes) async {
    if (!widget.state.isConnected || profile.id != widget.state.activeId) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先切换到该订阅并连接后再测速')));
      return;
    }
    await Future.wait(
      nodes.map((node) => _testNode(profile, node.tag, silent: true)),
    );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('测速完成')));
    }
  }

  /// 编辑订阅本身（地址、名称、指纹）。
  Future<void> _edit(Profile profile) async {
    final result = await showDialog<(String, String, String)>(
      context: context,
      builder: (context) => _ProfileDialog(initial: profile),
    );
    if (result == null) return;
    try {
      await widget.state.updateProfile(
        profile,
        url: result.$1,
        name: result.$2,
        certPin: result.$3,
      );
      if (!mounted) return;
      setState(() {
        _nodes.remove(profile.id);
        _errors.remove(profile.id);
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('订阅已更新')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// 重新拉一次面板用量（面板是唯一数据源）。
  Future<void> _refreshUsage(Profile profile) async {
    await widget.state.refreshUsage(profile: profile);
    if (!mounted) return;
    final error = widget.state.usageErrorOf(profile);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _remove(Profile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除订阅'),
        content: Text('确认删除「${profile.name}」？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.state.removeProfile(profile.id);
    _nodes.remove(profile.id);
    _errors.remove(profile.id);
    _delays.removeWhere((key, _) => key.startsWith('${profile.id}::'));
    if (_expandedId == profile.id) _expandedId = null;
  }

  Widget _buildProfileCard(Profile profile) {
    return _ProfileCard(
      profile: profile,
      usage: widget.state.usageOf(profile),
      usageError: widget.state.usageErrorOf(profile),
      onRefreshUsage: () => _refreshUsage(profile),
      active: profile.id == widget.state.activeId,
      expanded: profile.id == _expandedId,
      loading: _loading.contains(profile.id),
      nodes: _nodes[profile.id],
      error: _errors[profile.id],
      autoNode: profile.id == widget.state.activeId
          ? widget.state.autoNode
          : '',
      onSelect: () => widget.state.setActive(profile.id),
      onToggle: () => _toggle(profile),
      onReload: () => _load(profile),
      onRemove: () => _remove(profile),
      delayFor: (tag) => _delays[_delayKey(profile, tag)],
      isTesting: (tag) => _testing.contains(_delayKey(profile, tag)),
      onSelectNode: (tag) => _selectNode(profile, tag),
      onTestNode: (tag) => _testNode(profile, tag),
      onTestAll: () => _testAll(profile, _nodes[profile.id] ?? const []),
      onEdit: () => _edit(profile),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final profiles = widget.state.profiles;
        final groups = <String, List<Profile>>{};
        for (final profile in profiles) {
          final host = Uri.tryParse(profile.url)?.host.trim() ?? '';
          final key = host.isEmpty ? '未知服务器' : host;
          groups.putIfAbsent(key, () => []).add(profile);
        }
        final groupedProfiles = groups.entries.toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
              child: Row(
                children: [
                  const Text(
                    '订阅',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  OutlinedButton.icon(
                    onPressed: _adding ? null : _scanImport,
                    icon: const Icon(Icons.qr_code_scanner, size: 18),
                    label: const Text('扫码'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _adding ? null : _add,
                    icon: _adding
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.add, size: 18),
                    label: const Text('添加'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: profiles.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cloud_off_outlined,
                              size: 46,
                              color: scheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 14),
                            const Text('还没有订阅'),
                            const SizedBox(height: 6),
                            Text(
                              '在面板「用户 → 链接」里复制 sing-box 订阅地址，粘贴到这里。',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.5,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      itemCount: groupedProfiles.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final group = groupedProfiles[index];
                        return _SubscriptionGroup(
                          key: ValueKey('subscription-group::${group.key}'),
                          server: group.key,
                          profiles: group.value,
                          activeId: widget.state.activeId,
                          cardBuilder: _buildProfileCard,
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _SubscriptionGroup extends StatefulWidget {
  const _SubscriptionGroup({
    super.key,
    required this.server,
    required this.profiles,
    required this.activeId,
    required this.cardBuilder,
  });

  final String server;
  final List<Profile> profiles;
  final String? activeId;
  final Widget Function(Profile profile) cardBuilder;

  @override
  State<_SubscriptionGroup> createState() => _SubscriptionGroupState();
}

class _SubscriptionGroupState extends State<_SubscriptionGroup> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.profiles.any((profile) => profile.id == widget.activeId);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasActive = widget.profiles.any(
      (profile) => profile.id == widget.activeId,
    );
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border.all(
          color: hasActive
              ? scheme.primary.withValues(alpha: 0.35)
              : scheme.outlineVariant.withValues(alpha: 0.6),
        ),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
              child: Row(
                children: [
                  Icon(Icons.dns_outlined, size: 18, color: scheme.primary),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      widget.server,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: HorseBoxTheme.mono(context, size: 13),
                    ),
                  ),
                  Text(
                    '${widget.profiles.length} 个订阅',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (hasActive) ...[
                    const SizedBox(width: 8),
                    Text(
                      '当前',
                      style: TextStyle(fontSize: 10, color: scheme.primary),
                    ),
                  ],
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(Icons.expand_more, size: 21),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: Column(
                children: [
                  for (final profile in widget.profiles)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: widget.cardBuilder(profile),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.active,
    required this.expanded,
    required this.loading,
    required this.nodes,
    required this.error,
    required this.autoNode,
    required this.onSelect,
    required this.onToggle,
    required this.onReload,
    required this.onRemove,
    required this.delayFor,
    required this.isTesting,
    required this.onSelectNode,
    required this.onTestNode,
    required this.onTestAll,
    required this.usage,
    required this.usageError,
    required this.onRefreshUsage,
    required this.onEdit,
  });

  final Profile profile;
  final bool active;
  final bool expanded;
  final bool loading;
  final List<SubscriptionNode>? nodes;
  final String? error;
  final String autoNode;
  final VoidCallback onSelect;
  final VoidCallback onToggle;
  final VoidCallback onReload;
  final VoidCallback onRemove;
  final int? Function(String tag) delayFor;
  final bool Function(String tag) isTesting;
  final ValueChanged<String> onSelectNode;
  final ValueChanged<String> onTestNode;
  final VoidCallback onTestAll;
  final PanelUsage? usage;
  final String? usageError;
  final VoidCallback onRefreshUsage;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = <String, List<SubscriptionNode>>{};
    for (final node in nodes ?? const <SubscriptionNode>[]) {
      final key = node.server.trim().isEmpty ? '未知服务器' : node.server.trim();
      groups.putIfAbsent(key, () => []).add(node);
    }
    return SectionCard(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onSelect,
            borderRadius: BorderRadius.circular(10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.cloud_outlined,
                    size: 20,
                    color: scheme.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              profile.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (active) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '当前',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: scheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        profile.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: expanded ? '收起' : '查看节点',
                  onPressed: onToggle,
                  icon: AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(Icons.expand_more),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: '刷新节点',
                  onPressed: loading ? null : onReload,
                  icon: const Icon(Icons.refresh, size: 18),
                ),
                IconButton(
                  tooltip: '删除',
                  onPressed: onRemove,
                  icon: const Icon(Icons.delete_outline, size: 20),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: _UsageBar(
              usage: usage,
              error: usageError,
              onRefresh: onRefreshUsage,
            ),
          ),
          if (expanded) ...[
            const SizedBox(height: 8),
            const Divider(height: 12),
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '节点',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        loading ? '加载中…' : '${nodes?.length ?? 0}',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: onEdit,
                        child: const Text('编辑', style: TextStyle(fontSize: 11)),
                      ),
                      if (nodes != null && nodes!.isNotEmpty)
                        TextButton(
                          onPressed: loading ? null : onTestAll,
                          child: const Text(
                            '全部测速',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                    ],
                  ),
                  if (loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: LinearProgressIndicator(minHeight: 2),
                    )
                  else if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        error!,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.5,
                          color: scheme.error,
                        ),
                      ),
                    )
                  else if (nodes == null || nodes!.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '没有解析到节点',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  else ...[
                    if (nodes!.length > 1)
                      _NodeRow(
                        title: '自动选择',
                        subtitle: autoNode.isEmpty
                            ? 'urltest 自动测速，选延迟最低的节点'
                            : '当前：$autoNode',
                        type: 'auto',
                        selected: profile.selectedNode.isEmpty,
                        delay: null,
                        testing: false,
                        onTap: () => onSelectNode(''),
                      ),
                    for (final group in groups.entries)
                      _ServerGroup(
                        server: group.key,
                        nodes: group.value,
                        selectedNode: profile.selectedNode,
                        delayFor: delayFor,
                        isTesting: isTesting,
                        onSelectNode: onSelectNode,
                        onTestNode: onTestNode,
                      ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ServerGroup extends StatefulWidget {
  const _ServerGroup({
    required this.server,
    required this.nodes,
    required this.selectedNode,
    required this.delayFor,
    required this.isTesting,
    required this.onSelectNode,
    required this.onTestNode,
  });

  final String server;
  final List<SubscriptionNode> nodes;
  final String selectedNode;
  final int? Function(String tag) delayFor;
  final bool Function(String tag) isTesting;
  final ValueChanged<String> onSelectNode;
  final ValueChanged<String> onTestNode;

  @override
  State<_ServerGroup> createState() => _ServerGroupState();
}

class _ServerGroupState extends State<_ServerGroup> {
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = widget.nodes.any((node) => node.tag == widget.selectedNode);
  }

  int? get _bestDelay {
    int? best;
    for (final node in widget.nodes) {
      final delay = widget.delayFor(node.tag);
      if (delay == null || delay < 0) continue;
      if (best == null || delay < best) best = delay;
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.nodes.any((node) => node.tag == widget.selectedNode);
    final best = _bestDelay;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        border: Border.all(
          color: selected
              ? scheme.primary.withValues(alpha: 0.45)
              : scheme.outlineVariant.withValues(alpha: 0.6),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 6, 9),
              child: Row(
                children: [
                  Icon(Icons.dns_outlined, size: 17, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.server,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: HorseBoxTheme.mono(context, size: 12),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.nodes.length} 个配置',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        '当前',
                        style: TextStyle(fontSize: 10, color: scheme.primary),
                      ),
                    ),
                  if (best != null)
                    Text(
                      '$best ms',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF4CAF7D),
                      ),
                    ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(Icons.expand_more, size: 20),
                  ),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            Divider(
              height: 1,
              color: scheme.outlineVariant.withValues(alpha: 0.4),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
              child: Column(
                children: [
                  for (final node in widget.nodes)
                    _NodeRow(
                      title: node.tag,
                      subtitle: node.endpoint,
                      type: node.type,
                      selected: widget.selectedNode == node.tag,
                      delay: widget.delayFor(node.tag),
                      testing: widget.isTesting(node.tag),
                      onTap: () => widget.onSelectNode(node.tag),
                      onTest: () => widget.onTestNode(node.tag),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    required this.title,
    required this.subtitle,
    required this.type,
    required this.selected,
    required this.delay,
    required this.testing,
    this.onTap,
    this.onTest,
  });

  final String title;
  final String subtitle;
  final String type;
  final bool selected;
  final int? delay;
  final bool testing;
  final VoidCallback? onTap;
  final VoidCallback? onTest;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final delayColor = delay == null
        ? scheme.onSurfaceVariant
        : delay == -1
        ? scheme.error
        : delay! < 200
        ? const Color(0xFF4CAF7D)
        : delay! < 500
        ? const Color(0xFFD9A441)
        : scheme.error;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
        decoration: BoxDecoration(
          color: selected ? scheme.primary.withValues(alpha: 0.08) : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: onTap == null
                  ? null
                  : Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      size: 17,
                      color: selected
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
            ),
            const SizedBox(width: 2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type == 'auto'
                        ? TextStyle(
                            fontSize: 10.5,
                            color: scheme.onSurfaceVariant,
                          )
                        : HorseBoxTheme.mono(context, size: 10.5),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                type,
                style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 4),
            if (onTest != null) ...[
              SizedBox(
                width: 48,
                child: Text(
                  testing
                      ? ''
                      : delay == null
                      ? ''
                      : delay == -1
                      ? '失败'
                      : '$delay ms',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 10.5, color: delayColor),
                ),
              ),
              SizedBox(
                width: 30,
                height: 30,
                child: testing
                    ? const Padding(
                        padding: EdgeInsets.all(7),
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '测速',
                        onPressed: onTest,
                        icon: const Icon(Icons.speed, size: 17),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({this.initial});

  /// 传了就进入编辑模式，留空是新增。
  final Profile? initial;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  final _url = TextEditingController();
  final _name = TextEditingController();
  final _pin = TextEditingController();
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      _url.text = initial.url;
      _name.text = initial.name;
      _pin.text = initial.certPin;
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _name.dispose();
    _pin.dispose();
    super.dispose();
  }

  void _submit() {
    final url = _url.text.trim();
    if (url.isEmpty) {
      setState(() => _error = '请填写订阅地址');
      return;
    }
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      setState(() => _error = '地址必须以 http:// 或 https:// 开头');
      return;
    }
    final pin = _pin.text.trim();
    if (pin.isNotEmpty && !SubscriptionClient.isValidPin(pin)) {
      setState(() => _error = '证书指纹应为 64 位十六进制（SHA-256）');
      return;
    }
    Navigator.of(context).pop((url, _name.text.trim(), pin));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_editing ? '编辑订阅' : '添加订阅'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              KeyField(
                controller: _url,
                label: '订阅地址',
                hint: 'https://面板地址/sub/令牌?target=singbox',
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              KeyField(
                controller: _name,
                label: '名称（可选）',
                hint: '留空则使用面板域名',
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              KeyField(
                controller: _pin,
                label: '面板证书 SHA-256 指纹（可选）',
                hint: '自签证书时填写，留空则只信任系统证书',
                onSubmitted: (_) => _submit(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(_editing ? '保存' : '添加')),
      ],
    );
  }
}

/// 订阅用量：已用 / 总量 / 到期，全部来自面板；面板不可达时保留上次的值。
class _UsageBar extends StatelessWidget {
  const _UsageBar({
    required this.usage,
    required this.error,
    required this.onRefresh,
  });

  final PanelUsage? usage;
  final String? error;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final data = usage;
    if (data == null) {
      return InkWell(
        onTap: onRefresh,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(
                Icons.insights_outlined,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  error ?? '正在从面板获取用量…',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.refresh, size: 15, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      );
    }

    final quota = data.quotaBytes;
    final unlimited = data.unlimited;
    final ratio = unlimited ? 0.0 : (data.usedBytes / quota).clamp(0.0, 1.0);
    final color = ratio >= 0.9
        ? scheme.error
        : ratio >= 0.75
        ? const Color(0xFFD9A31B)
        : scheme.primary;
    final head = unlimited
        ? '已用 ${formatBytes(data.usedBytes)}'
        : '已用 ${formatBytes(data.usedBytes)} / 共 ${formatBytes(quota)}';
    final tail = unlimited
        ? '不限'
        : (data.usedBytes >= quota
              ? '已用完'
              : '剩 ${formatBytes(quota - data.usedBytes)}');
    final meta = error != null
        ? error!
        : '${_expireText(data)} · ${_agoText(data.fetchedAt)}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: unlimited ? 0 : ratio,
              minHeight: 4,
              backgroundColor: scheme.onSurface.withValues(alpha: 0.10),
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  head,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tail,
                style: TextStyle(
                  fontSize: 10.5,
                  color: !unlimited && data.usedBytes >= quota
                      ? scheme.error
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: error != null
                        ? scheme.error
                        : scheme.onSurfaceVariant.withValues(alpha: 0.85),
                  ),
                ),
              ),
              InkWell(
                onTap: onRefresh,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    Icons.refresh,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _expireText(PanelUsage data) {
    final expire = data.expireAt;
    if (expire == null) return '不限期';
    final days = data.daysLeft ?? 0;
    if (days <= 0) return '已到期';
    return '剩 $days 天到期';
  }

  String _agoText(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '刚刚更新';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前更新';
    if (diff.inHours < 24) return '${diff.inHours} 小时前更新';
    return '${diff.inDays} 天前更新';
  }
}
