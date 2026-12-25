import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/github_api.dart';
import '../services/github_oauth.dart';
import '../services/globals.dart';

/// Вход через сайт GitHub (OAuth Device Flow): показывает код, открывает
/// браузер, ждёт подтверждения и сохраняет токен.
class GithubDeviceLoginPage extends StatefulWidget {
  const GithubDeviceLoginPage({super.key});

  @override
  State<GithubDeviceLoginPage> createState() => _GithubDeviceLoginPageState();
}

class _GithubDeviceLoginPageState extends State<GithubDeviceLoginPage> {
  final GithubOAuthClient _oauth = GithubOAuthClient();

  DeviceCode? _code;
  String? _error;
  bool _starting = true;
  bool _finishing = false;
  int _interval = 5;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _timer?.cancel();
    setState(() {
      _starting = true;
      _error = null;
      _code = null;
      _finishing = false;
    });
    try {
      final code = await _oauth.requestDeviceCode();
      if (!mounted) return;
      setState(() {
        _code = code;
        _starting = false;
        _interval = code.interval;
      });
      _schedulePoll();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e is GithubOAuthException ? e.message : e.toString();
      });
    }
  }

  void _schedulePoll() {
    _timer?.cancel();
    _timer = Timer(Duration(seconds: _interval), _poll);
  }

  Future<void> _poll() async {
    final code = _code;
    if (code == null || _finishing || !mounted) return;
    if (DateTime.now().isAfter(code.expiresAt)) {
      setState(() {
        _error = 'Код подтверждения истёк. Начните вход заново.';
        _code = null;
      });
      return;
    }
    try {
      final status = await _oauth.pollToken(code.deviceCode);
      if (!mounted) return;
      if (status is DeviceTokenSuccess) {
        setState(() => _finishing = true);
        await _finishLogin(status);
        return;
      }
      if (status is DeviceTokenSlowDown) {
        _interval = status.interval;
      } else if (status is DeviceTokenFailure) {
        setState(() {
          _error = status.message;
          _code = null;
        });
        return;
      }
      _schedulePoll();
    } catch (_) {
      // Сетевой сбой — пробуем ещё раз через интервал.
      _schedulePoll();
    }
  }

  Future<void> _finishLogin(DeviceTokenSuccess token) async {
    try {
      final user = await GithubApi(token: token.token).getUser();
      await settingsStore.setGithub(
        token: token.token,
        login: user.login,
        avatarUrl: user.avatarUrl,
        name: user.name,
        email: user.email,
        refreshToken: token.refreshToken,
        expiresIn: token.expiresIn,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _error = e is GithubApiException ? e.message : e.toString();
        _code = null;
      });
    }
  }

  Future<void> _openBrowser() async {
    final code = _code;
    if (code == null) return;
    final uri = Uri.tryParse(code.verificationUri);
    if (uri == null) return;
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: code.verificationUri));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось открыть браузер — ссылка скопирована'),
        ),
      );
    }
  }

  Future<void> _copyCode() async {
    final code = _code;
    if (code == null) return;
    await Clipboard.setData(ClipboardData(text: code.userCode));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Код ${code.userCode} скопирован')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Вход через GitHub')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: _starting
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Запрос кода у GitHub…'),
                  ],
                ),
              )
            : _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.error_outline,
                      size: 56,
                      color: theme.colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _start,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Повторить'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Назад'),
                    ),
                  ],
                ),
              )
            : _code != null
            ? ListView(
                children: [
                  Text(
                    '1. Откройте страницу GitHub в браузере и введите код:',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              _code!.userCode,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold,
                                letterSpacing: 4,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Скопировать код',
                            icon: const Icon(Icons.copy),
                            onPressed: _copyCode,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _finishing ? null : _openBrowser,
                    icon: const Icon(Icons.open_in_browser),
                    label: const Text('Открыть github.com/login/device'),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: SelectableText(
                      _code!.verificationUri,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          _finishing
                              ? 'Сохраняем аккаунт…'
                              : 'Ожидание подтверждения в браузере…',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'После подтверждения вход произойдёт автоматически. '
                    'Код действует ${(_code!.expiresIn / 60).ceil()} мин.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Отменить'),
                    ),
                  ),
                ],
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}
