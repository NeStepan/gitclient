import 'package:flutter/material.dart';

import '../services/format.dart';
import '../services/git_ops.dart';
import '../services/globals.dart';
import '../services/store.dart';
import '../widgets/repo_avatar.dart';
import 'change_page.dart';
import 'commit_page.dart';

/// Экран локального репозитория: ветка, изменения, история, pull/push/коммит.
class RepoDetailPage extends StatefulWidget {
  const RepoDetailPage({super.key, required this.record});

  final RepoRecord record;

  @override
  State<RepoDetailPage> createState() => _RepoDetailPageState();
}

class _RepoDetailPageState extends State<RepoDetailPage> {
  String _branch = '';
  List<StatusItem> _status = const [];
  List<LogItem> _log = const [];
  bool _loading = true;
  bool _busy = false;
  String _busyLabel = '';
  String? _error;

  String get _path => widget.record.path;

  GitOps _ops() => GitOps(
    authorName: settingsStore.authorName,
    authorEmail: settingsStore.authorEmail,
  );

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final data = await _readRepo();
      if (!mounted) return;
      setState(() {
        _branch = data.$1;
        _status = data.$2;
        _log = data.$3;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is GitOpsException ? e.message : e.toString();
      });
    }
  }

  Future<(String, List<StatusItem>, List<LogItem>)> _readRepo() async {
    final ops = _ops();
    final branch = await ops.currentBranch(_path);
    final status = await ops.status(_path);
    final log = await ops.log(_path, limit: 30);
    return (branch, status, log);
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runBusy(String label, Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await action();
    } catch (e) {
      _toast(e is GitOpsException ? e.message : 'Ошибка: $e');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    await _reload();
  }

  Future<void> _pull() async {
    await _runBusy('Получение изменений из origin…', () async {
      final result = await _ops().pull(
        _path,
        token: await settingsStore.freshGithubToken(),
      );
      if (!mounted) return;
      if (result.hasConflicts) {
        await _showConflicts(result.conflicts);
      } else if (result.upToDate) {
        _toast(
          result.ahead > 0
              ? 'Новых изменений нет; впереди ${result.ahead} своих коммитов'
              : 'Уже актуально (${result.branch})',
        );
      } else {
        _toast('Получено коммитов: ${result.pulledCommits}');
      }
    });
  }

  Future<void> _showConflicts(List<String> files) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Конфликты при rebase'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Локальные коммиты расходятся с origin и конфликтуют. Rebase отменён, ветка не изменена. Конфликтующие файлы:',
            ),
            const SizedBox(height: 8),
            for (final f in files) Text('• $f'),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  Future<void> _commit() async {
    final controller = TextEditingController();
    final message = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Коммит'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Сообщение коммита'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Закоммитить'),
          ),
        ],
      ),
    );
    if (message == null || message.trim().isEmpty) return;
    await _runBusy('Создание коммита…', () async {
      final id = await _ops().commitAll(_path, message);
      if (id == null) {
        _toast('Нечего коммитить: нет изменений');
      } else {
        final short = id.length > 7 ? id.substring(0, 7) : id;
        _toast('Создан коммит $short');
      }
    });
  }

  Future<void> _push() async {
    await _runBusy('Отправка в origin…', () async {
      await _ops().push(_path, token: await settingsStore.freshGithubToken());
      _toast('Ветка $_branch отправлена в origin');
    });
  }

  Future<void> _showBranches() async {
    List<String> branches;
    try {
      branches = await _ops().branches(_path);
    } catch (e) {
      _toast(e is GitOpsException ? e.message : 'Ошибка: $e');
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.alt_route),
              title: const Text('Ветки'),
              subtitle: Text('Текущая: $_branch'),
            ),
            const Divider(height: 1),
            for (final b in branches)
              ListTile(
                leading: Icon(
                  b == _branch
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(b),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  if (b == _branch) return;
                  _runBusy('Переключение на ветку $b…', () async {
                    await _ops().switchBranch(_path, b);
                    _toast('Текущая ветка: $b');
                  });
                },
              ),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Новая ветка…'),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _createBranch();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createBranch() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая ветка'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'например, feature/login',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _runBusy('Создание ветки $name…', () async {
      await _ops().createBranch(_path, name);
      _toast('Создана ветка $name');
    });
  }

  Color _statusColor(BuildContext context, StatusItem item) {
    final scheme = Theme.of(context).colorScheme;
    if (item.isUntracked) return scheme.tertiary;
    if (item.label == 'удалён') return scheme.error;
    if (item.label == 'конфликт') return scheme.error;
    return scheme.primary;
  }

  Widget _sectionTitle(BuildContext context, String title, {String? trailing}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (trailing != null)
            Text(trailing, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final record = widget.record;
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            RepoAvatar(repo: record, radius: 14),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                record.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Pull — получить изменения',
            icon: const Icon(Icons.cloud_download_outlined),
            onPressed: _busy ? null : _pull,
          ),
          IconButton(
            tooltip: 'Ветки',
            icon: const Icon(Icons.alt_route),
            onPressed: _busy ? null : _showBranches,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          children: [
            if (_busy)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const LinearProgressIndicator(),
                      const SizedBox(height: 8),
                      Text(_busyLabel),
                    ],
                  ),
                ),
              ),
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.folder_outlined,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            record.path,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      record.url,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ActionChip(
                          avatar: const Icon(Icons.alt_route, size: 18),
                          label: Text(_branch.isEmpty ? '…' : _branch),
                          onPressed: _busy ? null : _showBranches,
                        ),
                        Chip(
                          avatar: Icon(
                            _status.isEmpty
                                ? Icons.check_circle_outline
                                : Icons.edit_outlined,
                            size: 18,
                          ),
                          label: Text(
                            _status.isEmpty
                                ? 'чисто'
                                : 'изменений: ${_status.length}',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Card(
                  margin: EdgeInsets.zero,
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline,
                          color: theme.colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: theme.colorScheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _sectionTitle(
                context,
                'Изменения',
                trailing: '${_status.length}',
              ),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: _status.isEmpty
                    ? const ListTile(
                        leading: Icon(Icons.check),
                        title: Text('Рабочая копия чистая'),
                      )
                    : Column(
                        children: [
                          for (final item in _status)
                            ListTile(
                              dense: true,
                              leading: SizedBox(
                                width: 28,
                                child: Text(
                                  item.code,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.bold,
                                    color: _statusColor(context, item),
                                  ),
                                ),
                              ),
                              title: Text(
                                item.path,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${item.label} • нажмите для просмотра',
                                style: theme.textTheme.bodySmall,
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                size: 18,
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      ChangePage(dir: _path, path: item.path),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              _sectionTitle(context, 'История', trailing: '${_log.length}'),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: _log.isEmpty
                    ? const ListTile(title: Text('Коммитов пока нет'))
                    : Column(
                        children: [
                          for (final c in _log)
                            ListTile(
                              title: Text(
                                c.subject,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${c.author} • ${fmtDate(c.date)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: Text(
                                c.shortId,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                ),
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      CommitPage(dir: _path, commitId: c.id),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _commit,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Коммит'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _push,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: const Text('Push'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
