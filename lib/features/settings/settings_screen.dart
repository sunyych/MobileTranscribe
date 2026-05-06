import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../data/settings_repository.dart';
import '../../providers.dart';
import '../../services/whisper_asr_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const List<String> _coreWhisperLanguages = <String>['zh', 'en'];

  bool _loading = true;
  String? _selectedLocaleId;
  List<LocaleName> _locales = const [];
  List<InputDevice> _inputDevices = const [];
  String? _selectedInputDeviceId;
  bool _inputDevicesLoading = false;
  String? _inputDeviceError;

  String _selectedWhisperModelId = SettingsRepository.defaultWhisperModelId;
  Set<String> _enabledWhisperLanguages = Set<String>.from(
    SettingsRepository.defaultWhisperLanguageCodes,
  );

  String? _whisperDirPath;
  bool _whisperModelsReady = false;
  bool _whisperDownloading = false;
  double _whisperDownloadProgress = 0;
  String? _whisperStatusError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _refreshWhisperStatus({String? modelId}) async {
    if (!_mobileWhisper) {
      return;
    }
    final activeModelId = modelId ?? _selectedWhisperModelId;
    try {
      final w = ref.read(whisperAsrServiceProvider);
      final dir = await w.modelDirectoryPath(activeModelId);
      var ok = await w.hasModelsOnDisk(activeModelId);
      if (!ok) {
        try {
          await w.ensureLocalModels(activeModelId);
          ok = true;
        } catch (_) {
          ok = false;
        }
      }
      if (mounted && activeModelId == _selectedWhisperModelId) {
        setState(() {
          _whisperDirPath = dir;
          _whisperModelsReady = ok;
          _whisperStatusError = null;
        });
      }
    } catch (e) {
      if (mounted && activeModelId == _selectedWhisperModelId) {
        setState(() => _whisperStatusError = '$e');
      }
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final speech = ref.read(speechServiceProvider);
    final ok = await speech.ensureInitialized();
    final repo = ref.read(settingsRepositoryProvider);
    final savedLocale = await repo.getSpeechLocaleId();
    final savedWhisperModelId = await repo.getWhisperModelId();
    final savedWhisperLanguages = await repo.getWhisperLanguageCodes();
    final savedInputDevice = await repo.getInputDevicePreference();

    if (!ok) {
      setState(() {
        _loading = false;
        _locales = const [];
        _selectedLocaleId = savedLocale;
        _selectedInputDeviceId = savedInputDevice?.id;
        _selectedWhisperModelId = savedWhisperModelId;
        _enabledWhisperLanguages = savedWhisperLanguages.toSet();
      });
      await _refreshInputDevices(requestPermission: false);
      await _refreshWhisperStatus(modelId: savedWhisperModelId);
      return;
    }

    final locales = await speech.loadLocales();
    String? selected = savedLocale;
    if (selected != null && !locales.any((l) => l.localeId == selected)) {
      selected = null;
    }
    setState(() {
      _loading = false;
      _locales = locales;
      _selectedLocaleId = selected;
      _selectedInputDeviceId = savedInputDevice?.id;
      _selectedWhisperModelId = savedWhisperModelId;
      _enabledWhisperLanguages = savedWhisperLanguages.toSet();
    });
    await _refreshInputDevices(requestPermission: false);
    await _refreshWhisperStatus(modelId: savedWhisperModelId);
  }

  Future<void> _persist(String? localeId) async {
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setSpeechLocaleId(localeId);
    setState(() => _selectedLocaleId = localeId);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Speech locale saved')),
      );
    }
  }

  Future<void> _refreshInputDevices({
    required bool requestPermission,
  }) async {
    setState(() {
      _inputDevicesLoading = true;
      _inputDeviceError = null;
    });
    final recorder = AudioRecorder();
    try {
      final allowed = await recorder.hasPermission(request: requestPermission);
      if (!allowed) {
        if (mounted) {
          setState(() {
            _inputDevices = const [];
            _inputDeviceError =
                'Microphone permission is needed to list devices.';
          });
        }
        return;
      }
      final devices = await recorder.listInputDevices();
      if (mounted) {
        setState(() {
          _inputDevices = devices;
          if (_selectedInputDeviceId != null &&
              !devices.any((d) => d.id == _selectedInputDeviceId)) {
            _inputDeviceError =
                'Selected microphone is not currently connected.';
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _inputDeviceError = 'Failed to list microphones: $e');
      }
    } finally {
      await recorder.dispose();
      if (mounted) {
        setState(() => _inputDevicesLoading = false);
      }
    }
  }

  Future<void> _persistInputDevice(String? deviceId) async {
    InputDevice? device;
    for (final candidate in _inputDevices) {
      if (candidate.id == deviceId) {
        device = candidate;
        break;
      }
    }
    await ref.read(settingsRepositoryProvider).setInputDevicePreference(
          device == null
              ? null
              : InputDevicePreference(id: device.id, label: device.label),
        );
    setState(() => _selectedInputDeviceId = device?.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Microphone saved')),
      );
    }
  }

  Future<void> _persistWhisperModel(String modelId) async {
    final repo = ref.read(settingsRepositoryProvider);
    setState(() {
      _selectedWhisperModelId = modelId;
      _whisperDirPath = null;
      _whisperModelsReady = false;
      _whisperStatusError = null;
    });
    await repo.setWhisperModelId(modelId);
    await _refreshWhisperStatus(modelId: modelId);
  }

  Future<void> _persistWhisperLanguages(Set<String> codes) async {
    final normalized = <String>{
      for (final code in codes)
        if (code.trim().isNotEmpty) code.trim().toLowerCase(),
    };
    final repo = ref.read(settingsRepositoryProvider);
    await repo.setWhisperLanguageCodes(normalized);
    if (mounted) {
      setState(() => _enabledWhisperLanguages = normalized);
    }
  }

  Future<void> _setCoreWhisperLanguage(String code, bool enabled) async {
    final updated = Set<String>.from(_enabledWhisperLanguages);
    if (enabled) {
      updated.add(code);
    } else {
      updated.remove(code);
    }
    await _persistWhisperLanguages(updated);
  }

  Future<void> _addExtraWhisperLanguage(String code) async {
    final updated = Set<String>.from(_enabledWhisperLanguages)..add(code);
    await _persistWhisperLanguages(updated);
  }

  Future<void> _removeWhisperLanguage(String code) async {
    final updated = Set<String>.from(_enabledWhisperLanguages)..remove(code);
    await _persistWhisperLanguages(updated);
  }

  Future<void> _downloadWhisperModels() async {
    final modelLabel =
        WhisperAsrService.modelLabelForId(_selectedWhisperModelId);
    setState(() {
      _whisperDownloading = true;
      _whisperDownloadProgress = 0;
      _whisperStatusError = null;
    });
    try {
      await ref.read(whisperAsrServiceProvider).downloadModelsFromHuggingFace(
            modelId: _selectedWhisperModelId,
            onProgress: (p) {
              if (mounted) {
                setState(() => _whisperDownloadProgress = p);
              }
            },
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$modelLabel is installed')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _whisperStatusError = '$e');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Download failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _whisperDownloading = false;
          _whisperDownloadProgress = 0;
        });
        await _refreshWhisperStatus();
      }
    }
  }

  Future<void> _confirmDeleteWhisperModels() async {
    final modelLabel =
        WhisperAsrService.modelLabelForId(_selectedWhisperModelId);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove $modelLabel?'),
        content: Text(
          'Deletes the downloaded $modelLabel files from app storage on this '
          'device. You can download them again from here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (go != true || !mounted) {
      return;
    }
    await ref
        .read(whisperAsrServiceProvider)
        .deleteDownloadedModels(_selectedWhisperModelId);
    await _refreshWhisperStatus();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$modelLabel removed')),
      );
    }
  }

  bool get _mobileWhisper {
    if (kIsWeb) {
      return false;
    }
    return defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android;
  }

  String get _selectedWhisperModelLabel {
    return WhisperAsrService.modelLabelForId(_selectedWhisperModelId);
  }

  List<_LanguageOption> get _languageOptions {
    final byCode = <String, _LanguageOption>{
      'zh': const _LanguageOption(code: 'zh', label: 'Chinese'),
      'en': const _LanguageOption(code: 'en', label: 'English'),
    };

    for (final locale in _locales) {
      final code =
          WhisperAsrService.whisperLanguageFromLocaleId(locale.localeId);
      if (code.isEmpty) {
        continue;
      }
      byCode.putIfAbsent(
        code,
        () => _LanguageOption(
          code: code,
          label: _friendlyLanguageLabel(locale.name, code),
        ),
      );
    }

    final options = byCode.values.toList()
      ..sort((a, b) => a.label.compareTo(b.label));
    return options;
  }

  List<_LanguageOption> get _extraLanguageOptions {
    return _languageOptions
        .where(
          (option) =>
              !_coreWhisperLanguages.contains(option.code) &&
              !_enabledWhisperLanguages.contains(option.code),
        )
        .toList();
  }

  List<String> get _selectedExtraLanguages {
    final values = _enabledWhisperLanguages
        .where((code) => !_coreWhisperLanguages.contains(code))
        .toList()
      ..sort();
    return values;
  }

  String _friendlyLanguageLabel(String rawName, String code) {
    final cleaned = rawName.split('(').first.trim();
    if (cleaned.isNotEmpty) {
      return cleaned;
    }
    switch (code) {
      case 'zh':
        return 'Chinese';
      case 'en':
        return 'English';
      default:
        return code.toUpperCase();
    }
  }

  String _labelForLanguageCode(String code) {
    for (final option in _languageOptions) {
      if (option.code == code) {
        return option.label;
      }
    }
    return code.toUpperCase();
  }

  String _modelDescription(String modelId) {
    switch (modelId) {
      case WhisperAsrService.tinyModelId:
        return 'Faster startup and lighter download. Best when you want quick notes.';
      case WhisperAsrService.baseModelId:
      default:
        return 'Higher accuracy than Tiny, with a larger download and heavier runtime.';
    }
  }

  Widget _buildDesktopLocaleSection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Speech locale', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'English is recommended to start. Chinese locales appear when the '
          'OS has installed them.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          initialValue: _selectedLocaleId,
          decoration: const InputDecoration(
            labelText: 'Recognition locale',
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('System default'),
            ),
            ..._locales.map(
              (l) => DropdownMenuItem<String?>(
                value: l.localeId,
                child: Text('${l.name} (${l.localeId})'),
              ),
            ),
          ],
          onChanged: (v) => _persist(v),
        ),
      ],
    );
  }

  Widget _buildInputDeviceSection(ThemeData theme) {
    final selectedConnected = _selectedInputDeviceId == null ||
        _inputDevices.any((d) => d.id == _selectedInputDeviceId);
    final selectedValue = selectedConnected ? _selectedInputDeviceId : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Microphone', style: theme.textTheme.titleMedium),
            ),
            IconButton(
              tooltip: 'Refresh microphones',
              onPressed: _inputDevicesLoading
                  ? null
                  : () => _refreshInputDevices(requestPermission: false),
              icon: _inputDevicesLoading
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.primary,
                      ),
                    )
                  : const Icon(Icons.refresh),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String?>(
          initialValue: selectedValue,
          decoration: const InputDecoration(
            labelText: 'Input device',
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('System default'),
            ),
            ..._inputDevices.map(
              (device) => DropdownMenuItem<String?>(
                value: device.id,
                child: Text(device.label),
              ),
            ),
          ],
          onChanged: _inputDevicesLoading ? null : _persistInputDevice,
        ),
        if (_inputDeviceError != null) ...[
          const SizedBox(height: 8),
          Text(
            _inputDeviceError!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (_inputDevices.isEmpty && !_inputDevicesLoading) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _refreshInputDevices(requestPermission: true),
              icon: const Icon(Icons.mic),
              label: const Text('Allow microphone'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMobileLanguagesSection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Recognition languages', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Chinese and English start enabled by default. Leave one language '
          'enabled to bias recognition, or enable multiple languages to let '
          'Whisper auto-detect among them.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Chinese'),
          subtitle: const Text('Default on'),
          value: _enabledWhisperLanguages.contains('zh'),
          onChanged: (value) => _setCoreWhisperLanguage('zh', value),
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('English'),
          subtitle: const Text('Default on'),
          value: _enabledWhisperLanguages.contains('en'),
          onChanged: (value) => _setCoreWhisperLanguage('en', value),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: null,
          decoration: const InputDecoration(
            labelText: 'Add another language',
          ),
          hint: const Text('Choose a language'),
          items: [
            ..._extraLanguageOptions.map(
              (option) => DropdownMenuItem<String>(
                value: option.code,
                child: Text(option.label),
              ),
            ),
          ],
          onChanged: _extraLanguageOptions.isEmpty
              ? null
              : (value) {
                  if (value != null) {
                    _addExtraWhisperLanguage(value);
                  }
                },
        ),
        if (_selectedExtraLanguages.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final code in _selectedExtraLanguages)
                InputChip(
                  label: Text(_labelForLanguageCode(code)),
                  onDeleted: () => _removeWhisperLanguage(code),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildWhisperModelSection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Whisper model', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Pick the on-device model you want to use for capture, then download '
          'that model to this device.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        RadioGroup<String>(
          groupValue: _selectedWhisperModelId,
          onChanged: (value) {
            if (!_whisperDownloading && value != null) {
              _persistWhisperModel(value);
            }
          },
          child: Column(
            children: [
              for (final modelId in WhisperAsrService.supportedModelIds())
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: modelId,
                  title: Text(WhisperAsrService.modelLabelForId(modelId)),
                  subtitle: Text(_modelDescription(modelId)),
                  enabled: !_whisperDownloading,
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Icon(
              _whisperModelsReady
                  ? Icons.check_circle
                  : Icons.warning_amber_rounded,
              color: _whisperModelsReady
                  ? theme.colorScheme.primary
                  : theme.colorScheme.error,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _whisperModelsReady
                    ? '$_selectedWhisperModelLabel is installed'
                    : '$_selectedWhisperModelLabel is not installed',
                style: theme.textTheme.bodyLarge,
              ),
            ),
          ],
        ),
        if (_whisperDirPath != null) ...[
          const SizedBox(height: 8),
          Text(
            _whisperDirPath!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (_whisperStatusError != null) ...[
          const SizedBox(height: 8),
          Text(
            _whisperStatusError!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _whisperDownloading ? null : _downloadWhisperModels,
          icon: _whisperDownloading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: theme.colorScheme.onPrimary,
                  ),
                )
              : const Icon(Icons.download),
          label: Text(
            _whisperDownloading
                ? 'Downloading…'
                : (_whisperModelsReady
                    ? 'Re-download $_selectedWhisperModelLabel'
                    : 'Download $_selectedWhisperModelLabel'),
          ),
        ),
        if (_whisperDownloading) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _whisperDownloadProgress),
          const SizedBox(height: 4),
          Text(
            '${(_whisperDownloadProgress * 100).clamp(0, 100).toStringAsFixed(0)}%',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (_whisperModelsReady && !_whisperDownloading) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _confirmDeleteWhisperModels,
            child: Text('Remove $_selectedWhisperModelLabel'),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildInputDeviceSection(theme),
                    const SizedBox(height: 28),
                    if (_mobileWhisper)
                      _buildMobileLanguagesSection(theme)
                    else
                      _buildDesktopLocaleSection(theme),
                    if (_mobileWhisper) ...[
                      const SizedBox(height: 28),
                      _buildWhisperModelSection(theme),
                    ],
                    const SizedBox(height: 28),
                    Text('Privacy', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Text(
                      _mobileWhisper
                          ? 'Audio is transcribed locally with '
                              '$_selectedWhisperModelLabel. Optional model '
                              'downloads use HTTPS to Hugging Face; speech '
                              'never leaves the device after files are saved.'
                          : 'Speech audio is processed on-device by the '
                              'operating system when possible. Exact behavior '
                              'depends on OS and installed language packs.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _LanguageOption {
  const _LanguageOption({
    required this.code,
    required this.label,
  });

  final String code;
  final String label;
}
