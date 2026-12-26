import 'dart:convert';

import 'package:http/http.dart' as http;

/// client_id отдельного OAuth-приложения GitHub (создано как «GitClient»,
/// приложение в BeaverGit)
/// (Device Flow включён в его настройках на github.com).
///
/// Можно переопределить при сборке:
/// `flutter build apk --dart-define=GITHUB_OAUTH_CLIENT_ID=...`
const String kGithubOAuthClientId = String.fromEnvironment(
  'GITHUB_OAUTH_CLIENT_ID',
  defaultValue: 'Ov23liIeDAlF72DInXE0',
);

/// Ответ GitHub на запрос кода устройства.
class DeviceCode {
  DeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresIn,
    required this.interval,
    required this.expiresAt,
  });

  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int expiresIn;

  /// Интервал опроса в секундах.
  final int interval;
  final DateTime expiresAt;
}

/// Результат опроса токена.
sealed class DeviceTokenStatus {
  const DeviceTokenStatus();
}

class DeviceTokenPending extends DeviceTokenStatus {
  const DeviceTokenPending();
}

class DeviceTokenSlowDown extends DeviceTokenStatus {
  const DeviceTokenSlowDown(this.interval);
  final int interval;
}

class DeviceTokenSuccess extends DeviceTokenStatus {
  const DeviceTokenSuccess(this.token, {this.refreshToken, this.expiresIn});
  final String token;

  /// Приходит, если у OAuth-приложения включены истекающие токены
  /// (или запрошен scope `offline_access`).
  final String? refreshToken;

  /// Срок жизни access-токена в секундах.
  final int? expiresIn;
}

class DeviceTokenFailure extends DeviceTokenStatus {
  const DeviceTokenFailure(this.message);
  final String message;
}

class GithubOAuthException implements Exception {
  GithubOAuthException(this.message, {this.code});
  final String message;

  /// Код ошибки GitHub (`bad_refresh_token`, `access_denied`, …), если был.
  final String? code;

  @override
  String toString() => message;
}

/// Вход через GitHub по OAuth Device Flow (без client_secret):
/// приложение получает код, пользователь подтверждает его на
/// github.com/login/device, приложение опрашивает токен.
class GithubOAuthClient {
  GithubOAuthClient({this.clientId = kGithubOAuthClientId, http.Client? client})
    : _client = client ?? http.Client();

  final String clientId;
  final http.Client _client;

  /// [offline_access] нужен, чтобы GitHub выдавал refresh_token даже без
  /// включённых «истекающих» токенов в настройках OAuth-приложения.
  Future<DeviceCode> requestDeviceCode({
    String scope = 'repo read:user offline_access',
  }) async {
    final id = clientId.trim();
    if (id.isEmpty) {
      throw GithubOAuthException(
        'OAuth не настроен: не задан client_id приложения GitHub',
      );
    }
    http.Response resp;
    try {
      resp = await _client
          .post(
            Uri.parse('https://github.com/login/device/code'),
            headers: const {'Accept': 'application/json'},
            body: {'client_id': id, 'scope': scope},
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw GithubOAuthException('Нет связи с GitHub: проверьте интернет');
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw GithubOAuthException(
        'Некорректный ответ GitHub (HTTP ${resp.statusCode})',
      );
    }
    final error = data['error']?.toString();
    if (error != null ||
        resp.statusCode != 200 ||
        data['device_code'] == null) {
      throw GithubOAuthException(
        _describe(
          error ?? 'http_${resp.statusCode}',
          data['error_description']?.toString(),
        ),
      );
    }
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 900;
    var interval = (data['interval'] as num?)?.toInt() ?? 5;
    if (interval < 1) interval = 5;
    return DeviceCode(
      deviceCode: data['device_code'].toString(),
      userCode: data['user_code'].toString(),
      verificationUri:
          (data['verification_uri'] ?? 'https://github.com/login/device')
              .toString(),
      expiresIn: expiresIn,
      interval: interval,
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
    );
  }

  /// Один опрос токена. Бросает [GithubOAuthException] при сетевой ошибке.
  Future<DeviceTokenStatus> pollToken(String deviceCode) async {
    http.Response resp;
    try {
      resp = await _client
          .post(
            Uri.parse('https://github.com/login/oauth/access_token'),
            headers: const {'Accept': 'application/json'},
            body: {
              'client_id': clientId.trim(),
              'device_code': deviceCode,
              'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
            },
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw GithubOAuthException('Нет связи с GitHub: проверьте интернет');
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw GithubOAuthException(
        'Некорректный ответ GitHub (HTTP ${resp.statusCode})',
      );
    }
    final token = data['access_token']?.toString() ?? '';
    if (token.isNotEmpty) {
      return DeviceTokenSuccess(
        token,
        refreshToken: _nonEmpty(data['refresh_token']),
        expiresIn: (data['expires_in'] as num?)?.toInt(),
      );
    }
    final error = data['error']?.toString() ?? '';
    if (error == 'authorization_pending') return const DeviceTokenPending();
    if (error == 'slow_down') {
      final iv = (data['interval'] as num?)?.toInt() ?? 10;
      return DeviceTokenSlowDown(iv < 5 ? 10 : iv);
    }
    return DeviceTokenFailure(
      _describe(
        error.isEmpty ? 'http_${resp.statusCode}' : error,
        data['error_description']?.toString(),
      ),
    );
  }

  /// Обновление пары токенов по refresh_token.
  ///
  /// Токены, выданные device flow, обновляются без client_secret.
  /// Старый refresh_token и старый access_token после обмена недействительны —
  /// новый refresh_token обязательно нужно сохранить.
  Future<DeviceTokenSuccess> refreshAccessToken(String refreshToken) async {
    http.Response resp;
    try {
      resp = await _client
          .post(
            Uri.parse('https://github.com/login/oauth/access_token'),
            headers: const {'Accept': 'application/json'},
            body: {
              'client_id': clientId.trim(),
              'grant_type': 'refresh_token',
              'refresh_token': refreshToken,
            },
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw GithubOAuthException('Нет связи с GitHub: проверьте интернет');
    }
    Map<String, dynamic> data;
    try {
      data = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
    } catch (_) {
      throw GithubOAuthException(
        'Некорректный ответ GitHub (HTTP ${resp.statusCode})',
      );
    }
    final token = data['access_token']?.toString() ?? '';
    if (token.isNotEmpty) {
      return DeviceTokenSuccess(
        token,
        refreshToken: _nonEmpty(data['refresh_token']) ?? refreshToken,
        expiresIn: (data['expires_in'] as num?)?.toInt(),
      );
    }
    final error = data['error']?.toString() ?? '';
    throw GithubOAuthException(
      _describe(
        error.isEmpty ? 'http_${resp.statusCode}' : error,
        data['error_description']?.toString(),
      ),
      code: error.isEmpty ? null : error,
    );
  }

  static String? _nonEmpty(Object? value) {
    final s = value?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  static String _describe(String error, String? description) {
    switch (error) {
      case 'device_flow_disabled':
        return 'В настройках приложения GitHub не включён Device Flow';
      case 'bad_refresh_token':
      case 'invalid_grant':
        return 'Сессия GitHub истекла — войдите заново';
      case 'unauthorized_client':
      case 'incorrect_client_credentials':
        return 'Неверный client_id OAuth-приложения';
      case 'access_denied':
        return 'Вход отклонён на сайте GitHub';
      case 'expired_token':
        return 'Код подтверждения истёк — начните вход заново';
      case 'unsupported_grant_type':
      case 'incorrect_device_code':
        return 'GitHub отклонил код подтверждения';
      default:
        if (description != null && description.trim().isNotEmpty) {
          return description.trim();
        }
        return 'Ошибка GitHub: $error';
    }
  }
}
