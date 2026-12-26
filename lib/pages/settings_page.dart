import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/globals.dart';
import '../services/storage.dart';

/// Настройки: GitHub-аккаунт, автор коммитов, доступ к файлам, о программе.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _emailCtrl;
  bool? _storageGranted;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: settingsStore.authorName);
    _emailCtrl = TextEditingController(text: settingsStore.authorEmail);
    _checkStorage();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkStorage() async {
    final ok = await hasStoragePermission();
    if (!mounted) return;
    setState(() => _storageGranted = ok);
  }

  Future<void> _requestStorage() async {
    final ok = await ensureStoragePermission();
    if (!mounted) return;
    setState(() => _storageGranted = ok);
    if (!ok) {
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Нужен доступ к файлам'),
          content: const Text(
            'Разрешите приложению «Доступ ко всем файлам» в настройках Android — '
            'иначе нельзя клонировать репозитории в выбранную папку.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Открыть настройки'),
            ),
          ],
        ),
      );
      if (open == true) {
        await openAppSettings();
      }
    }
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из GitHub?'),
        content: const Text('Токен будет удалён с устройства.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await settingsStore.clearGithub();
    }
  }

  Widget _sectionTitle(BuildContext context, String title) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        title.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.primary,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListenableBuilder(
        listenable: settingsStore,
        builder: (context, _) {
          final folder = settingsStore.lastFolder.trim().isEmpty
              ? defaultBaseDir()
              : settingsStore.lastFolder.trim();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _sectionTitle(context, 'GitHub'),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: const Icon(Icons.code),
                  title: Text(
                    settingsStore.hasGithub
                        ? '@${settingsStore.githubLogin}'
                        : 'Не подключён',
                  ),
                  subtitle: Text(
                    settingsStore.hasGithub
                        ? 'Токен сохранён на устройстве'
                        : 'Подключите токен на вкладке «GitHub»',
                  ),
                  trailing: settingsStore.hasGithub
                      ? TextButton(
                          onPressed: _logout,
                          child: const Text('Выйти'),
                        )
                      : null,
                ),
              ),
              _sectionTitle(context, 'Автор коммитов'),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Имя (git user.name)',
                  prefixIcon: Icon(Icons.person_outline),
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => settingsStore.setAuthorName(value),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email (git user.email)',
                  prefixIcon: Icon(Icons.alternate_email),
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => settingsStore.setAuthorEmail(value),
              ),
              _sectionTitle(context, 'Хранилище'),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: const Text('Папка по умолчанию'),
                      subtitle: Text(folder),
                    ),
                    ListTile(
                      leading: Icon(
                        _storageGranted == true
                            ? Icons.verified_user_outlined
                            : Icons.warning_amber_outlined,
                        color: _storageGranted == true
                            ? theme.colorScheme.primary
                            : theme.colorScheme.error,
                      ),
                      title: Text(
                        _storageGranted == true
                            ? 'Доступ к файлам разрешён'
                            : 'Доступ к файлам не разрешён',
                      ),
                      subtitle: const Text(
                        'Нужен для клонирования в выбранную папку',
                      ),
                      trailing: _storageGranted == true
                          ? IconButton(
                              tooltip: 'Проверить снова',
                              icon: const Icon(Icons.refresh),
                              onPressed: _checkStorage,
                            )
                          : TextButton(
                              onPressed: _requestStorage,
                              child: const Text('Разрешить'),
                            ),
                    ),
                  ],
                ),
              ),
              _sectionTitle(context, 'О приложении'),
              const Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('BeaverGit 1.0.0'),
                  subtitle: Text(
                    'Git-клиент на Flutter с чистым Dart-движком dargit: '
                    'клонирование в папку устройства, коммиты, pull/push, ветки '
                    'и интеграция с GitHub API.',
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
