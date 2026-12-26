# BeaverGit

Git-клиент для Android на Flutter: клонирует репозитории в папку, выбранную на
устройстве, и интегрирован с GitHub.

## Возможности

- Клонирование любого git-репозитория (HTTPS) в выбранную папку устройства:
  встроенный файловый менеджер папок (реальные пути через `dart:io`), запрос
  доступа «Ко всем файлам» на Android 11+.
- Список локальных репозиториев на главном экране (хранится в
  `SharedPreferences`), удаление из списка или с диска. У каждого репозитория
  можно выбрать свою иконку (18 вариантов) и цвет (12 цветов + цвет темы).
- Экран репозитория: текущая ветка, `git status` (изменённые/новые/удалённые
  файлы), история коммитов, коммит всех изменений, `pull` (fast-forward или
  rebase с отчётом о конфликтах), `push`, переключение и создание веток.
- Коммит открывается по тапу в истории: сообщение, автор, дата, статистика
  (+/−), список изменённых файлов, у каждого — унифицированный diff с
  подсветкой строк. Картинки (png/jpg/gif/webp/bmp) показываются превью
  «До/После» вместо патча, бинарные и слишком большие файлы помечаются.
- Предпросмотр текущих изменений: тап по файлу в разделе «Изменения» открывает
  diff рабочей копии относительно HEAD (или превью картинки).
- GitHub: вход через сайт по OAuth Device Flow (кнопка «Войти через GitHub»:
  приложение показывает код, открывает github.com/login/device и ждёт
  подтверждения) или вручную по Personal Access Token (есть кнопка создания
  токена на сайте с готовыми правами). Токен хранится в `SharedPreferences`,
  даёт список своих репозиториев (включая приватные), поиск по GitHub,
  карточку с README и issues/PR и клонирование в один тап. Токен отправляется
  только на `github.com` (Basic auth для HTTPS-clone).
- Вход через сайт работает по OAuth Device Flow отдельного OAuth-приложения
  GitHub «GitClient» (название приложения на сайте GitHub; Device Flow
  включён в его настройках); client_id
  `Ov23liIeDAlF72DInXE0` прописан по умолчанию и переопределяется при сборке:
  `--dart-define=GITHUB_OAUTH_CLIENT_ID=...`.
- Чистый Dart-движок [`dargit`](https://pub.dev/packages/dargit) — без
  нативного git и FFI, поэтому работает на Android без Termux.

## Структура

- `lib/services/git_ops.dart` — обёртка над dargit: clone (с retry при сетевых
  сбоях), pull, push, status, log, ветки, коммиты, детали коммита.
- `lib/services/diff.dart` — Myers-diff и унифицированный патч (чистый Dart).
- `lib/services/github_api.dart` — REST-клиент GitHub API.
- `lib/services/store.dart` — настройки и список репозиториев.
- `lib/pages/` — экраны: репозитории, клонирование, репозиторий, коммит
  (изменения файлов), GitHub, карточка репозитория GitHub, выбор папки,
  настройки.
- `android/` — Android-проект; `su.pssx.gitclient`, arm64-v8a.

## Сборка

APK собирается в GitHub Actions (`.github/workflows/build.yml`): Flutter
3.50.4, Java 21, `flutter build apk --release --target-platform android-arm64`,
release-подпись из секретов, затем APK отправляется в Telegram.

Локально нужен Flutter SDK ≥ 3.47:

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
```