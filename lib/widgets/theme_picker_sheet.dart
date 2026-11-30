import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../controllers/theme_controller.dart';
import 'theme_selector.dart';

/// Membuka kontrol mode tema global dan gambar wallpaper dalam memori.
Future<void> showThemePickerSheet(BuildContext context) {
  final controller = ThemeController.instance;

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tema Latar Belakang',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<Uint8List?>(
                valueListenable: controller.backgroundImageBytes,
                builder: (context, imageBytes, _) {
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Flexible(
                        child: ThemeSelector(),
                      ),
                      const SizedBox(width: 8),
                      Tooltip(
                        message: imageBytes == null
                            ? 'Pilih Gambar Latar'
                            : 'Ganti Gambar Latar',
                        child: IconButton.filledTonal(
                          onPressed: () async {
                            await controller.pickBackgroundImage();
                          },
                          icon: Icon(
                            imageBytes == null
                                ? Icons.image_outlined
                                : Icons.photo_library_outlined,
                          ),
                        ),
                      ),
                      if (imageBytes != null) ...[
                        const SizedBox(width: 4),
                        Tooltip(
                          message: 'Hapus Gambar Latar',
                          child: IconButton(
                            onPressed: () {
                              controller.clearBackgroundImage();
                            },
                            icon: const Icon(Icons.delete_outline),
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}