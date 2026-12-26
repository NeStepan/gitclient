import 'package:flutter/material.dart';

import '../services/repo_icons.dart';
import '../services/store.dart';

/// Выбор иконки и цвета репозитория. Возвращает обновлённую запись или null.
Future<RepoRecord?> showRepoStyleSheet(BuildContext context, RepoRecord repo) {
  return showModalBottomSheet<RepoRecord>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _RepoStyleSheet(repo: repo),
  );
}

class _RepoStyleSheet extends StatefulWidget {
  const _RepoStyleSheet({required this.repo});

  final RepoRecord repo;

  @override
  State<_RepoStyleSheet> createState() => _RepoStyleSheetState();
}

class _RepoStyleSheetState extends State<_RepoStyleSheet> {
  late String _icon = widget.repo.icon;
  late int _color = widget.repo.color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = repoColor(_color) ?? theme.colorScheme.primaryContainer;
    final fg = _color == 0
        ? theme.colorScheme.onPrimaryContainer
        : repoForeground(bg);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: bg,
                  child: Icon(repoIconData(_icon), color: fg, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.repo.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text('Иконка и цвет', style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _icon = '';
                    _color = 0;
                  }),
                  child: const Text('Сбросить'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text('Иконка', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SizedBox(
              height: 116,
              child: GridView.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 6,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: kRepoIcons.length,
                itemBuilder: (context, i) {
                  final option = kRepoIcons[i];
                  final selected = option.key == _icon;
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => setState(() => _icon = option.key),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? theme.colorScheme.primary
                              : Colors.transparent,
                          width: 2,
                        ),
                        color: selected
                            ? theme.colorScheme.primary.withValues(alpha: 0.12)
                            : null,
                      ),
                      child: Icon(
                        option.icon,
                        color: selected
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Text('Цвет', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final argb in kRepoColors)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = argb),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: argb == 0
                            ? theme.colorScheme.surfaceContainerHighest
                            : Color(argb),
                        border: Border.all(
                          color: argb == _color
                              ? theme.colorScheme.onSurface
                              : theme.colorScheme.outlineVariant,
                          width: argb == _color ? 3 : 1,
                        ),
                      ),
                      child: argb == 0
                          ? Icon(
                              Icons.format_color_reset_outlined,
                              size: 18,
                              color: theme.colorScheme.onSurfaceVariant,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context)
                      .pop(widget.repo.copyWith(icon: _icon, color: _color)),
              child: const Text('Готово'),
            ),
          ],
        ),
      ),
    );
  }
}
