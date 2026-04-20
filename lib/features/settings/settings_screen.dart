import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../providers.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _loading = true;
  String? _selectedLocaleId;
  List<LocaleName> _locales = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final speech = ref.read(speechServiceProvider);
    final ok = await speech.ensureInitialized();
    final repo = ref.read(settingsRepositoryProvider);
    final saved = await repo.getSpeechLocaleId();
    if (!ok) {
      setState(() {
        _loading = false;
        _locales = const [];
        _selectedLocaleId = saved;
      });
      return;
    }
    final locales = await speech.loadLocales();
    String? selected = saved;
    if (selected != null && !locales.any((l) => l.localeId == selected)) {
      selected = null;
    }
    setState(() {
      _loading = false;
      _locales = locales;
      _selectedLocaleId = selected;
    });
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          IconButton(
            tooltip: 'Refresh locales',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Speech locale', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    'English is recommended to start. Chinese locales appear when the OS has installed them.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    value: _selectedLocaleId,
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
                  const SizedBox(height: 24),
                  Text('Privacy', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(
                    'Speech audio is processed by the operating system. Network or on-device behavior depends on OS settings and language packs.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ],
              ),
      ),
    );
  }
}
