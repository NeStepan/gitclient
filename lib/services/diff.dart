import 'dart:convert';
import 'dart:typed_data';

/// Ограничения, чтобы не подвесить телефон на гигантских файлах.
const int kDiffMaxLines = 4000;
const int kDiffMaxBytes = 400000;

/// Итог построения патча одного файла.
class FileDiff {
  const FileDiff({
    required this.additions,
    required this.deletions,
    this.patch,
    this.binary = false,
    this.tooLarge = false,
  });

  final int additions;
  final int deletions;

  /// Унифицированный diff (`@@ ... @@` + строки с `+`/`-`/` `).
  /// null у бинарных и слишком больших файлов.
  final String? patch;
  final bool binary;
  final bool tooLarge;
}

/// Бинарный ли файл: нулевой байт в начале содержимого (как у git).
bool looksBinary(Uint8List bytes) {
  final n = bytes.length < 8000 ? bytes.length : 8000;
  for (var i = 0; i < n; i++) {
    if (bytes[i] == 0) return true;
  }
  return false;
}

/// Строка правки: символ (` `, `+`, `-`) и текст.
typedef EditLine = (String, String);

/// Кратчайший по количеству правок diff двух списков строк (Myers O(ND)).
List<EditLine> diffLines(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  if (n == 0 && m == 0) return const [];
  if (n == 0) return [for (final s in b) ('+', s)];
  if (m == 0) return [for (final s in a) ('-', s)];

  final max = n + m;
  final offset = max;
  final v = List<int>.filled(2 * max + 2, 0);
  final trace = <List<int>>[];
  var found = false;
  for (var d = 0; d <= max && !found; d++) {
    trace.add(List<int>.of(v));
    for (var k = -d; k <= d; k += 2) {
      int x;
      if (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1])) {
        x = v[offset + k + 1];
      } else {
        x = v[offset + k - 1] + 1;
      }
      var y = x - k;
      while (x < n && y < m && a[x] == b[y]) {
        x++;
        y++;
      }
      v[offset + k] = x;
      if (x >= n && y >= m) {
        found = true;
        break;
      }
    }
  }

  final out = <EditLine>[];
  var x = n;
  var y = m;
  for (var d = trace.length - 1; d >= 0; d--) {
    final vv = trace[d];
    final k = x - y;
    int prevK;
    if (k == -d || (k != d && vv[offset + k - 1] < vv[offset + k + 1])) {
      prevK = k + 1;
    } else {
      prevK = k - 1;
    }
    final prevX = vv[offset + prevK];
    final prevY = prevX - prevK;
    while (x > prevX && y > prevY) {
      out.add((' ', a[x - 1]));
      x--;
      y--;
    }
    if (d == 0) break;
    if (x == prevX) {
      out.add(('+', b[y - 1]));
      y--;
    } else {
      out.add(('-', a[x - 1]));
      x--;
    }
  }
  return out.reversed.toList(growable: false);
}

/// Строки текста; завершающий перевод строки не даёт пустую строку.
List<String> splitLines(String text) {
  if (text.isEmpty) return const [];
  final lines = text.split('\n');
  if (lines.isNotEmpty && lines.last.isEmpty) lines.removeLast();
  return [
    for (final l in lines) l.endsWith('\r') ? l.substring(0, l.length - 1) : l,
  ];
}

/// Унифицированный diff (контекст [context] строк) в формате `git diff`.
String formatUnified(List<EditLine> edits, {int context = 3}) {
  final changed = <int>[];
  for (var i = 0; i < edits.length; i++) {
    if (edits[i].$1 != ' ') changed.add(i);
  }
  if (changed.isEmpty) return '';

  // Границы ханков: изменения, между которыми не больше 2*context контекста.
  final hunks = <(int, int)>[];
  var first = changed.first;
  var prev = changed.first;
  for (final idx in changed.skip(1)) {
    if (idx - prev - 1 > context * 2) {
      hunks.add((first, prev));
      first = idx;
    }
    prev = idx;
  }
  hunks.add((first, prev));

  // Сколько старых/новых строк уже пройдено до каждой правки.
  final oldBefore = List<int>.filled(edits.length + 1, 0);
  final newBefore = List<int>.filled(edits.length + 1, 0);
  for (var i = 0; i < edits.length; i++) {
    oldBefore[i + 1] = oldBefore[i] + (edits[i].$1 == '+' ? 0 : 1);
    newBefore[i + 1] = newBefore[i] + (edits[i].$1 == '-' ? 0 : 1);
  }

  final sb = StringBuffer();
  for (final (from, to) in hunks) {
    final start = from - context < 0 ? 0 : from - context;
    final end = to + context + 1 > edits.length
        ? edits.length
        : to + context + 1;
    var oldCount = 0;
    var newCount = 0;
    for (var i = start; i < end; i++) {
      if (edits[i].$1 != '+') oldCount++;
      if (edits[i].$1 != '-') newCount++;
    }
    sb.writeln(
      '@@ -${_range(oldBefore[start], oldCount)} '
      '+${_range(newBefore[start], newCount)} @@',
    );
    for (var i = start; i < end; i++) {
      sb.writeln('${edits[i].$1}${edits[i].$2}');
    }
  }
  return sb.toString();
}

String _range(int consumed, int count) {
  if (count == 0) return '$consumed,0';
  if (count == 1) return '${consumed + 1}';
  return '${consumed + 1},$count';
}

/// Полный патч файла: заголовок `---/+++` + ханки. null, если изменений нет.
String? buildFilePatch(
  String oldPath,
  String newPath,
  String before,
  String after, {
  int context = 3,
}) {
  final edits = diffLines(splitLines(before), splitLines(after));
  final body = formatUnified(edits, context: context);
  if (body.isEmpty) return null;
  return '--- a/$oldPath\n+++ b/$newPath\n$body';
}

/// Текст диффа из байтов (для текстовых файлов).
String decodeText(Uint8List bytes) => utf8.decode(bytes, allowMalformed: true);
