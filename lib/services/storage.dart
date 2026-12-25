import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Запрос доступа к файлам устройства: на Android 11+ это
/// MANAGE_EXTERNAL_STORAGE («Доступ ко всем файлам»), на Android 10- —
/// обычные разрешения на чтение/запись общей памяти.
Future<bool> ensureStoragePermission() async {
  if (!Platform.isAndroid) return true;
  final manage = Permission.manageExternalStorage;
  if (await manage.isGranted) return true;
  try {
    await manage.request();
  } catch (_) {}
  if (await manage.isGranted) return true;
  try {
    final storage = await Permission.storage.request();
    if (storage.isGranted) return true;
  } catch (_) {}
  return manage.isGranted;
}

/// Проверка (без запроса) есть ли сейчас доступ к общей памяти.
Future<bool> hasStoragePermission() async {
  if (!Platform.isAndroid) return true;
  try {
    final manage = await Permission.manageExternalStorage.isGranted;
    if (manage) return true;
    return Permission.storage.isGranted;
  } catch (_) {
    return false;
  }
}

/// Папка по умолчанию для клонирования.
String defaultBaseDir() {
  if (Platform.isAndroid) return '/storage/emulated/0/GitClient';
  final home = Platform.environment['HOME'] ?? '.';
  return '$home/GitClient';
}

/// Склейка пути без пакета path.
String joinFsPath(String base, String name) {
  var b = base.trim();
  while (b.length > 1 && b.endsWith('/')) {
    b = b.substring(0, b.length - 1);
  }
  return b == '/' ? '/$name' : '$b/$name';
}

/// Родительская папка для пути.
String parentFsPath(String path) {
  var p = path.trim();
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  final idx = p.lastIndexOf('/');
  if (idx <= 0) return '/';
  return p.substring(0, idx);
}

/// Имя последнего сегмента пути.
String baseFsName(String path) {
  var p = path.trim();
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  final idx = p.lastIndexOf('/');
  return idx < 0 ? p : p.substring(idx + 1);
}
