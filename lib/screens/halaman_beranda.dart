import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../controllers/theme_controller.dart';
import '../controllers/pin_controller.dart';
import '../widgets/theme_picker_sheet.dart'; // ini manggel mekanisme latar belkang tema
import '../widgets/pin_entry_dialog.dart';
import 'halaman_editor_catatan.dart';
import 'halaman_arsip.dart';
import '../utils/bagikan_catatan.dart';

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
  static const _notesStorageKey = 'private_note_items_v1';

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
    final publicNotes = _notes.where(
      (note) => !note.isPrivate && !note.isArchived,
      );
    if (query.isEmpty) return publicNotes.toList();
    return publicNotes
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

  @override
  void initState() {
    super.initState();
    _loadNotes();
  }

  Future<void> _loadNotes() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_notesStorageKey);
    if (stored == null) {
      await _saveNotes();
      return;
    }
    try {
      final decoded = jsonDecode(stored) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _notes
          ..clear()
          ..addAll(
            decoded.map(
              (item) => NoteItem.fromJson(item as Map<String, dynamic>),
            ),
          );
      });
    } catch (_) {
      await prefs.remove(_notesStorageKey);
    }
  }

  Future<void> _saveNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _notesStorageKey,
      jsonEncode(_notes.map((note) => note.toJson()).toList()),
    );
  }

  Future<bool> _managePin([BuildContext? feedbackContext]) async {
    final messenger = ScaffoldMessenger.of(feedbackContext ?? context);
    final pinController = PinController.instance;
    final alreadyConfigured = await pinController.hasPin;
    if (alreadyConfigured) {
      if (!mounted) return false;
      final oldPin = await showPinEntryDialog(
        context,
        title: 'Verifikasi PIN lama',
      );
      if (!mounted || oldPin == null) return false;
      if (!await pinController.verify(oldPin)) {
        if (mounted) _showMessageIn(messenger, 'PIN lama salah.');
        return false;
      }
    }
    if (!mounted) return false;
    final newPin = await showPinEntryDialog(
      context,
      title: alreadyConfigured ? 'Masukkan PIN baru' : 'Buat PIN baru',
    );
    if (!mounted || newPin == null) return false;
    final confirmation = await showPinEntryDialog(
      context,
      title: 'Konfirmasi PIN baru',
    );
    if (!mounted || confirmation == null) return false;
    if (newPin != confirmation) {
      _showMessageIn(messenger, 'Konfirmasi PIN tidak cocok.');
      return false;
    }
    await pinController.setPin(newPin);
    if (mounted) _showMessageIn(messenger, 'PIN berhasil disimpan.');
    return true;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _showMessageIn(ScaffoldMessengerState messenger, String message) {
    if (!messenger.mounted) return;
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openPrivateArea() async {
    final pinController = PinController.instance;
    if (!await pinController.hasPin) {
      if (!mounted) return;
      final create = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Buat PIN privat'),
          content: const Text(
            'Buat PIN maksimal 10 angka sebelum membuka catatan privat. PIN boleh kurang dari 10 angka.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Nanti'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Buat PIN'),
            ),
          ],
        ),
      );
      if (create != true) return;
      await _managePin();
      if (!mounted || !await pinController.hasPin) return;
    }
    if (!mounted) return;
    final pin = await showPinEntryDialog(
      context,
      title: 'Buka catatan privat',
      submitLabel: 'Buka',
    );
    if (!mounted || pin == null) return;
    if (!await pinController.verify(pin)) {
      if (mounted) _showMessage('PIN salah. Coba lagi.');
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (_, animation, _) => FadeTransition(
          opacity: animation,
          child: _PrivateNotesScreen(
            notes: () => _notes.where((note) => note.isPrivate).toList(),
            onOpen: _openNote,
            onChangePin: (feedbackContext) async {
              await _managePin(feedbackContext);
            },
          ),
        ),
      ),
    );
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
          initialIsPrivate: note.isPrivate,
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
        id: note.id,
        isPrivate: result.isPrivate,
        isArchived: note.isArchived,
      );
    });
    await _saveNotes();
  }

  Future<void> _moveNoteToPrivate(NoteItem note) async {
    if (note.isPrivate) return;

    final pinController = PinController.instance;
    if (!await pinController.hasPin) {
      if (!mounted) return;
      final pinCreated = await _managePin();
      if (!pinCreated) return;
    }

    final index = _notes.indexWhere((item) => item.id == note.id);
    if (index == -1) return;
    setState(() {
      _notes[index] = NoteItem(
        id: note.id,
        title: note.title,
        content: note.content,
        tags: note.tags,
        timeAgo: 'Just now',
        dotColor: note.dotColor,
        isPinned: note.isPinned,
        backgroundImageBytes: note.backgroundImageBytes,
        appearanceMode: note.appearanceMode,
        isPrivate: true,
        isArchived: note.isArchived,
      );
    });
    await _saveNotes();
    if (mounted) _showMessage('Catatan berhasil dipindahkan ke Privat.');
  }

    Future<void> _setArchived(NoteItem note, bool archived) async {
    final index = _notes.indexWhere((item) => item.id == note.id);
    if (index == -1) return;
    setState(() => _notes[index] = note.withArchived(archived));
    await _saveNotes();
    if (mounted) {
      _showMessage(
        archived
            ? 'Catatan dipindahkan ke Arsip.'
            : 'Catatan dikembalikan ke Beranda.',
      );
    }
  }


    Future<void> _deleteNote(NoteItem note) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus catatan?'),
        content: Text('"${note.title}" akan dihapus permanen.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _notes.removeWhere((item) => item.id == note.id));
    await _saveNotes();
    if (mounted) _showMessage('Catatan dihapus.');
  }


    Future<void> _openArchive() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HalamanArsipScreen(
          notes: () => _notes.where((n) => n.isArchived).toList(),
          onOpen: _openNote,
          onRestore: (note) => _setArchived(note, false),
          onDelete: _deleteNote,
        ),
      ),
    );
    if (mounted) setState(() {});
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
      Icons.archive_outlined,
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
                                      if (index == 1) {
                                        _openPrivateArea();
                                        return;
                                      }
                                      if (index == 2) {
                                        setState(() => _isSearching = true);
                                        return;
                                      }
                                      if (index == 4) {
                                        _openArchive();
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
                                                PopupMenuButton<String>(
                                                  tooltip: 'Menu catatan',
                                                onSelected: (action) {
                                                if (action == 'private') _moveNoteToPrivate(note);
                                                if (action == 'archive') _setArchived(note, true);
                                                if (action == 'delete') _deleteNote(note);
                                                if (action == 'share') bagikanCatatan(this.context, judul: note.title, isi: note.content);
                                              },
                                              itemBuilder: (context) => const [
                                                PopupMenuItem(
                                                  value: 'private',
                                                  child: Text('Pindahkan ke Privat'),
                                                ),
                                                PopupMenuItem(
                                                  value: 'archive',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.archive_outlined, size: 20),
                                                      SizedBox(width: 12),
                                                      Text('Arsipkan'),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'share',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.share_outlined, size: 20),
                                                      SizedBox(width: 12),
                                                      Text('Bagikan'),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                                  child: Icon(
                                                    Icons.more_vert,
                                                    size: 20,
                                                    color: noteForeground
                                                        .withValues(alpha: 0.7),
                                                  ),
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
                                              PopupMenuButton<String>(
                                                tooltip: 'Menu catatan',
                                              onSelected: (action) {
                                                if (action == 'private') _moveNoteToPrivate(note);
                                                if (action == 'archive') _setArchived(note, true);
                                                if (action == 'delete') _deleteNote(note);
                                                if (action == 'share') bagikanCatatan(this.context, judul: note.title, isi: note.content);
                                              },
                                              itemBuilder: (context) => const [
                                                PopupMenuItem(
                                                  value: 'private',
                                                  child: Text('Pindahkan ke Privat'),
                                                ),
                                                PopupMenuItem(
                                                  value: 'archive',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.archive_outlined, size: 20),
                                                      SizedBox(width: 12),
                                                      Text('Arsipkan'),
                                                    ],
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'share',
                                                  child: Row(
                                                    children: [
                                                      Icon(Icons.share_outlined, size: 20),
                                                      SizedBox(width: 12),
                                                      Text('Bagikan'),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                                child: Icon(
                                                  Icons.more_vert,
                                                  size: 20,
                                                  color: noteForeground
                                                      .withValues(alpha: 0.7),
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
                        isPrivate: result.isPrivate,
                      ),
                    );
                  });
                  await _saveNotes();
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
  final String id;
  final String title;
  final String content;
  final List<String> tags;
  final String timeAgo;
  final Color dotColor;
  final bool isPinned;
  final Uint8List? backgroundImageBytes;
  final ThemeMode appearanceMode;
  final bool isPrivate;
  final bool isArchived;

  NoteItem({
    required this.title,
    required this.content,
    required this.tags,
    required this.timeAgo,
    required this.dotColor,
    required this.isPinned,
    String? id,
    this.backgroundImageBytes,
    this.appearanceMode = ThemeMode.system,
    this.isPrivate = false,
    this.isArchived = false,
  }) : id = id ?? '${DateTime.now().microsecondsSinceEpoch}_${title.hashCode}';

    NoteItem withArchived(bool value) => NoteItem(
    id: id,
    title: title,
    content: content,
    tags: tags,
    timeAgo: 'Just now',
    dotColor: dotColor,
    isPinned: isPinned,
    backgroundImageBytes: backgroundImageBytes,
    appearanceMode: appearanceMode,
    isPrivate: isPrivate,
    isArchived: value,
  );


  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
    'tags': tags,
    'timeAgo': timeAgo,
    'dotColor': dotColor.toARGB32(),
    'isPinned': isPinned,
    'background': backgroundImageBytes == null
        ? null
        : base64Encode(backgroundImageBytes!),
    'appearanceMode': appearanceMode.name,
    'isPrivate': isPrivate,
    'isArchived': isArchived,
  };

  factory NoteItem.fromJson(Map<String, dynamic> json) => NoteItem(
    id: json['id'] as String?,
    title: json['title'] as String? ?? '',
    content: json['content'] as String? ?? '',
    tags: (json['tags'] as List<dynamic>? ?? const []).cast<String>(),
    timeAgo: json['timeAgo'] as String? ?? 'Baru saja',
    dotColor: Color(json['dotColor'] as int? ?? 0xFFC9A882),
    isPinned: json['isPinned'] as bool? ?? false,
    backgroundImageBytes: json['background'] == null
        ? null
        : base64Decode(json['background'] as String),
    appearanceMode: ThemeMode.values.firstWhere(
      (mode) => mode.name == json['appearanceMode'],
      orElse: () => ThemeMode.system,
    ),
    isPrivate: json['isPrivate'] as bool? ?? false,
    isArchived: json['isArchived'] as bool? ?? false,
  );
}

class _PrivateNotesScreen extends StatefulWidget {
  const _PrivateNotesScreen({
    required this.notes,
    required this.onOpen,
    required this.onChangePin,
  });
  final List<NoteItem> Function() notes;
  final Future<void> Function(NoteItem) onOpen;
  final Future<void> Function(BuildContext) onChangePin;

  @override
  State<_PrivateNotesScreen> createState() => _PrivateNotesScreenState();
}

class _PrivateNotesScreenState extends State<_PrivateNotesScreen> {
  @override
  Widget build(BuildContext context) {
    final notes = widget.notes();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Catatan Privat'),
        actions: [
          IconButton(
            tooltip: 'Ubah PIN',
            icon: const Icon(Icons.key),
            onPressed: () => widget.onChangePin(context),
          ),
        ],
      ),
      body: notes.isEmpty
          ? const Center(
              child: Text(
                'Belum ada catatan privat. Pindahkan catatan melalui menu editor.',
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: notes.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final note = notes[index];
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.lock_outline),
                    title: Text(note.title),
                    subtitle: Text(
                      note.content,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () async {
                      await widget.onOpen(note);
                      if (mounted) setState(() {});
                    },
                  ),
                );
              },
            ),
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
