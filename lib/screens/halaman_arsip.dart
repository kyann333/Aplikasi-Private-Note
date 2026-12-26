import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../controllers/theme_controller.dart';
import '../widgets/theme_picker_sheet.dart';
import 'halaman_beranda.dart' show NoteItem;

class HalamanArsipScreen extends StatefulWidget {
  const HalamanArsipScreen({
    super.key,
    required this.notes,
    required this.onOpen,
    required this.onRestore,
    required this.onDelete,
  });

  final List<NoteItem> Function() notes;
  final Future<void> Function(NoteItem) onOpen;
  final Future<void> Function(NoteItem) onRestore;
  final Future<void> Function(NoteItem) onDelete;

  @override
  State<HalamanArsipScreen> createState() => _HalamanArsipScreenState();
}

class _HalamanArsipScreenState extends State<HalamanArsipScreen> {
  bool _isDarkForNote(NoteItem note, BuildContext context) {
    if (note.appearanceMode == ThemeMode.dark) return true;
    if (note.appearanceMode == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  BoxDecoration _noteCardDecoration(NoteItem note, bool isDark) {
    final imageBytes = note.backgroundImageBytes;
    return BoxDecoration(
      color: imageBytes == null
          ? (isDark ? const Color(0xFF151311) : Colors.white)
          : null,
      image: imageBytes == null
          ? null
          : DecorationImage(
              image: MemoryImage(imageBytes),
              fit: BoxFit.cover,
              colorFilter: ColorFilter.mode(
                (isDark ? Colors.black : Colors.white).withValues(
                  alpha: isDark ? 0.48 : 0.58,
                ),
                BlendMode.srcOver,
              ),
            ),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = colors.onSurface;
    final notes = widget.notes();

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: ValueListenableBuilder<Uint8List?>(
        valueListenable: ThemeController.instance.backgroundImageBytes,
        builder: (context, imageBytes, _) {
          return Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: theme.scaffoldBackgroundColor),
              if (imageBytes != null)
                Image.memory(
                  imageBytes,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              if (imageBytes == null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _StarDustPainter(isDark: isDark),
                    ),
                  ),
                ),
              SafeArea(
                child: Column(
                  children: [
                    // Bar atas: kembali, judul, ganti tema
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(36),
                          border: Border.all(
                            color: colors.outline.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Kembali',
                              icon: Icon(Icons.arrow_back, color: onSurface),
                              onPressed: () => Navigator.pop(context),
                            ),
                            Expanded(
                              child: Text(
                                'Arsip',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: onSurface,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Ganti tema',
                              icon: Icon(
                                Icons.tune,
                                color: onSurface.withValues(alpha: 0.75),
                              ),
                              onPressed: () => showThemePickerSheet(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: notes.isEmpty
                          ? _buildEmpty(onSurface)
                          : _buildList(context, notes, onSurface),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmpty(Color onSurface) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.inventory_2_outlined,
            size: 64,
            color: onSurface.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 16),
          Text(
            'Arsip masih kosong',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Catatan yang kamu arsipkan akan muncul di sini.',
            style: TextStyle(color: onSurface.withValues(alpha: 0.6)),
          ),
        ],
      ),
    );
  }

  Widget _buildList(
    BuildContext context,
    List<NoteItem> notes,
    Color onSurface,
  ) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: notes.length + 1,
      separatorBuilder: (_, _) => const SizedBox(height: 14),
      itemBuilder: (context, index) {
        if (index == 0) {
          return Text(
            '${notes.length} catatan diarsipkan',
                  style: TextStyle(
                  fontSize: 13,
                  letterSpacing: 0.5,
                  fontWeight: FontWeight.w600,
                  color: onSurface.withValues(alpha: 0.8),
                  shadows: [
                    Shadow(
                      color: (Theme.of(context).brightness == Brightness.dark
                              ? Colors.black
                              : Colors.white)
                          .withValues(alpha: 0.75),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
          );
        }
        final note = notes[index - 1];
        final noteIsDark = Theme.of(context).brightness == Brightness.dark;
        final fg = noteIsDark
            ? const Color(0xFFF3EFEA)
            : const Color(0xFF24211D);

        return GestureDetector(
          onTap: () async {
            await widget.onOpen(note);
            if (mounted) setState(() {});
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: _noteCardDecoration(note, noteIsDark),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.archive_outlined, size: 18, color: note.dotColor),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        note.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Menu catatan',
                      onSelected: (action) async {
                        if (action == 'restore') {
                          await widget.onRestore(note);
                        } else if (action == 'delete') {
                          await widget.onDelete(note);
                        }
                        if (mounted) setState(() {});
                      },
                      itemBuilder: (context) => const [
                        PopupMenuItem(
                          value: 'restore',
                          child: Row(
                            children: [
                              Icon(Icons.unarchive_outlined, size: 20),
                              SizedBox(width: 12),
                              Text('Kembalikan ke Beranda'),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(Icons.delete_outline, size: 20),
                              SizedBox(width: 12),
                              Text('Hapus'),
                            ],
                          ),
                        ),
                      ],
                      child: Icon(
                        Icons.more_vert,
                        size: 20,
                        color: fg.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  note.content,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15.5,
                    height: 1.45,
                    color: fg.withValues(alpha: 0.78),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  note.tags.isEmpty
                      ? note.timeAgo
                      : '${note.tags.first} • ${note.timeAgo}',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: fg.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StarDustPainter extends CustomPainter {
  const _StarDustPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (!isDark) return;
    final random = Random(42);
    for (int i = 0; i < 85; i++) {
      final dx = random.nextDouble() * size.width;
      final dy = random.nextDouble() * size.height;
      final radius = random.nextDouble() * 1.4 + 0.4;
      final paint = Paint()
        ..color = Colors.white.withValues(
          alpha: random.nextDouble() * 0.35 + 0.08,
        );
      canvas.drawCircle(Offset(dx, dy), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _StarDustPainter oldDelegate) =>
      isDark != oldDelegate.isDark;
}