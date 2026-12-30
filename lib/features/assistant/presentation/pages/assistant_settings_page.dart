import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/assistant_orchestrator.dart';
import '../../data/assistant_settings_repository.dart';
import '../../data/llm_provider.dart';
import '../../domain/entities/assistant_config.dart';
import '../bloc/assistant_bloc.dart';
import '../bloc/assistant_event_state.dart';

class AssistantSettingsPage extends StatefulWidget {
  const AssistantSettingsPage({super.key});

  @override
  State<AssistantSettingsPage> createState() => _AssistantSettingsPageState();
}

class _AssistantSettingsPageState extends State<AssistantSettingsPage> {
  final _repo = sl<AssistantSettingsRepository>();
  final _orchestrator = sl<AssistantOrchestrator>();
  final _apiKey = TextEditingController();
  final _model = TextEditingController();
  final _baseUrl = TextEditingController();

  AssistantProviderKind _provider = AssistantProviderKind.offline;
  bool _hasExistingKey = false;
  bool _obscureKey = true;
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  String? _testResult;
  bool _testSucceeded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _apiKey.dispose();
    _model.dispose();
    _baseUrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final config = await _repo.loadConfig();
    final key = await _repo.getApiKey(config.provider);
    if (!mounted) return;
    setState(() {
      _provider = config.provider;
      _model.text = config.model;
      _baseUrl.text = config.baseUrl;
      _apiKey.text = key ?? '';
      _hasExistingKey = key != null && key.isNotEmpty;
      _loading = false;
    });
  }

  Future<void> _switchProvider(AssistantProviderKind next) async {
    final key = await _repo.getApiKey(next);
    if (!mounted) return;
    setState(() {
      _provider = next;
      _testResult = null;
      _apiKey.text = key ?? '';
      _hasExistingKey = key != null && key.isNotEmpty;
      if (next == AssistantProviderKind.gemini) {
        _model.text = AssistantConfig.defaultGeminiModel;
      } else if (next == AssistantProviderKind.openAiCompatible) {
        _model.text = AssistantConfig.defaultOpenAiModel;
        if (_baseUrl.text.trim().isEmpty) {
          _baseUrl.text = AssistantConfig.defaultOpenAiBaseUrl;
        }
      }
    });
  }

  /// Entries can hold bank details captured from notifications, so nothing is
  /// sent to an AI provider before the user has agreed to it.
  Future<bool> _confirmDataConsent() async {
    if (await _repo.hasDataConsent()) return true;
    if (!mounted) return false;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kirim data ke layanan AI?'),
        content: const Text(
          'Isi chat, memori pribadi, serta catatan, keuangan, dan kendaraan '
          'yang dibaca asisten akan dikirim lewat internet ke penyedia yang '
          'kamu pilih. Pada paket gratis, penyedia bisa memakai data itu untuk '
          'mengembangkan produknya.\n\n'
          'Kamu bisa kembali ke mode offline kapan saja.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Setuju'),
          ),
        ],
      ),
    );
    if (agreed != true) return false;
    await _repo.saveDataConsent();
    return true;
  }

  Future<void> _save() async {
    if (_provider == AssistantProviderKind.openAiCompatible) {
      final urlError = AssistantConfig.baseUrlError(_baseUrl.text);
      if (urlError != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(urlError)));
        return;
      }
    }
    if (_provider != AssistantProviderKind.offline &&
        !await _confirmDataConsent()) {
      return;
    }
    if (!mounted) return;
    setState(() => _saving = true);
    try {
      await _repo.saveConfig(
        provider: _provider,
        model: _model.text.trim(),
        baseUrl: _baseUrl.text.trim(),
      );
      if (_provider != AssistantProviderKind.offline) {
        await _repo.saveApiKey(_provider, _apiKey.text.trim());
      }
      if (!mounted) return;
      context.read<AssistantBloc>().add(const AssistantConfigReloaded());
      setState(() {
        _hasExistingKey = _apiKey.text.trim().isNotEmpty;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pengaturan asisten AI tersimpan.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    final key = _apiKey.text.trim();
    if (key.isEmpty) {
      setState(() {
        _testSucceeded = false;
        _testResult = 'Masukkan API key terlebih dahulu.';
      });
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    try {
      final config = AssistantConfig(
        provider: _provider,
        model: _model.text.trim().isEmpty
            ? (_provider == AssistantProviderKind.gemini
                  ? AssistantConfig.defaultGeminiModel
                  : AssistantConfig.defaultOpenAiModel)
            : _model.text.trim(),
        baseUrl: _baseUrl.text.trim().isEmpty
            ? AssistantConfig.defaultOpenAiBaseUrl
            : _baseUrl.text.trim(),
        hasApiKey: true,
      );
      final reply = await _orchestrator.testConnection(
        config: config,
        apiKey: key,
      );
      if (!mounted) return;
      setState(() {
        _testSucceeded = true;
        _testResult = reply;
      });
    } on LlmException catch (error) {
      if (!mounted) return;
      setState(() {
        _testSucceeded = false;
        _testResult = error.message;
      });
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CeilaColors.of(context);
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Asisten AI (BYOK)')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              Text(
                'Memuat pengaturan AI...',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Asisten AI (BYOK)')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.task.bg,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, color: colors.task.fg, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'API key disimpan terenkripsi di Android Keystore perangkatmu '
                    'dan tidak ikut masuk ke file cadangan JSON. Saat AI aktif, isi '
                    'chat dan data yang dibaca asisten dikirim ke penyedia AI.',
                    style: TextStyle(
                      color: colors.task.fg,
                      fontSize: 13,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Penyedia AI',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<AssistantProviderKind>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: AssistantProviderKind.offline,
                label: Text('Offline'),
              ),
              ButtonSegment(
                value: AssistantProviderKind.gemini,
                label: Text('Gemini'),
              ),
              ButtonSegment(
                value: AssistantProviderKind.openAiCompatible,
                label: Text('OpenAI API'),
              ),
            ],
            selected: {_provider},
            onSelectionChanged: (s) => _switchProvider(s.first),
          ),
          const SizedBox(height: 16),
          if (_provider == AssistantProviderKind.offline)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Mode offline aktif',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Ceila tidak memakai internet. Kamu tetap bisa memberi perintah '
                      'cepat seperti "keluar 25rb kopi", "tugas bayar listrik besok 09:00", '
                      '"saldo bulan ini", atau "ingat bahwa motor utamaku Vario 160".',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _provider == AssistantProviderKind.gemini
                          ? 'Google Gemini API (Google AI Studio)'
                          : 'Endpoint OpenAI-compatible (Groq / OpenRouter / Ollama)',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _provider == AssistantProviderKind.gemini
                          ? 'Buat API key gratis di aistudio.google.com lalu tempel di bawah.'
                          : 'Masukkan Base URL, nama model, dan API key dari penyedia pilihanmu.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _apiKey,
                      obscureText: _obscureKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: _hasExistingKey
                            ? 'API key (tersimpan terenkripsi)'
                            : 'API key',
                        hintText: _provider == AssistantProviderKind.gemini
                            ? 'AIza...'
                            : 'gsk_... atau sk-...',
                        suffixIcon: IconButton(
                          tooltip: _obscureKey
                              ? 'Tampilkan API key'
                              : 'Sembunyikan API key',
                          icon: Icon(
                            _obscureKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                          onPressed: () =>
                              setState(() => _obscureKey = !_obscureKey),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_provider ==
                        AssistantProviderKind.openAiCompatible) ...[
                      TextField(
                        controller: _baseUrl,
                        keyboardType: TextInputType.url,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Base URL',
                          hintText: 'https://api.groq.com/openai/v1',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ActionChip(
                            label: const Text('Groq (GPT-OSS)'),
                            onPressed: () => setState(() {
                              _baseUrl.text = 'https://api.groq.com/openai/v1';
                              _model.text = AssistantConfig.defaultOpenAiModel;
                            }),
                          ),
                          ActionChip(
                            label: const Text('OpenRouter'),
                            onPressed: () => setState(() {
                              _baseUrl.text = 'https://openrouter.ai/api/v1';
                              _model.text = 'openrouter/free';
                            }),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: _model,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Nama model',
                        hintText: AssistantConfig.defaultGeminiModel,
                      ),
                    ),
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _testing ? null : _testConnection,
                      icon: _testing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.wifi_tethering_rounded),
                      label: Text(_testing ? 'Menguji...' : 'Tes koneksi'),
                    ),
                    if (_testResult != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _testSucceeded
                              ? colors.income.bg
                              : colors.expense.bg,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              _testSucceeded
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              size: 18,
                              color: _testSucceeded
                                  ? colors.income.fg
                                  : colors.expense.fg,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _testResult!,
                                style: TextStyle(
                                  color: _testSucceeded
                                      ? colors.income.fg
                                      : colors.expense.fg,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Menyimpan...' : 'Simpan pengaturan AI'),
          ),
        ],
      ),
    );
  }
}
