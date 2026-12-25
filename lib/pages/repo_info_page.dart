import 'package:flutter/material.dart';

import '../services/format.dart';
import '../services/github_api.dart';
import '../services/globals.dart';
import 'clone_page.dart';

/// Подробности репозитория GitHub + README + открытые issues, с кнопкой
/// клонирования в папку устройства.
class RepoInfoPage extends StatefulWidget {
  const RepoInfoPage({super.key, required this.repo});

  final GithubRepo repo;

  @override
  State<RepoInfoPage> createState() => _RepoInfoPageState();
}

class _RepoInfoPageState extends State<RepoInfoPage> {
  String? _readme;
  bool _readmeLoaded = false;
  bool _readmeFailed = false;
  List<GithubIssue> _issues = const [];
  bool _issuesLoaded = false;

  @override
  void initState() {
    super.initState();
    _loadReadme();
    _loadIssues();
  }

  Future<void> _loadReadme() async {
    try {
      final api = GithubApi(token: settingsStore.githubToken);
      final text = await api.getReadme(widget.repo.fullName);
      if (!mounted) return;
      setState(() {
        _readme = text;
        _readmeLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _readmeLoaded = true;
        _readmeFailed = true;
      });
    }
  }

  Future<void> _loadIssues() async {
    try {
      final api = GithubApi(token: settingsStore.githubToken);
      final list = await api.getIssues(widget.repo.fullName);
      if (!mounted) return;
      setState(() {
        _issues = list;
        _issuesLoaded = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _issuesLoaded = true);
    }
  }

  void _openClone() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ClonePage(
          initialUrl: widget.repo.cloneUrl,
          initialName: widget.repo.name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final repo = widget.repo;
    return Scaffold(
      appBar: AppBar(title: Text(repo.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            repo.fullName,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
            ),
          ),
          if (repo.description != null && repo.description!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(repo.description!, style: theme.textTheme.bodyLarge),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Chip(
                avatar: Icon(
                  repo.isPrivate ? Icons.lock_outline : Icons.public,
                  size: 16,
                ),
                label: Text(repo.isPrivate ? 'приватный' : 'публичный'),
              ),
              if (repo.language != null) Chip(label: Text(repo.language!)),
              Chip(
                avatar: const Icon(Icons.star_border, size: 16),
                label: Text('${repo.stars}'),
              ),
              Chip(
                avatar: const Icon(Icons.call_split, size: 16),
                label: Text('${repo.forks} форков'),
              ),
              if (repo.updatedAt != null)
                Chip(
                  avatar: const Icon(Icons.schedule, size: 16),
                  label: Text('обновлён ${fmtDate(repo.updatedAt!)}'),
                ),
              Chip(
                avatar: const Icon(Icons.alt_route, size: 16),
                label: Text(repo.defaultBranch),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _openClone,
            icon: const Icon(Icons.download),
            label: const Text('Клонировать в папку на устройстве'),
          ),
          const SizedBox(height: 8),
          SelectableText(
            repo.cloneUrl,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          Text('README', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (!_readmeLoaded)
            const LinearProgressIndicator()
          else if (_readme == null)
            Text(
              _readmeFailed
                  ? 'Не удалось загрузить README'
                  : 'README не найден',
              style: theme.textTheme.bodyMedium,
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SelectableText(
                _readme!,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            ),
          if (_issuesLoaded && _issues.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'Открытые issues / PR (${_issues.length})',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            for (final issue in _issues)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  issue.isPullRequest
                      ? Icons.merge_type
                      : Icons.chat_bubble_outline,
                  size: 20,
                ),
                title: Text(
                  '#${issue.number} ${issue.title}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${issue.author}'
                  '${issue.createdAt != null ? ' • ${fmtDate(issue.createdAt!)}' : ''}'
                  '${issue.comments > 0 ? ' • 💬 ${issue.comments}' : ''}',
                ),
              ),
          ],
        ],
      ),
    );
  }
}
