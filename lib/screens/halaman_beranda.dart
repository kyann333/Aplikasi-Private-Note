import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../controllers/theme_controller.dart';
import '../widgets/theme_picker_sheet.dart'; // ini manggel mekanisme latar belkang tema
import 'halaman_editor_catatan.dart';

class HalamanBerandaScreen extends StatefulWidget {
  const HalamanBerandaScreen({super.key});

  @override
  State<HalamanBerandaScreen> createState() => _HalamanBerandaScreenState();
}

class _HalamanBerandaScreenState extends State<HalamanBerandaScreen> {
  bool isListView = true;
  int selectedTopIndex = -1;
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final SpeechToText _speechToText = SpeechToText();
  bool _speechEnabled = false;
  bool _isListening = false;
  bool _isInitializingSpeech = false;
  bool _speechErrorShown = false;

  final List<NoteItem> _notes = [
    NoteItem(
      title: 'judul note 1',
      content: 'deskripsi note 1',
      tags: ['Research', 'Pinned'],
      timeAgo: '15d',
      dotColor: const Color(0xFFC9A882),
      isPinned: true,
    ),
    NoteItem(
      title: 'judul note 2',
      content: 'deskripsi note 2',
      tags: ['Draft'],
      timeAgo: '10d',
      dotColor: const Color(0xFFC9A882),
      isPinned: false,
    ),
    NoteItem(
      title: 'judul note 3',
      content: 'deskripsi note 3',
      tags: ['Architecture'],
      timeAgo: '7d',
      dotColor: const Color(0xFFC9A882),
      isPinned: false,
    ),
  ];

  List<NoteItem> get _filteredNotes {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return _notes;
    return _notes
        .where(
          (note) =>
              note.title.toLowerCase().contains(query) ||
              note.content.toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  void dispose() {
    if (_speechEnabled) unawaited(_speechToText.cancel());
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _closeOrClearSearch() {
    if (_searchController.text.isNotEmpty) {
      _cancelSpeechSearch();
      _searchController.clear();
      setState(() => _searchQuery = '');
      FocusScope.of(context).requestFocus(_searchFocusNode);
      return;
    }

    _exitSearch();
  }

  void _exitSearch() {
    _cancelSpeechSearch();
    setState(() {
      _isSearching = false;
      _searchQuery = '';
    });
    _searchController.clear();
  }

  Future<void> _toggleSpeechSearch() async {
    if (_isListening) {
      await _speechToText.stop();
      if (mounted) setState(() => _isListening = false);
      return;
    }
    if (_isInitializingSpeech || !_isSearching) return;

    _isInitializingSpeech = true;
    _speechErrorShown = false;
    try {
      if (!_speechEnabled) {
        _speechEnabled = await _speechToText.initialize(
          onStatus: _handleSpeechStatus,
          onError: _handleSpeechError,
        );
      }
      if (!mounted || !_isSearching) {
        if (_speechEnabled) await _speechToText.cancel();
        return;
      }
      if (!_speechEnabled) {
        _showSpeechSearchUnavailable();
        return;
      }

      final locales = await _speechToText.locales();
      if (!mounted || !_isSearching) {
        await _speechToText.cancel();
        return;
      }
      String? indonesianLocale;
      for (final locale in locales) {
        final normalizedLocale = locale.localeId
            .replaceAll('-', '_')
            .toLowerCase();
        if (normalizedLocale == 'id_id') {
          indonesianLocale = locale.localeId;
          break;
        }
        if (indonesianLocale == null &&
            (normalizedLocale == 'id' || normalizedLocale.startsWith('id_'))) {
          indonesianLocale = locale.localeId;
        }
      }

      await _speechToText.listen(
        onResult: (result) {
          if (!mounted || !_isSearching) return;
          final recognizedText = result.recognizedWords;
          _searchController.value = TextEditingValue(
            text: recognizedText,
            selection: TextSelection.collapsed(offset: recognizedText.length),
          );
          setState(() => _searchQuery = recognizedText);
        },
        listenOptions: SpeechListenOptions(
          localeId: indonesianLocale,
          listenMode: ListenMode.search,
          partialResults: true,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
        ),
      );
      if (mounted) setState(() => _isListening = _speechToText.isListening);
    } catch (_) {
      if (mounted) {
        setState(() => _isListening = false);
        _showSpeechSearchUnavailable();
      }
    } finally {
      _isInitializingSpeech = false;
    }
  }

  void _handleSpeechStatus(String status) {
    if (!mounted) return;
    setState(() => _isListening = status == 'listening');
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    if (!mounted) return;
    setState(() => _isListening = false);
    _showSpeechSearchUnavailable();
  }

  void _showSpeechSearchUnavailable() {
    if (!mounted || _speechErrorShown) return;
    _speechErrorShown = true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Izin mikrofon ditolak atau fitur suara tidak tersedia',
          ),
          duration: Duration(seconds: 2),
        ),
      );
  }

  void _cancelSpeechSearch() {
    if (_speechEnabled) unawaited(_speechToText.cancel());
    _isListening = false;
  }

  Future<void> _openNote(NoteItem note) async {
    // Isi editor dari catatan ini, lalu terapkan hasilnya ke daftar.
    final result = await Navigator.push<NoteEditorResult>(
      context,
      MaterialPageRoute(
        builder: (context) => HalamanEditorScreen(
          isEditing: true,
          initialTitle: note.title,
          initialContent: note.content,
          initialFolder: note.tags.isNotEmpty ? note.tags.first : 'Private',
          initialBackgroundImageBytes: note.backgroundImageBytes,
          initialAppearanceMode: note.appearanceMode,
        ),
      ),
    );
    if (result == null) return;
    final index = _notes.indexOf(note);
    if (index == -1) return;
    setState(() {
      _notes[index] = NoteItem(
        title: result.title,
        content: result.content,
        tags: [result.folder, ...note.tags.skip(1)],
        timeAgo: 'Just now',
        dotColor: note.dotColor,
        isPinned: note.isPinned,
        backgroundImageBytes: result.backgroundImageBytes,
        appearanceMode: result.appearanceMode,
      );
    });
  }

  bool _isDarkForNote(NoteItem note, BuildContext context) {
    if (note.appearanceMode == ThemeMode.dark) return true;
    if (note.appearanceMode == ThemeMode.light) return false;
    return MediaQuery.platformBrightnessOf(context) == Brightness.dark;
  }

  BoxDecoration _noteCardDecoration(
    NoteItem note, {
    required bool isDark,
    required double radius,
  }) {
    final imageBytes = note.backgroundImageBytes;
    return BoxDecoration(
      color: imageBytes == null
          ? isDark
                ? const Color(0xFF151311)
                : Colors.white
          : null,
      image: imageBytes == null
          ? null
          : DecorationImage(
              image: MemoryImage(imageBytes),
              fit: BoxFit.cover,
              // Lapisi kartu bergambar agar teks catatan tetap mudah dibaca.
              colorFilter: ColorFilter.mode(
                (isDark ? Colors.black : Colors.white).withValues(
                  alpha: isDark ? 0.48 : 0.58,
                ),
                BlendMode.srcOver,
              ),
            ),
      borderRadius: BorderRadius.circular(radius),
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
    final headerShadow = Shadow(
      color: (isDark ? Colors.black : Colors.white).withValues(alpha: 0.75),
      blurRadius: 3,
      offset: const Offset(0, 1),
    );
    const topIcons = [
      Icons.tune,
      Icons.lock_outline,
      Icons.search,
      Icons.visibility_outlined,
      Icons.folder_outlined,
    ];

    return PopScope(
      canPop: !_isSearching,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isSearching) _exitSearch();
      },
      child: Scaffold(
        backgroundColor: theme.scaffoldBackgroundColor,
        // Bangun ulang latar saat byte wallpaper global berubah.
        body: ValueListenableBuilder<Uint8List?>(
          valueListenable: ThemeController.instance.backgroundImageBytes,
          builder: (context, imageBytes, _) {
            return Stack(
              fit: StackFit.expand,
              children: [
                // 1. Warna dasar tema
                ColoredBox(color: theme.scaffoldBackgroundColor),

                // 2. Gambar latar pilihan user (jika ada)
                if (imageBytes != null)
                  Image.memory(
                    imageBytes,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                  ),

                // 3. Dekorasi bintang hanya saat tidak ada gambar latar
                if (imageBytes == null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _StarDustPainter(isDark: isDark),
                      ),
                    ),
                  ),

                // 4. Konten utama beranda
                // Konten utama berada di atas wallpaper atau bintang dekoratif.
                SafeArea(
                  child: CustomScrollView(
                    physics: const BouncingScrollPhysics(),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            // 1. Top Action Bar
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(36),
                                border: Border.all(
                                  color: colors.outline.withValues(alpha: 0.2),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: List.generate(topIcons.length, (
                                  index,
                                ) {
                                  final isSelected = selectedTopIndex == index;
                                  if (index == 2 && _isSearching) {
                                    return Expanded(
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _searchController,
                                              focusNode: _searchFocusNode,
                                              autofocus: true,
                                              textInputAction:
                                                  TextInputAction.search,
                                              onChanged: (value) => setState(
                                                () => _searchQuery = value,
                                              ),
                                              style: TextStyle(
                                                color: onSurface,
                                                fontSize: 15,
                                              ),
                                              cursorColor: onSurface,
                                              decoration: InputDecoration(
                                                hintText: 'Cari catatan...',
                                                hintStyle: TextStyle(
                                                  color: onSurface.withValues(
                                                    alpha: 0.55,
                                                  ),
                                                ),
                                                isDense: true,
                                                border: InputBorder.none,
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                    ),
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: _isListening
                                                ? 'Hentikan pencarian suara'
                                                : 'Cari dengan suara',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: _toggleSpeechSearch,
                                            icon: Icon(
                                              _isListening
                                                  ? Icons.stop_circle
                                                  : Icons.mic_none,
                                              size: 21,
                                              color: _isListening
                                                  ? const Color(0xFFC9A882)
                                                  : onSurface.withValues(
                                                      alpha: 0.75,
                                                    ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip:
                                                'Hapus atau tutup pencarian',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: _closeOrClearSearch,
                                            icon: Icon(
                                              Icons.close,
                                              size: 20,
                                              color: onSurface.withValues(
                                                alpha: 0.75,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  return GestureDetector(
                                    onTap: () {
                                      if (index == 0) {
                                        showThemePickerSheet(context);
                                        return;
                                      }
                                      if (index == 2) {
                                        setState(() => _isSearching = true);
                                        return;
                                      }

                                      setState(() {
                                        selectedTopIndex = isSelected
                                            ? -1
                                            : index;
                                      });
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Tombol ke-${index + 1} ditekan',
                                          ),
                                          duration: const Duration(
                                            milliseconds: 700,
                                          ),
                                        ),
                                      );
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(
                                        milliseconds: 180,
                                      ),
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isSelected
                                            ? const Color(0xFFC9A882)
                                                  .withValues(alpha: 0.25)
                                            : colors.surface,
                                      ),
                                      child: Icon(
                                        topIcons[index],
                                        size: 20,
                                        color: isSelected
                                            ? const Color(0xFFD6B895)
                                            : onSurface.withValues(alpha: 0.7),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                            ),

                            const SizedBox(height: 16),

                            const SizedBox(height: 28),

                            // 2. Library & View Mode Toggle
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'LIBRARY',
                                        style: TextStyle(
                                          fontSize: 12,
                                          letterSpacing: 1.6,
                                          fontWeight: FontWeight.w600,
                                          color: onSurface.withValues(
                                            alpha: 0.55,
                                          ),
                                          shadows: [headerShadow],
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Note Terbaru',
                                        style:
                                            const TextStyle(
                                              fontSize: 30,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -0.5,
                                            ).copyWith(
                                              color: onSurface,
                                              shadows: [headerShadow],
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: colors.surface,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(
                                      color: colors.outline.withValues(
                                        alpha: 0.2,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      GestureDetector(
                                        onTap: () =>
                                            setState(() => isListView = true),
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          width: 44,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: isListView
                                                ? const Color(0xFFC7A680)
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.view_agenda_outlined,
                                            size: 18,
                                            color: isListView
                                                ? const Color(0xFF14110E)
                                                : onSurface.withValues(
                                                    alpha: 0.75,
                                                  ),
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: () =>
                                            setState(() => isListView = false),
                                        child: AnimatedContainer(
                                          duration: const Duration(
                                            milliseconds: 180,
                                          ),
                                          width: 44,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: !isListView
                                                ? const Color(0xFFC7A680)
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                          ),
                                          child: Icon(
                                            Icons.grid_view_rounded,
                                            size: 18,
                                            color: !isListView
                                                ? const Color(0xFF14110E)
                                                : onSurface.withValues(
                                                    alpha: 0.75,
                                                  ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),

                            const SizedBox(height: 16),

                            // 3. List atau Grid Catatan
                            if (_isSearching &&
                                _searchQuery.trim().isNotEmpty &&
                                _filteredNotes.isEmpty)
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 28,
                                ),
                                decoration: BoxDecoration(
                                  color: colors.surface.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: colors.outline.withValues(
                                      alpha: 0.2,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  'Catatan tidak ditemukan',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: onSurface,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              )
                            else if (isListView)
                              Column(
                                children: _filteredNotes.map((note) {
                                  final noteIsDark = _isDarkForNote(
                                    note,
                                    context,
                                  );
                                  final noteForeground = noteIsDark
                                      ? const Color(0xFFF3EFEA)
                                      : const Color(0xFF24211D);
                                  final noteTagSurface =
                                      (noteIsDark
                                              ? const Color(0xFF151311)
                                              : Colors.white)
                                          .withValues(
                                            alpha:
                                                note.backgroundImageBytes ==
                                                    null
                                                ? 1
                                                : 0.86,
                                          );
                                  return GestureDetector(
                                    onTap: () => _openNote(note),
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 14,
                                      ),
                                      child: Container(
                                        width: double.infinity,
                                        padding: const EdgeInsets.all(20),
                                        decoration: _noteCardDecoration(
                                          note,
                                          isDark: noteIsDark,
                                          radius: 24,
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 10,
                                                  height: 10,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: note.dotColor,
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: Text(
                                                    note.title,
                                                    style: TextStyle(
                                                      fontSize: 18,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: noteForeground,
                                                    ),
                                                  ),
                                                ),
                                                if (note.isPinned) ...[
                                                  Transform.rotate(
                                                    angle: 0.55,
                                                    child: Icon(
                                                      Icons.push_pin,
                                                      size: 17,
                                                      color: noteForeground
                                                          .withValues(
                                                            alpha: 0.65,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                ],
                                                Icon(
                                                  Icons.more_vert,
                                                  size: 20,
                                                  color: noteForeground
                                                      .withValues(alpha: 0.7),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 14),
                                            Text(
                                              note.content,
                                              style: TextStyle(
                                                fontSize: 15.5,
                                                height: 1.45,
                                                color: noteForeground
                                                    .withValues(alpha: 0.78),
                                              ),
                                            ),
                                            const SizedBox(height: 18),
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 8,
                                              children: note.tags.map((tag) {
                                                final isFolderTag =
                                                    tag == 'Research';
                                                return Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 12,
                                                        vertical: 6,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: noteTagSurface,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          12,
                                                        ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      if (isFolderTag) ...[
                                                        Icon(
                                                          Icons.folder_outlined,
                                                          size: 14,
                                                          color: noteForeground
                                                              .withValues(
                                                                alpha: 0.75,
                                                              ),
                                                        ),
                                                        const SizedBox(
                                                          width: 6,
                                                        ),
                                                      ],
                                                      Text(
                                                        tag,
                                                        style: TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                          color: noteForeground
                                                              .withValues(
                                                                alpha: 0.85,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }).toList(),
                                            ),
                                            const SizedBox(height: 14),
                                            Row(
                                              children: [
                                                Icon(
                                                  Icons.access_time,
                                                  size: 14,
                                                  color: noteForeground
                                                      .withValues(alpha: 0.5),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  note.timeAgo,
                                                  style: TextStyle(
                                                    fontSize: 13.5,
                                                    color: noteForeground
                                                        .withValues(
                                                          alpha: 0.55,
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              )
                            else
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _filteredNotes.length,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 2,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                      childAspectRatio: 0.8,
                                    ),
                                itemBuilder: (context, index) {
                                  final note = _filteredNotes[index];
                                  final noteIsDark = _isDarkForNote(
                                    note,
                                    context,
                                  );
                                  final noteForeground = noteIsDark
                                      ? const Color(0xFFF3EFEA)
                                      : const Color(0xFF24211D);
                                  return GestureDetector(
                                    onTap: () => _openNote(note),
                                    child: Container(
                                      padding: const EdgeInsets.all(16),
                                      decoration: _noteCardDecoration(
                                        note,
                                        isDark: noteIsDark,
                                        radius: 22,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                width: 9,
                                                height: 9,
                                                decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: note.dotColor,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  note.title,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                    color: noteForeground,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Expanded(
                                            child: Text(
                                              note.content,
                                              maxLines: 4,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                height: 1.4,
                                                color: noteForeground
                                                    .withValues(alpha: 0.75),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            note.timeAgo,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: noteForeground.withValues(
                                                alpha: 0.5,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),

        // 4. Floating Action Buttons
        floatingActionButton: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: colors.outline.withValues(alpha: 0.25),
                ),
              ),
              child: IconButton(
                icon: const Icon(Icons.mic_none, color: Color(0xFFC9A882)),
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Voice note ditekan'),
                      duration: Duration(milliseconds: 700),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: colors.outline.withValues(alpha: 0.3),
                ),
              ),
              child: IconButton(
                icon: Icon(Icons.add, color: onSurface, size: 26),
                onPressed: () async {
                  // Tambahkan catatan baru ke memori dari hasil yang dikembalikan editor.
                  final result = await Navigator.push<NoteEditorResult>(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const HalamanEditorScreen(),
                    ),
                  );
                  if (result == null) return;
                  setState(() {
                    _notes.insert(
                      0,
                      NoteItem(
                        title: result.title,
                        content: result.content,
                        tags: [result.folder],
                        timeAgo: 'Just now',
                        dotColor: const Color(0xFFC9A882),
                        isPinned: false,
                        backgroundImageBytes: result.backgroundImageBytes,
                        appearanceMode: result.appearanceMode,
                      ),
                    );
                  });
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Item pustaka dalam memori, termasuk pengaturan tampilan per catatan.
class NoteItem {
  final String title;
  final String content;
  final List<String> tags;
  final String timeAgo;
  final Color dotColor;
  final bool isPinned;
  final Uint8List? backgroundImageBytes;
  final ThemeMode appearanceMode;

  NoteItem({
    required this.title,
    required this.content,
    required this.tags,
    required this.timeAgo,
    required this.dotColor,
    required this.isPinned,
    this.backgroundImageBytes,
    this.appearanceMode = ThemeMode.system,
  });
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
