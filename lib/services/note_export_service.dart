import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Shares or saves Markdown bytes using platform UI.
class NoteExportService {
  const NoteExportService();

  Future<void> shareMarkdown({
    required String fileName,
    required String content,
  }) async {
    final dir = await getTemporaryDirectory();
    final path = p.join(dir.path, fileName);
    final file = File(path);
    await file.writeAsString(content, flush: true);
    await Share.shareXFiles([XFile(path)], text: 'Obsidian note');
  }

  Future<bool> saveMarkdownToUserLocation({
    required String fileName,
    required String content,
  }) async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save Markdown',
      fileName: fileName,
      type: FileType.custom,
      allowedExtensions: const ['md'],
    );
    if (path == null) {
      return false;
    }
    final resolved = path.toLowerCase().endsWith('.md') ? path : '$path.md';
    final file = File(resolved);
    await file.writeAsString(content, flush: true);
    return true;
  }
}
