import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/stt_models.dart';
import '../services/stt_transcript_store.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import '../widgets/confirm_dialog.dart';
import 'api_key_wizard_screen.dart';

/// 5.26.189: AI Speech-to-Text (STT) provider, model, endpoint & secure API key settings.
class SttSettingsScreen extends StatefulWidget {
  const SttSettingsScreen({super.key, this.store});

  final SttTranscriptStore? store;

  @override
  State<SttSettingsScreen> createState() => _SttSettingsScreenState();
}

class _SttSettingsScreenState extends State<SttSettingsScreen> {
  SttTranscriptStore? _store;
  SttSettings _settings = const SttSettings();
  Map<String, SttKeyStatus> _keyStatuses = const {};
  bool _initialized = false;
  bool _loading = true;
  bool _obscureKey = true;
  bool _savingKey = false;

  final TextEditingController _modelController = TextEditingController();
  final TextEditingController _customUrlController = TextEditingController();
  final TextEditingController _clovaUrlController = TextEditingController();
  final TextEditingController _keyController = TextEditingController();

  static const _languageOptions = [
    ('ko', '한국어 (기본)'),
    ('en', '영어 (en)'),
    ('ja', '일본어 (ja)'),
    ('auto', '자동 감지'),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _init();
    }
  }

  @override
  void dispose() {
    _modelController.dispose();
    _customUrlController.dispose();
    _clovaUrlController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final bridge = AppStateScope.of(context).nativeBridge;
    final store = widget.store ?? await SttTranscriptStore.open();
    final settings = store.loadSettings();
    final statuses = await bridge.sttStatus(SttProviderPresets.allWireIds);
    if (!mounted) return;
    _store = store;
    _settings = settings;
    _modelController.text = settings.effectiveModel;
    _customUrlController.text = settings.customBaseUrl;
    _clovaUrlController.text = settings.clovaInvokeUrl;
    setState(() {
      _keyStatuses = statuses;
      _loading = false;
    });
  }

  Future<void> _refreshKeyStatuses() async {
    final bridge = AppStateScope.of(context).nativeBridge;
    final statuses = await bridge.sttStatus(SttProviderPresets.allWireIds);
    if (mounted) {
      setState(() => _keyStatuses = statuses);
    }
  }

  Future<void> _updateSettings(SttSettings next) async {
    setState(() => _settings = next);
    await _store?.saveSettings(next);
  }

  void _selectProvider(SttProviderId id) {
    final preset = SttProviderPresets.byId(id);
    _modelController.text = preset.defaultModel;
    _keyController.clear();
    _updateSettings(_settings.copyWith(
      providerId: id,
      model: preset.defaultModel,
    ));
  }

  Future<void> _saveApiKey() async {
    var raw = _keyController.text.trim();
    if (_settings.providerId == SttProviderId.rtzrVito &&
        raw.isNotEmpty &&
        !RtzrVitoCredentials.parse(raw).isComplete) {
      _snack('RTZR VITO는 ‘Client ID:Client Secret’ 형식으로 입력해 주세요.');
      return;
    }
    if (raw.isEmpty) {
      _snack('API 키를 입력해 주세요.');
      return;
    }
    setState(() => _savingKey = true);
    try {
      final bridge = AppStateScope.of(context).nativeBridge;
      final ok = await bridge.sttSaveKey(_settings.providerId.wireId, raw);
      if (!mounted) return;
      if (ok) {
        _keyController.clear();
        await _refreshKeyStatuses();
        _snack('${_settings.preset.shortName} API 키를 보안 저장소에 저장했어요.');
      } else {
        _snack('API 키를 저장하지 못했어요.');
      }
    } finally {
      if (mounted) setState(() => _savingKey = false);
    }
  }

  Future<void> _deleteApiKey() async {
    final confirmed = await confirmDelete(
      context,
      title: '${_settings.preset.shortName} API 키를 삭제할까요?',
      message: '기기 보안 저장소에서 해당 제공자의 API 키가 완전히 삭제돼요.',
      confirmKey: const ValueKey('stt-key-delete-confirm'),
    );
    if (!confirmed || !mounted) return;
    final bridge = AppStateScope.of(context).nativeBridge;
    final ok = await bridge.sttDeleteKey(_settings.providerId.wireId);
    if (!mounted) return;
    if (ok) {
      await _refreshKeyStatuses();
      _snack('API 키를 삭제했어요.');
    }
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  String _previewNormalizedUrl() {
    final raw = _settings.providerId == SttProviderId.clova
        ? _clovaUrlController.text
        : _customUrlController.text;
    if (raw.trim().isEmpty) return '';
    try {
      final uri = _settings.providerId == SttProviderId.clova
          ? SttProviderPresets.normalizeClovaEndpoint(raw)
          : SttProviderPresets.normalizeOpenAiEndpoint(raw);
      return uri.toString();
    } on FormatException catch (e) {
      return e.message;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final preset = _settings.preset;
    final keyStatus = _keyStatuses[preset.id.wireId] ?? SttKeyStatus.empty;

    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '음성 받아쓰기 · 설교 요약',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Security notice banner
                        SanctuaryCard(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.verified_user_rounded, color: c.accent, size: 22),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'API 키는 이 기기의 암호화 보안 저장소(Android KeyStore)에만 보관되며, '
                                  '설정 백업 파일이나 앱 로그에 절대 포함되지 않습니다.',
                                  style: TextStyle(fontSize: 13, color: c.secondary, height: 1.4),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Provider selection
                        const SanctuarySectionHeader(title: 'STT 제공자 선택', compact: true),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final p in SttProviderPresets.all) ...[
                                InkWell(
                                  key: ValueKey('stt-provider-${p.id.wireId}'),
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _selectProvider(p.id),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                                    child: Row(
                                      children: [
                                        Icon(
                                          _settings.providerId == p.id
                                              ? Icons.radio_button_checked_rounded
                                              : Icons.radio_button_off_rounded,
                                          color: _settings.providerId == p.id
                                              ? c.accent
                                              : c.tertiary,
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      p.displayName,
                                                      style: TextStyle(
                                                        fontWeight: FontWeight.w700,
                                                        fontSize: 14,
                                                        color: c.ink,
                                                      ),
                                                    ),
                                                  ),
                                                  if ((_keyStatuses[p.id.wireId]?.hasKey ?? false))
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color: c.surfaceMuted,
                                                        borderRadius: BorderRadius.circular(
                                                          LogosGeometry.pillRadius,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        '키 등록됨',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight: FontWeight.w700,
                                                          color: c.accent,
                                                        ),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                p.description,
                                                style: TextStyle(fontSize: 12.5, color: c.secondary),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (p != SttProviderPresets.all.last)
                                  Divider(height: 1, color: c.separator),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Model, Language & Custom Endpoint
                        const SanctuarySectionHeader(title: '모델 · 언어 설정', compact: true),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (preset.models.length > 1) ...[
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    for (final m in preset.models)
                                      ChoiceChip(
                                        label: Text(m),
                                        selected: _settings.effectiveModel == m,
                                        onSelected: (_) {
                                          _modelController.text = m;
                                          _updateSettings(_settings.copyWith(model: m));
                                        },
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (preset.allowCustomModel) ...[
                                TextField(textInputAction: TextInputAction.done, 
                                  key: const ValueKey('stt-model-input'),
                                  controller: _modelController,
                                  decoration: const InputDecoration(
                                    labelText: '모델명',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  onChanged: (v) =>
                                      _updateSettings(_settings.copyWith(model: v.trim())),
                                ),
                                const SizedBox(height: 12),
                              ],
                              if (preset.requiresCustomUrl) ...[
                                TextField(textInputAction: TextInputAction.done, 
                                  key: const ValueKey('stt-custom-url-input'),
                                  controller: preset.id == SttProviderId.clova
                                      ? _clovaUrlController
                                      : _customUrlController,
                                  keyboardType: TextInputType.url,
                                  decoration: InputDecoration(
                                    labelText: preset.customUrlLabel,
                                    hintText: preset.customUrlHint,
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  onChanged: (v) {
                                    if (preset.id == SttProviderId.clova) {
                                      _updateSettings(_settings.copyWith(clovaInvokeUrl: v.trim()));
                                    } else {
                                      _updateSettings(_settings.copyWith(customBaseUrl: v.trim()));
                                    }
                                  },
                                ),
                                if (preset.id == SttProviderId.customOpenai &&
                                    RtzrVitoCredentials.isVitoUrl(_customUrlController.text)) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    'RTZR VITO(openapi.vito.ai)는 OpenAI 호환 API가 아니에요. 이 주소는 VITO 전용 방식(인증 → 변환 → 결과 확인)으로 처리돼요. 제공자 목록의 ‘RTZR VITO (sommers)’를 선택하면 더 편해요.',
                                    key: const ValueKey('stt-vito-custom-hint'),
                                    style: TextStyle(fontSize: 12.5, color: c.accent, height: 1.4),
                                  ),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton(
                                      key: const ValueKey('stt-vito-switch'),
                                      onPressed: () => _selectProvider(SttProviderId.rtzrVito),
                                      child: const Text('VITO 한국어(추천)로 바꾸기'),
                                    ),
                                  ),
                                ],
                                if (_previewNormalizedUrl().isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    '호출 주소: ${_previewNormalizedUrl()}',
                                    style: TextStyle(fontSize: 12, color: c.secondary),
                                  ),
                                ],
                                const SizedBox(height: 12),
                              ],
                              Text(
                                '인식 언어',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: c.ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  for (final (code, label) in _languageOptions)
                                    ChoiceChip(
                                      label: Text(label),
                                      selected: _settings.effectiveLanguage == code,
                                      onSelected: (_) =>
                                          _updateSettings(_settings.copyWith(language: code)),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // 5.26.207: guided 30-second key setup.
                        SanctuaryCard(
                          child: ListTile(
                            key: const ValueKey('stt-open-key-wizard'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.auto_fix_high_rounded),
                            title: const Text('30초 API 키 연동 마법사'),
                            subtitle: const Text('무료 키 받기 · 클립보드 자동 감지 · 연결 테스트 · 가족 전달'),
                            trailing: const Icon(Icons.chevron_right_rounded),
                            onTap: () async {
                              await Navigator.of(context).push<void>(
                                MaterialPageRoute<void>(builder: (_) => const ApiKeyWizardScreen()),
                              );
                              if (mounted) await _refreshKeyStatuses();
                            },
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Secure API Key Entry
                        SanctuarySectionHeader(
                          title: '${preset.shortName} API 키 관리',
                          compact: true,
                        ),
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    keyStatus.hasKey
                                        ? Icons.lock_rounded
                                        : Icons.lock_open_rounded,
                                    size: 18,
                                    color: keyStatus.hasKey ? c.accent : c.tertiary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      keyStatus.hasKey
                                          ? '보안 저장됨: ${keyStatus.masked}'
                                          : '등록된 API 키가 없어요',
                                      key: const ValueKey('stt-key-status'),
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: keyStatus.hasKey ? c.ink : c.secondary,
                                      ),
                                    ),
                                  ),
                                  if (keyStatus.hasKey)
                                    TextButton(
                                      key: const ValueKey('stt-key-delete'),
                                      onPressed: _deleteApiKey,
                                      child: const Text('삭제'),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              TextField(textInputAction: TextInputAction.done, 
                                key: const ValueKey('stt-key-input'),
                                controller: _keyController,
                                obscureText: _obscureKey,
                                autocorrect: false,
                                enableSuggestions: false,
                                decoration: InputDecoration(
                                  labelText: preset.id == SttProviderId.rtzrVito
                                      ? (keyStatus.hasKey
                                          ? '새 Client ID · Client Secret으로 교체'
                                          : 'Client ID:Client Secret 입력')
                                      : keyStatus.hasKey
                                          ? '새 API 키로 교체'
                                          : '${preset.shortName} API 키 입력',
                                  hintText: preset.keyHint,
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                  suffixIcon: IconButton(
                                    tooltip: _obscureKey ? '키 표시' : '키 숨기기',
                                    icon: Icon(
                                      _obscureKey
                                          ? Icons.visibility_rounded
                                          : Icons.visibility_off_rounded,
                                    ),
                                    onPressed: () => setState(() => _obscureKey = !_obscureKey),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                key: const ValueKey('stt-key-save'),
                                onPressed: _savingKey ? null : _saveApiKey,
                                icon: const Icon(Icons.key_rounded, size: 18),
                                label: Text(keyStatus.hasKey ? '키 저장' : 'API 키 보안 저장'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}
