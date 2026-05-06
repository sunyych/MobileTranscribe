import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/note_record.dart';
import '../../providers.dart';
import '../../services/markdown_export.dart';
import '../../services/note_export_service.dart';

class NoteDetailScreen extends ConsumerStatefulWidget {
  const NoteDetailScreen({super.key, required this.noteId});

  final int noteId;

  @override
  ConsumerState<NoteDetailScreen> createState() => _NoteDetailScreenState();
}

class _NoteDetailScreenState extends ConsumerState<NoteDetailScreen> {
  TextEditingController? _title;
  TextEditingController? _body;
  TextEditingController? _tags;
  String _source = 'note';
  int? _boundNoteId;

  @override
  void dispose() {
    _title?.dispose();
    _body?.dispose();
    _tags?.dispose();
    super.dispose();
  }

  String _effectiveSource(String raw) {
    const allowed = {'note', 'meeting', 'class', 'daily'};
    if (allowed.contains(raw)) {
      return raw;
    }
    return 'note';
  }

  void _bindControllers(NoteRecord note) {
    if (_boundNoteId == note.id) {
      return;
    }
    _title?.dispose();
    _body?.dispose();
    _tags?.dispose();
    _title = TextEditingController(text: note.title);
    _body = TextEditingController(text: note.body);
    _tags = TextEditingController(text: note.tags);
    _source = _effectiveSource(note.source);
    _boundNoteId = note.id;
  }

  Future<void> _save(NoteRecord baseline) async {
    final t = _title;
    final b = _body;
    final g = _tags;
    if (t == null || b == null || g == null || baseline.id == null) {
      return;
    }
    final now = DateTime.now();
    final updated = baseline.copyWith(
      title: t.text.trim().isEmpty ? baseline.title : t.text.trim(),
      body: b.text,
      tags: g.text,
      source: _source,
      updatedAt: now,
    );
    await ref.read(appDatabaseProvider).updateNote(updated);
    ref.invalidate(notesListProvider);
    ref.invalidate(noteByIdProvider(widget.noteId));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved')),
      );
    }
  }

  Future<void> _delete(NoteRecord baseline) async {
    final id = baseline.id;
    if (id == null) {
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete note?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) {
      return;
    }
    await ref.read(appDatabaseProvider).deleteNote(id);
    ref.invalidate(notesListProvider);
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _share(NoteRecord note) async {
    final md = const MarkdownExport().build(note);
    final name = const MarkdownExport().safeFileName(note);
    await const NoteExportService().shareMarkdown(fileName: name, content: md);
  }

  Future<void> _saveFile(NoteRecord note) async {
    final md = const MarkdownExport().build(note);
    final name = const MarkdownExport().safeFileName(note);
    final ok = await const NoteExportService().saveMarkdownToUserLocation(
      fileName: name,
      content: md,
    );
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(ok ? 'Saved Markdown file' : 'Save cancelled')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final asyncNote = ref.watch(noteByIdProvider(widget.noteId));
    return asyncNote.when(
      data: (note) {
        if (note == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Note')),
            body: const Center(child: Text('Note not found')),
          );
        }
        _bindControllers(note);
        final t = _title!;
        final b = _body!;
        final g = _tags!;
        final created = DateFormat('yyyy-MM-dd HH:mm').format(note.createdAt);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Note'),
            actions: [
              IconButton(
                tooltip: 'Save',
                onPressed: () => _save(note),
                icon: const Icon(Icons.save_outlined),
              ),
              PopupMenuButton<String>(
                onSelected: (value) async {
                  final draft = note.copyWith(
                    title: t.text.trim().isEmpty ? note.title : t.text.trim(),
                    body: b.text,
                    tags: g.text,
                    source: _source,
                    updatedAt: DateTime.now(),
                  );
                  if (value == 'share') {
                    await _share(draft);
                  } else if (value == 'savefile') {
                    await _saveFile(draft);
                  } else if (value == 'delete') {
                    await _delete(note);
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'share', child: Text('Share Markdown')),
                  PopupMenuItem(
                      value: 'savefile', child: Text('Save Markdown…')),
                  PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Created: $created', style: theme.textTheme.labelLarge),
              const SizedBox(height: 12),
              TextField(
                controller: t,
                decoration: const InputDecoration(labelText: 'Title'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _source,
                decoration: const InputDecoration(labelText: 'Source'),
                items: const [
                  DropdownMenuItem(value: 'note', child: Text('note')),
                  DropdownMenuItem(value: 'meeting', child: Text('meeting')),
                  DropdownMenuItem(value: 'class', child: Text('class')),
                  DropdownMenuItem(value: 'daily', child: Text('daily')),
                ],
                onChanged: (v) {
                  if (v == null) {
                    return;
                  }
                  setState(() => _source = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: g,
                decoration: const InputDecoration(
                  labelText: 'Tags',
                  helperText:
                      'Comma-separated, also written to YAML frontmatter',
                ),
              ),
              const SizedBox(height: 12),
              Text('Body', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              TextField(
                controller: b,
                minLines: 8,
                maxLines: 24,
                decoration: const InputDecoration(alignLabelWithHint: true),
              ),
            ],
          ),
        );
      },
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Note')),
        body: const Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Note')),
        body: Center(child: Text('Error: $e')),
      ),
    );
  }
}
