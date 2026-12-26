import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dargit/dargit.dart';
// Внутренние классы dargit (Repository/ObjectDatabase): публичный API не умеет
// читать деревья коммитов, а для диффа они нужны. Версия пакета зафиксирована.
// ignore: implementation_imports
import 'package:dargit/src/objects.dart';
// ignore: implementation_imports
import 'package:dargit/src/repository.dart';

import 'diff.dart';

/// Сколько файлов в коммите показываем максимум.
const int kCommitFilesLimit = 300;

/// Строки патча одного файла: не больше этого числа на файл.
const int kCommitPatchLinesLimit = 400;

/// Ошибка git-операции с человекочитаемым сообщением (для показа в UI).
class GitOpsException implements Exception {
  GitOpsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Запись `git status --porcelain`.
class StatusItem {
  StatusItem(this.path, this.index, this.worktree);

  final String path;

  /// Статус в индексе относительно HEAD: `M`, `A`, `D`, `U`, `?`, ` `.
  final String index;

  /// Статус в рабочем дереве относительно индекса: `M`, `D`, `?`, ` `.
  final String worktree;

  bool get isUntracked => index == '?' || worktree == '?';

  String get code {
    final raw = '$index$worktree'.replaceAll(' ', '');
    return raw.isEmpty ? '?' : raw;
  }

  String get label {
    if (index == 'U' || worktree == 'U') return 'конфликт';
    if (isUntracked) return 'новый';
    if (index == 'A') return 'добавлен';
    if (index == 'D' || worktree == 'D') return 'удалён';
    return 'изменён';
  }
}

/// Предел размера картинки для превью в интерфейсе.
const int kImagePreviewMaxBytes = 3 * 1024 * 1024;

/// Расширения, которые Flutter умеет показать через Image.memory.
const Set<String> kImageExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
};

/// Картинка ли файл (по расширению пути).
bool looksLikeImagePath(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return false;
  return kImageExtensions.contains(path.substring(dot + 1).toLowerCase());
}

/// Файл, изменённый в коммите или в рабочей копии.
class CommitFile {
  CommitFile({
    required this.path,
    required this.status,
    this.additions,
    this.deletions,
    this.patch,
    this.binary = false,
    this.patchTruncated = false,
    this.tooLarge = false,
    this.isImage = false,
    this.imageBefore,
    this.imageAfter,
    this.imageTooLarge = false,
  });

  final String path;

  /// `A` — добавлен, `M` — изменён, `D` — удалён.
  final String status;

  /// null, если файл бинарный или слишком большой.
  final int? additions;
  final int? deletions;

  /// Унифицированный diff (без заголовков `---/+++`).
  final String? patch;
  final bool binary;

  /// Патч длиннее лимита и обрезан.
  final bool patchTruncated;
  final bool tooLarge;

  /// Картинка (png/jpg/gif/webp/bmp): вместо патча показывается превью.
  final bool isImage;

  /// Байты картинки до/после изменения (null, если стороны нет).
  final Uint8List? imageBefore;
  final Uint8List? imageAfter;

  /// Картинка больше [kImagePreviewMaxBytes] — превью не прикладывается.
  final bool imageTooLarge;

  String get statusLabel => switch (status) {
    'A' => 'добавлен',
    'D' => 'удалён',
    _ => 'изменён',
  };
}

/// Что изменилось в коммите: метаданные + файлы с патчами.
class CommitDetails {
  CommitDetails({
    required this.id,
    required this.message,
    required this.authorName,
    required this.authorEmail,
    required this.date,
    required this.files,
    this.isMerge = false,
    this.filesTruncated = false,
  });

  final String id;

  /// Полное сообщение коммита.
  final String message;
  final String authorName;
  final String authorEmail;
  final DateTime date;
  final List<CommitFile> files;
  final bool isMerge;

  /// Файлов больше [kCommitFilesLimit] — список обрезан.
  final bool filesTruncated;

  String get subject => message.split('\n').first;

  String get shortId => id.length > 7 ? id.substring(0, 7) : id;

  int get additions => files.fold(0, (sum, f) => sum + (f.additions ?? 0));
  int get deletions => files.fold(0, (sum, f) => sum + (f.deletions ?? 0));
}

/// Запись истории коммитов.
class LogItem {
  LogItem({
    required this.id,
    required this.subject,
    required this.author,
    required this.date,
  });

  final String id;
  final String subject;
  final String author;
  final DateTime date;

  String get shortId => id.length > 7 ? id.substring(0, 7) : id;
}

/// Итог операции pull.
class PullOutcome {
  PullOutcome({
    required this.branch,
    required this.upToDate,
    required this.ahead,
    required this.behind,
    required this.pulledCommits,
    required this.conflicts,
  });

  final String branch;
  final bool upToDate;

  /// Сколько локальных коммитов не отправлено в origin (до pull).
  final int ahead;

  /// Сколько коммитов пришло из origin (до pull).
  final int behind;

  /// Сколько коммитов реально подтянуто/переиграно.
  final int pulledCommits;

  /// Файлы с конфликтами, если rebase не удался (ветка осталась нетронутой).
  final List<String> conflicts;

  bool get hasConflicts => conflicts.isNotEmpty;
}

/// Обёртка над чистым Dart-движком git ([dargit]): клонирование, pull, push,
/// коммиты, ветки. Никакого нативного git/FFI — работает на Android/Flutter.
class GitOps {
  GitOps({String? authorName, String? authorEmail})
    : authorName = (authorName ?? '').trim().isEmpty
          ? 'BeaverGit'
          : authorName!.trim(),
      authorEmail = (authorEmail ?? '').trim().isEmpty
          ? 'beavergit@users.noreply.github.com'
          : authorEmail!.trim();

  final String authorName;
  final String authorEmail;

  /// Токен уходит только на github.com; для любых других хостов — анонимно.
  static Credentials _credentials(String? token, String? url) {
    final t = (token ?? '').trim();
    if (t.isEmpty || url == null) return const NoCredentials();
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    if (host == 'github.com' || host == 'www.github.com') {
      return UserPassword('x-access-token', t);
    }
    return const NoCredentials();
  }

  Git _git({String? token, String? remoteUrl}) => Git(
    credentials: _credentials(token, remoteUrl),
    authorName: authorName,
    authorEmail: authorEmail,
  );

  Future<T> _guard<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on GitOpsException {
      rethrow;
    } on GitException catch (e) {
      throw GitOpsException(e.message);
    } on FileSystemException catch (e) {
      throw GitOpsException('Ошибка файловой системы: ${e.message}');
    }
  }

  // ---------------------------------------------------------------------------
  // Настройка / клонирование

  /// `git clone`: клонирует [url] в папку [destination]. Папка должна
  /// отсутствовать или быть пустой. Сетевые сбои повторяются (до 3 попыток).
  Future<void> clone(
    String url,
    String destination, {
    String? token,
    String? branch,
  }) async {
    final remote = url.trim();
    if (remote.isEmpty) {
      throw GitOpsException('Укажите URL репозитория');
    }
    final dest = destination.trim();
    if (dest.isEmpty) {
      throw GitOpsException('Выберите папку для клонирования');
    }
    final dir = Directory(dest);
    try {
      if (!dir.parent.existsSync()) {
        dir.parent.createSync(recursive: true);
      }
      if (dir.existsSync() && dir.listSync().isNotEmpty) {
        throw GitOpsException('Папка уже существует и не пуста: $dest');
      }
    } on FileSystemException catch (e) {
      throw GitOpsException(
        'Нет доступа к папке $dest: ${e.message}. Разрешите доступ к файлам.',
      );
    }

    GitException? last;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await _git(token: token, remoteUrl: remote).clone(
          remote,
          dest,
          branch: (branch == null || branch.trim().isEmpty)
              ? null
              : branch.trim(),
        );
        return;
      } on GitException catch (e) {
        last = e;
        if (attempt < 2 && _isTransient(e.message)) {
          try {
            if (dir.existsSync()) dir.deleteSync(recursive: true);
          } catch (_) {}
          await Future<void>.delayed(Duration(seconds: 2 + attempt * 2));
          continue;
        }
        throw GitOpsException(_friendlyCloneError(e.message, remote));
      } on FileSystemException catch (e) {
        throw GitOpsException(
          'Нет доступа к папке $dest: ${e.message}. Разрешите доступ к файлам.',
        );
      }
    }
    throw GitOpsException(
      _friendlyCloneError(last?.message ?? 'неизвестная ошибка', remote),
    );
  }

  static bool _isTransient(String message) {
    final m = message.toLowerCase();
    return m.contains('i/o error') ||
        m.contains('network') ||
        m.contains('timeout') ||
        m.contains('tls') ||
        m.contains('connection') ||
        m.contains('socket') ||
        m.contains('closed') ||
        m.contains('reset');
  }

  static String _friendlyCloneError(String message, String url) {
    final m = message.toLowerCase();
    if (m.contains('authentication') ||
        m.contains('401') ||
        m.contains('403') ||
        m.contains('could not read username') ||
        m.contains('credential')) {
      return 'Не удалось авторизоваться (${message.trim()}). '
          'Для приватных репозиториев подключите GitHub-токен в настройках.';
    }
    if (m.contains('404') ||
        m.contains('not found') ||
        m.contains('does not appear')) {
      return 'Репозиторий не найден или приватный: $url';
    }
    if (_isTransient(message)) {
      return 'Нет связи с сервером (${message.trim()}). Проверьте интернет и повторите.';
    }
    return 'Не удалось клонировать: ${message.trim()}';
  }

  // ---------------------------------------------------------------------------
  // Чтение состояния репозитория

  /// Текущая ветка (или короткий SHA при detached HEAD).
  Future<String> currentBranch(String dir) async {
    try {
      final file = File('$dir/.git/HEAD');
      if (!file.existsSync()) {
        final gitFile = File('$dir/.git');
        if (gitFile.existsSync() && gitFile.lengthSync() < 4096) {
          final content = await gitFile.readAsString();
          final p = content.split(':').last.trim();
          final headFile = File(p.endsWith('/') ? '${p}HEAD' : '$p/HEAD');
          if (headFile.existsSync()) {
            return _parseHead(await headFile.readAsString());
          }
        }
        throw GitOpsException('Это не git-репозиторий: $dir');
      }
      return _parseHead(await file.readAsString());
    } on FileSystemException catch (e) {
      throw GitOpsException(
        'Не удалось прочитать состояние репозитория: ${e.message}',
      );
    }
  }

  static String _parseHead(String text) {
    final t = text.trim();
    if (t.startsWith('ref: refs/heads/')) {
      return t.substring('ref: refs/heads/'.length);
    }
    if (t.startsWith('ref: ')) return t.substring(5).replaceFirst('refs/', '');
    return t.length >= 7 ? t.substring(0, 7) : (t.isEmpty ? 'HEAD' : t);
  }

  /// Локальные ветки (refs/heads).
  Future<List<String>> branches(String dir) async {
    try {
      final names = <String>{};
      final heads = Directory('$dir/.git/refs/heads');
      if (await heads.exists()) {
        await for (final entity in heads.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File) {
            final rel = entity.path
                .substring(heads.path.length + 1)
                .replaceAll(Platform.pathSeparator, '/');
            if (!rel.endsWith('.lock')) names.add(rel);
          }
        }
      }
      final packed = File('$dir/.git/packed-refs');
      if (await packed.exists()) {
        for (final line in await packed.readAsLines()) {
          final trimmed = line.trim();
          if (trimmed.isEmpty ||
              trimmed.startsWith('#') ||
              trimmed.startsWith('^')) {
            continue;
          }
          final idx = trimmed.indexOf(' ');
          if (idx < 0) continue;
          final ref = trimmed.substring(idx + 1).trim();
          if (ref.startsWith('refs/heads/')) {
            names.add(ref.substring('refs/heads/'.length));
          }
        }
      }
      final list = names.toList()..sort();
      return list;
    } on FileSystemException catch (e) {
      throw GitOpsException('Не удалось прочитать ветки: ${e.message}');
    }
  }

  Future<List<StatusItem>> status(String dir) {
    return _guard(() async {
      final entries = await _git().status(dir);
      return entries
          .map((e) => StatusItem(e.path, e.index, e.worktree))
          .toList(growable: false);
    });
  }

  /// Последние коммиты (свежие первыми). Для пустого репозитория — пустой список.
  Future<List<LogItem>> log(String dir, {int limit = 30}) {
    return _guard(() async {
      try {
        final entries = await _git().log(dir);
        return entries
            .take(limit)
            .map(
              (e) => LogItem(
                id: e.commit,
                subject: e.subject,
                author: e.authorName,
                date: e.date,
              ),
            )
            .toList(growable: false);
      } on GitException {
        return const <LogItem>[];
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Детали коммита (изменённые файлы + патчи)

  /// Что изменилось в коммите [commitId]: файлы, статистика, унифицированные
  /// патчи. Считается в фоновом isolate, чтобы не подвешивать UI.
  Future<CommitDetails> commitDetails(String dir, String commitId) {
    return _guard(() async {
      try {
        return await Isolate.run(() => _readCommitDetails(dir, commitId));
      } on GitOpsException {
        rethrow;
      } on GitException catch (e) {
        throw GitOpsException(e.message);
      } catch (e) {
        throw GitOpsException('Не удалось прочитать коммит: $e');
      }
    });
  }

  static CommitDetails _readCommitDetails(String dir, String commitId) {
    final repo = Repository.open(dir);
    try {
      final odb = repo.odb;
      final commit = odb.readCommit(commitId);
      final parentId = commit.parents.isEmpty ? null : commit.parents.first;
      final oldTree = parentId == null
          ? const <String, TreeEntry>{}
          : repo.treeOfCommit(parentId);
      final newTree = repo.treeOfCommit(commitId);
      final paths = <String>{...oldTree.keys, ...newTree.keys}.toList()..sort();

      final files = <CommitFile>[];
      for (final path in paths) {
        if (files.length >= kCommitFilesLimit) break;
        final oldEntry = oldTree[path];
        final newEntry = newTree[path];
        if (oldEntry != null && newEntry != null) {
          if (oldEntry.id == newEntry.id) {
            if (oldEntry.mode == newEntry.mode) continue;
            // Сменились только права — контент тот же.
            files.add(
              CommitFile(path: path, status: 'M', additions: 0, deletions: 0),
            );
            continue;
          }
        }
        final status = oldEntry == null ? 'A' : (newEntry == null ? 'D' : 'M');
        final before = oldEntry == null ? null : _readBlob(odb, oldEntry.id);
        final after = newEntry == null ? null : _readBlob(odb, newEntry.id);
        files.add(_diffFile(path, status, before, after));
      }

      return CommitDetails(
        id: commitId,
        message: commit.message.replaceFirst(RegExp(r'\n+$'), ''),
        authorName: commit.author.name,
        authorEmail: commit.author.email,
        date: commit.author.time,
        files: files,
        isMerge: commit.parents.length > 1,
        filesTruncated:
            files.length >= kCommitFilesLimit &&
            paths.length > kCommitFilesLimit,
      );
    } finally {
      try {
        repo.odb.close();
      } catch (_) {}
    }
  }

  /// Изменение файла в рабочей копии (то, что показывает `git status`):
  /// HEAD → файл на диске, с патчем или превью картинки.
  Future<CommitFile> workingChange(String dir, String path) {
    return _guard(() async {
      return await Isolate.run(() => _readWorkingChange(dir, path));
    });
  }

  static CommitFile _readWorkingChange(String dir, String path) {
    final repo = Repository.open(dir);
    try {
      final odb = repo.odb;
      final head = repo.headCommit;
      Uint8List? before;
      if (head != null) {
        final entry = repo.treeOfCommit(head)[path];
        if (entry != null) before = _readBlob(odb, entry.id);
      }
      Uint8List? after;
      final work = repo.workDir;
      if (work != null) {
        final file = File('$work/$path');
        if (file.existsSync()) after = file.readAsBytesSync();
      }
      final status = before == null ? 'A' : (after == null ? 'D' : 'M');
      return _diffFile(path, status, before, after);
    } finally {
      try {
        repo.odb.close();
      } catch (_) {}
    }
  }

  /// Содержимое blob-объекта; null для submodule/отсутствующих объектов.
  static Uint8List? _readBlob(ObjectDatabase odb, String id) {
    try {
      final obj = odb.read(id);
      if (obj.type != ObjectType.blob) return null;
      return obj.data;
    } catch (_) {
      return null;
    }
  }

  static CommitFile _diffFile(
    String path,
    String status,
    Uint8List? before,
    Uint8List? after,
  ) {
    final b = before ?? Uint8List(0);
    final a = after ?? Uint8List(0);
    if (looksLikeImagePath(path)) {
      final tooBig =
          b.length > kImagePreviewMaxBytes || a.length > kImagePreviewMaxBytes;
      return CommitFile(
        path: path,
        status: status,
        binary: true,
        isImage: true,
        imageTooLarge: tooBig,
        imageBefore: tooBig || b.isEmpty ? null : b,
        imageAfter: tooBig || a.isEmpty ? null : a,
      );
    }
    if (looksBinary(b) || looksBinary(a)) {
      return CommitFile(path: path, status: status, binary: true);
    }
    if (b.length > kDiffMaxBytes ||
        a.length > kDiffMaxBytes ||
        b.length + a.length > kDiffMaxBytes * 2) {
      return CommitFile(path: path, status: status, tooLarge: true);
    }
    final oldLines = splitLines(decodeText(b));
    final newLines = splitLines(decodeText(a));
    if (oldLines.length > kDiffMaxLines || newLines.length > kDiffMaxLines) {
      return CommitFile(path: path, status: status, tooLarge: true);
    }
    final edits = diffLines(oldLines, newLines);
    var additions = 0;
    var deletions = 0;
    for (final (kind, _) in edits) {
      if (kind == '+') additions++;
      if (kind == '-') deletions++;
    }
    final body = formatUnified(edits, context: 3);
    var patch = body;
    var truncated = false;
    final lines = body.split('\n');
    if (lines.length > kCommitPatchLinesLimit) {
      patch = '${lines.take(kCommitPatchLinesLimit).join('\n')}\n';
      truncated = true;
    }
    return CommitFile(
      path: path,
      status: status,
      additions: additions,
      deletions: deletions,
      patch: patch.isEmpty ? null : patch,
      patchTruncated: truncated,
    );
  }

  // ---------------------------------------------------------------------------
  // Сеть: pull / push

  Future<PullOutcome> pull(String dir, {String? token}) {
    return _guard(() async {
      final branch = await currentBranch(dir);
      final base = _git();
      final remoteUrl = await base.remoteGetUrl(dir);
      if (remoteUrl == null) {
        throw GitOpsException('У репозитория нет remote origin');
      }
      final git = _git(token: token, remoteUrl: remoteUrl);
      await git.fetch(dir);
      final remoteRef = 'refs/remotes/origin/$branch';
      if (await git.revParse(dir, remoteRef) == null) {
        throw GitOpsException('На удалённом репозитории нет ветки «$branch»');
      }
      final ahead = await git.revListCount(dir, 'HEAD', exclude: remoteRef);
      final behind = await git.revListCount(dir, remoteRef, exclude: 'HEAD');
      if (behind == 0) {
        return PullOutcome(
          branch: branch,
          upToDate: ahead == 0,
          ahead: ahead,
          behind: 0,
          pulledCommits: 0,
          conflicts: const [],
        );
      }
      if (ahead == 0) {
        await git.resetHard(dir, remoteRef);
        return PullOutcome(
          branch: branch,
          upToDate: false,
          ahead: 0,
          behind: behind,
          pulledCommits: behind,
          conflicts: const [],
        );
      }
      final result = await git.rebase(dir, remoteRef);
      if (!result.ok) {
        return PullOutcome(
          branch: branch,
          upToDate: false,
          ahead: ahead,
          behind: behind,
          pulledCommits: 0,
          conflicts: result.conflicts,
        );
      }
      return PullOutcome(
        branch: branch,
        upToDate: false,
        ahead: 0,
        behind: behind,
        pulledCommits: behind,
        conflicts: const [],
      );
    });
  }

  Future<void> push(String dir, {String? token}) {
    return _guard(() async {
      final branch = await currentBranch(dir);
      final base = _git();
      final remoteUrl = await base.remoteGetUrl(dir);
      if (remoteUrl == null) {
        throw GitOpsException('У репозитория нет remote origin');
      }
      final git = _git(token: token, remoteUrl: remoteUrl);
      await git.push(dir, 'HEAD:$branch');
    });
  }

  // ---------------------------------------------------------------------------
  // Коммиты и ветки

  /// `git add -A` + `git commit -m`. Возвращает id коммита или null, если
  /// коммитить нечего.
  Future<String?> commitAll(String dir, String message) {
    return _guard(() async {
      final text = message.trim();
      if (text.isEmpty) {
        throw GitOpsException('Введите сообщение коммита');
      }
      final git = _git();
      await git.add(dir, ['.']);
      return git.commit(dir, text);
    });
  }

  /// Переключение на существующую локальную ветку (рабочая копия должна быть
  /// чистой).
  Future<void> switchBranch(String dir, String branch) {
    return _guard(() async {
      final current = await currentBranch(dir);
      if (current == branch) return;
      final st = await _git().status(dir);
      if (st.isNotEmpty) {
        throw GitOpsException(
          'Рабочая копия не чистая: закоммитьте или уберите изменения перед сменой ветки',
        );
      }
      final git = _git();
      final id = await git.revParse(dir, 'refs/heads/$branch');
      if (id == null) {
        throw GitOpsException('Ветка «$branch» не найдена');
      }
      await File('$dir/.git/HEAD').writeAsString('ref: refs/heads/$branch\n');
      await git.resetHard(dir, 'refs/heads/$branch');
    });
  }

  /// Создать ветку от HEAD и переключиться на неё.
  Future<void> createBranch(String dir, String name) {
    return _guard(() async {
      final branch = name.trim();
      if (branch.isEmpty || branch.contains(' ') || branch.contains('..')) {
        throw GitOpsException('Недопустимое имя ветки');
      }
      final git = _git();
      final head = await git.revParse(dir, 'HEAD');
      if (head == null) {
        throw GitOpsException('В репозитории ещё нет коммитов');
      }
      final refFile = File('$dir/.git/refs/heads/$branch');
      if (await refFile.exists()) {
        throw GitOpsException('Ветка «$branch» уже существует');
      }
      await refFile.parent.create(recursive: true);
      await refFile.writeAsString('$head\n');
      final current = await currentBranch(dir);
      if (current == branch) return;
      await File('$dir/.git/HEAD').writeAsString('ref: refs/heads/$branch\n');
      await git.resetHard(dir, 'refs/heads/$branch');
    });
  }

  /// Приводит введённый адрес к URL для git: `owner/repo` → GitHub HTTPS,
  /// `git@host:path` → HTTPS, пустое/разное оставляет как есть.
  static String normalizeUrl(String input) {
    var u = input.trim();
    if (u.isEmpty) return u;
    if (u.contains('://') || u.startsWith('/') || u.startsWith('file:'))
      return u;
    final ssh = RegExp(r'^git@([^:]+):(.+)$').firstMatch(u);
    if (ssh != null) {
      final path = ssh.group(2)!;
      return 'https://${ssh.group(1)}/$path${path.endsWith('.git') ? '' : '.git'}';
    }
    final scpLike = RegExp(r'^[\w.-]+@[\w.-]+:[\w./-]+$').firstMatch(u);
    if (scpLike != null) {
      final parts = u.split(':');
      final path = parts.last;
      return 'https://${parts.first.split('@').last}/$path';
    }
    if (RegExp(r'^[\w.-]+/[\w.-]+$').hasMatch(u)) {
      return 'https://github.com/$u${u.endsWith('.git') ? '' : '.git'}';
    }
    if (!u.startsWith('http')) {
      return 'https://$u';
    }
    return u;
  }

  /// Имя репозитория из URL (для папки назначения).
  static String repoNameFromUrl(String url) {
    var cleaned = url.trim();
    cleaned = cleaned.replaceAll(RegExp(r'/+$'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\.git$'), '');
    final match = RegExp(r'([^/:]+)$').firstMatch(cleaned);
    final raw = match?.group(1) ?? '';
    if (raw.isEmpty) return 'repo';
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }
}
