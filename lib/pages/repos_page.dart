import 'dart:io';

import 'package:flutter/material.dart';

import '../services/globals.dart';
import '../services/store.dart';
import '../widgets/repo_avatar.dart';
import 'clone_page.dart';
import 'repo_detail_page.dart';
import 'repo_style_sheet.dart';

/// Главная вкладка — список склонированных на устройство репозиториев.
class ReposPage extends StatelessWidget {
  const ReposPage({super.key});

  void _openClone(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const ClonePage()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: reposStore,
      builder: (context, _) {
        final repos = reposStore.repos;
        return Scaffold(
          appBar: AppBar(title: const Text('BeaverGit')),
          body: repos.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.folder_copy_outlined,
                          size: 72,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Пока нет репозиториев',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Склонируйте репозиторий из GitHub или по ссылке — '
                          'он сохранится в выбранную папку на устройстве.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          onPressed: () => _openClone(context),
                          icon: const Icon(Icons.add),
                          label: const Text('Клонировать репозиторий'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
                  itemCount: repos.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final repo = repos[index];
                    return Card(
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                        leading: RepoAvatar(repo: repo),
                        title: Text(
                          repo.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        subtitle: Text(
                          '${repo.path}\n${repo.url}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        isThreeLine: true,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => RepoDetailPage(record: repo),
                          ),
                        ),
                        trailing: PopupMenuButton<String>(
                          tooltip: 'Действия',
                          onSelected: (value) =>
                              _onAction(context, repo, value),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'style',
                              child: Text('Иконка и цвет'),
                            ),
                            PopupMenuItem(
                              value: 'remove',
                              child: Text('Убрать из списка'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Удалить папку с диска'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          floatingActionButton: repos.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _openClone(context),
                  icon: const Icon(Icons.add),
                  label: const Text('Клонировать'),
                ),
        );
      },
    );
  }

  Future<void> _onAction(
    BuildContext context,
    RepoRecord repo,
    String action,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (action == 'style') {
      final updated = await showRepoStyleSheet(context, repo);
      if (updated != null) await reposStore.update(updated);
      return;
    }
    if (action == 'remove') {
      await reposStore.remove(repo.path);
      messenger.showSnackBar(
        SnackBar(content: Text('«${repo.name}» убран из списка')),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить папку?'),
        content: Text(
          'Папка ${repo.path} будет удалена с устройства вместе с файлами репозитория.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final dir = Directory(repo.path);
      if (repo.path.length < 5 || repo.path == '/') {
        throw const FileSystemException('Некорректный путь');
      }
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      await reposStore.remove(repo.path);
      messenger.showSnackBar(
        SnackBar(content: Text('Папка «${repo.name}» удалена')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Не удалось удалить: $e')));
    }
  }
}
