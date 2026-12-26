import 'package:flutter/material.dart';

/// Кастомная иконка репозитория из фиксированного набора.
class RepoIconOption {
  const RepoIconOption(this.key, this.icon, this.label);

  final String key;
  final IconData icon;
  final String label;
}

/// Выбор иконки для репозитория (ключ сохраняется в SharedPreferences).
const List<RepoIconOption> kRepoIcons = [
  RepoIconOption('', Icons.folder_outlined, 'Папка'),
  RepoIconOption('code', Icons.code, 'Код'),
  RepoIconOption('terminal', Icons.terminal, 'Терминал'),
  RepoIconOption('bug', Icons.bug_report_outlined, 'Баги'),
  RepoIconOption('rocket', Icons.rocket_launch_outlined, 'Ракета'),
  RepoIconOption('star', Icons.star_outline, 'Звезда'),
  RepoIconOption('book', Icons.menu_book_outlined, 'Книга'),
  RepoIconOption('lock', Icons.lock_outline, 'Замок'),
  RepoIconOption('cloud', Icons.cloud_outlined, 'Облако'),
  RepoIconOption('server', Icons.dns_outlined, 'Сервер'),
  RepoIconOption('game', Icons.sports_esports_outlined, 'Игра'),
  RepoIconOption('music', Icons.music_note_outlined, 'Музыка'),
  RepoIconOption('video', Icons.videocam_outlined, 'Видео'),
  RepoIconOption('image', Icons.image_outlined, 'Картинки'),
  RepoIconOption('bot', Icons.smart_toy_outlined, 'Бот'),
  RepoIconOption('school', Icons.school_outlined, 'Учёба'),
  RepoIconOption('home', Icons.home_outlined, 'Дом'),
  RepoIconOption('heart', Icons.favorite_outline, 'Сердце'),
];

/// Цвета иконки (0 — цвет темы по умолчанию).
const List<int> kRepoColors = [
  0x00000000,
  0xFFE53935, // красный
  0xFFFB8C00, // оранжевый
  0xFFFDD835, // жёлтый
  0xFF43A047, // зелёный
  0xFF00897B, // бирюзовый
  0xFF00ACC1, // голубой
  0xFF1E88E5, // синий
  0xFF3949AB, // индиго
  0xFF8E24AA, // фиолетовый
  0xFFD81B60, // розовый
  0xFF6D4C41, // коричневый
  0xFF546E7A, // серо-синий
];

IconData repoIconData(String key) {
  for (final o in kRepoIcons) {
    if (o.key == key) return o.icon;
  }
  return Icons.folder_outlined;
}

/// Цвет иконки или null, если используется цвет темы.
Color? repoColor(int argb) => argb == 0 ? null : Color(argb);

/// Цвет содержимого на фоне [bg] (тёмный или белый по контрасту).
Color repoForeground(Color bg) =>
    bg.computeLuminance() > 0.55 ? Colors.black87 : Colors.white;
