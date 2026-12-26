import 'package:flutter/material.dart';

import '../services/repo_icons.dart';
import '../services/store.dart';

/// Кружок с иконкой репозитория (кастомной или стандартной) и его цветом.
class RepoAvatar extends StatelessWidget {
  const RepoAvatar({super.key, required this.repo, this.radius = 20});

  final RepoRecord repo;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final custom = repoColor(repo.color);
    final bg = custom ?? theme.colorScheme.primaryContainer;
    final fg = custom == null
        ? theme.colorScheme.onPrimaryContainer
        : repoForeground(custom);
    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Icon(repoIconData(repo.icon), color: fg, size: radius * 1.1),
    );
  }
}
