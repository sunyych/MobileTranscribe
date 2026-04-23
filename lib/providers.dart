import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/app_database.dart';
import 'data/lexicon_entry.dart';
import 'data/note_record.dart';
import 'data/settings_repository.dart';
import 'services/speech_service.dart';
import 'services/whisper_asr_service.dart';

/// Overridden in [main] with the opened singleton.
final appDatabaseProvider = Provider<AppDatabase>(
  (ref) => throw UnimplementedError('appDatabaseProvider must be overridden'),
);

final notesListProvider = FutureProvider<List<NoteRecord>>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  return db.listNotes();
});

final lexiconListProvider = FutureProvider<List<LexiconEntry>>((ref) async {
  final db = ref.watch(appDatabaseProvider);
  return db.listLexicon();
});

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(),
);

final speechServiceProvider = Provider<SpeechService>(
  (ref) => SpeechService(),
);

final whisperAsrServiceProvider = Provider<WhisperAsrService>((ref) {
  final service = WhisperAsrService();
  ref.onDispose(service.dispose);
  return service;
});

final noteByIdProvider = FutureProvider.family<NoteRecord?, int>(
  (ref, id) async {
    final db = ref.watch(appDatabaseProvider);
    return db.getNote(id);
  },
);
