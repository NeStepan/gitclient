import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gitclient/main.dart';
import 'package:gitclient/pages/github_device_login_page.dart';
import 'package:gitclient/services/globals.dart';

void main() {
  testWidgets('smoke: вкладки, клонирование, настройки рендерятся', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await settingsStore.load();
    await reposStore.load();

    await tester.pumpWidget(const GitClientApp());
    await tester.pumpAndSettle();
    expect(find.text('Пока нет репозиториев'), findsOneWidget);

    // Вкладка GitHub (без токена — экран входа).
    await tester.tap(find.text('GitHub'));
    await tester.pumpAndSettle();
    expect(find.text('Подключение GitHub'), findsOneWidget);

    // Вкладка настроек.
    await tester.tap(find.text('Настройки'));
    await tester.pumpAndSettle();
    expect(find.text('АВТОР КОММИТОВ'), findsOneWidget);

    // Назад к репозиториям, экран клонирования.
    await tester.tap(find.text('Репозитории'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Клонировать репозиторий'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(AppBar, 'Клонировать репозиторий'),
      findsOneWidget,
    );

    // Имя папки подставляется из URL.
    await tester.enterText(
      find.byType(TextField).first,
      'https://github.com/NeStepan/gitclient.git',
    );
    await tester.pump();
    expect(find.textContaining('/gitclient'), findsWidgets);
  });

  testWidgets('device-flow: без сети показывает ошибку и «Повторить»', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: GithubDeviceLoginPage()));
    await tester.pumpAndSettle();
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('Вход через GitHub'), findsOneWidget);
  });
}
