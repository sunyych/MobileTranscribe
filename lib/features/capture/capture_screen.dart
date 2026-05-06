import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../data/note_record.dart';
import '../../data/settings_repository.dart';
import '../../providers.dart';
import '../../services/glossary_service.dart';
import '../../services/speech_service.dart';
import '../../services/whisper_asr_service.dart';
import '../notes/note_detail_screen.dart';

class CaptureScreen extends ConsumerStatefulWidget {
  const CaptureScreen({super.key});

  @override
  ConsumerState<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends ConsumerState<CaptureScreen> {
  static const int _whisperSampleRate = 16000;
  static const int _whisperBytesPerSecond = _whisperSampleRate * 2;
  static const int _whisperMinDecodeBytes = _whisperBytesPerSecond;
  static const int _whisperCommitBytes = _whisperBytesPerSecond * 8;
  static const int _whisperMinFinalDecodeBytes = 3200;

  final _glossary = const GlossaryService();
  final List<_TimedSegment> _segments = [];
  String _activeSegment = '';
  String _lastError = '';
  bool _initializing = false;
  bool _listening = false;
  bool _allDayMode = false;
  bool _keepListening = false;
  bool _restartQueued = false;
  bool _restartingSession = false;
  bool _manuallyStopped = false;
  int? _autoSaveNoteId;
  bool _autoSaveBusy = false;
  bool _autoSaveQueued = false;
  Timer? _autoSaveTimer;

  AudioRecorder? _whisperRecorder;
  BytesBuilder? _pcmBuilder;
  Timer? _whisperDecodeTimer;
  StreamSubscription<Uint8List>? _pcmSubscription;
  bool _whisperDecodeBusy = false;

  late final SpeechService _speechService;

  bool get _useMobileWhisper =>
      !kIsWeb && (Platform.isIOS || Platform.isAndroid);

  String get _sessionTranscript {
    return _formatTimedTranscript(includeActive: true);
  }

  @override
  void initState() {
    super.initState();
    _speechService = ref.read(speechServiceProvider);
    _speechService.addStatusListener(_handleSpeechStatus);
    _speechService.addErrorListener(_handleSpeechError);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadPreferences());
  }

  @override
  void dispose() {
    _speechService.removeStatusListener(_handleSpeechStatus);
    _speechService.removeErrorListener(_handleSpeechError);
    _autoSaveTimer?.cancel();
    _pcmSubscription?.cancel();
    _whisperDecodeTimer?.cancel();
    _whisperRecorder?.dispose();
    _setWakeLock(false);
    super.dispose();
  }

  Future<void> _loadPreferences() async {
    final allDay = await ref.read(settingsRepositoryProvider).getAllDayMode();
    if (mounted) {
      setState(() => _allDayMode = allDay);
    }
  }

  Future<bool> _ensureMicAndSpeech({bool requestIosSpeech = true}) async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      setState(() => _lastError = 'Microphone permission denied.');
      return false;
    }
    if (requestIosSpeech && !kIsWeb && Platform.isIOS) {
      final speech = await Permission.speech.request();
      if (!speech.isGranted) {
        setState(() => _lastError = 'Speech recognition permission denied.');
        return false;
      }
    }
    return true;
  }

  Future<void> _setWakeLock(bool enabled) async {
    try {
      await WakelockPlus.toggle(enable: enabled);
    } catch (_) {
      // Best-effort only.
    }
  }

  Future<void> _setAllDayMode(bool enabled) async {
    await ref.read(settingsRepositoryProvider).setAllDayMode(enabled);
    if (mounted) {
      setState(() => _allDayMode = enabled);
    }
  }

  InputDevice? _recordInputDevice(InputDevicePreference? preference) {
    if (preference == null || preference.id.trim().isEmpty) {
      return null;
    }
    return InputDevice(id: preference.id, label: preference.label);
  }

  Future<void> _ensureAutoSaveNote() async {
    if (_autoSaveNoteId != null) {
      return;
    }
    final now = DateTime.now();
    final db = ref.read(appDatabaseProvider);
    final id = await db.insertNote(
      NoteRecord(
        id: null,
        title: 'All-day ${DateFormat('yyyy-MM-dd').format(now)}',
        body: '',
        tags: 'all-day,transcript',
        source: 'daily',
        createdAt: now,
        updatedAt: now,
      ),
    );
    _autoSaveNoteId = id;
    ref.invalidate(notesListProvider);
  }

  void _scheduleAutoSave() {
    if (!_allDayMode || _autoSaveNoteId == null) {
      return;
    }
    _autoSaveTimer?.cancel();
    _autoSaveTimer = Timer(const Duration(seconds: 2), () {
      _flushAutoSave();
    });
  }

  Future<void> _flushAutoSave() async {
    final noteId = _autoSaveNoteId;
    if (!_allDayMode || noteId == null) {
      return;
    }
    if (_autoSaveBusy) {
      _autoSaveQueued = true;
      return;
    }

    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    _autoSaveBusy = true;
    try {
      final body = _formatTimedTranscript(includeActive: false);
      if (body.trim().isEmpty) {
        return;
      }
      final db = ref.read(appDatabaseProvider);
      final note = await db.getNote(noteId);
      if (note == null) {
        return;
      }
      final lexicon = await db.listLexicon();
      final processed = _glossary.apply(body, lexicon);
      await db.updateNote(
        note.copyWith(
          body: processed,
          updatedAt: DateTime.now(),
        ),
      );
      ref.invalidate(notesListProvider);
      ref.invalidate(noteByIdProvider(noteId));
    } finally {
      _autoSaveBusy = false;
      if (_autoSaveQueued) {
        _autoSaveQueued = false;
        _scheduleAutoSave();
      }
    }
  }

  AndroidRecordConfig _androidRecordConfig() {
    return const AndroidRecordConfig(
      service: AndroidService(
        title: 'Mobile Transcribe is transcribing',
        content: 'Screen can be off; transcription keeps running',
      ),
    );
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
    final okPerm =
        await _ensureMicAndSpeech(requestIosSpeech: !_useMobileWhisper);
    if (!okPerm) {
      setState(() => _initializing = false);
      return;
    }

    _keepListening = true;
    _manuallyStopped = false;
    _restartingSession = false;
    await _setWakeLock(true);
    if (_allDayMode) {
      try {
        await _ensureAutoSaveNote();
      } catch (e) {
        setState(() {
          _initializing = false;
          _listening = false;
          _lastError = 'Failed to prepare all-day note: $e';
        });
        _keepListening = false;
        await _setWakeLock(false);
        return;
      }
    }

    if (_useMobileWhisper) {
      await _startMobileWhisper();
      return;
    }

    final speechService = ref.read(speechServiceProvider);
    final ready = await speechService.ensureInitialized();
    if (!ready) {
      setState(() {
        _initializing = false;
        _lastError = 'Speech recognition is not available on this device.';
      });
      await _setWakeLock(false);
      return;
    }

    await _beginListeningCycle();
  }

  Future<void> _startMobileWhisper() async {
    final whisper = ref.read(whisperAsrServiceProvider);
    final settings = ref.read(settingsRepositoryProvider);
    final modelId = await settings.getWhisperModelId();
    final modelLabel = WhisperAsrService.modelLabelForId(modelId);
    setState(() => _lastError = '');
    try {
      await whisper.ensureLocalModels(modelId);
      final enabledLanguages = await settings.getWhisperLanguageCodes();
      final lang = WhisperAsrService.whisperLanguageFromLanguageCodes(
        enabledLanguages,
      );
      await whisper.ensureRecognizer(
        modelId: modelId,
        whisperLanguage: lang,
      );

      final recorder = AudioRecorder();
      if (!await recorder.hasPermission()) {
        setState(() {
          _initializing = false;
          _lastError = 'Microphone permission denied.';
        });
        await recorder.dispose();
        await _setWakeLock(false);
        return;
      }
      const encoder = AudioEncoder.pcm16bits;
      if (!await recorder.isEncoderSupported(encoder)) {
        setState(() {
          _initializing = false;
          _lastError = 'PCM streaming is not supported on this device.';
        });
        await recorder.dispose();
        await _setWakeLock(false);
        return;
      }

      final preferredInput = await settings.getInputDevicePreference();
      final cfg = RecordConfig(
        encoder: encoder,
        sampleRate: _whisperSampleRate,
        numChannels: 1,
        device: _recordInputDevice(preferredInput),
        androidConfig: _androidRecordConfig(),
      );

      _pcmBuilder = BytesBuilder(copy: false);
      _whisperRecorder = recorder;
      final stream = await recorder.startStream(cfg);
      _pcmSubscription = stream.listen((chunk) {
        _pcmBuilder?.add(chunk);
      });

      _whisperDecodeTimer = Timer.periodic(
        const Duration(milliseconds: 2500),
        (_) => _runWhisperPartialDecode(),
      );

      setState(() {
        _initializing = false;
        _listening = true;
      });
    } catch (e) {
      await _setWakeLock(false);
      final msg = e is WhisperModelsMissingException
          ? '$modelLabel is missing. Settings → Whisper model → Download selected model.'
          : 'Whisper setup failed: $e';
      setState(() {
        _initializing = false;
        _listening = false;
        _lastError = msg;
      });
    }
  }

  void _runWhisperPartialDecode() {
    if (!_keepListening || _whisperDecodeBusy || !_listening) {
      return;
    }
    final builder = _pcmBuilder;
    if (builder == null) {
      return;
    }
    final bytes = builder.toBytes();
    if (bytes.length < _whisperMinDecodeBytes) {
      return;
    }

    final shouldCommit = bytes.length >= _whisperCommitBytes;
    if (shouldCommit) {
      _pcmBuilder = BytesBuilder(copy: false);
    }

    _whisperDecodeBusy = true;
    final whisper = ref.read(whisperAsrServiceProvider);
    scheduleMicrotask(() {
      try {
        final f32 = WhisperAsrService.pcm16BytesToFloat32(bytes);
        final text = whisper.transcribeWaveform(f32, _whisperSampleRate).trim();
        if (mounted && _keepListening) {
          setState(() {
            if (shouldCommit) {
              _commitSegment(text);
              _activeSegment = '';
            } else {
              _activeSegment = text;
            }
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() => _lastError = 'Recognition error: $e');
        }
      } finally {
        _whisperDecodeBusy = false;
      }
    });
  }

  Future<void> _beginListeningCycle() async {
    if (!mounted || !_keepListening) {
      return;
    }

    final speechService = ref.read(speechServiceProvider);
    final engine = speechService.engine;
    if (engine.isListening) {
      return;
    }

    final settings = ref.read(settingsRepositoryProvider);
    final localeId = await settings.getSpeechLocaleId();

    try {
      await engine.listen(
        onResult: _handleSpeechResult,
        localeId: localeId,
        pauseFor: const Duration(seconds: 8),
        listenFor: const Duration(minutes: 30),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          onDevice: true,
          listenMode: _listenMode(),
          autoPunctuation: true,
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
    _keepListening = false;
    _manuallyStopped = true;
    _restartQueued = false;
    _restartingSession = false;

    if (_useMobileWhisper) {
      _whisperDecodeTimer?.cancel();
      _whisperDecodeTimer = null;
      await _pcmSubscription?.cancel();
      _pcmSubscription = null;
      await _whisperRecorder?.stop();
      await _whisperRecorder?.dispose();
      _whisperRecorder = null;

      final builder = _pcmBuilder;
      _pcmBuilder = null;

      String? finalText;
      if (builder != null && builder.isNotEmpty) {
        final bytes = builder.toBytes();
        if (bytes.length >= _whisperMinFinalDecodeBytes) {
          try {
            final whisper = ref.read(whisperAsrServiceProvider);
            final f32 = WhisperAsrService.pcm16BytesToFloat32(bytes);
            finalText = whisper
                .transcribeWaveform(
                  f32,
                  _whisperSampleRate,
                )
                .trim();
          } catch (_) {}
        }
      }

      final fallback = _activeSegment.trim();
      final toCommit =
          (finalText != null && finalText.isNotEmpty) ? finalText : fallback;

      await _setWakeLock(false);
      if (mounted) {
        if (toCommit.isNotEmpty) {
          setState(() {
            _commitSegment(toCommit);
            _activeSegment = '';
            _listening = false;
          });
        } else {
          setState(() {
            _activeSegment = '';
            _listening = false;
          });
        }
      }
      await _flushAutoSave();
      return;
    }

    final speechService = ref.read(speechServiceProvider);
    await speechService.engine.stop();
    await _setWakeLock(false);
    if (mounted) {
      setState(() => _listening = false);
    }
    await _flushAutoSave();
  }

  Future<void> _saveNote() async {
    if (_autoSaveNoteId != null) {
      await _flushAutoSave();
      if (!mounted) {
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NoteDetailScreen(noteId: _autoSaveNoteId!),
        ),
      );
      return;
    }

    final db = ref.read(appDatabaseProvider);
    final lexicon = await db.listLexicon();
    final processed = _glossary.apply(_sessionTranscript, lexicon);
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

  void _handleSpeechResult(SpeechRecognitionResult result) {
    if (!mounted) {
      return;
    }

    final recognized = result.recognizedWords.trim();
    if (result.finalResult) {
      setState(() {
        _commitSegment(recognized);
        _activeSegment = '';
      });
      return;
    }

    setState(() => _activeSegment = recognized);
  }

  void _handleSpeechStatus(String status) {
    if (!mounted) {
      return;
    }
    if (status == SpeechToText.doneStatus ||
        status == SpeechToText.notListeningStatus) {
      if (_restartingSession) {
        return;
      }
      if (_keepListening && !_manuallyStopped) {
        _scheduleRestart();
        return;
      }
      setState(() => _listening = false);
    }
  }

  void _handleSpeechError(SpeechRecognitionError error) {
    if (!mounted) {
      return;
    }

    setState(() => _lastError = error.errorMsg);

    if (!_keepListening || _manuallyStopped) {
      return;
    }
    if (error.permanent) {
      _keepListening = false;
      setState(() => _listening = false);
      return;
    }
    _scheduleRestart();
  }

  void _scheduleRestart() {
    if (_restartQueued || !_keepListening || _manuallyStopped) {
      return;
    }
    _restartQueued = true;
    Future<void>.delayed(const Duration(milliseconds: 250), () async {
      _restartQueued = false;
      if (!mounted || !_keepListening || _manuallyStopped) {
        return;
      }
      _restartingSession = true;
      final speechService = ref.read(speechServiceProvider);
      try {
        await speechService.engine.stop();
      } catch (_) {
        // Some platforms have already ended the session by this point.
      }
      if (mounted) {
        setState(() => _listening = false);
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      _restartingSession = false;
      await _beginListeningCycle();
    });
  }

  void _commitSegment(String text) {
    final normalized = _normalizeSegment(text);
    if (normalized.isEmpty) {
      return;
    }
    if (_segments.isNotEmpty &&
        _normalizeSegment(_segments.last.text) == normalized) {
      return;
    }
    _segments.add(
      _TimedSegment(
        text: text.trim(),
        committedAt: DateTime.now(),
      ),
    );
    _scheduleAutoSave();
  }

  String _normalizeSegment(String text) {
    return text.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  String _formatTimedTranscript({required bool includeActive}) {
    final items = <_TimedSegment>[
      ..._segments,
      if (includeActive && _activeSegment.trim().isNotEmpty)
        _TimedSegment(
          text: _activeSegment.trim(),
          committedAt: DateTime.now(),
        ),
    ];
    if (items.isEmpty) {
      return '';
    }

    final bucketFormat = DateFormat('yyyy-MM-dd HH:00');
    final timeFormat = DateFormat('HH:mm:ss');
    final buffer = StringBuffer();
    String? currentBucket;

    for (final item in items) {
      final bucket = bucketFormat.format(item.committedAt);
      if (bucket != currentBucket) {
        if (buffer.isNotEmpty) {
          buffer.writeln();
        }
        buffer.writeln('## $bucket');
        currentBucket = bucket;
      }
      buffer.writeln('- ${timeFormat.format(item.committedAt)} ${item.text}');
    }

    return buffer.toString().trimRight();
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
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('All-day mode'),
              subtitle: Text(
                _autoSaveNoteId == null
                    ? 'Keeps a time-bucketed daily note while listening'
                    : 'Saving to note #$_autoSaveNoteId',
              ),
              value: _allDayMode,
              onChanged: _listening || _initializing ? null : _setAllDayMode,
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
                      _sessionTranscript.isEmpty
                          ? 'Tap the microphone to dictate. Lexicon replacements apply when you save.'
                          : _sessionTranscript,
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
                    onPressed: (_sessionTranscript.trim().isEmpty || _listening)
                        ? null
                        : _saveNote,
                    child: Text(
                      _autoSaveNoteId == null ? 'Save note' : 'Open note',
                    ),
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

class _TimedSegment {
  const _TimedSegment({
    required this.text,
    required this.committedAt,
  });

  final String text;
  final DateTime committedAt;
}
