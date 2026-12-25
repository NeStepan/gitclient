import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/format.dart';
import '../services/github_api.dart';
import '../services/github_oauth.dart';
import '../services/globals.dart';
import 'clone_page.dart';
import 'github_device_login_page.dart';
import 'repo_info_page.dart';

/// Вкладка GitHub: вход по Personal Access Token, свои репозитории и поиск.
class GithubPage extends StatefulWidget {
  const GithubPage({super.key});

  @override
  State<GithubPage> createState() => _GithubPageState();
}

class _GithubPageState extends State<GithubPage> {
  final TextEditingController _tokenCtrl = TextEditingController();
  final TextEditingController _searchCtrl = TextEditingController();

  // Вход
  bool _loginBusy = false;
  bool _manualLogin = false;
  String? _loginError;

  // Списки
  int _mode = 0; // 0 — мои репозитории, 1 — поиск
  List<GithubRepo> _repos = [];
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  int _page = 1;
  bool _hasMore = false;
  String _searchQuery = '';
  String _loadedForToken = '';
  String _listKind = 'mine'; // mine | search

  @override
  void initState() {
    super.initState();
    settingsStore.addListener(_onSettingsChanged);
    if (settingsStore.hasGithub) {
      _loadMine();
    }
  }

  @override
  void dispose() {
    settingsStore.removeListener(_onSettingsChanged);
    _tokenCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    if (!settingsStore.hasGithub) {
      setState(() {
        _repos = [];
        _loadedForToken = '';
        _error = null;
        _loading = false;
        _mode = 0;
        _searchQuery = '';
        _listKind = 'mine';
      });
      return;
    }
    if (_loadedForToken != settingsStore.githubToken) {
      _loadMine();
    } else {
      setState(() {});
    }
  }

  Future<void> _openOAuth() async {
    if (kGithubOAuthClientId.trim().isEmpty) {
      setState(() {
        _loginError = 'OAuth не настроен: не задан client_id приложения GitHub';
        _manualLogin = true;
      });
      return;
    }
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const GithubDeviceLoginPage()),
    );
  }

  Future<void> _openTokenPage() async {
    final uri = Uri.parse(
      'https://github.com/settings/tokens/new?scopes=repo,read:user&description=GitClient',
    );
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: uri.toString()));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не удалось открыть браузер — ссылка скопирована'),
        ),
      );
    }
  }

  Future<void> _login() async {
    final token = _tokenCtrl.text.trim();
    if (token.isEmpty) {
      setState(() => _loginError = 'Вставьте токен GitHub');
      return;
    }
    setState(() {
      _loginBusy = true;
      _loginError = null;
    });
    try {
      final api = GithubApi(token: token);
      final user = await api.getUser();
      await settingsStore.setGithub(
        token: token,
        login: user.login,
        avatarUrl: user.avatarUrl,
        name: user.name,
        email: user.email,
      );
      _tokenCtrl.clear();
      if (!mounted) return;
      setState(() => _loginBusy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loginBusy = false;
        _loginError = e is GithubApiException ? e.message : e.toString();
      });
    }
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из GitHub?'),
        content: const Text('Токен будет удалён с устройства.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await settingsStore.clearGithub();
    }
  }

  Future<void> _loadMine({bool more = false}) async {
    final token = settingsStore.githubToken;
    if (token.isEmpty) return;
    if (!more) {
      setState(() {
        _loading = true;
        _error = null;
        _repos = [];
        _page = 1;
        _listKind = 'mine';
        _loadedForToken = token;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final api = GithubApi(token: token);
      final nextPage = more ? _page + 1 : 1;
      final list = await api.listMyRepos(page: nextPage, perPage: 30);
      if (!mounted) return;
      setState(() {
        if (more) {
          final seen = _repos.map((r) => r.id).toSet();
          _repos = [..._repos, ...list.where((r) => !seen.contains(r.id))];
        } else {
          _repos = list;
        }
        _page = nextPage;
        _hasMore = list.length >= 30;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e is GithubApiException ? e.message : e.toString();
      });
    }
  }

  Future<void> _loadSearch({bool more = false}) async {
    final query = _searchQuery.trim();
    if (query.isEmpty) return;
    if (!more) {
      setState(() {
        _loading = true;
        _error = null;
        _repos = [];
        _page = 1;
        _listKind = 'search';
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final api = GithubApi(token: settingsStore.githubToken);
      final nextPage = more ? _page + 1 : 1;
      final list = await api.searchRepos(query, page: nextPage, perPage: 30);
      if (!mounted) return;
      setState(() {
        if (more) {
          final seen = _repos.map((r) => r.id).toSet();
          _repos = [..._repos, ...list.where((r) => !seen.contains(r.id))];
        } else {
          _repos = list;
        }
        _page = nextPage;
        _hasMore = list.length >= 30;
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = e is GithubApiException ? e.message : e.toString();
      });
    }
  }

  void _loadMore() {
    if (_loadingMore || _loading) return;
    if (_listKind == 'search') {
      _loadSearch(more: true);
    } else {
      _loadMine(more: true);
    }
  }

  void _openClone(GithubRepo repo) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ClonePage(initialUrl: repo.cloneUrl, initialName: repo.name),
      ),
    );
  }

  void _openInfo(GithubRepo repo) {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => RepoInfoPage(repo: repo)));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settingsStore,
      builder: (context, _) {
        if (!settingsStore.hasGithub) return _buildLogin(context);
        return _buildMain(context);
      },
    );
  }

  Widget _buildLogin(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('GitHub')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Icon(Icons.code, size: 32, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Подключение GitHub',
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'С токеном доступны ваши репозитории (включая приватные), поиск '
            'по GitHub и клонирование приватных репозиториев по HTTPS. '
            'Без токена доступны поиск публичных репозиториев и клонирование по '
            'прямой ссылке.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _loginBusy ? null : _openOAuth,
            icon: const Icon(Icons.open_in_browser),
            label: const Text('Войти через GitHub'),
          ),
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: () => setState(() => _manualLogin = !_manualLogin),
              child: Text(
                _manualLogin
                    ? 'Скрыть вход по токену'
                    : 'Войти по токену вручную',
              ),
            ),
          ),
          if (_loginError != null) ...[
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline,
                      color: theme.colorScheme.onErrorContainer,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _loginError!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_manualLogin) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _tokenCtrl,
              obscureText: true,
              enabled: !_loginBusy,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Personal Access Token',
                hintText: 'ghp_… или github_pat_…',
                prefixIcon: Icon(Icons.key),
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _login(),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _openTokenPage,
                icon: const Icon(Icons.open_in_browser),
                label: const Text('Создать токен на сайте GitHub'),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _loginBusy ? null : _login,
              icon: _loginBusy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: Text(_loginBusy ? 'Проверка токена…' : 'Войти по токену'),
            ),
          ],
          const SizedBox(height: 24),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Где взять токен', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  const Text('1. github.com → Settings → Developer settings.'),
                  const Text(
                    '2. Personal access tokens → Tokens (classic) или Fine-grained.',
                  ),
                  const Text(
                    '3. Права: для classic — «repo»; для fine-grained — доступ к нужным репозиториям с Contents: Read and write.',
                  ),
                  const SizedBox(height: 8),
                  const SelectableText('https://github.com/settings/tokens'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMain(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('GitHub'),
        actions: [
          IconButton(
            tooltip: 'Выйти из GitHub',
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      body: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundImage: settingsStore.githubAvatar.isNotEmpty
                  ? NetworkImage(settingsStore.githubAvatar)
                  : null,
              child: settingsStore.githubAvatar.isEmpty
                  ? const Icon(Icons.person)
                  : null,
            ),
            title: Text('@${settingsStore.githubLogin}'),
            subtitle: const Text('GitHub подключён'),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment<int>(
                  value: 0,
                  icon: Icon(Icons.person_outline),
                  label: Text('Мои'),
                ),
                ButtonSegment<int>(
                  value: 1,
                  icon: Icon(Icons.search),
                  label: Text('Поиск'),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (selection) {
                final mode = selection.first;
                setState(() => _mode = mode);
                if (mode == 0) {
                  if (_listKind != 'mine') _loadMine();
                } else if (_searchQuery.isNotEmpty) {
                  _loadSearch();
                }
              },
            ),
          ),
          if (_mode == 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                controller: _searchCtrl,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Поиск репозиториев, например: flutter websocket',
                  prefixIcon: const Icon(Icons.search),
                  border: const OutlineInputBorder(),
                  isDense: true,
                  suffixIcon: IconButton(
                    tooltip: 'Найти',
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: () {
                      _searchQuery = _searchCtrl.text.trim();
                      _loadSearch();
                    },
                  ),
                ),
                onSubmitted: (value) {
                  _searchQuery = value.trim();
                  _loadSearch();
                },
              ),
            ),
          if (_error != null)
            Container(
              width: double.infinity,
              color: theme.colorScheme.errorContainer,
              padding: const EdgeInsets.all(12),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.onErrorContainer),
              ),
            ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(child: _buildList(context)),
        ],
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final theme = Theme.of(context);
    if (_repos.isEmpty) {
      if (_loading) {
        return const Center(child: CircularProgressIndicator());
      }
      final hint = _mode == 1
          ? (_searchQuery.isEmpty
                ? 'Введите запрос и нажмите «Найти»'
                : 'Ничего не найдено')
          : (_listKind == 'search'
                ? 'Ничего не найдено'
                : 'У вас пока нет репозиториев на GitHub');
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            hint,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        if (_listKind == 'search') {
          await _loadSearch();
        } else {
          await _loadMine();
        }
      },
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
        itemCount: _repos.length + (_hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _repos.length) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Center(
                child: _loadingMore
                    ? const CircularProgressIndicator()
                    : OutlinedButton(
                        onPressed: _loadMore,
                        child: const Text('Загрузить ещё'),
                      ),
              ),
            );
          }
          final repo = _repos[index];
          return _RepoCard(
            repo: repo,
            onTap: () => _openInfo(repo),
            onClone: () => _openClone(repo),
          );
        },
      ),
    );
  }
}

class _RepoCard extends StatelessWidget {
  const _RepoCard({
    required this.repo,
    required this.onTap,
    required this.onClone,
  });

  final GithubRepo repo;
  final VoidCallback onTap;
  final VoidCallback onClone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = <String>[
      if (repo.language != null && repo.language!.isNotEmpty) repo.language!,
      '★ ${repo.stars}',
      if (repo.updatedAt != null) fmtDate(repo.updatedAt!),
    ].join('  •  ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(
          repo.isPrivate ? Icons.lock_outline : Icons.book_outlined,
        ),
        title: Text(
          repo.fullName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (repo.description != null && repo.description!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  repo.description!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                meta,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        isThreeLine: true,
        onTap: onTap,
        trailing: IconButton(
          tooltip: 'Клонировать',
          icon: const Icon(Icons.download),
          onPressed: onClone,
        ),
      ),
    );
  }
}
