import 'package:flutter/material.dart';

import '../services/format.dart';
import '../services/git_ops.dart';
import '../services/globals.dart';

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
        for (final f in d.files) _FileChangesCard(file: f),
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

class _FileChangesCard extends StatelessWidget {
  const _FileChangesCard({required this.file});

  final CommitFile file;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = switch (file.status) {
      'A' => Colors.green.shade600,
      'D' => Colors.red.shade600,
      _ => Colors.orange.shade700,
    };
    final stats = <String>[
      file.statusLabel,
      if (file.additions != null) '+${file.additions}',
      if (file.deletions != null) '−${file.deletions}',
    ].join('  ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: CircleAvatar(
          radius: 12,
          backgroundColor: color,
          child: Text(
            file.status,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        title: Text(
          file.path,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
        ),
        subtitle: Text(stats, style: theme.textTheme.bodySmall),
        childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [_buildBody(context)],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context);
    if (file.binary) {
      return _note(context, 'Бинарный файл — текстовый патч не показан');
    }
    if (file.tooLarge) {
      return _note(context, 'Файл слишком большой — патч не показан');
    }
    final patch = file.patch;
    if (patch == null || patch.trim().isEmpty) {
      return _note(context, 'Нет текстовых изменений');
    }
    final lines = patch.trimRight().split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [for (final line in lines) _patchLine(theme, line)],
            ),
          ),
        ),
        if (file.patchTruncated)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Патч обрезан: показаны первые ${lines.length} строк.',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _patchLine(ThemeData theme, String line) {
    Color? bg;
    Color? fg;
    if (line.startsWith('@@')) {
      fg = theme.colorScheme.primary;
    } else if (line.startsWith('+')) {
      bg = Colors.green.withValues(alpha: 0.18);
      fg = theme.brightness == Brightness.dark
          ? Colors.green.shade200
          : Colors.green.shade900;
    } else if (line.startsWith('-')) {
      bg = Colors.red.withValues(alpha: 0.18);
      fg = theme.brightness == Brightness.dark
          ? Colors.red.shade200
          : Colors.red.shade900;
    }
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Text(
        line.isEmpty ? ' ' : line,
        softWrap: false,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          height: 1.35,
          color: fg,
        ),
      ),
    );
  }

  Widget _note(BuildContext context, String text) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
