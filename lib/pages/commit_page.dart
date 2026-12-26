import 'package:flutter/material.dart';

import '../services/format.dart';
import '../services/git_ops.dart';
import '../services/globals.dart';
import '../widgets/file_diff_card.dart';

/// Экран коммита: сообщение, автор, статистика и что изменилось по файлам.
class CommitPage extends StatefulWidget {
  const CommitPage({super.key, required this.dir, required this.commitId});

  final String dir;
  final String commitId;

  @override
  State<CommitPage> createState() => _CommitPageState();
}

class _CommitPageState extends State<CommitPage> {
  CommitDetails? _details;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ops = GitOps(
        authorName: settingsStore.authorName,
        authorEmail: settingsStore.authorEmail,
      );
      final details = await ops.commitDetails(widget.dir, widget.commitId);
      if (!mounted) return;
      setState(() {
        _details = details;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is GitOpsException ? e.message : e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = _details;
    final shortId = widget.commitId.length > 7
        ? widget.commitId.substring(0, 7)
        : widget.commitId;
    return Scaffold(
      appBar: AppBar(title: Text('Коммит $shortId')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 48,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Повторить'),
                    ),
                  ],
                ),
              ),
            )
          : _buildDetails(context, details!),
    );
  }

  Widget _buildDetails(BuildContext context, CommitDetails d) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  d.message.trim(),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.person_outline, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        d.authorEmail.isEmpty
                            ? d.authorName
                            : '${d.authorName} <${d.authorEmail}>',
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Icon(Icons.schedule, size: 16),
                    const SizedBox(width: 6),
                    Text(fmtDate(d.date), style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _statChip(
                      context,
                      '${d.files.length} ${_filesWord(d.files.length)}',
                      theme.colorScheme.secondaryContainer,
                      theme.colorScheme.onSecondaryContainer,
                    ),
                    _statChip(
                      context,
                      '+${d.additions}',
                      theme.colorScheme.primaryContainer,
                      theme.colorScheme.onPrimaryContainer,
                    ),
                    _statChip(
                      context,
                      '−${d.deletions}',
                      theme.colorScheme.errorContainer,
                      theme.colorScheme.onErrorContainer,
                    ),
                    if (d.isMerge)
                      _statChip(
                        context,
                        'merge (первый родитель)',
                        theme.colorScheme.surfaceContainerHighest,
                        theme.colorScheme.onSurfaceVariant,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (d.files.isEmpty)
          const Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Изменений нет (пустой коммит)'),
            ),
          ),
        for (final f in d.files) FileDiffCard(file: f),
        if (d.filesTruncated)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Показаны первые ${d.files.length} файлов — в коммите их больше.',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  static String _filesWord(int n) {
    final mod10 = n % 10;
    final mod100 = n % 100;
    if (mod10 == 1 && mod100 != 11) return 'файл';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return 'файла';
    }
    return 'файлов';
  }

  Widget _statChip(BuildContext context, String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}
