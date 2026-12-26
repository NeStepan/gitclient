import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../services/git_ops.dart';

/// Карточка изменённого файла: статус, статистика и тело — патч или превью
/// картинки. Используется на экране коммита и в предпросмотре изменений.
class FileDiffCard extends StatelessWidget {
  const FileDiffCard({
    super.key,
    required this.file,
    this.initiallyExpanded = false,
  });

  final CommitFile file;
  final bool initiallyExpanded;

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
        initiallyExpanded: initiallyExpanded,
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
    if (file.isImage) return _buildImage(context);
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

  Widget _buildImage(BuildContext context) {
    final theme = Theme.of(context);
    final before = file.imageBefore;
    final after = file.imageAfter;
    if (file.imageTooLarge) {
      return _note(context, 'Картинка больше 3 МБ — превью не показано');
    }
    if (before == null && after == null) {
      return _note(context, 'Нет данных картинки для превью');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (before != null) _imageBlock(context, 'До', before),
        if (before != null && after != null) const SizedBox(height: 10),
        if (after != null) _imageBlock(context, 'После', after),
        const SizedBox(height: 6),
        Text(
          'Картинка — текстовый патч не строится',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _imageBlock(BuildContext context, String label, Uint8List bytes) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          constraints: const BoxConstraints(maxHeight: 260),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Center(
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (context, error, stack) => Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Не удалось показать изображение',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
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
