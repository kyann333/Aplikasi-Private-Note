import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privatenote_rmf_pab1_project/controllers/theme_controller.dart';
import 'package:privatenote_rmf_pab1_project/main.dart';
import 'package:privatenote_rmf_pab1_project/screens/halaman_editor_catatan.dart';

Color _editorBackground(WidgetTester tester) {
  final editorStack = tester.widget<Stack>(
    find
        .descendant(
          of: find.byType(HalamanEditorScreen),
          matching: find.byType(Stack),
        )
        .first,
  );
  return (editorStack.children.first as ColoredBox).color;
}

void main() {
  testWidgets('appearance mode is saved per note, independent of home theme', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final controller = ThemeController.instance;
    controller.setThemeMode(ThemeMode.light);
    addTearDown(() => controller.setThemeMode(ThemeMode.system));

    await tester.pumpWidget(const PrivateNote());
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.text('judul note 1')).style?.color,
      const Color(0xFFF3EFEA),
    );
    await tester.tap(find.text('judul note 1'));
    await tester.pumpAndSettle();
    expect(_editorBackground(tester), const Color(0xFF070707));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(_editorBackground(tester), const Color(0xFFF8F9FA));
    expect(controller.themeMode.value, ThemeMode.light);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('judul note 1')).style?.color,
      const Color(0xFF24211D),
    );
    await tester.tap(find.text('judul note 1'));
    await tester.pumpAndSettle();
    expect(_editorBackground(tester), const Color(0xFFF8F9FA));

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('judul note 2'));
    await tester.pumpAndSettle();
    expect(_editorBackground(tester), const Color(0xFF070707));

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('judul note 2')).style?.color,
      const Color(0xFFF3EFEA),
    );
  });
}
