import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Dialog PIN hingga sepuluh digit yang dapat dipakai untuk verifikasi dan konfirmasi.
Future<String?> showPinEntryDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  String submitLabel = 'Lanjutkan',
}) => showDialog<String>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _PinEntryDialog(
    title: title,
    subtitle: subtitle,
    submitLabel: submitLabel,
  ),
);

class _PinEntryDialog extends StatefulWidget {
  const _PinEntryDialog({
    required this.title,
    this.subtitle,
    required this.submitLabel,
  });
  final String title;
  final String? subtitle;
  final String submitLabel;

  @override
  State<_PinEntryDialog> createState() => _PinEntryDialogState();
}

class _PinEntryDialogState extends State<_PinEntryDialog> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String? _error;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    if (_isSubmitting) return;
    final pin = _controller.text;
    if (!RegExp(r'^\d{1,10}$').hasMatch(pin)) {
      setState(() => _error = 'Masukkan PIN berupa 1–10 angka.');
      return;
    }
    _isSubmitting = true;
    Navigator.of(context).pop(pin);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.subtitle != null) ...[
          Text(widget.subtitle!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
        ],
        const Text(
          'PIN maksimal 10 angka. Anda boleh menggunakan kurang dari 10 angka.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          focusNode: _focusNode,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          maxLength: 10,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          onChanged: (_) => setState(() => _error = null),
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            hintText: '••••••••••',
            counterText: '${_controller.text.length}/10',
            errorText: _error,
            border: const OutlineInputBorder(),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      FilledButton(onPressed: _submit, child: Text(widget.submitLabel)),
    ],
  );
}
