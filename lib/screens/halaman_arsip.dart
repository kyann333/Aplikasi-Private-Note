import 'package:flutter/material.dart';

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
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final notes = widget.notes();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Arsip'),
        centerTitle: true,
      ),
      body: notes.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.inventory_2_outlined,
                    size: 64,
                    color: colors.onSurface.withValues(alpha: 0.35),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Arsip masih kosong',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Catatan yang kamu arsipkan akan muncul di sini.',
                    style: TextStyle(
                      color: colors.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: notes.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Text(
                    '${notes.length} catatan diarsipkan',
                    style: TextStyle(
                      fontSize: 13,
                      letterSpacing: 0.5,
                      color: colors.onSurface.withValues(alpha: 0.6),
                    ),
                  );
                }
                final note = notes[index - 1];
                return Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colors.outline.withValues(alpha: 0.2),
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () async {
                      await widget.onOpen(note);
                      if (mounted) setState(() {});
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 8, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.archive_outlined,
                                size: 18,
                                color: note.dotColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  note.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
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
                                        Icon(Icons.unarchive_outlined,
                                            size: 20),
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
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Text(
                              note.content,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                height: 1.4,
                                color: colors.onSurface.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            note.tags.isEmpty
                                ? note.timeAgo
                                : '${note.tags.first} • ${note.timeAgo}',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.onSurface.withValues(alpha: 0.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}