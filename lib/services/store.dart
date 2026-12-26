import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'github_oauth.dart';

/// Настройки приложения (SharedPreferences) + данные GitHub-аккаунта.
class SettingsStore extends ChangeNotifier {
  static const _kToken = 'github_token';
  static const _kRefreshToken = 'github_refresh_token';
  static const _kTokenExpiresAt = 'github_token_expires_at';
  static const _kLogin = 'github_login';
  static const _kAvatar = 'github_avatar';
  static const _kAuthorName = 'git_author_name';
  static const _kAuthorEmail = 'git_author_email';
  static const _kLastFolder = 'last_folder';

  SharedPreferences? _prefs;

  String githubToken = '';
  String githubRefreshToken = '';
  DateTime? githubTokenExpiresAt;
  String githubLogin = '';
  String githubAvatar = '';
  String authorName = '';
  String authorEmail = '';
  String lastFolder = '';

  Future<bool>? _refreshInFlight;

  bool get hasGithub => githubLogin.isNotEmpty && githubToken.isNotEmpty;

  /// Токен получен через OAuth и его можно обновить без нового входа.
  bool get canRefreshGithub => githubRefreshToken.isNotEmpty;

  bool get _tokenExpiresSoon {
    final exp = githubTokenExpiresAt;
    if (exp == null) return false;
    return DateTime.now().add(const Duration(seconds: 120)).isAfter(exp);
  }

  Future<void> load() async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    githubToken = p.getString(_kToken) ?? '';
    githubRefreshToken = p.getString(_kRefreshToken) ?? '';
    githubTokenExpiresAt = DateTime.tryParse(
      p.getString(_kTokenExpiresAt) ?? '',
    );
    githubLogin = p.getString(_kLogin) ?? '';
    githubAvatar = p.getString(_kAvatar) ?? '';
    authorName = p.getString(_kAuthorName) ?? '';
    authorEmail = p.getString(_kAuthorEmail) ?? '';
    lastFolder = p.getString(_kLastFolder) ?? '';
  }

  Future<void> setGithub({
    required String token,
    required String login,
    String? avatarUrl,
    String? name,
    String? email,
    String? refreshToken,
    int? expiresIn,
  }) async {
    githubToken = token;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      githubRefreshToken = refreshToken;
      githubTokenExpiresAt = expiresIn != null
          ? DateTime.now().add(Duration(seconds: expiresIn))
          : null;
    } else {
      // Ручной Personal Access Token — обновлять нечем.
      githubRefreshToken = '';
      githubTokenExpiresAt = null;
    }
    githubLogin = login;
    githubAvatar = avatarUrl ?? '';
    if (authorName.trim().isEmpty) {
      authorName = (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : login;
    }
    if (authorEmail.trim().isEmpty) {
      final e = (email ?? '').trim();
      authorEmail = e.isNotEmpty ? e : '${login}@users.noreply.github.com';
    }
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.setString(_kToken, githubToken);
    await _persistSessionTokens(p);
    await p.setString(_kLogin, githubLogin);
    await p.setString(_kAvatar, githubAvatar);
    await p.setString(_kAuthorName, authorName);
    await p.setString(_kAuthorEmail, authorEmail);
    notifyListeners();
  }

  Future<void> _persistSessionTokens(SharedPreferences p) async {
    await p.setString(_kToken, githubToken);
    if (githubRefreshToken.isEmpty) {
      await p.remove(_kRefreshToken);
    } else {
      await p.setString(_kRefreshToken, githubRefreshToken);
    }
    final exp = githubTokenExpiresAt;
    if (exp == null) {
      await p.remove(_kTokenExpiresAt);
    } else {
      await p.setString(_kTokenExpiresAt, exp.toIso8601String());
    }
  }

  /// Токен, готовый к использованию: обновляет его заранее, если срок вышел
  /// или вот-вот выйдет. При сетевой ошибке возвращает текущий токен.
  Future<String> freshGithubToken() async {
    if (githubRefreshToken.isNotEmpty && _tokenExpiresSoon) {
      await refreshGithubToken();
    }
    return githubToken;
  }

  /// Обновляет access-токен по refresh-токену.
  ///
  /// Возвращает true, если токен обновлён. Параллельные вызовы ждут один запрос:
  /// GitHub гасит старый refresh_token после первого использования.
  Future<bool> refreshGithubToken() {
    if (githubRefreshToken.isEmpty) return Future.value(false);
    final running = _refreshInFlight;
    if (running != null) return running;
    final future = _doRefresh();
    _refreshInFlight = future;
    return future.whenComplete(() {
      if (identical(_refreshInFlight, future)) _refreshInFlight = null;
    });
  }

  Future<bool> _doRefresh() async {
    final refresh = githubRefreshToken;
    if (refresh.isEmpty) return false;
    try {
      final res = await GithubOAuthClient().refreshAccessToken(refresh);
      // Пока шёл запрос, пользователь мог выйти или войти другим токеном.
      if (githubRefreshToken != refresh) return false;
      githubToken = res.token;
      githubRefreshToken = res.refreshToken ?? refresh;
      githubTokenExpiresAt = res.expiresIn != null
          ? DateTime.now().add(Duration(seconds: res.expiresIn!))
          : null;
      final p = _prefs ?? await SharedPreferences.getInstance();
      _prefs = p;
      await _persistSessionTokens(p);
      notifyListeners();
      return true;
    } on GithubOAuthException catch (e) {
      // Refresh-токен просрочен (6 мес.) или отозван — вход только заново.
      if (e.code == 'bad_refresh_token' ||
          e.code == 'invalid_grant' ||
          e.code == 'unauthorized_client') {
        githubRefreshToken = '';
        githubTokenExpiresAt = null;
        final p = _prefs ?? await SharedPreferences.getInstance();
        _prefs = p;
        await _persistSessionTokens(p);
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> clearGithub() async {
    githubToken = '';
    githubRefreshToken = '';
    githubTokenExpiresAt = null;
    githubLogin = '';
    githubAvatar = '';
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.remove(_kToken);
    await p.remove(_kRefreshToken);
    await p.remove(_kTokenExpiresAt);
    await p.remove(_kLogin);
    await p.remove(_kAvatar);
    notifyListeners();
  }

  Future<void> setAuthorName(String value) async {
    authorName = value.trim();
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.setString(_kAuthorName, authorName);
    notifyListeners();
  }

  Future<void> setAuthorEmail(String value) async {
    authorEmail = value.trim();
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.setString(_kAuthorEmail, authorEmail);
    notifyListeners();
  }

  Future<void> setLastFolder(String value) async {
    lastFolder = value.trim();
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.setString(_kLastFolder, lastFolder);
    notifyListeners();
  }
}

/// Клонированный на устройство репозиторий.
class RepoRecord {
  RepoRecord({
    required this.path,
    required this.url,
    required this.name,
    required this.addedAt,
    this.icon = '',
    this.color = 0,
  });

  final String path;
  final String url;
  final String name;
  final DateTime addedAt;

  /// Ключ кастомной иконки ('' — стандартная папка), см. `repo_icons.dart`.
  final String icon;

  /// Цвет иконки ARGB (0 — цвет темы по умолчанию).
  final int color;

  RepoRecord copyWith({String? icon, int? color}) => RepoRecord(
    path: path,
    url: url,
    name: name,
    addedAt: addedAt,
    icon: icon ?? this.icon,
    color: color ?? this.color,
  );

  Map<String, dynamic> toJson() => {
    'path': path,
    'url': url,
    'name': name,
    'addedAt': addedAt.toIso8601String(),
    if (icon.isNotEmpty) 'icon': icon,
    if (color != 0) 'color': color,
  };

  factory RepoRecord.fromJson(Map<String, dynamic> json) => RepoRecord(
    path: (json['path'] ?? '').toString(),
    url: (json['url'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    addedAt:
        DateTime.tryParse((json['addedAt'] ?? '').toString()) ?? DateTime.now(),
    icon: (json['icon'] ?? '').toString(),
    color: (json['color'] as num?)?.toInt() ?? 0,
  );
}

/// Список локальных репозиториев (persist в SharedPreferences).
class ReposStore extends ChangeNotifier {
  static const _kRepos = 'cloned_repos';

  ReposStore();

  List<RepoRecord> repos = [];

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString(_kRepos);
    repos = [];
    if (raw != null && raw.isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is List) {
          repos = data
              .whereType<Map>()
              .map((e) => RepoRecord.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        }
      } catch (_) {
        repos = [];
      }
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(
      _kRepos,
      jsonEncode(repos.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> add(RepoRecord record) async {
    repos = [record, ...repos.where((r) => r.path != record.path)];
    await _save();
    notifyListeners();
  }

  Future<void> remove(String path) async {
    repos = repos.where((r) => r.path != path).toList();
    await _save();
    notifyListeners();
  }

  /// Заменяет запись с тем же [RepoRecord.path] (например, после смены иконки).
  Future<void> update(RepoRecord record) async {
    repos = [for (final r in repos) r.path == record.path ? record : r];
    await _save();
    notifyListeners();
  }
}
