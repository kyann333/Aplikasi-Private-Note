import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:privatenote_rmf_pab1_project/controllers/theme_controller.dart';
import 'package:privatenote_rmf_pab1_project/screens/halaman_editor_catatan.dart';

void main() {
  testWidgets('editor uses and returns its own note background', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final controller = ThemeController.instance;
    controller.setThemeMode(ThemeMode.light);
    controller.clearBackgroundImage();
    addTearDown(() {
      controller.clearBackgroundImage();
      controller.setThemeMode(ThemeMode.system);
    });
    final noteBackground = Uint8List.fromList(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/l0sAAAAASUVORK5CYII=',
      ),
    );
    NoteEditorResult? result;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await Navigator.push<NoteEditorResult>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => HalamanEditorScreen(
                      isEditing: true,
                      initialBackgroundImageBytes: noteBackground,
                      initialAppearanceMode: ThemeMode.dark,
                    ),
                  ),
                );
              },
              child: const Text('Open note'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open note'));
    await tester.pumpAndSettle();

    Color editorBackgroundColor() =>
        (tester.widget<Stack>(find.byType(Stack).first).children.first
                as ColoredBox)
            .color;

    final image = tester.widget<Image>(find.byType(Image).first);
    expect(image.fit, BoxFit.cover);
    expect((image.image as MemoryImage).bytes, noteBackground);
    expect(editorBackgroundColor(), const Color(0xFF070707));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Ganti latar belakang'), findsOneWidget);
    expect(find.text('Hapus latar belakang'), findsOneWidget);
    expect(find.text('Tandai tersimpan'), findsOneWidget);

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(editorBackgroundColor(), const Color(0xFFF8F9FA));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(editorBackgroundColor(), const Color(0xFF070707));

    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tandai tersimpan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(result?.backgroundImageBytes, noteBackground);
    expect(result?.appearanceMode, ThemeMode.system);
    expect(controller.backgroundImageBytes.value, isNull);
    expect(controller.themeMode.value, ThemeMode.light);
  });
}
