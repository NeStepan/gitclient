import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Настройки приложения (SharedPreferences) + данные GitHub-аккаунта.
class SettingsStore extends ChangeNotifier {
  static const _kToken = 'github_token';
  static const _kLogin = 'github_login';
  static const _kAvatar = 'github_avatar';
  static const _kAuthorName = 'git_author_name';
  static const _kAuthorEmail = 'git_author_email';
  static const _kLastFolder = 'last_folder';

  SharedPreferences? _prefs;

  String githubToken = '';
  String githubLogin = '';
  String githubAvatar = '';
  String authorName = '';
  String authorEmail = '';
  String lastFolder = '';

  bool get hasGithub => githubLogin.isNotEmpty && githubToken.isNotEmpty;

  Future<void> load() async {
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    githubToken = p.getString(_kToken) ?? '';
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
  }) async {
    githubToken = token;
    githubLogin = login;
    githubAvatar = avatarUrl ?? '';
    if (authorName.trim().isEmpty) {
      authorName = (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : login;
    }
    if (authorEmail.trim().isEmpty) {
      authorEmail = (email != null && email!.trim().isNotEmpty)
          ? email!.trim()
          : '${login}@users.noreply.github.com';
    }
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.setString(_kToken, githubToken);
    await p.setString(_kLogin, githubLogin);
    await p.setString(_kAvatar, githubAvatar);
    await p.setString(_kAuthorName, authorName);
    await p.setString(_kAuthorEmail, authorEmail);
    notifyListeners();
  }

  Future<void> clearGithub() async {
    githubToken = '';
    githubLogin = '';
    githubAvatar = '';
    final p = _prefs ?? await SharedPreferences.getInstance();
    _prefs = p;
    await p.remove(_kToken);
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
  });

  final String path;
  final String url;
  final String name;
  final DateTime addedAt;

  Map<String, dynamic> toJson() => {
    'path': path,
    'url': url,
    'name': name,
    'addedAt': addedAt.toIso8601String(),
  };

  factory RepoRecord.fromJson(Map<String, dynamic> json) => RepoRecord(
    path: (json['path'] ?? '').toString(),
    url: (json['url'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    addedAt:
        DateTime.tryParse((json['addedAt'] ?? '').toString()) ?? DateTime.now(),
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
}
