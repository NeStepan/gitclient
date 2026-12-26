import 'dart:convert';

import 'package:http/http.dart' as http;

/// Ошибка GitHub API с человекочитаемым сообщением.
class GithubApiException implements Exception {
  GithubApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

/// Авторизованный пользователь GitHub.
class GithubUser {
  GithubUser({required this.login, this.name, this.avatarUrl, this.email});

  final String login;
  final String? name;
  final String? avatarUrl;
  final String? email;

  factory GithubUser.fromJson(Map<String, dynamic> json) => GithubUser(
    login: (json['login'] ?? '').toString(),
    name: json['name']?.toString(),
    avatarUrl: json['avatar_url']?.toString(),
    email: json['email']?.toString(),
  );
}

/// Краткие данные репозитория GitHub.
class GithubRepo {
  GithubRepo({
    required this.id,
    required this.fullName,
    required this.name,
    required this.owner,
    this.description,
    required this.isPrivate,
    this.language,
    required this.stars,
    required this.forks,
    required this.openIssues,
    required this.defaultBranch,
    required this.cloneUrl,
    required this.htmlUrl,
    this.updatedAt,
    this.ownerAvatarUrl,
  });

  final int id;
  final String fullName;
  final String name;
  final String owner;
  final String? description;
  final bool isPrivate;
  final String? language;
  final int stars;
  final int forks;
  final int openIssues;
  final String defaultBranch;
  final String cloneUrl;
  final String htmlUrl;
  final DateTime? updatedAt;
  final String? ownerAvatarUrl;

  factory GithubRepo.fromJson(Map<String, dynamic> json) {
    final ownerMap = json['owner'] is Map ? json['owner'] as Map : const {};
    return GithubRepo(
      id: (json['id'] as num?)?.toInt() ?? 0,
      fullName: (json['full_name'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      owner: (ownerMap['login'] ?? '').toString(),
      description: (json['description'] as String?)?.trim(),
      isPrivate: json['private'] == true,
      language: json['language']?.toString(),
      stars: (json['stargazers_count'] as num?)?.toInt() ?? 0,
      forks: (json['forks_count'] as num?)?.toInt() ?? 0,
      openIssues: (json['open_issues_count'] as num?)?.toInt() ?? 0,
      defaultBranch: (json['default_branch'] ?? 'main').toString(),
      cloneUrl: (json['clone_url'] ?? '').toString(),
      htmlUrl: (json['html_url'] ?? '').toString(),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
      ownerAvatarUrl: ownerMap['avatar_url']?.toString(),
    );
  }
}

/// Issue или pull request GitHub.
class GithubIssue {
  GithubIssue({
    required this.number,
    required this.title,
    required this.author,
    required this.isPullRequest,
    this.createdAt,
    required this.comments,
    required this.htmlUrl,
  });

  final int number;
  final String title;
  final String author;
  final bool isPullRequest;
  final DateTime? createdAt;
  final int comments;
  final String htmlUrl;

  factory GithubIssue.fromJson(Map<String, dynamic> json) {
    final userMap = json['user'] is Map ? json['user'] as Map : const {};
    return GithubIssue(
      number: (json['number'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      author: (userMap['login'] ?? '').toString(),
      isPullRequest: json['pull_request'] != null,
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
      comments: (json['comments'] as num?)?.toInt() ?? 0,
      htmlUrl: (json['html_url'] ?? '').toString(),
    );
  }
}

/// Клиент REST API GitHub (api.github.com).
class GithubApi {
  GithubApi({String? token, this.refreshToken, http.Client? client})
    : token = (token ?? '').trim(),
      _client = client ?? http.Client();

  String token;

  /// Обновляет access-токен и возвращает новый (или null, если не вышло).
  /// Вызывается один раз при ответе 401.
  final Future<String?> Function()? refreshToken;

  final http.Client _client;
  bool _refreshTried = false;

  static const String _base = 'https://api.github.com';

  Map<String, String> get _headers => {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
    'User-Agent': 'BeaverGit-Android',
    if (token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  Uri _uri(String path, [Map<String, String>? query]) {
    final uri = Uri.parse(path.startsWith('http') ? path : '$_base$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: {...uri.queryParameters, ...query});
  }

  Future<dynamic> _get(String path, {Map<String, String>? query}) async {
    var response = await _send(path, query);
    // Токен мог истечь (OAuth-токены живут 8 ч) — обновляем и пробуем ещё раз.
    if (response.statusCode == 401 && refreshToken != null && !_refreshTried) {
      _refreshTried = true;
      String? next;
      try {
        next = await refreshToken!.call();
      } catch (_) {
        next = null;
      }
      if (next != null && next.isNotEmpty && next != token) {
        token = next;
        response = await _send(path, query);
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      try {
        return jsonDecode(utf8.decode(response.bodyBytes));
      } catch (_) {
        throw GithubApiException(
          response.statusCode,
          'Некорректный ответ GitHub',
        );
      }
    }
    String message = '';
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body is Map && body['message'] != null) {
        message = body['message'].toString();
      }
    } catch (_) {}
    throw GithubApiException(
      response.statusCode,
      _friendly(response.statusCode, message),
    );
  }

  /// GET с повторами на сетевых сбоях и 5xx.
  Future<http.Response> _send(String path, Map<String, String>? query) async {
    http.Response? resp;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        resp = await _client
            .get(_uri(path, query), headers: _headers)
            .timeout(const Duration(seconds: 20));
      } catch (e) {
        resp = null;
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(seconds: 2));
          continue;
        }
        throw GithubApiException(0, 'Нет связи с GitHub: проверьте интернет');
      }
      if (resp.statusCode >= 500 && attempt == 0) {
        await Future<void>.delayed(const Duration(seconds: 2));
        continue;
      }
      break;
    }
    return resp!;
  }

  static String _friendly(int status, String message) {
    switch (status) {
      case 401:
        return 'Токен GitHub истёк или отозван — войдите заново';
      case 403:
        if (message.toLowerCase().contains('rate limit')) {
          return 'Превышен лимит запросов GitHub. Попробуйте позже или войдите с токеном.';
        }
        return 'Доступ запрещён${message.isEmpty ? '' : ': $message'}';
      case 404:
        return 'Не найдено на GitHub';
      default:
        return 'Ошибка GitHub (HTTP $status)${message.isEmpty ? '' : ': $message'}';
    }
  }

  /// GET /user — проверка токена и данные аккаунта.
  Future<GithubUser> getUser() async {
    if (token.isEmpty) {
      throw GithubApiException(401, 'Сначала укажите токен GitHub');
    }
    final data = await _get('/user');
    if (data is! Map<String, dynamic>) {
      throw GithubApiException(0, 'Неожиданный ответ GitHub');
    }
    return GithubUser.fromJson(data);
  }

  List<GithubRepo> _parseRepoList(dynamic data, String key) {
    final list = data is Map ? data[key] : data;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => GithubRepo.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }

  /// GET /user/repos — репозитории пользователя (свежие сверху).
  Future<List<GithubRepo>> listMyRepos({int page = 1, int perPage = 40}) async {
    final data = await _get(
      '/user/repos',
      query: {
        'affiliation': 'owner,collaborator,organization_member',
        'sort': 'updated',
        'direction': 'desc',
        'per_page': '$perPage',
        'page': '$page',
      },
    );
    return _parseRepoList(data, '');
  }

  /// GET /search/repositories — поиск публичных репозиториев.
  Future<List<GithubRepo>> searchRepos(
    String query, {
    int page = 1,
    int perPage = 30,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final data = await _get(
      '/search/repositories',
      query: {
        'q': q,
        'sort': 'stars',
        'order': 'desc',
        'per_page': '$perPage',
        'page': '$page',
      },
    );
    return _parseRepoList(data, 'items');
  }

  /// GET /repos/{owner}/{repo}/readme — текст README (или null, если его нет).
  Future<String?> getReadme(String fullName) async {
    try {
      final data = await _get('/repos/$fullName/readme');
      if (data is Map && data['content'] != null) {
        final raw = data['content'].toString().replaceAll(RegExp(r'\s'), '');
        return utf8.decode(base64.decode(raw), allowMalformed: true);
      }
      return null;
    } on GithubApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// GET /repos/{owner}/{repo}/issues — открытые issues и pull requests.
  Future<List<GithubIssue>> getIssues(
    String fullName, {
    int perPage = 30,
  }) async {
    final data = await _get(
      '/repos/$fullName/issues',
      query: {'state': 'open', 'per_page': '$perPage'},
    );
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => GithubIssue.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false);
  }
}
