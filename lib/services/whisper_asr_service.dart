import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart';

/// Thrown when Whisper weight files are missing locally (documents dir and
/// optional bundled assets).
class WhisperModelsMissingException implements Exception {
  WhisperModelsMissingException(this.directory, this.requiredFiles);

  final String directory;
  final List<String> requiredFiles;

  @override
  String toString() => 'Local Whisper models not found. Add these files to:\n'
      '$directory\n'
      '${requiredFiles.join('\n')}';
}

/// On-device Whisper Base (multilingual) via sherpa-onnx.
class WhisperAsrService {
  WhisperAsrService();

  static const String tinyModelId = 'tiny';
  static const String baseModelId = 'base';

  static const Map<String, _WhisperModelSpec> _modelSpecs =
      <String, _WhisperModelSpec>{
    tinyModelId: _WhisperModelSpec(
      id: tinyModelId,
      label: 'Whisper Tiny',
      directoryName: 'sherpa-onnx-whisper-tiny',
      huggingFaceResolve:
          'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-tiny/resolve/main',
      fileNames: <String>[
        'tiny-encoder.int8.onnx',
        'tiny-decoder.int8.onnx',
        'tiny-tokens.txt',
      ],
    ),
    baseModelId: _WhisperModelSpec(
      id: baseModelId,
      label: 'Whisper Base',
      directoryName: 'sherpa-onnx-whisper-base',
      huggingFaceResolve:
          'https://huggingface.co/csukuangfj/sherpa-onnx-whisper-base/resolve/main',
      fileNames: <String>[
        'base-encoder.int8.onnx',
        'base-decoder.int8.onnx',
        'base-tokens.txt',
      ],
      bundledAssetPrefix: 'assets/sherpa_whisper_base/',
    ),
  };

  static const Map<String, String> _localeLanguageAliases = <String, String>{
    'cmn': 'zh',
    'zho': 'zh',
    'chi': 'zh',
    'yue': 'zh',
    'wuu': 'zh',
    'nan': 'zh',
    'eng': 'en',
  };

  OfflineRecognizer? _recognizer;
  String _appliedLanguage = '';
  String _appliedModelId = '';
  String _loadedModelId = '';
  String? _encoderPath;
  String? _decoderPath;
  String? _tokensPath;

  bool get isReady => _recognizer != null;

  static List<String> supportedModelIds() =>
      _modelSpecs.keys.toList(growable: false);

  static String modelLabelForId(String? modelId) => _specForId(modelId).label;

  static String normalizeWhisperLanguageCode(String? value) {
    if (value == null || value.trim().isEmpty) {
      return '';
    }
    final head = value.split(RegExp(r'[_-]')).first.trim().toLowerCase();
    if (head.isEmpty) {
      return '';
    }
    if (_localeLanguageAliases.containsKey(head)) {
      return _localeLanguageAliases[head]!;
    }
    if (head.length == 2) {
      return head;
    }
    return '';
  }

  /// Empty string lets Whisper pick the language (multilingual model).
  static String whisperLanguageFromLocaleId(String? localeId) {
    return normalizeWhisperLanguageCode(localeId);
  }

  /// Returns a single language hint when only one language is enabled.
  /// Otherwise Whisper falls back to automatic detection.
  static String whisperLanguageFromLanguageCodes(Iterable<String> codes) {
    final normalized = <String>{
      for (final code in codes)
        if (normalizeWhisperLanguageCode(code).isNotEmpty)
          normalizeWhisperLanguageCode(code),
    };
    if (normalized.length == 1) {
      return normalized.first;
    }
    return '';
  }

  Future<Directory> modelDirectory(String modelId) async {
    final spec = _specForId(modelId);
    final dir = await getApplicationDocumentsDirectory();
    return Directory(p.join(dir.path, spec.directoryName));
  }

  /// Human-readable storage path for UI (documents subdirectory).
  Future<String> modelDirectoryPath(String modelId) async {
    final d = await modelDirectory(modelId);
    return d.path;
  }

  /// True if all three files exist under the app documents directory with
  /// plausible size (does not verify assets).
  Future<bool> hasModelsOnDisk(String modelId) async {
    final spec = _specForId(modelId);
    final dir = await modelDirectory(modelId);
    if (!await dir.exists()) {
      return false;
    }
    for (final name in spec.fileNames) {
      final f = File(p.join(dir.path, name));
      if (!await f.exists() || await f.length() <= 1024) {
        return false;
      }
    }
    return true;
  }

  /// Downloads missing files from [huggingFaceResolve] into the app documents
  /// directory. Existing valid files are skipped. Recognition runs locally
  /// after download; only this step uses the network.
  Future<void> downloadModelsFromHuggingFace({
    required String modelId,
    void Function(double progress)? onProgress,
  }) async {
    final spec = _specForId(modelId);
    final dir = await modelDirectory(modelId);
    await dir.create(recursive: true);

    var doneBytes = 0;
    final sizes = await _fetchContentLengths(spec);
    final totalBytes =
        sizes.values.fold<int>(0, (a, b) => a + b).clamp(1, 1 << 30);

    for (final name in spec.fileNames) {
      final out = File(p.join(dir.path, name));
      if (await out.exists() && await out.length() > 1024) {
        doneBytes += sizes[name] ?? 0;
        onProgress?.call((doneBytes / totalBytes).clamp(0.0, 1.0));
        continue;
      }
      final url = '${spec.huggingFaceResolve}/$name';
      await _downloadFile(
        url,
        out,
        baseDoneBytes: doneBytes,
        totalBytes: totalBytes,
        onProgress: onProgress,
      );
      doneBytes += sizes[name] ?? 0;
    }

    _assignModelPaths(spec, dir.path);
    _resetRecognizer();
    onProgress?.call(1.0);
  }

  Future<Map<String, int>> _fetchContentLengths(_WhisperModelSpec spec) async {
    final map = <String, int>{};
    final client = HttpClient();
    try {
      for (final name in spec.fileNames) {
        final uri = Uri.parse('${spec.huggingFaceResolve}/$name');
        final rq = await client.headUrl(uri);
        final rs = await rq.close();
        final n = rs.headers.contentLength;
        map[name] = n > 0 ? n : 12 * 1024 * 1024;
      }
    } finally {
      client.close(force: true);
    }
    return map;
  }

  Future<void> _downloadFile(
    String url,
    File out, {
    required int baseDoneBytes,
    required int totalBytes,
    void Function(double progress)? onProgress,
  }) async {
    final uri = Uri.parse(url);
    final client = HttpClient();
    try {
      final req = await client.getUrl(uri);
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw HttpException('GET $url → ${resp.statusCode}');
      }
      final sink = out.openWrite();
      try {
        var got = baseDoneBytes;
        await for (final chunk in resp) {
          sink.add(chunk);
          got += chunk.length;
          onProgress?.call((got / totalBytes).clamp(0.0, 1.0));
        }
      } finally {
        await sink.close();
      }
    } finally {
      client.close(force: true);
    }
  }

  void _assignModelPaths(_WhisperModelSpec spec, String dirPath) {
    _encoderPath = p.join(dirPath, spec.fileNames[0]);
    _decoderPath = p.join(dirPath, spec.fileNames[1]);
    _tokensPath = p.join(dirPath, spec.fileNames[2]);
    _loadedModelId = spec.id;
  }

  /// Removes downloaded ONNX files from the app documents folder (not bundled
  /// assets). Frees disk space; download again from Settings when needed.
  Future<void> deleteDownloadedModels(String modelId) async {
    final spec = _specForId(modelId);
    final dir = await modelDirectory(modelId);
    if (!await dir.exists()) {
      return;
    }
    for (final name in spec.fileNames) {
      final f = File(p.join(dir.path, name));
      if (await f.exists()) {
        await f.delete();
      }
    }
    if (_loadedModelId == spec.id) {
      _encoderPath = null;
      _decoderPath = null;
      _tokensPath = null;
      _loadedModelId = '';
    }
    if (_appliedModelId == spec.id) {
      _resetRecognizer();
    }
  }

  /// Ensures model files exist: documents directory first, then optional
  /// bundled assets. Use [downloadModelsFromHuggingFace] in Settings if files
  /// are missing.
  Future<void> ensureLocalModels(String modelId) async {
    final spec = _specForId(modelId);
    final dir = await modelDirectory(modelId);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    for (final name in spec.fileNames) {
      final f = File(p.join(dir.path, name));
      if (await f.exists() && await f.length() > 1024) {
        continue;
      }
      final ok = await _tryCopyBundledAsset(spec, name, f);
      if (!ok || !await f.exists() || await f.length() <= 1024) {
        throw WhisperModelsMissingException(
          dir.path,
          List<String>.from(spec.fileNames),
        );
      }
    }

    _assignModelPaths(spec, dir.path);
  }

  Future<bool> _tryCopyBundledAsset(
    _WhisperModelSpec spec,
    String name,
    File dest,
  ) async {
    final prefix = spec.bundledAssetPrefix;
    if (prefix == null || prefix.isEmpty) {
      return false;
    }
    try {
      final data = await rootBundle.load('$prefix$name');
      final bytes = data.buffer.asUint8List();
      if (bytes.length <= 1024) {
        return false;
      }
      await dest.writeAsBytes(bytes, flush: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// ISO-639-1 single word or empty string for automatic language detection.
  OfflineRecognizerConfig _configForLanguage(String language) {
    final enc = _encoderPath!;
    final dec = _decoderPath!;
    final tok = _tokensPath!;
    return OfflineRecognizerConfig(
      feat: const FeatureConfig(sampleRate: 16000, featureDim: 80),
      model: OfflineModelConfig(
        whisper: OfflineWhisperModelConfig(
          encoder: enc,
          decoder: dec,
          language: language,
          task: 'transcribe',
        ),
        tokens: tok,
        modelType: 'whisper',
        numThreads: 2,
        debug: false,
        provider: 'cpu',
      ),
    );
  }

  Future<void> ensureRecognizer({
    required String modelId,
    required String whisperLanguage,
  }) async {
    if (_encoderPath == null || _decoderPath == null || _tokensPath == null) {
      throw StateError('Models missing; call ensureLocalModels first.');
    }
    if (_recognizer != null &&
        (whisperLanguage != _appliedLanguage || modelId != _appliedModelId)) {
      // Recreate the native recognizer when the requested language changes.
      // This is more stable on mobile than updating the config in place.
      _resetRecognizer();
    }
    _recognizer ??= OfflineRecognizer(_configForLanguage(whisperLanguage));
    _appliedLanguage = whisperLanguage;
    _appliedModelId = modelId;
  }

  /// [samples] mono float32 [-1, 1], typically 16 kHz.
  String transcribeWaveform(Float32List samples, int sampleRate) {
    final rec = _recognizer;
    if (rec == null) {
      return '';
    }
    final stream = rec.createStream();
    try {
      stream.acceptWaveform(samples: samples, sampleRate: sampleRate);
      rec.decode(stream);
      return rec.getResult(stream).text.trim();
    } finally {
      stream.free();
    }
  }

  /// Little-endian PCM16 from a byte stream (e.g. [record] encoder). Drops a
  /// trailing odd byte if present. Avoids [Int16List.sublistView] length
  /// semantics (bytes vs samples), which caused RangeError on some buffers.
  static Float32List pcm16BytesToFloat32(Uint8List bytes) {
    final byteLen = bytes.length - (bytes.length % 2);
    if (byteLen < 2) {
      return Float32List(0);
    }
    final n = byteLen ~/ 2;
    final bd = ByteData.view(bytes.buffer, bytes.offsetInBytes, byteLen);
    final out = Float32List(n);
    for (var i = 0; i < n; i++) {
      out[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
    }
    return out;
  }

  void dispose() {
    _resetRecognizer();
  }

  void _resetRecognizer() {
    _recognizer?.free();
    _recognizer = null;
    _appliedLanguage = '';
    _appliedModelId = '';
  }

  static _WhisperModelSpec _specForId(String? modelId) {
    return _modelSpecs[modelId] ?? _modelSpecs[baseModelId]!;
  }
}

class _WhisperModelSpec {
  const _WhisperModelSpec({
    required this.id,
    required this.label,
    required this.directoryName,
    required this.huggingFaceResolve,
    required this.fileNames,
    this.bundledAssetPrefix,
  });

  final String id;
  final String label;
  final String directoryName;
  final String huggingFaceResolve;
  final List<String> fileNames;
  final String? bundledAssetPrefix;
}
