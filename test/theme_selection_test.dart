import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privatenote_rmf_pab1_project/controllers/theme_controller.dart';
import 'package:privatenote_rmf_pab1_project/main.dart';
import 'package:privatenote_rmf_pab1_project/theme/app_theme.dart';

void main() {
  testWidgets('theme selection updates the home screen background', (
    tester,
  ) async {
    ThemeController.instance.setThemeMode(ThemeMode.dark);
    await tester.pumpWidget(const PrivateNote());
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
      AppTheme.lightTheme.scaffoldBackgroundColor,
    );
  });

  testWidgets('wallpaper is displayed without dimming or star decoration', (
    tester,
  ) async {
    final controller = ThemeController.instance;
    controller.setThemeMode(ThemeMode.dark);
    controller.backgroundImageBytes.value = Uint8List.fromList(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l0sAAAAASUVORK5CYII=',
      ),
    );
    addTearDown(() {
      controller.clearBackgroundImage();
      controller.setThemeMode(ThemeMode.system);
    });

    await tester.pumpWidget(const PrivateNote());
    await tester.pump();

    final backgroundStack = tester.widget<Stack>(find.byType(Stack).first);
    final backgroundImage = backgroundStack.children.whereType<Image>().single;

    expect(backgroundStack.fit, StackFit.expand);
    expect(backgroundImage.fit, BoxFit.cover);
    expect(backgroundStack.children.whereType<CustomPaint>(), isEmpty);
    expect(backgroundStack.children.whereType<IgnorePointer>(), isEmpty);
  });
}
