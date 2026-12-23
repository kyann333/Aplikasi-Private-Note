import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../utils/bagikan_catatan.dart';
import '../controllers/theme_controller.dart';

class HalamanEditorScreen extends StatefulWidget {
  final String initialTitle;
  final String initialContent;
  final String initialFolder;
  final bool isEditing;
  final bool initialIsPrivate;
  final Uint8List? initialBackgroundImageBytes;
  final ThemeMode initialAppearanceMode;

  const HalamanEditorScreen({
    super.key,
    this.initialTitle = '',
    this.initialContent = '',
    this.initialFolder = 'Private',
    this.isEditing = false,
    this.initialIsPrivate = false,
    this.initialBackgroundImageBytes,
    this.initialAppearanceMode = ThemeMode.system,
  });

  @override
  State<HalamanEditorScreen> createState() => _HalamanEditorScreenState();
}

class _HalamanEditorScreenState extends State<HalamanEditorScreen> {
  late final TextEditingController _titleController;
  late final TextEditingController _contentController;
  late final FocusNode _contentFocusNode;
  late final FocusNode _undoFocusNode;
  late final FocusNode _redoFocusNode;
  late TextEditingValue _lastContentValue;

  String _selectedFolder = 'Private';
  late bool _isPrivate;
  // State tampilan per catatan dikembalikan ke pustaka, bukan disimpan di sini.
  late final ValueNotifier<Uint8List?> _backgroundImageBytes;
  late final ValueNotifier<ThemeMode> _appearanceMode;
  // Snapshot menyimpan teks dan seleksi; pengetikan cepat dikelompokkan.
  final List<TextEditingValue> _undoStack = [];
  final List<TextEditingValue> _redoStack = [];
  bool _isSaved = true;
  // Tombol gaya di toolbar mengatur tampilan teks isi catatan.
  bool _isBold = false;
  bool _isItalic = false;
  bool _isUnderline = false;
  // Cegah snapshot hasil pemulihan tercatat sebagai perubahan baru.
  bool _isApplyingHistory = false;
  int _activeFormatIndex = -1;
  Timer? _debounce;
  Timer? _historyGroupTimer;
  static const _historyGroupDuration = Duration(milliseconds: 600);
  static const _maxHistoryEntries = 100;
  // Key SharedPreferences ini hanya menyimpan draft catatan baru yang belum selesai.
  static const _kDraftTitle = 'draft_title';
  static const _kDraftContent = 'draft_content';
  static const _kDraftFolder = 'draft_folder';

  final List<String> _folders = ['Private', 'Research', 'Personal', 'Work'];

  @override
  void initState() {
    super.initState();
    _selectedFolder = widget.initialFolder;
    _isPrivate = widget.initialIsPrivate;
    _backgroundImageBytes = ValueNotifier<Uint8List?>(
      widget.initialBackgroundImageBytes,
    );
    _appearanceMode = ValueNotifier<ThemeMode>(widget.initialAppearanceMode);
    _titleController = TextEditingController(text: widget.initialTitle);
    _contentController = TextEditingController(text: widget.initialContent);
    _lastContentValue = _contentController.value;
    _contentFocusNode = FocusNode()..addListener(_onContentFocusChanged);
    _undoFocusNode = FocusNode(canRequestFocus: false);
    _redoFocusNode = FocusNode(canRequestFocus: false);

    _loadDraft();

    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onContentChanged);
  }

  Future<void> _loadDraft() async {
    // Muat draft yang belum selesai hanya saat membuat catatan baru.
    if (widget.isEditing) return;

    final prefs = await SharedPreferences.getInstance();
    final title = prefs.getString(_kDraftTitle) ?? '';
    final content = prefs.getString(_kDraftContent) ?? '';
    final folder = prefs.getString(_kDraftFolder) ?? widget.initialFolder;
    if (!mounted) return;
    _isApplyingHistory = true;
    try {
      setState(() {
        _titleController.text = title;
        _contentController.text = content;
        _selectedFolder = folder;
        _isSaved = true;
      });
      _lastContentValue = _contentController.value;
      _undoStack.clear();
      _redoStack.clear();
      _historyGroupTimer?.cancel();
      _historyGroupTimer = null;
    } finally {
      _isApplyingHistory = false;
    }
  }

  Future<void> _saveDraft() async {
    // Catatan yang ada dikembalikan ke pustaka; hanya draft catatan baru disimpan.
    if (!widget.isEditing) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kDraftTitle, _titleController.text);
      await prefs.setString(_kDraftContent, _contentController.text);
      await prefs.setString(_kDraftFolder, _selectedFolder);
    }
    if (!mounted) return;
    setState(() => _isSaved = true);
  }

  Future<void> _clearDraft() async {
    // Hapus draft yang belum selesai saat editor catatan baru ditutup.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kDraftTitle);
    await prefs.remove(_kDraftContent);
    await prefs.remove(_kDraftFolder);
  }

  void _onTextChanged() {
    if (_isSaved) {
      setState(() => _isSaved = false);
    }
    // Gabungkan perubahan cepat menjadi satu penyimpanan setelah pengetikan berhenti.
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 1), _saveDraft);
  }

  void _onContentChanged() {
    final value = _contentController.value;
    if (_isApplyingHistory) {
      _lastContentValue = value;
      return;
    }
    if (value.text != _lastContentValue.text) {
      final undoWasEmpty = _undoStack.isEmpty;
      final redoWasAvailable = _redoStack.isNotEmpty;
      if (_historyGroupTimer == null) {
        _undoStack.add(_lastContentValue);
        if (_undoStack.length > _maxHistoryEntries) {
          _undoStack.removeAt(0);
        }
      }
      _redoStack.clear();
      _historyGroupTimer?.cancel();
      _historyGroupTimer = Timer(_historyGroupDuration, () {
        _historyGroupTimer = null;
      });
      if (undoWasEmpty != _undoStack.isEmpty ||
          redoWasAvailable != _redoStack.isNotEmpty) {
        setState(() {});
      }
    }
    _lastContentValue = value;
    _onTextChanged();
  }

  // Rebuild the app bar when note-content focus changes.
  void _onContentFocusChanged() {
    if (mounted) setState(() {});
  }

  void _undoContent() {
    if (_undoStack.isEmpty) return;
    _historyGroupTimer?.cancel();
    _historyGroupTimer = null;
    final value = _undoStack.removeLast();
    _isApplyingHistory = true;
    try {
      setState(() {
        _redoStack.add(_contentController.value);
        _contentController.value = value;
        _lastContentValue = value;
      });
    } finally {
      _isApplyingHistory = false;
    }
    _onTextChanged();
  }

  void _redoContent() {
    if (_redoStack.isEmpty) return;
    _historyGroupTimer?.cancel();
    _historyGroupTimer = null;
    final value = _redoStack.removeLast();
    _isApplyingHistory = true;
    try {
      setState(() {
        _undoStack.add(_contentController.value);
        if (_undoStack.length > _maxHistoryEntries) {
          _undoStack.removeAt(0);
        }
        _contentController.value = value;
        _lastContentValue = value;
      });
    } finally {
      _isApplyingHistory = false;
    }
    _onTextChanged();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _historyGroupTimer?.cancel();
    _titleController.dispose();
    _contentController.dispose();
    _contentFocusNode.dispose();
    _undoFocusNode.dispose();
    _redoFocusNode.dispose();
    _backgroundImageBytes.dispose();
    _appearanceMode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Bangun ulang editor saat tema atau wallpaper catatan berubah.
    return AnimatedBuilder(
      animation: Listenable.merge([_backgroundImageBytes, _appearanceMode]),
      builder: (context, _) {
        final imageBytes = _backgroundImageBytes.value;
        final hasBgImage = imageBytes != null;
        final appearanceMode = _appearanceMode.value;
        final brightness = appearanceMode == ThemeMode.system
            ? MediaQuery.platformBrightnessOf(context)
            : appearanceMode == ThemeMode.dark
            ? Brightness.dark
            : Brightness.light;
        final isDark = brightness == Brightness.dark;
        final backgroundColor = isDark
            ? const Color(0xFF070707)
            : const Color(0xFFF8F9FA);
        final panelColor = isDark
            ? const Color(0xFF151413)
            : const Color(0xFFFFFFFF);
        final toolbarColor = isDark
            ? const Color(0xFF141312)
            : const Color(0xFFF0EEEB);
        final primaryText = isDark
            ? const Color(0xFFF6F3EE)
            : const Color(0xFF24211D);
        final secondaryText = isDark
            ? const Color(0xFFD9D2C7)
            : const Color(0xFF625C55);
        final hintText = isDark
            ? const Color(0xFFBCB4A8)
            : const Color(0xFF79736B);
        final activeControlColor = isDark
            ? const Color(0xFF3A352F)
            : const Color(0xFFD8C4AA);
        final inactiveControlColor = isDark
            ? const Color(0xFF282624)
            : const Color(0xFFE7E4E0);
        final controlTextColor = isDark
            ? const Color(0xFFE5DFD7)
            : const Color(0xFF3A332D);
        final controlIconColor = isDark
            ? const Color(0xFFD5CFC7)
            : const Color(0xFF5A534C);
        final borderColor = (isDark ? Colors.white : Colors.black).withValues(
          alpha: 0.14,
        );
        final shadowList = [
          Shadow(
            offset: const Offset(0, 1),
            blurRadius: 6,
            color: isDark ? Colors.black87 : Colors.white70,
          ),
        ];

        return Theme(
          data: ThemeData(
            useMaterial3: true,
            brightness: brightness,
            scaffoldBackgroundColor: backgroundColor,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFFC9A882),
              brightness: brightness,
              surface: panelColor,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Keep wallpaper behind the editor; foreground panels add contrast.
              ColoredBox(color: backgroundColor),

              // 2. Gambar latar pilihan user
              if (hasBgImage)
                Image.memory(
                  imageBytes,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),

              // 3. Konten editor
              // Arahkan pintasan undo/redo ke stack riwayat kustom yang sama.
              CallbackShortcuts(
                bindings: <ShortcutActivator, VoidCallback>{
                  const SingleActivator(
                    LogicalKeyboardKey.keyZ,
                    control: true,
                  ): () {
                    if (_undoStack.isNotEmpty) _undoContent();
                  },
                  const SingleActivator(
                    LogicalKeyboardKey.keyY,
                    control: true,
                  ): () {
                    if (_redoStack.isNotEmpty) _redoContent();
                  },
                },
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  body: SafeArea(
                    child: Column(
                      children: [
                        // 1. Top App Bar (Back + Cloud Saved + AI Sparkle + More)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                          child: Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  Icons.arrow_back,
                                  color: primaryText,
                                  size: 24,
                                  shadows: shadowList,
                                ),
                                onPressed: () async {
                                  _debounce?.cancel();
                                  final title = _titleController.text.trim();
                                  final content = _contentController.text
                                      .trim();
                                  if (!widget.isEditing) await _clearDraft();
                                  if (!context.mounted) return;
                                  if (title.isEmpty &&
                                      content.isEmpty &&
                                      imageBytes == null) {
                                    Navigator.pop(context);
                                    return;
                                  }
                                  Navigator.pop(
                                    context,
                                    NoteEditorResult(
                                      title: title.isEmpty
                                          ? 'Tanpa judul'
                                          : title,
                                      content: content,
                                      folder: _selectedFolder,
                                      isPrivate: _isPrivate,
                                      backgroundImageBytes: imageBytes,
                                      appearanceMode: appearanceMode,
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                Icons.cloud_done_outlined,
                                size: 18,
                                color: secondaryText,
                                shadows: shadowList,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _isSaved ? 'Saved' : 'Saving...',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: primaryText,
                                  shadows: shadowList,
                                ),
                              ),
                              // Tampilkan kontrol riwayat selama masih ada perubahan.
                              if (_contentFocusNode.hasFocus ||
                                  _undoStack.isNotEmpty ||
                                  _redoStack.isNotEmpty) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  focusNode: _undoFocusNode,
                                  tooltip: 'Undo',
                                  onPressed: _undoStack.isNotEmpty
                                      ? _undoContent
                                      : null,
                                  color: const Color(0xFFF6F3EE),
                                  disabledColor: const Color(0xFFF6F3EE)
                                      .withValues(alpha: 0.3),
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(
                                    Icons.undo,
                                    size: 20,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black54,
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  focusNode: _redoFocusNode,
                                  tooltip: 'Redo',
                                  onPressed: _redoStack.isNotEmpty
                                      ? _redoContent
                                      : null,
                                  color: const Color(0xFFF6F3EE),
                                  disabledColor: const Color(0xFFF6F3EE)
                                      .withValues(alpha: 0.3),
                                  constraints: const BoxConstraints.tightFor(
                                    width: 36,
                                    height: 36,
                                  ),
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(
                                    Icons.redo,
                                    size: 20,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black54,
                                        blurRadius: 3,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                              const Spacer(),
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: panelColor,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: IconButton(
                                  icon: Icon(
                                    Icons.auto_awesome,
                                    color: isDark
                                        ? const Color(0xFFC9A882)
                                        : const Color(0xFF7A5731),
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'AI Assistant untuk catatan ini',
                                        ),
                                        duration: Duration(milliseconds: 800),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(width: 4),
                              PopupMenuButton<_EditorMenuAction>(
                                tooltip: 'Opsi catatan',
                                icon: Icon(
                                  Icons.more_vert,
                                  color: primaryText,
                                  size: 22,
                                  shadows: shadowList,
                                ),
                                onSelected: (action) async {
                                  if (action ==
                                      _EditorMenuAction.setLightTheme) {
                                    _appearanceMode.value = ThemeMode.light;
                                  } else if (action ==
                                      _EditorMenuAction.setDarkTheme) {
                                    _appearanceMode.value = ThemeMode.dark;
                                  } else if (action ==
                                      _EditorMenuAction.setSystemTheme) {
                                    _appearanceMode.value = ThemeMode.system;
                                  } else if (action ==
                                      _EditorMenuAction.changeBackground) {
                                    final bytes = await ThemeController.instance
                                        .pickImageBytes();
                                    if (bytes == null || !mounted) return;
                                    _backgroundImageBytes.value = bytes;
                                  } else if (action ==
                                      _EditorMenuAction.removeBackground) {
                                    _backgroundImageBytes.value = null;
                                } else if (action ==
                                    _EditorMenuAction.togglePrivate) {
                                  setState(() => _isPrivate = !_isPrivate);
                                } else if (action == _EditorMenuAction.share) {
                                  await bagikanCatatan(
                                    context,
                                    judul: _titleController.text,
                                    isi: _contentController.text,
                                  );
                                } else {
                                  setState(() {
                                    _isSaved = true;
                                  });
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Catatan ditandai tersimpan',
                                        ),
                                        duration: Duration(milliseconds: 700),
                                      ),
                                    );
                                  }
                                },
                                itemBuilder: (context) {
                                  PopupMenuItem<_EditorMenuAction> themeItem({
                                    required _EditorMenuAction action,
                                    required IconData icon,
                                    required String label,
                                    required bool selected,
                                  }) {
                                    return PopupMenuItem(
                                      value: action,
                                      child: Row(
                                        children: [
                                          Icon(icon),
                                          const SizedBox(width: 12),
                                          Expanded(child: Text(label)),
                                          if (selected)
                                            const Icon(Icons.check, size: 18),
                                        ],
                                      ),
                                    );
                                  }

                                  return [
                                    themeItem(
                                      action: _EditorMenuAction.setLightTheme,
                                      icon: Icons.light_mode_outlined,
                                      label: 'Light',
                                      selected:
                                          appearanceMode == ThemeMode.light,
                                    ),
                                    themeItem(
                                      action: _EditorMenuAction.setDarkTheme,
                                      icon: Icons.dark_mode_outlined,
                                      label: 'Dark',
                                      selected:
                                          appearanceMode == ThemeMode.dark,
                                    ),
                                    themeItem(
                                      action: _EditorMenuAction.setSystemTheme,
                                      icon: Icons.settings_brightness_outlined,
                                      label: 'System',
                                      selected:
                                          appearanceMode == ThemeMode.system,
                                    ),
                                    const PopupMenuDivider(),
                                    PopupMenuItem(
                                      value: _EditorMenuAction.togglePrivate,
                                      child: Row(
                                        children: [
                                          Icon(
                                            _isPrivate
                                                ? Icons.lock_open_outlined
                                                : Icons.lock_outline,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              _isPrivate
                                                  ? 'Pindahkan ke catatan biasa'
                                                  : 'Pindahkan ke catatan privat',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    PopupMenuItem(
                                      value: _EditorMenuAction.changeBackground,
                                      child: Row(
                                        children: [
                                          const Icon(Icons.wallpaper_outlined),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              imageBytes == null
                                                  ? 'Pilih latar belakang'
                                                  : 'Ganti latar belakang',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (imageBytes != null)
                                      const PopupMenuItem(
                                        value:
                                            _EditorMenuAction.removeBackground,
                                        child: Row(
                                          children: [
                                            Icon(Icons.delete_outline),
                                            SizedBox(width: 12),
                                            Expanded(
                                              child: Text(
                                                'Hapus latar belakang',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    const PopupMenuItem(
                                      value: _EditorMenuAction.share,
                                      child: Row(
                                        children: [
                                          Icon(Icons.share_outlined),
                                          SizedBox(width: 12),
                                          Text('Bagikan'),
                                        ],
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: _EditorMenuAction.markSaved,
                                      child: Row(
                                        children: [
                                          Icon(Icons.cloud_done_outlined),
                                          SizedBox(width: 12),
                                          Text('Tandai tersimpan'),
                                        ],
                                      ),
                                    ),
                                  ];
                                },
                              ),
                            ],
                          )
                        ),

                        // 2. Konten Utama (Judul, Folder Selector, Isi Catatan)
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Kotak Judul
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 14,
                                  ),
                                  decoration: BoxDecoration(
                                    color: panelColor,
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(color: borderColor),
                                  ),
                                  child: TextField(
                                    controller: _titleController,
                                    style: TextStyle(
                                      fontFamily: 'serif',
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                      color: primaryText,
                                      height: 1.25,
                                    ),
                                    decoration: InputDecoration(
                                      border: InputBorder.none,
                                      isCollapsed: true,
                                      hintText: 'Note title...',
                                      hintStyle: TextStyle(
                                        fontFamily: 'serif',
                                        fontSize: 28,
                                        color: hintText,
                                        shadows: shadowList,
                                      ),
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 18),

                                // Pemilih Folder (Private v)
                                PopupMenuButton<String>(
                                  color: panelColor,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  onSelected: (value) {
                                    setState(() {
                                      _selectedFolder = value;
                                      _isSaved = false;
                                    });
                                    _debounce?.cancel();
                                    _debounce = Timer(
                                      const Duration(seconds: 1),
                                      _saveDraft,
                                    );
                                  },
                                  itemBuilder: (context) => _folders
                                      .map(
                                        (folder) => PopupMenuItem<String>(
                                          value: folder,
                                          child: Text(
                                            folder,
                                            style: TextStyle(
                                              color: primaryText,
                                            ),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: panelColor,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.folder_outlined,
                                          size: 18,
                                          color: secondaryText,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          _selectedFolder,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                            color: primaryText,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Icon(
                                          Icons.keyboard_arrow_down,
                                          size: 18,
                                          color: secondaryText,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),

                                const SizedBox(height: 22),

                                // Area Teks Catatan
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: hasBgImage
                                        ? panelColor
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: TextField(
                                    controller: _contentController,
                                    focusNode: _contentFocusNode,
                                    maxLines: null,
                                    cursorColor: primaryText,
                                    style: TextStyle(
                                      fontFamily: 'serif',
                                      fontSize: 21,
                                      height: 1.4,
                                      fontWeight: _isBold
                                          ? FontWeight.w700
                                          : FontWeight.w400,
                                      fontStyle: _isItalic
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      decoration: _isUnderline
                                          ? TextDecoration.underline
                                          : TextDecoration.none,
                                      decorationColor: primaryText,
                                      color: primaryText,
                                      shadows: shadowList,
                                    ),
                                    decoration: InputDecoration(
                                      border: InputBorder.none,
                                      isCollapsed: true,
                                      hintText: 'Start writing...',
                                      hintStyle: TextStyle(
                                        fontFamily: 'serif',
                                        fontSize: 21,
                                        color: secondaryText,
                                        shadows: shadowList,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // 3. Bottom Formatting Toolbar
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: toolbarColor,
                            border: Border(top: BorderSide(color: borderColor)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // B (Bold)
                              GestureDetector(
                                onTap: () => setState(() => _isBold = !_isBold),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isBold
                                        ? activeControlColor
                                        : inactiveControlColor,
                                  ),
                                  child: Text(
                                    'B',
                                    style: TextStyle(
                                      fontFamily: 'serif',
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                      color: controlTextColor,
                                    ),
                                  ),
                                ),
                              ),

                              // I (Italic)
                              GestureDetector(
                                onTap: () =>
                                    setState(() => _isItalic = !_isItalic),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isItalic
                                        ? activeControlColor
                                        : inactiveControlColor,
                                  ),
                                  child: Text(
                                    'I',
                                    style: TextStyle(
                                      fontFamily: 'serif',
                                      fontSize: 17,
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w600,
                                      color: controlTextColor,
                                    ),
                                  ),
                                ),
                              ),

                              // U (Underline)
                              GestureDetector(
                                onTap: () => setState(
                                  () => _isUnderline = !_isUnderline,
                                ),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isUnderline
                                        ? activeControlColor
                                        : inactiveControlColor,
                                  ),
                                  child: Text(
                                    'U',
                                    style: TextStyle(
                                      fontFamily: 'serif',
                                      fontSize: 17,
                                      fontWeight: FontWeight.w600,
                                      decoration: TextDecoration.underline,
                                      decorationColor: controlTextColor,
                                      color: controlTextColor,
                                    ),
                                  ),
                                ),
                              ),

                              // Align / Paragraph
                              GestureDetector(
                                onTap: () => setState(() {
                                  _activeFormatIndex = _activeFormatIndex == 3
                                      ? -1
                                      : 3;
                                }),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _activeFormatIndex == 3
                                        ? activeControlColor
                                        : inactiveControlColor,
                                  ),
                                  child: Icon(
                                    Icons.format_align_center,
                                    size: 20,
                                    color: controlIconColor,
                                  ),
                                ),
                              ),

                              // Bullet List
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _activeFormatIndex = _activeFormatIndex == 4
                                        ? -1
                                        : 4;
                                    _contentController.text =
                                        '${_contentController.text}\n• ';
                                    _contentController
                                        .selection = TextSelection.fromPosition(
                                      TextPosition(
                                        offset: _contentController.text.length,
                                      ),
                                    );
                                  });
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _activeFormatIndex == 4
                                        ? activeControlColor
                                        : inactiveControlColor,
                                  ),
                                  child: Icon(
                                    Icons.format_list_bulleted,
                                    size: 20,
                                    color: controlIconColor,
                                  ),
                                ),
                              ),

                              // Checklist
                              GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _activeFormatIndex = _activeFormatIndex == 5
                                        ? -1
                                        : 5;
                                    _contentController.text =
                                        '${_contentController.text}\n☐ ';
                                    _contentController
                                        .selection = TextSelection.fromPosition(
                                      TextPosition(
                                        offset: _contentController.text.length,
                                      ),
                                    );
                                  });
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _activeFormatIndex == 5
                                        ? activeControlColor
                                        : inactiveControlColor,
                                  ),
                                  child: Icon(
                                    Icons.checklist,
                                    size: 20,
                                    color: controlIconColor,
                                  ),
                                ),
                              ),

                              // Image
                              GestureDetector(
                                onTap: () {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Sisipkan gambar ke catatan',
                                      ),
                                      duration: Duration(milliseconds: 700),
                                    ),
                                  );
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: inactiveControlColor,
                                  ),
                                  child: Icon(
                                    Icons.image_outlined,
                                    size: 20,
                                    color: controlIconColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

enum _EditorMenuAction {
  setLightTheme,
  setDarkTheme,
  setSystemTheme,
  changeBackground,
  removeBackground,
  togglePrivate,
  markSaved,
  share,
}

/// Nilai yang dikembalikan ke pustaka saat rute editor ditutup.
class NoteEditorResult {
  final String title;
  final String content;
  final String folder;
  final Uint8List? backgroundImageBytes;
  final ThemeMode appearanceMode;
  final bool isPrivate;

  const NoteEditorResult({
    required this.title,
    required this.content,
    required this.folder,
    required this.backgroundImageBytes,
    required this.appearanceMode,
    required this.isPrivate,
  });
}
