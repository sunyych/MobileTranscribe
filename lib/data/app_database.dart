import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'lexicon_entry.dart';
import 'note_record.dart';

class AppDatabase {
  AppDatabase._(this._db);

  final Database _db;

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
CREATE TABLE notes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  tags TEXT NOT NULL DEFAULT '',
  source TEXT NOT NULL DEFAULT 'note',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
''');
    await db.execute('''
CREATE TABLE lexicon_entries (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  pattern TEXT NOT NULL,
  replacement TEXT NOT NULL,
  priority INTEGER NOT NULL DEFAULT 0
);
''');
    await db.execute(
      'CREATE UNIQUE INDEX idx_lexicon_pattern ON lexicon_entries(pattern);',
    );
  }

  static Future<AppDatabase> open() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'mobile_transcribe.db');
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: _onCreate,
    );
    return AppDatabase._(db);
  }

  /// For tests and tooling.
  static Future<AppDatabase> openInMemory() async {
    final db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: _onCreate,
    );
    return AppDatabase._(db);
  }

  Future<List<NoteRecord>> listNotes() async {
    final rows = await _db.query('notes', orderBy: 'created_at DESC');
    return rows.map(NoteRecord.fromMap).toList();
  }

  Future<NoteRecord?> getNote(int id) async {
    final rows = await _db.query('notes', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) {
      return null;
    }
    return NoteRecord.fromMap(rows.first);
  }

  Future<int> insertNote(NoteRecord note) async {
    return _db.insert('notes', note.toMap(forInsert: true));
  }

  Future<void> updateNote(NoteRecord note) async {
    final id = note.id;
    if (id == null) {
      throw ArgumentError('updateNote requires a persisted id');
    }
    await _db.update(
      'notes',
      note.toMap(forInsert: false),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteNote(int id) async {
    await _db.delete('notes', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<LexiconEntry>> listLexicon() async {
    final rows = await _db.query('lexicon_entries', orderBy: 'priority DESC');
    return rows.map(LexiconEntry.fromMap).toList();
  }

  Future<void> upsertLexicon(LexiconEntry entry) async {
    await _db.insert(
      'lexicon_entries',
      entry.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteLexicon(int id) async {
    await _db.delete('lexicon_entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> clearLexicon() async {
    await _db.delete('lexicon_entries');
  }

  Future<void> insertLexiconBatch(List<LexiconEntry> entries) async {
    final batch = _db.batch();
    for (final e in entries) {
      batch.insert(
        'lexicon_entries',
        e.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> close() async {
    await _db.close();
  }
}
