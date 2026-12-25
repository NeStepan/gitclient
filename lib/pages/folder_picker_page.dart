import 'dart:io';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/storage.dart';

/// Встроенный файловый менеджер папок устройства: ходит по реальным путям
/// (через dart:io), поэтому выбранную папку можно сразу использовать для
/// клонирования.
class FolderPickerPage extends StatefulWidget {
  const FolderPickerPage({
    super.key,
    required this.initialPath,
    this.title = 'Выбрать папку',
  });

  final String initialPath;
  final String title;

  @override
  State<FolderPickerPage> createState() => _FolderPickerPageState();
}

class _FolderPickerPageState extends State<FolderPickerPage> {
  late String _current;
  List<Directory> _dirs = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final start = widget.initialPath.trim().isEmpty
        ? defaultBaseDir()
        : widget.initialPath.trim();
    _current = start;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dir = Directory(_current);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      final entries = await dir.list(followLinks: false).toList();
      final dirs = <Directory>[];
      for (final e in entries) {
        if (e is Directory) dirs.add(e);
      }
      dirs.sort(
        (a, b) =>
            baseFsName(a.path)
                .toLowerCase()
                .compareTo(baseFsName(b.path).toLowerCase()),
      );
      if (!mounted) return;
      setState(() {
        _dirs = dirs;
        _loading = false;
      });
    } on FileSystemException catch (e) {
      if (!mounted) return;
      setState(() {
        _dirs = const [];
        _loading = false;
        _error =
            'Нет доступа к папке ${e.path ?? _current}'
            '${e.osError != null ? ': ${e.osError!.message}' : ''}';
      });
    }
  }

  Future<void> _goUp() async {
    if (_current == '/') return;
    setState(() => _current = parentFsPath(_current));
    await _load();
  }

  Future<void> _open(Directory dir) async {
    setState(() => _current = dir.path);
    await _load();
  }

  Future<void> _requestAccess() async {
    final ok = await ensureStoragePermission();
    if (!mounted) return;
    if (!ok) {
      final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Нужен доступ к файлам'),
          content: const Text(
            'Чтобы клонировать репозитории в папку на устройстве, разрешите '
            'приложению доступ ко всем файлам в настройках Android.',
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
      return;
    }
    await _load();
  }

  Future<void> _createFolder() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая папка'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Имя папки'),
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
    if (name.contains('/')) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Имя папки не должно содержать «/»')),
      );
      return;
    }
    try {
      final dir = Directory(joinFsPath(_current, name));
      if (await dir.exists()) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Папка «$name» уже существует')));
        return;
      }
      await dir.create(recursive: true);
      if (!mounted) return;
      setState(() => _current = dir.path);
      await _load();
    } on FileSystemException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось создать папку: ${e.message}')),
      );
    }
  }

  List<String> get _roots {
    final roots = <String>['/storage/emulated/0'];
    if (!Platform.isAndroid) {
      roots
        ..clear()
        ..add(defaultBaseDir());
      return roots;
    }
    try {
      final storage = Directory('/storage');
      if (storage.existsSync()) {
        for (final e in storage.listSync(followLinks: false)) {
          if (e is Directory) {
            final name = baseFsName(e.path);
            if (name != 'emulated' && name != 'self' && name != 'sdcard') {
              roots.add(e.path);
            }
          }
        }
      }
    } catch (_) {}
    return roots;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: 'Новая папка',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: _createFolder,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            color: theme.colorScheme.surfaceContainerHighest,
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Наверх',
                  icon: const Icon(Icons.arrow_upward),
                  onPressed: _current == '/' ? null : _goUp,
                ),
                Expanded(
                  child: Text(
                    _current,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Обновить',
                  icon: const Icon(Icons.refresh),
                  onPressed: _load,
                ),
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              children: [
                for (final root in _roots) ...[
                  ActionChip(
                    avatar: const Icon(Icons.sd_storage_outlined, size: 18),
                    label: Text(
                      Platform.isAndroid && root == '/storage/emulated/0'
                          ? 'Память устройства'
                          : root,
                    ),
                    onPressed: () async {
                      setState(() => _current = root);
                      await _load();
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Card(
                color: theme.colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _error!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton.tonal(
                        onPressed: _requestAccess,
                        child: const Text('Разрешить доступ к файлам'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _dirs.isEmpty
                ? Center(
                    child: Text(
                      'Внутри нет папок',
                      style: theme.textTheme.bodyMedium,
                    ),
                  )
                : ListView.builder(
                    itemCount: _dirs.length,
                    itemBuilder: (context, index) {
                      final dir = _dirs[index];
                      return ListTile(
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(baseFsName(dir.path)),
                        onTap: () => _open(dir),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(context).pop(_current),
        icon: const Icon(Icons.check),
        label: const Text('Выбрать папку'),
      ),
    );
  }
}
