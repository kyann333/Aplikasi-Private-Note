import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// State tema dan wallpaper global dalam memori; keduanya tidak disimpan permanen.
class ThemeController {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  // UI mendengarkan nilai ini agar tampilan segera diperbarui.
  final ValueNotifier<ThemeMode> themeMode = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );

  final ValueNotifier<Uint8List?> backgroundImageBytes =
      ValueNotifier<Uint8List?>(null);

  final ImagePicker _picker = ImagePicker();

  void setThemeMode(ThemeMode mode) {
    themeMode.value = mode;
  }

  Future<Uint8List?> pickImageBytes() async {
    final XFile? picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );

    if (picked == null) return null;

    return picked.readAsBytes();
  }

  Future<void> pickBackgroundImage() async {
    final bytes = await pickImageBytes();
    if (bytes == null) return;

    backgroundImageBytes.value = bytes;
  }

  void clearBackgroundImage() {
    backgroundImageBytes.value = null;
  }
}
