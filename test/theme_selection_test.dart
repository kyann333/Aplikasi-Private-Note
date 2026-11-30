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
}
