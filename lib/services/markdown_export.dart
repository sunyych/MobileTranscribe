import 'package:intl/intl.dart';

import '../data/note_record.dart';

/// Builds Obsidian-friendly Markdown with YAML frontmatter.
class MarkdownExport {
  const MarkdownExport();

  String build(NoteRecord note) {
    final created = note.createdAt;
    final sessionDate = DateFormat('yyyy-MM-dd').format(created);
    final hour = created.hour.toString().padLeft(2, '0');
    final nextHour = ((created.hour + 1) % 24).toString().padLeft(2, '0');
    final bucket = '$hour:00-$nextHour:00';
    final createdIso = created.toIso8601String();
    final tagsYaml = note.tagList.map((t) => '  - $t').join('\n');
    final tagsBlock = note.tagList.isEmpty ? '  []' : tagsYaml;
    final displayTime = DateFormat('yyyy-MM-dd HH:mm').format(created);
    final titleEsc = note.title.replaceAll('"', r'\"');

    return '''---
title: "$titleEsc"
created: $createdIso
session_date: $sessionDate
session_time_bucket: "$bucket"
tags:
$tagsBlock
source: ${note.source}
---

> $displayTime

${note.body}
''';
  }

  String safeFileName(NoteRecord note) {
    final idPart = note.id?.toString() ?? 'draft';
    final raw =
        note.title.trim().isEmpty ? 'note-$idPart' : note.title.trim();
    final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return '$cleaned.md';
  }
}
