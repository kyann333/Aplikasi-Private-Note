import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

class ThemeController {
  ThemeController._();

  static final ThemeController instance = ThemeController._();

  final ValueNotifier<ThemeMode> themeMode =
      ValueNotifier<ThemeMode>(ThemeMode.system);

  final ValueNotifier<Uint8List?> backgroundImageBytes =
      ValueNotifier<Uint8List?>(null);

  final ImagePicker _picker = ImagePicker();

  void setThemeMode(ThemeMode mode) {
    themeMode.value = mode;
  }

  Future<void> pickBackgroundImage() async {
    final XFile? picked = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1920,
      maxHeight: 1920,
      imageQuality: 85,
    );

    if (picked == null) return;

    final bytes = await picked.readAsBytes();
    backgroundImageBytes.value = bytes;
  }

  void clearBackgroundImage() {
    backgroundImageBytes.value = null;
  }
}