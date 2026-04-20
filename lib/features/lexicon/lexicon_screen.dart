import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/lexicon_entry.dart';
import '../../providers.dart';
import '../../services/csv_lexicon_parser.dart';

class LexiconScreen extends ConsumerWidget {
  const LexiconScreen({super.key});

  Future<void> _addEntry(BuildContext context, WidgetRef ref) async {
    final pattern = TextEditingController();
    final replacement = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add lexicon entry'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pattern,
              decoration: const InputDecoration(labelText: 'Heard / pattern'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: replacement,
              decoration: const InputDecoration(labelText: 'Replacement'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Add')),
        ],
      ),
    );
    if (ok != true || !context.mounted) {
      return;
    }
    final p = pattern.text.trim();
    final r = replacement.text.trim();
    if (p.isEmpty || r.isEmpty) {
      return;
    }
    await ref.read(appDatabaseProvider).upsertLexicon(
          LexiconEntry(pattern: p, replacement: r, priority: 10),
        );
    ref.invalidate(lexiconListProvider);
  }

  Future<void> _importCsv(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['csv', 'txt'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) {
      return;
    }
    final file = result.files.single;
    final bytes = file.bytes;
    if (bytes == null && file.path == null) {
      return;
    }
    final raw = bytes != null
        ? String.fromCharCodes(bytes)
        : await File(file.path!).readAsString();
    final entries = const CsvLexiconParser().parse(raw);
    if (entries.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No rows parsed from CSV')),
        );
      }
      return;
    }
    await ref.read(appDatabaseProvider).insertLexiconBatch(entries);
    ref.invalidate(lexiconListProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${entries.length} entries')),
      );
    }
  }

  Future<void> _importContacts(BuildContext context, WidgetRef ref) async {
    final perm = await Permission.contacts.request();
    if (!perm.isGranted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contacts permission denied')),
        );
      }
      return;
    }
    final granted = await FlutterContacts.requestPermission();
    if (!granted) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Contacts permission denied')),
        );
      }
      return;
    }
    final contacts = await FlutterContacts.getContacts(withProperties: false);
    final entries = <LexiconEntry>[];
    for (final c in contacts) {
      final name = c.displayName.trim();
      if (name.isEmpty) {
        continue;
      }
      entries.add(LexiconEntry(pattern: name, replacement: name, priority: 3));
    }
    if (entries.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No contact names found')),
        );
      }
      return;
    }
    await ref.read(appDatabaseProvider).insertLexiconBatch(entries);
    ref.invalidate(lexiconListProvider);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Imported ${entries.length} names')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(lexiconListProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lexicon'),
        actions: [
          IconButton(
            tooltip: 'Import CSV',
            onPressed: () => _importCsv(context, ref),
            icon: const Icon(Icons.upload_file_outlined),
          ),
          IconButton(
            tooltip: 'Import contacts',
            onPressed: () => _importContacts(context, ref),
            icon: const Icon(Icons.import_contacts_outlined),
          ),
        ],
      ),
      body: async.when(
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text('No lexicon entries. Add manual rows or import CSV / contacts.'),
            );
          }
          return ListView.separated(
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final e = items[index];
              return ListTile(
                title: Text(e.pattern),
                subtitle: Text('→ ${e.replacement}'),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: e.id == null
                      ? null
                      : () async {
                          await ref.read(appDatabaseProvider).deleteLexicon(e.id!);
                          ref.invalidate(lexiconListProvider);
                        },
                ),
              );
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Failed to load lexicon: $e')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _addEntry(context, ref),
        child: const Icon(Icons.add),
      ),
    );
  }
}
