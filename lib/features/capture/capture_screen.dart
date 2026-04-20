import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../data/note_record.dart';
import '../../providers.dart';
import '../../services/glossary_service.dart';
import '../../services/speech_service.dart';
import '../notes/note_detail_screen.dart';

class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key});

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  final _glossary = const GlossaryService();
  String _liveText = '';
  String _lastError = '';
  bool _initializing = false;
  bool _listening = false;

  Future<bool> _ensureMicAndSpeech() async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      setState(() => _lastError = 'Microphone permission denied.');
      return false;
    }
    if (!kIsWeb && Platform.isIOS) {
      final speech = await Permission.speech.request();
      if (!speech.isGranted) {
        setState(() => _lastError = 'Speech recognition permission denied.');
        return false;
      }
    }
    return true;
  }

  ListenMode _listenMode() {
    if (kIsWeb) {
      return ListenMode.dictation;
    }
    return Platform.isIOS ? ListenMode.dictation : ListenMode.deviceDefault;
  }

  Future<void> _startListening() async {
    setState(() {
      _lastError = '';
      _initializing = true;
    });
    final okPerm = await _ensureMicAndSpeech();
    if (!okPerm) {
      setState(() => _initializing = false);
      return;
    }

    final speechService = ref.read(speechServiceProvider);
    final ready = await speechService.ensureInitialized(
      onStatus: (s) {
        if (s == 'done' || s == 'notListening') {
          if (mounted) {
            setState(() => _listening = false);
          }
        }
      },
      onError: (e) {
        if (mounted) {
          setState(() => _lastError = e.errorMsg);
        }
      },
    );
    if (!ready) {
      setState(() {
        _initializing = false;
        _lastError = 'Speech recognition is not available on this device.';
      });
      return;
    }

    final settings = ref.read(settingsRepositoryProvider);
    final localeId = await settings.getSpeechLocaleId();
    final engine = speechService.engine;

    try {
      await engine.listen(
        onResult: (result) {
          if (!mounted) {
            return;
          }
          setState(() => _liveText = result.recognizedWords);
        },
        localeId: localeId,
        pauseFor: const Duration(seconds: 4),
        listenFor: const Duration(minutes: 30),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          onDevice: true,
          listenMode: _listenMode(),
        ),
      );
      setState(() {
        _initializing = false;
        _listening = true;
      });
    } catch (e) {
      setState(() {
        _initializing = false;
        _listening = false;
        _lastError = 'Failed to start listening: $e';
      });
    }
  }

  Future<void> _stopListening() async {
    final speechService = ref.read(speechServiceProvider);
    await speechService.engine.stop();
    if (mounted) {
      setState(() => _listening = false);
    }
  }

  Future<void> _saveNote() async {
    final db = ref.read(appDatabaseProvider);
    final lexicon = await db.listLexicon();
    final processed = _glossary.apply(_liveText, lexicon);
    final now = DateTime.now();
    final title = DateFormat('yyyy-MM-dd HH:mm').format(now);
    final id = await db.insertNote(
      NoteRecord(
        id: null,
        title: title,
        body: processed,
        tags: '',
        source: 'note',
        createdAt: now,
        updatedAt: now,
      ),
    );
    ref.invalidate(notesListProvider);
    if (!mounted) {
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteDetailScreen(noteId: id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Capture'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Session transcript',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: SingleChildScrollView(
                    child: Text(
                      _liveText.isEmpty
                          ? 'Tap the microphone to dictate. Lexicon replacements apply when you save.'
                          : _liveText,
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ),
              ),
            ),
            if (_lastError.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _lastError,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _initializing
                        ? null
                        : (_listening ? _stopListening : _startListening),
                    icon: Icon(_listening ? Icons.stop : Icons.mic),
                    label: Text(_listening ? 'Stop' : 'Listen'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: (_liveText.trim().isEmpty || _listening)
                        ? null
                        : _saveNote,
                    child: const Text('Save note'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
