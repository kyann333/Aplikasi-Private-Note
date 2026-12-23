import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

Future<void> bagikanCatatan(
  BuildContext context, {
  required String judul,
  required String isi,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final format = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.picture_as_pdf_outlined),
            title: const Text('Bagikan sebagai PDF'),
            onTap: () => Navigator.pop(context, 'pdf'),
          ),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Bagikan sebagai Word'),
            onTap: () => Navigator.pop(context, 'docx'),
          ),
        ],
      ),
    ),
  );
  if (format == null) return;

  try {
    final title = judul.trim().isEmpty ? 'Tanpa judul' : judul.trim();
    final bytes = format == 'pdf'
        ? await _buatPdf(title, isi)
        : _buatWord(title, isi);
    final safeName = title.replaceAll(RegExp(r'[\\/:*?"<>|\n]'), '_');
    final fileName = '$safeName.$format';
    final mimeType = format == 'pdf'
        ? 'application/pdf'
        : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';

    final xFile = XFile.fromData(
      bytes,
      mimeType: mimeType,
      name: fileName,
    );

    if (kIsWeb) {
      // Di Web, langsung unduh file agar tidak terblokir Web Share API.
      await xFile.saveTo(fileName);
    } else {
      await SharePlus.instance.share(
        ShareParams(
          files: [xFile],
          fileNameOverrides: [fileName],
        ),
      );
    }
  } catch (e) {
    debugPrint('Gagal membagikan: $e');
    messenger.showSnackBar(
      const SnackBar(content: Text('Gagal membagikan catatan.')),
    );
  }
}

// Font bawaan PDF tidak punya simbol ini, jadi diganti.
String _amankanUntukPdf(String text) => text
    .replaceAll('•', '-')
    .replaceAll('☐', '[ ]')
    .replaceAll('☑', '[x]')
    .replaceAll(RegExp('[“”]'), '"')
    .replaceAll(RegExp('[‘’]'), "'");

Future<Uint8List> _buatPdf(String judul, String isi) {
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      build: (_) => [
        pw.Text(
          _amankanUntukPdf(judul),
          style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 16),
        for (final line in _amankanUntukPdf(isi).split('\n'))
          line.isEmpty ? pw.SizedBox(height: 12) : pw.Paragraph(text: line),
      ],
    ),
  );
  return doc.save();
}

Uint8List _buatWord(String judul, String isi) {
  String escape(String s) => const HtmlEscape(HtmlEscapeMode.element)
      .convert(s.replaceAll(RegExp(r'[\x00-\x08\x0B-\x1F]'), ''));

  String paragraph(String text, {bool heading = false}) {
    final style = heading ? '<w:rPr><w:b/><w:sz w:val="36"/></w:rPr>' : '';
    return '<w:p><w:r>$style<w:t xml:space="preserve">${escape(text)}</w:t></w:r></w:p>';
  }

  final files = {
    '[Content_Types].xml':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
        '</Types>',
    '_rels/.rels':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
        '</Relationships>',
    'word/document.xml':
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>'
        '${paragraph(judul, heading: true)}'
        '${isi.split('\n').map(paragraph).join()}'
        '</w:body></w:document>',
  };

  final archive = Archive();
  files.forEach((name, content) {
    final data = utf8.encode(content);
    archive.addFile(ArchiveFile(name, data.length, data));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}