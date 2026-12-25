import 'package:flutter/material.dart';

import '../services/git_ops.dart';
import '../services/globals.dart';
import '../services/storage.dart';
import '../services/store.dart';
import 'folder_picker_page.dart';
import 'repo_detail_page.dart';

/// Экран клонирования: URL, папка назначения на устройстве, имя подпапки.
class ClonePage extends StatefulWidget {
  const ClonePage({super.key, this.initialUrl, this.initialName});

  final String? initialUrl;
  final String? initialName;

  @override
  State<ClonePage> createState() => _ClonePageState();
}

class _ClonePageState extends State<ClonePage> {
  late final TextEditingController _urlCtrl;
  late final TextEditingController _nameCtrl;
  late String _baseDir;

  bool _autoName = true;
  bool _busy = false;
  String? _error;
  String _stage = '';

  @override
  void initState() {
    super.initState();
    final initialUrl = widget.initialUrl ?? '';
    _urlCtrl = TextEditingController(text: initialUrl);
    _autoName = (widget.initialName == null || widget.initialName!.isEmpty);
    _nameCtrl = TextEditingController(
      text: _autoName
          ? (initialUrl.isEmpty ? '' : GitOps.repoNameFromUrl(initialUrl))
          : widget.initialName!,
    );
    _baseDir = settingsStore.lastFolder.trim().isEmpty
        ? defaultBaseDir()
        : settingsStore.lastFolder.trim();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  bool get _isGithubUrl {
    final host = (Uri.tryParse(GitOps.normalizeUrl(_urlCtrl.text))?.host ?? '')
        .toLowerCase();
    return host == 'github.com' || host == 'www.github.com';
  }

  Future<void> _pickFolder() async {
    final ok = await ensureStoragePermission();
    if (!mounted) return;
    if (!ok) {
      setState(
        () => _error = 'Нет доступа к файлам устройства. Разрешите «Доступ ко всем файлам» в настройках Android.',
      );
      return;
    }
    final selected = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => FolderPickerPage(initialPath: _baseDir),
      ),
    );
    if (selected == null || selected.isEmpty) return;
    setState(() {
      _baseDir = selected;
      _error = null;
    });
    await settingsStore.setLastFolder(selected);
  }

  Future<void> _clone() async {
    FocusScope.of(context).unfocus();
    final url = GitOps.normalizeUrl(_urlCtrl.text);
    final name = _nameCtrl.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Укажите URL репозитория');
      return;
    }
    if (name.isEmpty || name.contains('/') || name == '.' || name == '..') {
      setState(() => _error = 'Укажите корректное имя папки');
      return;
    }
    final ok = await ensureStoragePermission();
    if (!mounted) return;
    if (!ok) {
      setState(
        () => _error = 'Нет доступа к файлам устройства. Разрешите «Доступ ко всем файлам» в настройках Android.',
      );
      return;
    }
    final dest = joinFsPath(_baseDir, name);
    setState(() {
      _busy = true;
      _error = null;
      _stage = 'Клонирование $url…';
    });
    try {
      await GitOps(
        authorName: settingsStore.authorName,
        authorEmail: settingsStore.authorEmail,
      ).clone(url, dest, token: await settingsStore.freshGithubToken());
      final record = RepoRecord(
        path: dest,
        url: url,
        name: name,
        addedAt: DateTime.now(),
      );
      await reposStore.add(record);
      await settingsStore.setLastFolder(_baseDir);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => RepoDetailPage(record: record)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is GitOpsException ? e.message : e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Клонировать репозиторий')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _urlCtrl,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'URL репозитория',
              hintText: 'https://github.com/owner/repo.git',
              helperText: 'Можно кратко: owner/repo',
              prefixIcon: Icon(Icons.link),
              border: OutlineInputBorder(),
            ),
            onChanged: (value) {
              if (_autoName) {
                _nameCtrl.text = value.trim().isEmpty
                    ? ''
                    : GitOps.repoNameFromUrl(value);
              }
              setState(() {});
            },
          ),
          const SizedBox(height: 16),
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Куда клонировать'),
              subtitle: Text(_baseDir),
              trailing: TextButton(
                onPressed: _busy ? null : _pickFolder,
                child: const Text('Выбрать'),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _nameCtrl,
            enabled: !_busy,
            decoration: InputDecoration(
              labelText: 'Имя папки',
              prefixIcon: const Icon(Icons.drive_file_rename_outline),
              border: const OutlineInputBorder(),
              suffixIcon: _autoName
                  ? null
                  : IconButton(
                      tooltip: 'Вернуть имя из URL',
                      icon: const Icon(Icons.refresh),
                      onPressed: () {
                        _autoName = true;
                        setState(() {
                          _nameCtrl.text = GitOps.repoNameFromUrl(
                            _urlCtrl.text,
                          );
                        });
                      },
                    ),
            ),
            onChanged: (_) {
              _autoName = false;
              setState(() {});
            },
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _nameCtrl,
            builder: (context, value, _) {
              final name = value.text.trim();
              final full = name.isEmpty ? '…' : joinFsPath(_baseDir, name);
              return Text(
                'Полный путь: $full',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          if (settingsStore.githubToken.isNotEmpty)
            Row(
              children: [
                Icon(Icons.key, size: 16, color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _isGithubUrl
                        ? 'GitHub-токен подключён — приватные репозитории доступны'
                        : 'Токен GitHub не отправляется на другие хосты',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          if (_busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(_stage, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
            Text(
              'Идёт загрузка объектов репозитория, это может занять время.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Card(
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
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _busy ? null : _clone,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            label: Text(_busy ? 'Клонирование…' : 'Клонировать'),
          ),
        ],
      ),
    );
  }
}
