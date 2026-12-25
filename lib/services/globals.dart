import 'github_api.dart';
import 'store.dart';

/// Глобальные хранилища (загружаются в main() до runApp).
final SettingsStore settingsStore = SettingsStore();
final ReposStore reposStore = ReposStore();

/// API-клиент с автообновлением OAuth-токена: при 401 просит [settingsStore]
/// обновить токен и повторяет запрос.
GithubApi githubApiFromSettings() => GithubApi(
  token: settingsStore.githubToken,
  refreshToken: () async {
    final ok = await settingsStore.refreshGithubToken();
    return ok ? settingsStore.githubToken : null;
  },
);
