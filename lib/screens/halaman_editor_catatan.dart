import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../controllers/theme_controller.dart';

class HalamanEditorScreen extends StatefulWidget {
  final String initialTitle;
  final String initialContent;
  final String initialFolder;
  final List<String> initialTags;
  final bool isEditing;
  final bool initialIsPrivate;
  final Uint8List? initialBackgroundImageBytes;
  final ThemeMode initialAppearanceMode;
  final List<Uint8List> initialInlineImages;

  const HalamanEditorScreen({
    super.key,
    this.initialTitle = '',
    this.initialContent = '',
    this.initialFolder = 'Private',
    this.isEditing = false,
    this.initialIsPrivate = false,
    this.initialBackgroundImageBytes,
    this.initialAppearanceMode = ThemeMode.system,
    this.initialTags = const [],
    this.initialInlineImages = const [],
  });

  @override
  State<HalamanEditorScreen> createState() => _HalamanEditorScreenState();
}

class _HalamanEditorScreenState extends State<HalamanEditorScreen> {
  late final TextEditingController _titleController;
  late final _RichNoteController _contentController;
  late final FocusNode _contentFocusNode;
  late final FocusNode _undoFocusNode;
  late final FocusNode _redoFocusNode;
  late TextEditingValue _lastContentValue;
  late final List<Uint8List> _inlineImages;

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
  bool _isBulletMode = false;
  bool _isChecklistMode = false;
  TextAlign _textAlign = TextAlign.start;
  final List<TextAlign> _paragraphAligns = [];
  final List<_EditorBlock> _blocks = [];
  int _activeBlockIndex = 0;
  Timer? _debounce;
  Timer? _historyGroupTimer;
  static const _historyGroupDuration = Duration(milliseconds: 600);
  static const _maxHistoryEntries = 100;
  // Key SharedPreferences ini hanya menyimpan draft catatan baru yang belum selesai.
  static const _kDraftTitle = 'draft_title';
  static const _kDraftContent = 'draft_content';
  static const _kDraftFolder = 'draft_folder';

  // Pengaturan untuk folder
  static const _kFoldersStorageKey = 'private_note_folders_v1';
  static const _kCustomTagsStorageKey = 'private_note_custom_tags_v1';
  static const _kHiddenTagsStorageKey = 'private_note_hidden_tags_v1';
  static const _defaultFolders = ['Research', 'Personal', 'Work'];
  static const _defaultPresetTags = ['Pinned', 'Draft', 'Architecture', 'Todo'];
  List<String> _folders = List<String>.from(_defaultFolders);
  // Untuk tags
  late List<String> _tags;
  List<String> _savedCustomTags = [];
  List<String> _hiddenTags = [];

  bool _isPinnedTag(String tag) => tag.trim().toLowerCase() == 'pinned';

  @override
  void initState() {
    super.initState();
    _selectedFolder = widget.initialFolder;
    _tags = List<String>.from(widget.initialTags);
    _isPrivate = widget.initialIsPrivate;
    _backgroundImageBytes = ValueNotifier<Uint8List?>(
      widget.initialBackgroundImageBytes,
    );
    _appearanceMode = ValueNotifier<ThemeMode>(widget.initialAppearanceMode);
    _titleController = TextEditingController(text: widget.initialTitle);
    _contentController = _RichNoteController(text: widget.initialContent)
      ..syncInitialText(widget.initialContent);
    _lastContentValue = _contentController.value;
    _contentFocusNode = FocusNode()..addListener(_onContentFocusChanged);
    _undoFocusNode = FocusNode(canRequestFocus: false);
    _redoFocusNode = FocusNode(canRequestFocus: false);
    _inlineImages = List<Uint8List>.from(widget.initialInlineImages);
    if (widget.isEditing) {
      _initBlocksFromText(widget.initialContent, _inlineImages);
    }
    
    _loadFolders();
    _loadCustomTags();
    _loadDraft();

    _titleController.addListener(_onTextChanged);
    _contentController.addListener(_onContentChanged);
    _contentController.addListener(_onContentSelectionOrStyleChanged);
    _contentController.syncInitialText(widget.initialContent);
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
        _contentController.syncInitialText(content);
        _selectedFolder = folder;
        _isSaved = true;
        _initBlocksFromText(content, _inlineImages);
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

  Future<void> _loadFolders() async {
    final prefs = await SharedPreferences.getInstance();
    final custom = prefs.getStringList(_kFoldersStorageKey) ?? const [];
    final hidden = (prefs.getStringList('private_note_hidden_folders_v1') ?? const [])
        .map((e) => e.toLowerCase())
        .toSet();

    final merged = <String>{
      for (final f in _defaultFolders)
        if (!hidden.contains(f.toLowerCase())) f,
      ...custom.where((e) => e.trim().isNotEmpty),
      if (widget.initialFolder.trim().isNotEmpty &&
          widget.initialFolder != 'Private')
        widget.initialFolder.trim(),
    }.toList()
      ..sort();

    if (!mounted) return;
    setState(() {
      _folders = merged;
      if (!_folders.contains(_selectedFolder) && _selectedFolder != 'Private') {
        _folders.add(_selectedFolder);
      }
    });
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

  _RichNoteController? get _activeTextController {
    if (_blocks.isEmpty) return null;
    final idx = _activeBlockIndex.clamp(0, _blocks.length - 1);
    final b = _blocks[idx];
    return b.type == _EditorBlockType.image ? null : b.controller;
  }

  void _onContentSelectionOrStyleChanged() {
    if (!mounted) return;
    final ctrl = _activeTextController;
    final nextBold = ctrl?.isSelectionBold ?? false;
    final nextItalic = ctrl?.isSelectionItalic ?? false;
    final nextUnderline = ctrl?.isSelectionUnderline ?? false;
    if (nextBold != _isBold ||
        nextItalic != _isItalic ||
        nextUnderline != _isUnderline) {
      setState(() {
        _isBold = nextBold;
        _isItalic = nextItalic;
        _isUnderline = nextUnderline;
      });
    }
  }

  TextAlign _nextTextAlign(TextAlign current) {
    switch (current) {
      case TextAlign.start:
      case TextAlign.left:
        return TextAlign.center;
      case TextAlign.center:
        return TextAlign.end;
      case TextAlign.end:
      case TextAlign.right:
        return TextAlign.justify;
      case TextAlign.justify:
        return TextAlign.start;
    }
  }

  IconData _alignIcon(TextAlign align) {
    switch (align) {
      case TextAlign.center:
        return Icons.format_align_center;
      case TextAlign.end:
      case TextAlign.right:
        return Icons.format_align_right;
      case TextAlign.justify:
        return Icons.format_align_justify;
      case TextAlign.start:
      case TextAlign.left:
        return Icons.format_align_left;
    }
  }



  Future<void> _openTagPickerSheet(Color panelColor, Color borderColor) async {
    final controller = TextEditingController();
    final tagFocusNode = FocusNode();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: panelColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> addTag(String raw) async {
              final t = raw.trim();
              if (t.isEmpty || !mounted) return;
              final lower = t.toLowerCase();
              final existsInNote = _tags.any(
                (e) => e.toLowerCase() == lower,
              );
              final existsInSaved = _savedCustomTags.any(
                (e) => e.toLowerCase() == lower,
              );
              setState(() {
                if (!existsInNote) _tags.add(t);
                if (!_isPinnedTag(t) && !existsInSaved) {
                  _savedCustomTags.add(t);
                }
                _hiddenTags.remove(lower);
                _isSaved = false;
              });
              await _saveCustomTags();
              final prefs = await SharedPreferences.getInstance();
              await prefs.setStringList(_kHiddenTagsStorageKey, _hiddenTags);
              if (context.mounted) setSheetState(() {});
              controller.clear();
            }

            // Deduplikasi case-insensitive: hormati tag yang sudah dihapus di Beranda.
            final hiddenSet = _hiddenTags.toSet();
            final byLower = <String, String>{};
            for (final preset in _defaultPresetTags) {
              if (_isPinnedTag(preset) ||
                  !hiddenSet.contains(preset.toLowerCase())) {
                byLower[preset.toLowerCase()] = preset;
              }
            }
            for (final tag in _savedCustomTags) {
              if (!hiddenSet.contains(tag.toLowerCase())) {
                byLower[tag.toLowerCase()] = tag;
              }
            }
            for (final tag in _tags) {
              byLower[tag.toLowerCase()] = tag;
            }
            final chipTags = byLower.values.toList();

            bool isTagSelected(String tag) =>
              _tags.any((e) => e.toLowerCase() == tag.toLowerCase());

            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Tags',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: controller,
                          focusNode: tagFocusNode,
                          decoration: InputDecoration(
                            hintText: 'Create a new tag',
                            enabledBorder: OutlineInputBorder(
                              borderSide: BorderSide(color: borderColor),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderSide: BorderSide(color: borderColor),
                            ),
                            isDense: true,
                          ),
                          onSubmitted: (v) => unawaited(addTag(v)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.add),
                        onPressed: () => unawaited(addTag(controller.text)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: chipTags.map((tag) {
                      final selected = isTagSelected(tag);
                      return FilterChip(
                        label: Text(tag),
                        selected: selected,
                        onSelected: (on) {
                          if (!mounted) return;
                          setState(() {
                            if (on) {
                              if (!isTagSelected(tag)) _tags.add(tag);
                            } else {
                              _tags.removeWhere(
                                (e) => e.toLowerCase() == tag.toLowerCase(),
                              );
                            }
                            _isSaved = false;
                          });
                          if (context.mounted) setSheetState(() {});
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () async {
                        tagFocusNode.unfocus();
                        FocusManager.instance.primaryFocus?.unfocus();
                        await Future<void>.delayed(Duration.zero);
                        if (!sheetContext.mounted) return;
                        if (mounted) setState(() => _isSaved = false);
                        Navigator.pop(sheetContext);
                      },
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
    tagFocusNode.dispose();
    controller.dispose();
  }

  List<String> get _paragraphs {
    final raw = _contentController.text;
    if (raw.isEmpty) return [''];
    return raw.split('\n');
  }

  void _ensureParagraphAlignCount(int count) {
    while (_paragraphAligns.length < count) {
      _paragraphAligns.add(TextAlign.start);
    }
    if (_paragraphAligns.length > count && count > 0) {
      _paragraphAligns.removeRange(count, _paragraphAligns.length);
    }
  }

  int _currentParagraphIndex() {
    final sel = _contentController.selection;
    final offset = sel.isValid ? sel.baseOffset.clamp(0, _contentController.text.length) : 0;
    final before = _contentController.text.substring(0, offset);
    return '\n'.allMatches(before).length;
  }

  void _cycleCurrentParagraphAlign() {
    final lines = _paragraphs;
    _ensureParagraphAlignCount(lines.length);
    final idx = _currentParagraphIndex().clamp(0, lines.length - 1);
    setState(() {
      _paragraphAligns[idx] = _nextTextAlign(_paragraphAligns[idx]);
      _textAlign = _paragraphAligns[idx]; // sinkronkan ikon toolbar dengan paragraf aktif
      _isSaved = false;
    });
  }

  void _toggleChecklistAtLine(int lineIndex) {
    final lines = _contentController.text.split('\n');
    if (lineIndex < 0 || lineIndex >= lines.length) return;

    final line = lines[lineIndex];
    if (line.startsWith('☐ ')) {
      lines[lineIndex] = '☑ ${line.substring(2)}';
    } else if (line.startsWith('☑ ')) {
      lines[lineIndex] = '☐ ${line.substring(2)}';
    } else {
      return;
    }

    final nextText = lines.join('\n');
    final sel = _contentController.selection;
    _contentController.value = TextEditingValue(
      text: nextText,
      selection: sel.isValid
          ? TextSelection.collapsed(
              offset: sel.baseOffset.clamp(0, nextText.length),
            )
          : TextSelection.collapsed(offset: nextText.length),
    );
    _onTextChanged();
  }

  void _initBlocksFromText(String raw, List<Uint8List> images) {
    for (final b in _blocks) {
      b.controller.dispose();
      b.focusNode.dispose();
      b.keyFocusNode.dispose();
    }
    _blocks.clear();

    final lines = raw.isEmpty ? [''] : raw.split('\n');
    final imgPattern = RegExp(r'^\[\[img:(\d+)\]\]$');

    for (final line in lines) {
      final match = imgPattern.firstMatch(line.trim());
      if (match != null) {
        final idx = int.tryParse(match.group(1)!) ?? -1;
        if (idx >= 0 && idx < images.length) {
          _blocks.add(_createBlock(_EditorBlockType.image, imageBytes: images[idx]));
          continue;
        }
      }
      if (line.startsWith('• ')) {
        _blocks.add(_createBlock(_EditorBlockType.bullet, text: line.substring(2)));
      } else if (line.startsWith('☐ ')) {
        _blocks.add(_createBlock(_EditorBlockType.checklist, text: line.substring(2), checked: false));
      } else if (line.startsWith('☑ ')) {
        _blocks.add(_createBlock(_EditorBlockType.checklist, text: line.substring(2), checked: true));
      } else {
        final alignMatch = RegExp(r'^\[\[align:(\w+)\]\](.*)$').firstMatch(line);
        if (alignMatch != null) {
          final alignName = alignMatch.group(1)!;
          final body = alignMatch.group(2) ?? '';
          final parsedAlign = TextAlign.values.firstWhere(
            (e) => e.name == alignName,
            orElse: () => TextAlign.start,
          );
          _blocks.add(
            _createBlock(_EditorBlockType.text, text: body, align: parsedAlign),
          );
        } else {
          _blocks.add(_createBlock(_EditorBlockType.text, text: line));
        }
      }
    }
    if (_blocks.isEmpty) {
      _blocks.add(_createBlock(_EditorBlockType.text));
    }
    _activeBlockIndex = 0;
  }

  _EditorBlock _createBlock(
    _EditorBlockType type, {
    String text = '',
    bool checked = false,
    Uint8List? imageBytes,
    TextAlign align = TextAlign.start,
  }) {
    final controller = _RichNoteController(text: text)..syncInitialText(text);
    final focusNode = FocusNode();
    late final _EditorBlock block;
    block = _EditorBlock(
      type: type,
      controller: controller,
      focusNode: focusNode,
      keyFocusNode: FocusNode(skipTraversal: true),
      align: align,
      checked: checked,
      imageBytes: imageBytes,
    );
    focusNode.addListener(() {
      if (focusNode.hasFocus) {
        final i = _blocks.indexOf(block);
        if (i != -1 && mounted) {
          setState(() {
            _activeBlockIndex = i;
            _textAlign = block.align;
            _isBulletMode = block.type == _EditorBlockType.bullet;
            _isChecklistMode = block.type == _EditorBlockType.checklist;
            _isBold = block.controller.isSelectionBold;
            _isItalic = block.controller.isSelectionItalic;
            _isUnderline = block.controller.isSelectionUnderline;
          });
        }
      }
    });
    controller.addListener(() {
      _handleBlockTextChange(block);
      if (block.focusNode.hasFocus) {
        _onContentSelectionOrStyleChanged();
      }
    });
    return block;
  }

  bool _isUpdatingBlocks = false;
  static const TextAlign _defaultAlignAfterEnter = TextAlign.start;

  void _handleBlockTextChange(_EditorBlock block) {
    if (_isUpdatingBlocks) return;
    final idx = _blocks.indexOf(block);
    if (idx == -1) return;

    final text = block.controller.text;

    if (text.contains('\n')) {
      // Enter di bullet/checklist kosong -> keluar ke blok text.
      if ((block.type == _EditorBlockType.bullet ||
              block.type == _EditorBlockType.checklist) &&
          text.trim().isEmpty) {
        _isUpdatingBlocks = true;
        final textBlock = _createBlock(
          _EditorBlockType.text,
          align: _defaultAlignAfterEnter,
        );
        block.controller.dispose();
        block.focusNode.dispose();
        block.keyFocusNode.dispose();
        _blocks[idx] = textBlock;
        _isUpdatingBlocks = false;

        setState(() {
          _activeBlockIndex = idx;
          _textAlign = textBlock.align;
          _isBulletMode = false;
          _isChecklistMode = false;
          _isSaved = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) textBlock.focusNode.requestFocus();
        });
        _syncControllerFromBlocks();
        _onTextChanged();
        return;
      }

      final parts = text.split('\n');
      final before = parts.first;
      final afterLines = parts.sublist(1);

      _isUpdatingBlocks = true;
      block.controller.value = TextEditingValue(
        text: before,
        selection: TextSelection.collapsed(offset: before.length),
      );

      final nextType = block.type == _EditorBlockType.text
          ? _EditorBlockType.text
          : block.type;
      final nextAlign = block.type == _EditorBlockType.text
          ? _defaultAlignAfterEnter
          : block.align;

      final insertedBlocks = <_EditorBlock>[];
      for (final line in afterLines) {
        insertedBlocks.add(
          _createBlock(
            nextType,
            text: line,
            align: nextAlign,
          ),
        );
      }
      _blocks.insertAll(idx + 1, insertedBlocks);
      _isUpdatingBlocks = false;

      final focusBlock = insertedBlocks.first;
      final focusIdx = idx + 1;

      setState(() {
        _activeBlockIndex = focusIdx;
        _textAlign = focusBlock.align;
        _isBulletMode = focusBlock.type == _EditorBlockType.bullet;
        _isChecklistMode = focusBlock.type == _EditorBlockType.checklist;
        _isSaved = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) focusBlock.focusNode.requestFocus();
      });
      _syncControllerFromBlocks();
      _onTextChanged();
      return;
    }

    _syncControllerFromBlocks();
    _onTextChanged();
  }

  void _handleKeyEventForBlock(_EditorBlock block, KeyEvent event) {
    if (event is! KeyDownEvent) return;
    if (event.logicalKey != LogicalKeyboardKey.backspace) return;
    final idx = _blocks.indexOf(block);
    if (idx == -1) return;
    final sel = block.controller.selection;
    final atStart = !sel.isValid || (sel.isCollapsed && sel.baseOffset == 0);
    if (!atStart && block.controller.text.isNotEmpty) return;
    // Batal bullet/checklist saat kosong & tekan Backspace
    if ((block.type == _EditorBlockType.bullet ||
            block.type == _EditorBlockType.checklist) &&
        block.controller.text.isEmpty) {
      final currentAlign = block.align;
      final focus = block.focusNode;
      final keyFocus = block.keyFocusNode;
      final ctrl = block.controller;
      _isUpdatingBlocks = true;
      _blocks[idx] = _createBlock(
        _EditorBlockType.text,
        text: '',
        align: currentAlign,
      );
      _isUpdatingBlocks = false;
      ctrl.dispose();
      focus.dispose();
      keyFocus.dispose();

      setState(() {
        _activeBlockIndex = idx;
        _isBulletMode = false;
        _isChecklistMode = false;
        _isSaved = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _blocks[idx].focusNode.requestFocus();
      });
      _syncControllerFromBlocks();
      return;
    }

    // Hapus blok/paragraf kosong (atau gabung ke blok sebelumnya)
    if (block.controller.text.isEmpty && idx > 0) {
      int prevIdx = idx - 1;
      while (prevIdx > 0 && _blocks[prevIdx].type == _EditorBlockType.image) {
        prevIdx--;
      }
      final prevBlock = _blocks[prevIdx];
      if (prevBlock.type == _EditorBlockType.image) return;
      final removed = _blocks.removeAt(idx);
      removed.controller.dispose();
      removed.focusNode.dispose();
      removed.keyFocusNode.dispose();
      final targetIdx = _blocks.indexOf(prevBlock);
      final cursorPos = prevBlock.controller.text.length;
      prevBlock.controller.selection = TextSelection.collapsed(offset: cursorPos);

      setState(() {
        _activeBlockIndex = targetIdx;
        _isBulletMode = prevBlock.type == _EditorBlockType.bullet;
        _isChecklistMode = prevBlock.type == _EditorBlockType.checklist;
        _isSaved = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) prevBlock.focusNode.requestFocus();
      });
      _syncControllerFromBlocks();
      return;
    } else if (atStart && idx > 0 && _blocks[idx - 1].type != _EditorBlockType.image) {
      final prevBlock = _blocks[idx - 1];
      final prevLen = prevBlock.controller.text.length;
      final mergedText = prevBlock.controller.text + block.controller.text;

      final removed = _blocks.removeAt(idx);
      removed.controller.dispose();
      removed.focusNode.dispose();
      removed.keyFocusNode.dispose();

      _isUpdatingBlocks = true;
      prevBlock.controller.value = TextEditingValue(
        text: mergedText,
        selection: TextSelection.collapsed(offset: prevLen),
      );
      _isUpdatingBlocks = false;

      setState(() {
        _activeBlockIndex = idx - 1;
        _isBulletMode = prevBlock.type == _EditorBlockType.bullet;
        _isChecklistMode = prevBlock.type == _EditorBlockType.checklist;
        _isSaved = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) prevBlock.focusNode.requestFocus();
      });
      _syncControllerFromBlocks();
    }
  }

  void _syncControllerFromBlocks() {
    final buffer = StringBuffer();
    final collectedImages = <Uint8List>[];

    for (int i = 0; i < _blocks.length; i++) {
      final b = _blocks[i];
      if (i > 0) buffer.write('\n');
      switch (b.type) {
        case _EditorBlockType.text:
          final alignTag =b.align == TextAlign.start ? '' : '[[align:${b.align.name}]]';
          buffer.write('$alignTag${b.controller.text}');
        case _EditorBlockType.bullet:
          buffer.write('• ${b.controller.text}');
        case _EditorBlockType.checklist:
          buffer.write('${b.checked ? '☑' : '☐'} ${b.controller.text}');
        case _EditorBlockType.image:
          if (b.imageBytes != null) {
            final imgIdx = collectedImages.length;
            collectedImages.add(b.imageBytes!);
            buffer.write('[[img:$imgIdx]]');
          }
      }
    }

    _inlineImages
      ..clear()
      ..addAll(collectedImages);
    final nextText = buffer.toString();
    if (_contentController.text != nextText) {
      _isApplyingHistory = true;
      try {
        _contentController.text = nextText;
        _lastContentValue = _contentController.value;
      } finally {
        _isApplyingHistory = false;
      }
    }
  }

  void _toggleActiveBlockType(_EditorBlockType targetType) {
    if (_blocks.isEmpty) return;
    final idx = _activeBlockIndex.clamp(0, _blocks.length - 1);
    final currentBlock = _blocks[idx];
    if (currentBlock.type == _EditorBlockType.image) return;

    final newType = currentBlock.type == targetType
        ? _EditorBlockType.text
        : targetType;

    final text = currentBlock.controller.text;
    final sel = currentBlock.controller.selection;
    final cursorOffset = sel.isValid
        ? sel.baseOffset.clamp(0, text.length)
        : text.length;

    // Cari batas baris aktif saja (\n sebelum dan sesudah kursor).
    final lineStart = text.lastIndexOf('\n', cursorOffset > 0 ? cursorOffset - 1 : 0);
    final start = lineStart == -1 ? 0 : lineStart + 1;
    final lineEnd = text.indexOf('\n', cursorOffset);
    final end = lineEnd == -1 ? text.length : lineEnd;

    final before = text.substring(0, start);
    final activeLine = text.substring(start, end);
    final after = text.substring(end);

    final replacementBlocks = <_EditorBlock>[];
    if (before.isNotEmpty) {
      final cleanBefore = before.endsWith('\n')
          ? before.substring(0, before.length - 1)
          : before;
      replacementBlocks.add(
        _createBlock(
          currentBlock.type,
          text: cleanBefore,
          checked: currentBlock.checked,
          align: currentBlock.align,
        ),
      );
    }

    final activeBlock = _createBlock(
      newType,
      text: activeLine,
      checked: false,
      align: currentBlock.align,
    );
    final localCursor = (cursorOffset - start).clamp(0, activeLine.length);
    activeBlock.controller.selection = TextSelection.collapsed(offset: localCursor);
    final focusIdx = replacementBlocks.length;
    replacementBlocks.add(activeBlock);

    if (after.isNotEmpty) {
      final cleanAfter = after.startsWith('\n') ? after.substring(1) : after;
      replacementBlocks.add(
        _createBlock(
          currentBlock.type,
          text: cleanAfter,
          checked: currentBlock.checked,
          align: currentBlock.align,
        ),
      );
    }

    currentBlock.controller.dispose();
    currentBlock.focusNode.dispose();
    currentBlock.keyFocusNode.dispose();

    setState(() {
      _blocks.replaceRange(idx, idx + 1, replacementBlocks);
      _activeBlockIndex = idx + focusIdx;
      _isBulletMode = newType == _EditorBlockType.bullet;
      _isChecklistMode = newType == _EditorBlockType.checklist;
      _textAlign = activeBlock.align;
      _isSaved = false;
    });

    _syncControllerFromBlocks();
    _onTextChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final targetIdx = (_activeBlockIndex).clamp(0, _blocks.length - 1);
      _blocks[targetIdx].focusNode.requestFocus();
    });
  }

  Future<void> _loadCustomTags() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_kCustomTagsStorageKey) ?? const [];
    final hidden = prefs.getStringList(_kHiddenTagsStorageKey) ?? const [];
    if (!mounted) return;
    setState(() {
      _hiddenTags = hidden
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty && e != 'pinned')
          .toList();
      _savedCustomTags = saved
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty && !_isPinnedTag(e))
          .toList();
    });
  }

  Future<void> _saveCustomTags() async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = _savedCustomTags
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !_isPinnedTag(e))
        .toSet()
        .toList()
      ..sort();
    _savedCustomTags = cleaned;
    await prefs.setStringList(_kCustomTagsStorageKey, _savedCustomTags);
  }



  @override
    void dispose() {
      _debounce?.cancel();
      _historyGroupTimer?.cancel();
      _titleController.removeListener(_onTextChanged);
      _contentController.removeListener(_onContentChanged);
      _contentController.removeListener(_onContentSelectionOrStyleChanged);
      _contentFocusNode.removeListener(_onContentFocusChanged);

      for (final b in _blocks) {
        b.controller.dispose();
        b.focusNode.dispose();
        b.keyFocusNode.dispose();
      }
      _blocks.clear();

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
                                      imageBytes == null && _inlineImages.isEmpty) {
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
                                      tags: _tags,
                                      isPrivate: _isPrivate,
                                      backgroundImageBytes: imageBytes,
                                      appearanceMode: appearanceMode,
                                      inlineImages: List<Uint8List>.from(_inlineImages),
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
                                      value: _EditorMenuAction.markSaved,
                                      child: Row(
                                        children: [
                                          Icon(Icons.cloud_done_outlined),
                                          SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              'Tandai tersimpan',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ];
                                },
                              ),
                            ],
                          ),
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
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ..._tags.map((tag) {
                                      final isPinned = _isPinnedTag(tag);
                                      return FilterChip(
                                        avatar: Icon(
                                          isPinned
                                              ? Icons.push_pin
                                              : Icons.sell_outlined,
                                          size: 15,
                                          color: isPinned
                                              ? const Color(0xFFC9A882)
                                              : secondaryText,
                                        ),
                                        label: Text(
                                          tag,
                                          style: TextStyle(color: primaryText),
                                        ),
                                        selected: true,
                                        showCheckmark: false,
                                        backgroundColor: panelColor,
                                        selectedColor: panelColor,
                                        side: BorderSide(color: borderColor),
                                        onSelected: isPinned
                                            ? null
                                            : (_) {
                                                setState(() {
                                                  _tags.remove(tag);
                                                  _isSaved = false;
                                                });
                                              },
                                      );
                                    }),
                                    ActionChip(
                                      avatar: Icon(Icons.add, size: 16, color: secondaryText),
                                      label: Text('Tag', style: TextStyle(color: primaryText)),
                                      backgroundColor: panelColor,
                                      side: BorderSide(color: borderColor),
                                      onPressed: () => _openTagPickerSheet(panelColor, borderColor),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 22),
                                // Area Teks Catatan
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: List.generate(_blocks.length, (i) {
                                    final b = _blocks[i];

                                    if (b.type == _EditorBlockType.image && b.imageBytes != null) {
                                      return Padding(
                                        padding: const EdgeInsets.only(bottom: 12),
                                        child: Stack(
                                          alignment: Alignment.topRight,
                                          children: [
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(14),
                                              child: Image.memory(b.imageBytes!, fit: BoxFit.cover),
                                            ),
                                            IconButton.filledTonal(
                                              icon: const Icon(Icons.close, size: 18),
                                              onPressed: () {
                                                final removed = _blocks.removeAt(i);
                                                removed.controller.dispose();
                                                removed.focusNode.dispose();
                                                removed.keyFocusNode.dispose();
                                                setState(() => _isSaved = false);
                                                _syncControllerFromBlocks();
                                              },
                                            ),
                                          ],
                                        ),
                                      );
                                    }

                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: KeyboardListener(
                                        focusNode: b.keyFocusNode,
                                        onKeyEvent: (event) => _handleKeyEventForBlock(b, event),
                                        child: Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            if (b.type == _EditorBlockType.bullet)
                                              Padding(
                                                padding: const EdgeInsets.only(top: 6, left: 10, right: 8),
                                                child: Text('•', style: TextStyle(fontSize: 21, color: primaryText)),
                                              ),
                                            if (b.type == _EditorBlockType.checklist)
                                              Material(
                                                color: Colors.transparent,
                                                child: InkWell(
                                                  borderRadius: BorderRadius.circular(6),
                                                  onTap: () {
                                                    setState(() {
                                                      b.checked = !b.checked;
                                                      _isSaved = false;
                                                    });
                                                    _syncControllerFromBlocks();
                                                  },
                                                  child: Padding(
                                                    padding: const EdgeInsets.only(top: 6, left: 10, right: 8),
                                                    child: Icon(
                                                      b.checked ? Icons.check_box : Icons.check_box_outline_blank,
                                                      size: 22,
                                                      color: primaryText,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            Expanded(
                                              child: TextField(
                                                controller: b.controller,
                                                focusNode: b.focusNode,
                                                textAlign: b.align,
                                                maxLines: null,
                                                onTap: () {
                                                  if (_activeBlockIndex != i) {
                                                    setState(() {
                                                      _activeBlockIndex = i;
                                                      _textAlign = b.align;
                                                      _isBulletMode = b.type == _EditorBlockType.bullet;
                                                      _isChecklistMode = b.type == _EditorBlockType.checklist;
                                                      _isBold = b.controller.isSelectionBold;
                                                      _isItalic = b.controller.isSelectionItalic;
                                                      _isUnderline = b.controller.isSelectionUnderline;
                                                    });
                                                  }
                                                },
                                                cursorColor: primaryText,
                                                style: TextStyle(
                                                  fontFamily: 'serif',
                                                  fontSize: 21,
                                                  height: 1.4,
                                                  color: primaryText,
                                                  decoration: b.type == _EditorBlockType.checklist && b.checked
                                                      ? TextDecoration.lineThrough
                                                      : null,
                                                  shadows: shadowList,
                                                ),
                                                decoration: InputDecoration(
                                                  border: InputBorder.none,
                                                  isCollapsed: true,
                                                  hintText: i == 0 && _blocks.length == 1 ? 'Start writing...' : null,
                                                  hintStyle: TextStyle(color: secondaryText, shadows: shadowList),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }),
                                )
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
                                onTap: () {
                                  final ctrl = _activeTextController;
                                  if (ctrl == null) return;
                                  ctrl.toggleStyleOnSelection(bold: true);
                                  _onContentSelectionOrStyleChanged();
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isBold ? activeControlColor : inactiveControlColor,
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
                                onTap: () {
                                  final ctrl = _activeTextController;
                                  if (ctrl == null) return;
                                  ctrl.toggleStyleOnSelection(italic: true);
                                  _onContentSelectionOrStyleChanged();
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isItalic ? activeControlColor : inactiveControlColor,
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
                                onTap: () {
                                  final ctrl = _activeTextController;
                                  if (ctrl == null) return;
                                  ctrl.toggleStyleOnSelection(underline: true);
                                  _onContentSelectionOrStyleChanged();
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isUnderline ? activeControlColor : inactiveControlColor,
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
                                onTap: () {
                                  if (_blocks.isEmpty) return;
                                  final idx = _activeBlockIndex.clamp(0, _blocks.length - 1);
                                  final block = _blocks[idx];
                                  if (block.type == _EditorBlockType.image) return;
                                  final next = _nextTextAlign(block.align);
                                  setState(() {
                                    _activeBlockIndex = idx;
                                    block.align = next;
                                    _textAlign = next;
                                    _isSaved = false;
                                  });
                                  _syncControllerFromBlocks();
                                  _onTextChanged();
                                },
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _textAlign == TextAlign.start
                                        ? inactiveControlColor
                                        : activeControlColor,
                                  ),
                                  child: Icon(
                                    _alignIcon(_textAlign),
                                    size: 20,
                                    color: controlIconColor,
                                  ),
                                ),
                              ),

                              // Bullet List
                              GestureDetector(
                                onTap: () => _toggleActiveBlockType(_EditorBlockType.bullet),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isBulletMode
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
                                onTap: () => _toggleActiveBlockType(_EditorBlockType.checklist),
                                child: Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _isChecklistMode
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
                                onTap: () async {
                                  final bytes = await ThemeController.instance.pickImageBytes();
                                  if (bytes == null || !mounted) return;

                                  final insertAt = (_activeBlockIndex + 1).clamp(0, _blocks.length);
                                  final imgBlock = _createBlock(_EditorBlockType.image, imageBytes: bytes);
                                  final trailingTextBlock = _createBlock(_EditorBlockType.text);

                                  setState(() {
                                    _blocks.insert(insertAt, imgBlock);
                                    _blocks.insert(insertAt + 1, trailingTextBlock);
                                    _activeBlockIndex = insertAt + 1;
                                    _isSaved = false;
                                  });
                                  _syncControllerFromBlocks();
                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                    if (mounted) trailingTextBlock.focusNode.requestFocus();
                                  });
                                  _onTextChanged();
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
}

/// Nilai yang dikembalikan ke pustaka saat rute editor ditutup.
class NoteEditorResult {
  final String title;
  final String content;
  final String folder;
  final List<String> tags;
  final Uint8List? backgroundImageBytes;
  final ThemeMode appearanceMode;
  final bool isPrivate;
  final List<Uint8List> inlineImages;

  const NoteEditorResult({
    required this.title,
    required this.content,
    required this.folder,
    required this.tags,
    required this.backgroundImageBytes,
    required this.appearanceMode,
    required this.isPrivate,
    this.inlineImages = const [],
  });
}

enum _EditorBlockType { text, bullet, checklist, image }

class _EditorBlock {
  _EditorBlock({
    required this.type,
    required this.controller,
    required this.focusNode,
    required this.keyFocusNode,
    this.align = TextAlign.start,
    this.checked = false,
    this.imageBytes,
  });

  final _EditorBlockType type;
  final _RichNoteController controller;
  final FocusNode focusNode;
  final FocusNode keyFocusNode;
  TextAlign align;
  bool checked;
  final Uint8List? imageBytes;
}

// bantuan untuk edit isi note (agar bold/italic/underline hanya terkena di yang didrag)
class _FormatSpan {
  int start;
  int end;
  bool bold;
  bool italic;
  bool underline;

  _FormatSpan({
    required this.start,
    required this.end,
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  bool get isEmptyStyle => !bold && !italic && !underline;
}

class _RichNoteController extends TextEditingController {
  _RichNoteController({super.text});

  final List<_FormatSpan> _spans = [];
  String _lastText = '';

  void syncInitialText(String text) {
    _lastText = text;
    _spans.clear();
  }

  bool _hasStyleAtSelection({
    required bool isBold,
    required bool isItalic,
    required bool isUnderline,
  }) {
    final sel = selection;
    if (!sel.isValid) return false;

    final start = sel.start < sel.end ? sel.start : sel.end;
    final end = sel.start < sel.end ? sel.end : sel.start;

    // Jika sedang drag/memilih rentang teks: aktif jika seluruh rentang punya gaya tersebut.
    if (start < end) {
      return _rangeHasStyle(
        start,
        end,
        isBold: isBold,
        isItalic: isItalic,
        isUnderline: isUnderline,
      );
    }

    // Jika hanya kursor (collapsed): cek karakter tepat di kirinya.
    if (start == 0 || text.isEmpty) return false;
    return _rangeHasStyle(
      start - 1,
      start,
      isBold: isBold,
      isItalic: isItalic,
      isUnderline: isUnderline,
    );
  }

  bool get isSelectionBold =>
      _hasStyleAtSelection(isBold: true, isItalic: false, isUnderline: false);

  bool get isSelectionItalic =>
      _hasStyleAtSelection(isBold: false, isItalic: true, isUnderline: false);

  bool get isSelectionUnderline =>
      _hasStyleAtSelection(isBold: false, isItalic: false, isUnderline: true);



  void toggleStyleOnSelection({
    bool? bold,
    bool? italic,
    bool? underline,
  }) {
    final sel = selection;
    if (!sel.isValid || sel.isCollapsed) return;

    final start = sel.start < sel.end ? sel.start : sel.end;
    final end = sel.start < sel.end ? sel.end : sel.start;
    if (start == end) return;

    // Cek apakah seluruh rentang sudah punya gaya yang diminta (untuk toggle off).
    final allHaveBold = bold == true && _rangeHasStyle(start, end, isBold: true);
    final allHaveItalic =
        italic == true && _rangeHasStyle(start, end, isItalic: true);
    final allHaveUnderline =
        underline == true && _rangeHasStyle(start, end, isUnderline: true);

    final nextSpans = <_FormatSpan>[];
    for (final s in _spans) {
      if (s.end <= start || s.start >= end) {
        nextSpans.add(s);
        continue;
      }
      // Bagian kiri di luar seleksi
      if (s.start < start) {
        nextSpans.add(
          _FormatSpan(
            start: s.start,
            end: start,
            bold: s.bold,
            italic: s.italic,
            underline: s.underline,
          ),
        );
      }
      // Bagian irisan di dalam seleksi
      final ovStart = s.start > start ? s.start : start;
      final ovEnd = s.end < end ? s.end : end;
      final newBold = bold == true ? !allHaveBold : s.bold;
      final newItalic = italic == true ? !allHaveItalic : s.italic;
      final newUnderline = underline == true ? !allHaveUnderline : s.underline;
      if (newBold || newItalic || newUnderline) {
        nextSpans.add(
          _FormatSpan(
            start: ovStart,
            end: ovEnd,
            bold: newBold,
            italic: newItalic,
            underline: newUnderline,
          ),
        );
      }
      // Bagian kanan di luar seleksi
      if (s.end > end) {
        nextSpans.add(
          _FormatSpan(
            start: end,
            end: s.end,
            bold: s.bold,
            italic: s.italic,
            underline: s.underline,
          ),
        );
      }
    }

    // Tambahkan span baru untuk bagian seleksi yang belum ter-cover.
    final addBold = bold == true && !allHaveBold;
    final addItalic = italic == true && !allHaveItalic;
    final addUnderline = underline == true && !allHaveUnderline;
    if (addBold || addItalic || addUnderline) {
      nextSpans.add(
        _FormatSpan(
          start: start,
          end: end,
          bold: addBold,
          italic: addItalic,
          underline: addUnderline,
        ),
      );
    }

    _spans
      ..clear()
      ..addAll(_mergeSpans(nextSpans));
    notifyListeners();
  }

  bool _rangeHasStyle(
    int start,
    int end, {
    bool isBold = false,
    bool isItalic = false,
    bool isUnderline = false,
  }) {
    for (int pos = start; pos < end; pos++) {
      bool matched = false;
      for (final s in _spans) {
        if (s.start <= pos && pos < s.end) {
          if (isBold && s.bold) matched = true;
          if (isItalic && s.italic) matched = true;
          if (isUnderline && s.underline) matched = true;
        }
      }
      if (!matched) return false;
    }
    return true;
  }

  List<_FormatSpan> _mergeSpans(List<_FormatSpan> raw) {
    final cleaned = raw.where((s) => s.end > s.start && !s.isEmptyStyle).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final merged = <_FormatSpan>[];
    for (final s in cleaned) {
      if (merged.isNotEmpty &&
          merged.last.end == s.start &&
          merged.last.bold == s.bold &&
          merged.last.italic == s.italic &&
          merged.last.underline == s.underline) {
        merged.last.end = s.end;
      } else {
        merged.add(s);
      }
    }
    return merged;
  }

  @override
  set value(TextEditingValue newValue) {
    final oldText = _lastText;
    final newText = newValue.text;
    if (oldText != newText) {
      _shiftSpansOnEdit(oldText, newText);
      _lastText = newText;
    }
    super.value = newValue;
  }

  void _shiftSpansOnEdit(String oldText, String newText) {
    int prefix = 0;
    final minLen = oldText.length < newText.length ? oldText.length : newText.length;
    while (prefix < minLen && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }
    int oldSuffix = oldText.length;
    int newSuffix = newText.length;
    while (oldSuffix > prefix &&
        newSuffix > prefix &&
        oldText.codeUnitAt(oldSuffix - 1) == newText.codeUnitAt(newSuffix - 1)) {
      oldSuffix--;
      newSuffix--;
    }
    final removedLen = oldSuffix - prefix;
    final insertedLen = newSuffix - prefix;
    final delta = insertedLen - removedLen;

    final updated = <_FormatSpan>[];
    for (final s in _spans) {
      if (s.end <= prefix) {
        updated.add(s);
      } else if (s.start >= oldSuffix) {
        updated.add(
          _FormatSpan(
            start: s.start + delta,
            end: s.end + delta,
            bold: s.bold,
            italic: s.italic,
            underline: s.underline,
          ),
        );
      } else {
        final newStart = s.start < prefix ? s.start : prefix;
        final newEnd = (s.end + delta).clamp(newStart, newText.length);
        if (newEnd > newStart) {
          updated.add(
            _FormatSpan(
              start: newStart,
              end: newEnd,
              bold: s.bold,
              italic: s.italic,
              underline: s.underline,
            ),
          );
        }
      }
    }
    _spans
      ..clear()
      ..addAll(_mergeSpans(updated));
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    if (text.isEmpty || _spans.isEmpty) {
      return TextSpan(text: text, style: style);
    }

    final boundaries = <int>{0, text.length};
    for (final s in _spans) {
      if (s.start >= 0 && s.start <= text.length) boundaries.add(s.start);
      if (s.end >= 0 && s.end <= text.length) boundaries.add(s.end);
    }
    final sorted = boundaries.toList()..sort();

    final children = <TextSpan>[];
    for (int i = 0; i < sorted.length - 1; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      if (b <= a) continue;

      bool bold = false;
      bool italic = false;
      bool underline = false;
      for (final s in _spans) {
        if (s.start <= a && b <= s.end) {
          if (s.bold) bold = true;
          if (s.italic) italic = true;
          if (s.underline) underline = true;
        }
      }

      final base = style ?? const TextStyle();
      children.add(
        TextSpan(
          text: text.substring(a, b),
          style: base.copyWith(
            fontWeight: bold ? FontWeight.w700 : base.fontWeight,
            fontStyle: italic ? FontStyle.italic : base.fontStyle,
            decoration: underline
                ? TextDecoration.underline
                : base.decoration,
          ),
        ),
      );
    }

    return TextSpan(style: style, children: children);
  }
}

