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

  // folder (start)
  static const _foldersStorageKey = 'private_note_folders_v1';
  static const _defaultFolders = ['Research', 'Personal', 'Work'];

  String? _selectedFolderFilter; // null ->  menampilkan semua folder
  List<String> _customFolders = [];

  static const _hiddenFoldersStorageKey = 'private_note_hidden_folders_v1';
  List<String> _hiddenDefaultFolders = [];
  // folder (end)

  static const _customTagsStorageKey = 'private_note_custom_tags_v1';
  static const _hiddenTagsStorageKey = 'private_note_hidden_tags_v1';
  static const _presetTags = {'Pinned', 'Draft', 'Architecture', 'Todo'};
  String? _selectedTagFilter;
  List<String> _customTags = [];
  List<String> _hiddenTags = [];

  bool _isPinnedTag(String tag) => tag.trim().toLowerCase() == 'pinned';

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

    static const _knownTags = {'Pinned', 'Draft', 'Architecture', 'Todo'};

  List<String> get _availableFolders {
    final hiddenLower = _hiddenDefaultFolders.map((e) => e.toLowerCase()).toSet();
    final customTagLower = _customTags.map((e) => e.toLowerCase()).toSet();
    final set = <String>{
      for (final f in _defaultFolders)
        if (!hiddenLower.contains(f.toLowerCase())) f,
      ..._customFolders,
      for (final note in _notes)
        for (final t in note.tags)
          if (t.toLowerCase() != 'pinned' &&
              !_knownTags.any((k) => k.toLowerCase() == t.toLowerCase()) &&
              !customTagLower.contains(t.toLowerCase()) &&
              !hiddenLower.contains(t.toLowerCase()))
            t,
    };
    return set.toList()..sort();
  }


  List<NoteItem> get _filteredNotes {
    final query = _searchQuery.trim().toLowerCase();
    final publicNotes = _notes.where(
      (note) => !note.isPrivate && !note.isArchived,
    );

    final list = publicNotes.where((note) {
      final matchesFolder =
          _selectedFolderFilter == null ||
          note.tags.any(
            (tag) => tag.toLowerCase() == _selectedFolderFilter!.toLowerCase(),
          );
      if (!matchesFolder) return false;

      final matchesTag =
          _selectedTagFilter == null ||
          note.tags.any(
            (tag) => tag.toLowerCase() == _selectedTagFilter!.toLowerCase(),
          );
      if (!matchesTag) return false;

      if (query.isEmpty) return true;
      return note.title.toLowerCase().contains(query) ||
          note.content.toLowerCase().contains(query);
    }).toList();

    list.sort((a, b) {
      final aPinned = _hasPinnedTag(a);
      final bPinned = _hasPinnedTag(b);
      if (aPinned == bPinned) return 0;
      return aPinned ? -1 : 1;
    });
    return list;
  }

  bool _hasPinnedTag(NoteItem note) =>
    note.isPinned ||
    note.tags.any((tag) => tag.trim().toLowerCase() == 'pinned');

  static final RegExp _alignTagPattern = RegExp(
    r'\[\[\s*align\s*:\s*\w+\s*\]\]|\[\s*align\s*:\s*\w+\s*\]',
    caseSensitive: false,
    multiLine: true,
  );
  static final RegExp _imageTagPattern = RegExp(
    r'^\s*\[\[?\s*img\s*:\s*\d+\s*\]\]?\s*$',
    caseSensitive: false,
    multiLine: true,
  );

  static String _formatNotePreview(
    String raw, {
    int maxLines = 4,
    int maxChars = 180,
  }) {
    final cleaned = raw
        .replaceAll(_alignTagPattern, '')
        .replaceAll(_imageTagPattern, '')
        .replaceAll(RegExp(r'\r\n?'), '\n');

    final lines = cleaned
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .take(maxLines)
        .toList();

    var preview = lines.join(' · ');
    if (preview.length > maxChars) {
      preview = '${preview.substring(0, maxChars).trimRight()}…';
    }
    return preview;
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
    _loadFolders();
    _loadCustomTags();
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

  Future<void> _loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_foldersStorageKey) ?? const [];
    final hidden = prefs.getStringList(_hiddenFoldersStorageKey) ?? const [];
    if (!mounted) return;
    setState(() {
      _customFolders = saved.where((e) => e.trim().isNotEmpty).toList();
      _hiddenDefaultFolders = hidden.where((e) => e.trim().isNotEmpty).toList();
    });
  }

  Future<void> _addFolderCategory(String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) return;

    final exists = _availableFolders.any(
      (f) => f.toLowerCase() == name.toLowerCase(),
    );
    if (!exists) {
      final prefs = await SharedPreferences.getInstance();
      setState(() {
        _customFolders.add(name);
        _selectedFolderFilter = name; // langsung aktifkan filter ke folder baru
      });
      await prefs.setStringList(_foldersStorageKey, _customFolders);
    } else {
      setState(() => _selectedFolderFilter = name);
    }
  }
  bool _isDefaultFolder(String folder) => _defaultFolders.any(
    (f) => f.toLowerCase() == folder.toLowerCase(),
  );

  Future<void> _deleteFolderCategory(String folder) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus kategori folder?'),
        content: Text(
          'Folder "$folder" akan dihapus dari daftar. Catatan yang ada tetap tersimpan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _customFolders.removeWhere((f) => f.toLowerCase() == folder.toLowerCase());
      if (_isDefaultFolder(folder) &&
          !_hiddenDefaultFolders.any((f) => f.toLowerCase() == folder.toLowerCase())) {
        _hiddenDefaultFolders.add(folder);
      }
      if (_selectedFolderFilter?.toLowerCase() == folder.toLowerCase()) {
        _selectedFolderFilter = null;
      }
    });
    await prefs.setStringList(_foldersStorageKey, _customFolders);
    await prefs.setStringList(_hiddenFoldersStorageKey, _hiddenDefaultFolders);
    if (mounted) _showMessage('Folder "$folder" dihapus.');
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
    final currentFolder = note.tags.isNotEmpty ? note.tags.first : 'Private';
    final initialTags = note.tags
        .skip(note.tags.isNotEmpty ? 1 : 0)
        .where((t) => t.toLowerCase() != currentFolder.toLowerCase())
        .toList();
    final result = await Navigator.push<NoteEditorResult>(
      context,
      MaterialPageRoute(
        builder: (context) => HalamanEditorScreen(
          isEditing: true,
          initialTitle: note.title,
          initialContent: note.content,
          initialFolder: currentFolder,
          initialTags: initialTags,
          initialBackgroundImageBytes: note.backgroundImageBytes,
          initialAppearanceMode: note.appearanceMode,
          initialIsPrivate: note.isPrivate,
          initialInlineImages: note.inlineImages,
        ),
      ),
    );
    if (result == null) return;
    final index = _notes.indexOf(note);
    if (index == -1) return;
    setState(() {
      final mergedTags = [
        result.folder,
        ...result.tags.where((t) => t.toLowerCase() != result.folder.toLowerCase()),
      ];
      final hasPinned = mergedTags.any((t) => t.trim().toLowerCase() == 'pinned');
      _notes[index] = NoteItem(
        title: result.title,
        content: result.content,
        tags: mergedTags,
        timeAgo: 'Just now',
        dotColor: note.dotColor,
        isPinned: hasPinned,
        backgroundImageBytes: result.backgroundImageBytes,
        appearanceMode: result.appearanceMode,
        id: note.id,
        isPrivate: result.isPrivate,
        isArchived: note.isArchived,
        inlineImages: result.inlineImages,
      );
    });
    await _saveNotes();
    await _loadCustomTags();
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
        inlineImages: note.inlineImages,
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

  Future<void> _openFolderFilterSheet() async {
    final newFolderController = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final folders = _availableFolders;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Filter berdasarkan Folder',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.create_new_folder_outlined),
                          label: const Text('Tambah'),
                          onPressed: () async {
                            final created = await showDialog<String>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: const Text('Kategori folder baru'),
                                content: TextField(
                                  controller: newFolderController,
                                  autofocus: true,
                                  decoration: const InputDecoration(
                                    hintText: 'Contoh: Kuliah, Skripsi',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(dialogContext),
                                    child: const Text('Batal'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(
                                      dialogContext,
                                      newFolderController.text,
                                    ),
                                    child: const Text('Simpan'),
                                  ),
                                ],
                              ),
                            );
                            if (created != null && created.trim().isNotEmpty) {
                              await _addFolderCategory(created);
                              setSheetState(() {});
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ListTile(
                      leading: const Icon(Icons.layers_clear_outlined),
                      title: const Text('Semua Folder'),
                      trailing: _selectedFolderFilter == null
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () {
                        setState(() => _selectedFolderFilter = null);
                        Navigator.pop(sheetContext);
                      },
                    ),
                    Flexible(
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: folders.length,
                        itemBuilder: (context, i) {
                          final folder = folders[i];
                          final selected = _selectedFolderFilter == folder;
                          final isCustom = !_isDefaultFolder(folder);
                          return ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(folder),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (selected) const Icon(Icons.check),
                                IconButton(
                                  tooltip: 'Hapus folder',
                                  icon: const Icon(Icons.delete_outline, size: 20),
                                  onPressed: () async {
                                    await _deleteFolderCategory(folder);
                                    setSheetState(() {});
                                  },
                                ),
                              ],
                            ),
                            onTap: () {
                              setState(() => _selectedFolderFilter = folder);
                              Navigator.pop(sheetContext);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    newFolderController.dispose();
  }

  Future<void> _loadCustomTags() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_customTagsStorageKey) ?? const [];
    final hidden = prefs.getStringList(_hiddenTagsStorageKey) ?? const [];
    if (!mounted) return;
    setState(() {
      _hiddenTags = hidden
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty && e != 'pinned')
          .toList();
      _customTags = saved
          .map((e) => e.trim())
          .where(
            (e) =>
                e.isNotEmpty &&
                !_isPinnedTag(e) &&
                !_hiddenTags.contains(e.toLowerCase()),
          )
          .toList();
    });
  }


  Future<void> _deleteCustomTag(String tag) async {
    if (_isPinnedTag(tag)) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus tag?'),
        content: Text(
          'Tag "$tag" akan dihapus dari daftar tag kustom dan dilepas dari catatan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final lower = tag.toLowerCase();
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _customTags.removeWhere((t) => t.toLowerCase() == lower);
      if (_presetTags.any((p) => p.toLowerCase() == lower) &&
          !_hiddenTags.contains(lower)) {
        _hiddenTags.add(lower);
      }
      for (int i = 0; i < _notes.length; i++) {
        final note = _notes[i];
        final updatedTags = note.tags
            .where((t) => t.toLowerCase() != lower)
            .toList();
        if (updatedTags.length != note.tags.length) {
          _notes[i] = NoteItem(
            id: note.id,
            title: note.title,
            content: note.content,
            tags: updatedTags,
            timeAgo: note.timeAgo,
            dotColor: note.dotColor,
            isPinned: _hasPinnedTag(note),
            backgroundImageBytes: note.backgroundImageBytes,
            appearanceMode: note.appearanceMode,
            isPrivate: note.isPrivate,
            isArchived: note.isArchived,
            inlineImages: note.inlineImages,
          );
        }
      }
      if (_selectedTagFilter?.toLowerCase() == lower) {
        _selectedTagFilter = null;
      }
    });
    await prefs.setStringList(_customTagsStorageKey, _customTags);
    await prefs.setStringList(_hiddenTagsStorageKey, _hiddenTags);
    await _saveNotes();
    if (mounted) _showMessage('Tag "$tag" dihapus.');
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
                                      if (index == 3) {
                                        _openFolderFilterSheet();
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
                                                        if (_selectedFolderFilter != null) ...[
                              const SizedBox(height: 10),
                              InputChip(
                                avatar: const Icon(Icons.folder_outlined, size: 16),
                                label: Text('Folder: $_selectedFolderFilter'),
                                onDeleted: () =>
                                    setState(() => _selectedFolderFilter = null),
                              ),
                            ],
                            if (_selectedTagFilter != null) ...[
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                children: [
                                  InputChip(
                                    avatar: Icon(
                                      _isPinnedTag(_selectedTagFilter!)
                                          ? Icons.push_pin
                                          : Icons.sell_outlined,
                                      size: 16,
                                    ),
                                    label: Text('Tag: $_selectedTagFilter'),
                                    onDeleted: () => setState(
                                      () => _selectedTagFilter = null,
                                    ),
                                  ),
                                  if (!_isPinnedTag(_selectedTagFilter!))
                                    ActionChip(
                                      avatar: const Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                      ),
                                      label: const Text('Hapus tag'),
                                      onPressed: () =>
                                          _deleteCustomTag(_selectedTagFilter!),
                                    ),
                                ],
                              ),
                            ],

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
                                                if (_hasPinnedTag(note)) ...[
                                                  Transform.rotate(
                                                    angle: 0.55,
                                                    child: Icon(
                                                      Icons.push_pin,
                                                      size: 17,
                                                      color: const Color(0xFFC9A882),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                ],
                                                PopupMenuButton<String>(
                                                  tooltip: 'Menu catatan',
                                                  onSelected: (action) {
                                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                                      if (!mounted) return;
                                                      if (action == 'private') _moveNoteToPrivate(note);
                                                      if (action == 'archive') _setArchived(note, true);
                                                      if (action == 'delete') _deleteNote(note);
                                                    });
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
                                                    color: noteForeground
                                                        .withValues(alpha: 0.7),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 14),
                                            Text(
                                              _formatNotePreview(
                                                note.content,
                                                maxLines: 4,
                                                maxChars: 180,
                                              ),
                                              maxLines: 4,
                                              overflow: TextOverflow.ellipsis,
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
                                                final isFolderTag = _availableFolders
                                                    .any(
                                                      (f) =>
                                                          f.toLowerCase() ==
                                                          tag.toLowerCase(),
                                                    );
                                                final isSelectedChip = isFolderTag
                                                    ? _selectedFolderFilter
                                                            ?.toLowerCase() ==
                                                        tag.toLowerCase()
                                                    : _selectedTagFilter
                                                            ?.toLowerCase() ==
                                                        tag.toLowerCase();
                                                return GestureDetector(
                                                  onTap: () {
                                                    setState(() {
                                                      if (isFolderTag) {
                                                        _selectedTagFilter = null;
                                                        _selectedFolderFilter =
                                                            isSelectedChip
                                                                ? null
                                                                : tag;
                                                      } else {
                                                        _selectedFolderFilter =
                                                            null;
                                                        _selectedTagFilter =
                                                            isSelectedChip
                                                                ? null
                                                                : tag;
                                                      }
                                                    });
                                                  },
                                                  child: Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 12,
                                                          vertical: 6,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: isSelectedChip
                                                          ? const Color(0xFFC9A882)
                                                              .withValues(alpha: 0.28)
                                                          : noteTagSurface,
                                                      borderRadius:
                                                          BorderRadius.circular(12),
                                                      border: isSelectedChip
                                                          ? Border.all(
                                                              color: const Color(
                                                                0xFFC9A882,
                                                              ),
                                                            )
                                                          : null,
                                                    ),
                                                    child: Row(
                                                      mainAxisSize: MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          tag.toLowerCase() == 'pinned'
                                                              ? Icons.push_pin
                                                              : isFolderTag
                                                                  ? Icons.folder_outlined
                                                                  : Icons.sell_outlined,
                                                          size: 14,
                                                          color: tag.toLowerCase() == 'pinned'
                                                              ? const Color(0xFFC9A882)
                                                              : noteForeground
                                                                  .withValues(alpha: 0.75),
                                                        ),
                                                        const SizedBox(width: 6),
                                                        Text(
                                                          tag,
                                                          style: TextStyle(
                                                            fontSize: 13,
                                                            fontWeight: FontWeight.w500,
                                                            color: noteForeground
                                                                .withValues(alpha: 0.85),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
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
                                              if (_hasPinnedTag(note)) ...[
                                                Transform.rotate(
                                                  angle: 0.55,
                                                  child: const Icon(
                                                    Icons.push_pin,
                                                    size: 15,
                                                    color: Color(0xFFC9A882),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                              ],
                                              PopupMenuButton<String>(
                                                tooltip: 'Menu catatan',
                                                onSelected: (action) {
                                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                                    if (!mounted) return;
                                                    if (action == 'private') _moveNoteToPrivate(note);
                                                    if (action == 'archive') _setArchived(note, true);
                                                    if (action == 'delete') _deleteNote(note);
                                                  });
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
                                                  color: noteForeground
                                                      .withValues(alpha: 0.7),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 10),
                                          Expanded(
                                            child: Text(
                                              _formatNotePreview(
                                                note.content,
                                                maxLines: 3,
                                                maxChars: 110,
                                              ),
                                              maxLines: 3,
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
                        tags: [
                          result.folder,
                          ...result.tags.where(
                            (t) => t.toLowerCase() != result.folder.toLowerCase(),
                          ),
                        ],
                        timeAgo: 'Just now',
                        dotColor: const Color(0xFFC9A882),
                        isPinned: result.tags.any(
                          (t) => t.trim().toLowerCase() == 'pinned',
                        ),
                        backgroundImageBytes: result.backgroundImageBytes,
                        appearanceMode: result.appearanceMode,
                        isPrivate: result.isPrivate,
                        inlineImages: result.inlineImages,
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
  final List<Uint8List> inlineImages;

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
    this.inlineImages = const [],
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
    inlineImages: inlineImages,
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
    'inlineImages': inlineImages.map(base64Encode).toList(),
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
    inlineImages: (json['inlineImages'] as List<dynamic>? ?? const[]).map((e) => base64Decode( e as String)).toList(),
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
                      _HalamanBerandaScreenState._formatNotePreview(
                        note.content,
                        maxLines: 2,
                        maxChars: 90,
                      ),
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
