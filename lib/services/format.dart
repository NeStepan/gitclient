String _two(int v) => v.toString().padLeft(2, '0');

/// Дата в локальном времени: `dd.MM.yyyy HH:mm`.
String fmtDate(DateTime d) {
  final l = d.toLocal();
  return '${_two(l.day)}.${_two(l.month)}.${l.year} ${_two(l.hour)}:${_two(l.minute)}';
}
